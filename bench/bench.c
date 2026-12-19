// bench: how fast a Linux environment runs the kinds of work Claude Code does.
//
// Built to compare File-Bridge's Linux (iSH-arm64) with others such as Swipterm, on the same
// phone. Every test does a fixed kind of work ("op") and reports ops per second, so results from
// different machines line up test by test. Each test is timed twice over:
//   cold  the very first run, small, as a program meets new code (emulators translate it first)
//   warm  the median of several longer runs, once the code has been seen
//
//   ./bench [-l label] [-t seconds] [-o test,test] [-d workdir] [-r resultsdir]
//   ./bench list
//   ./bench compare results/A.tsv results/B.tsv
//
// One C file, C11 and POSIX only, for glibc or musl:  cc -O2 -pthread -o bench bench.c -lm
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <pthread.h>
#include <signal.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#ifdef __GLIBC__
#include <gnu/libc-version.h>
#endif

#define VERSION "1"

// ---------------------------------------------------------------------------------------------
// Small helpers

static double now(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec * 1e-9;
}

// Results flow into here so the compiler cannot drop the work.
static volatile uint64_t sink;
#define KEEP(x) do { sink += (uint64_t) (x); __asm__ volatile("" ::: "memory"); } while (0)

static char failure[256];
static double fail(const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(failure, sizeof failure, fmt, ap);
    va_end(ap);
    return NAN;
}

static uint64_t rng_state = 0x9e3779b97f4a7c15ull;
static uint64_t rnd(void) {
    rng_state ^= rng_state << 13;
    rng_state ^= rng_state >> 7;
    rng_state ^= rng_state << 17;
    return rng_state;
}

static int cpus(void) {
    long n = sysconf(_SC_NPROCESSORS_ONLN);
    return n < 1 ? 1 : n > 64 ? 64 : (int) n;
}

static const char *workdir = ".";   // file tests run in a fresh folder under here

// ---------------------------------------------------------------------------------------------
// Compute

// Integer arithmetic: multiply, add, xor, shift, rotate. op = one round.
static double t_int_arith(long n) {
    uint64_t a = 1, b = 0x12345678;
    for (long i = 0; i < n; i++) {
        a = a * 6364136223846793005ull + 1442695040888963407ull;
        b ^= a >> 17;
        b = (b << 5) | (b >> 59);
        b += a ^ (uint64_t) i;
    }
    KEEP(a ^ b);
    return 0;
}

// Floating point: multiply-add, divide, square root. op = one round.
static double t_float_math(long n) {
    double x = 1.0, y = 0.5, z = 0;
    for (long i = 0; i < n; i++) {
        x = x * 1.0000001 + y;
        y = y / 1.0000003 + 1e-9;
        z += sqrt(x * y + 1.0);
    }
    KEEP(z);
    return 0;
}

// Recursive calls: fib(20) is 21,891 calls. op = one call.
static long fib(int k) { return k < 2 ? k : fib(k - 1) + fib(k - 2); }
static long (*volatile fib_ptr)(int) = fib;
static double t_calls(long n) {
    long calls = 0, total = 0;
    while (calls < n) { total += fib_ptr(20); calls += 21891; }
    KEEP(total);
    return 0;
}

// A small bytecode interpreter, the way a JavaScript engine's interpreter dispatches.
// op = one bytecode executed.
enum { OP_PUSH, OP_ADD, OP_SUB, OP_MUL, OP_DUP, OP_SWAP, OP_JNZ, OP_DEC, OP_POP, OP_HALT };
static double t_interpreter(long n) {
    // acc = 0; for (k = 1000; k != 0; k--) acc = acc * 3 + k - 1;  12 ops per round
    static const int prog[] = {
        OP_PUSH, 0, OP_PUSH, 1000,                          // acc k
        OP_SWAP, OP_PUSH, 3, OP_MUL, OP_SWAP,               // acc*3 k
        OP_DUP, OP_SWAP, OP_POP,                            // (no-op shuffle, keeps dispatch busy)
        OP_SWAP, OP_PUSH, 1, OP_SUB, OP_SWAP,               // acc*3-1 k
        OP_DEC, OP_DUP, OP_JNZ, 4, OP_POP, OP_HALT };
    long executed = 0;
    uint64_t result = 0;
    while (executed < n) {
        uint64_t st[16];
        int sp = 0, pc = 0;
        for (;;) {
            executed++;
            switch (prog[pc++]) {
            case OP_PUSH: st[sp++] = (uint64_t) prog[pc++]; break;
            case OP_ADD: sp--; st[sp - 1] += st[sp]; break;
            case OP_SUB: sp--; st[sp - 1] -= st[sp]; break;
            case OP_MUL: sp--; st[sp - 1] *= st[sp]; break;
            case OP_DUP: st[sp] = st[sp - 1]; sp++; break;
            case OP_SWAP: { uint64_t t = st[sp - 1]; st[sp - 1] = st[sp - 2]; st[sp - 2] = t; break; }
            case OP_JNZ: { int to = prog[pc++]; if (st[--sp]) pc = to; break; }
            case OP_DEC: st[sp - 1]--; break;
            case OP_POP: sp--; break;
            case OP_HALT: goto done;
            }
        }
    done:
        result += st[0];
    }
    KEEP(result);
    return 0;
}

// Branches the CPU cannot predict. op = one branch.
static double t_branches(long n) {
    uint64_t r = 88172645463325252ull, acc = 0;
    for (long i = 0; i < n; i++) {
        r ^= r << 13; r ^= r >> 7; r ^= r << 17;
        if (r & 1) acc += r >> 3; else acc ^= r;
        if (r & 4) acc -= i;
    }
    KEEP(acc);
    return 0;
}

// Floating-point sum over an array the compiler can vectorize. op = one element.
static float vec_data[16384];
static void s_vector(void) { for (int i = 0; i < 16384; i++) vec_data[i] = (float) (i % 97) * 0.25f; }
static double t_vector(long n) {
    float total = 0;
    for (long done = 0; done < n; done += 16384) {
        float s0 = 0, s1 = 0, s2 = 0, s3 = 0;
        for (int i = 0; i < 16384; i += 4) {
            s0 += vec_data[i] * 1.5f; s1 += vec_data[i + 1] * 1.5f;
            s2 += vec_data[i + 2] * 1.5f; s3 += vec_data[i + 3] * 1.5f;
        }
        total += s0 + s1 + s2 + s3;
        __asm__ volatile("" ::: "memory");
    }
    KEEP(total);
    return 0;
}

// ---------------------------------------------------------------------------------------------
// Memory and data

#define BIG (8u << 20)
static unsigned char *big_a, *big_b;
static int big_ready(void) { return big_a && big_b; }
static void s_big(void) {
    if (!big_a) { big_a = malloc(BIG); big_b = malloc(BIG); }
    if (big_a && big_b) { memset(big_a, 1, BIG); memset(big_b, 2, BIG); }   // touch every page first
}

// memcpy of 8 MB blocks. op = one byte.
static double t_memcpy(long n) {
    if (!big_ready()) return fail("no memory");
    for (long done = 0; done < n; done += BIG) { memcpy(big_b, big_a, BIG); KEEP(big_b[done % BIG]); }
    return 0;
}

// memset of 8 MB blocks. op = one byte.
static double t_memset(long n) {
    if (!big_ready()) return fail("no memory");
    int v = 0;
    for (long done = 0; done < n; done += BIG) { memset(big_a, v++, BIG); KEEP(big_a[done % BIG]); }
    return 0;
}

// Following pointers in random order through 32 MB: memory latency. op = one load.
static uint32_t *chase;
#define CHASE_N (8u << 20)
static void s_chase(void) {
    if (chase) return;
    chase = malloc(CHASE_N * sizeof *chase);
    if (!chase) return;
    for (uint32_t i = 0; i < CHASE_N; i++) chase[i] = i;
    for (uint32_t i = CHASE_N - 1; i > 0; i--) {   // Sattolo: one cycle through everything
        uint32_t j = (uint32_t) (rnd() % i), t = chase[i];
        chase[i] = chase[j]; chase[j] = t;
    }
}
static double t_mem_latency(long n) {
    if (!chase) return fail("no memory");
    uint32_t p = 0;
    for (long i = 0; i < n; i++) p = chase[p];
    KEEP(p);
    return 0;
}

// malloc and free of mixed sizes, with a few thousand blocks alive. op = one malloc + free.
static double t_malloc(long n) {
    enum { LIVE = 4096 };
    void *live[LIVE] = {0};
    for (long i = 0; i < n; i++) {
        int slot = (int) (rnd() % LIVE);
        free(live[slot]);
        size_t size = 16 + (rnd() % 8 == 0 ? rnd() % 16384 : rnd() % 256);
        live[slot] = malloc(size);
        if (!live[slot]) return fail("malloc failed");
        ((char *) live[slot])[0] = (char) i;
    }
    for (int i = 0; i < LIVE; i++) free(live[i]);
    return 0;
}

// Searching text for a word, as grep and ripgrep do. op = one byte searched.
static char *text;
#define TEXT_N (1u << 20)
static void s_text(void) {
    if (text) return;
    static const char *words[] = { "the ", "file ", "bridge ", "agent ", "phone ", "linux ", "code ", "patch ", "\n" };
    text = malloc(TEXT_N + 1);
    if (!text) return;
    size_t at = 0;
    while (at < TEXT_N - 16) { const char *w = words[rnd() % 9]; size_t l = strlen(w); memcpy(text + at, w, l); at += l; }
    memset(text + at, ' ', TEXT_N - at);
    text[TEXT_N] = 0;
}
static double t_search(long n) {
    if (!text) return fail("no memory");
    // Written out here rather than strstr, whose speed differs a lot between C libraries.
    static const char word[] = "agent phone";
    const size_t len = sizeof word - 1;
    long hits = 0;
    for (long done = 0; done < n; done += TEXT_N) {
        const char *p = text, *end = text + TEXT_N - len;
        while (p <= end && (p = memchr(p, word[0], (size_t) (end - p) + 1))) {
            if (memcmp(p, word, len) == 0) hits++;
            p++;
        }
    }
    KEEP(hits);
    return 0;
}

// FNV-1a hashing, byte by byte. op = one byte.
static double t_hash(long n) {
    if (!text) return fail("no memory");
    uint64_t h = 1469598103934665603ull;
    for (long done = 0; done < n; done += TEXT_N)
        for (size_t i = 0; i < TEXT_N; i++) { h ^= (unsigned char) text[i]; h *= 1099511628211ull; }
    KEEP(h);
    return 0;
}

// Sorting 100,000 integers with qsort. op = one element sorted.
static int cmp_int(const void *a, const void *b) { int x = *(const int *) a, y = *(const int *) b; return (x > y) - (x < y); }
static double t_sort(long n) {
    enum { N = 100000 };
    int *v = malloc(N * sizeof *v);
    if (!v) return fail("no memory");
    for (long done = 0; done < n; done += N) {
        for (int i = 0; i < N; i++) v[i] = (int) rnd();
        qsort(v, N, sizeof *v, cmp_int);
        KEEP(v[N / 2]);
    }
    free(v);
    return 0;
}

// mmap fresh memory, touch every page, unmap: page faults. op = one 4 KB page.
static double t_page_faults(long n) {
    const size_t size = 16u << 20, page = 4096;
    for (long done = 0; done < n; done += (long) (size / page)) {
        unsigned char *m = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (m == MAP_FAILED) return fail("mmap: %s", strerror(errno));
        for (size_t o = 0; o < size; o += page) m[o] = 1;
        KEEP(m[size / 2]);
        munmap(m, size);
    }
    return 0;
}

// Gives back the big buffers, so they do not slow the tests after them: fork copies the memory
// map of the whole process.
static void release(void) {
    free(big_a); free(big_b); free(chase); free(text);
    big_a = big_b = NULL; chase = NULL; text = NULL;
}

// ---------------------------------------------------------------------------------------------
// System calls and processes

// A system call that does almost nothing. op = one call.
static double t_syscall(long n) {
    long total = 0;
    for (long i = 0; i < n; i++) total += syscall(SYS_getppid);
    KEEP(total);
    return 0;
}

// Reading the clock, which real Linux answers without entering the kernel. op = one read.
static double t_clock(long n) {
    struct timespec ts;
    long total = 0;
    for (long i = 0; i < n; i++) { clock_gettime(CLOCK_MONOTONIC, &ts); total += ts.tv_nsec; }
    KEEP(total);
    return 0;
}

// Two processes passing one byte back and forth through pipes. op = one round trip.
static double t_pipe_pingpong(long n) {
    int ab[2], ba[2];
    if (pipe(ab) || pipe(ba)) return fail("pipe: %s", strerror(errno));
    pid_t pid = fork();
    if (pid < 0) return fail("fork: %s", strerror(errno));
    if (pid == 0) {
        char c;
        close(ab[1]); close(ba[0]);
        while (read(ab[0], &c, 1) == 1) if (write(ba[1], &c, 1) != 1) break;
        _exit(0);
    }
    close(ab[0]); close(ba[1]);
    char c = 'x';
    for (long i = 0; i < n; i++) {
        if (write(ab[1], &c, 1) != 1 || read(ba[0], &c, 1) != 1) { close(ab[1]); close(ba[0]); waitpid(pid, NULL, 0); return fail("pipe broke"); }
    }
    close(ab[1]); close(ba[0]);
    waitpid(pid, NULL, 0);
    return 0;
}

// Copying data through a pipe in 64 KB writes, as programs stream output. op = one byte.
static double t_pipe_stream(long n) {
    int p[2];
    if (pipe(p)) return fail("pipe: %s", strerror(errno));
    pid_t pid = fork();
    if (pid < 0) return fail("fork: %s", strerror(errno));
    if (pid == 0) {
        static char buf[65536];
        close(p[1]);
        while (read(p[0], buf, sizeof buf) > 0) {}
        _exit(0);
    }
    close(p[0]);
    static char buf[65536];
    memset(buf, 'a', sizeof buf);
    for (long done = 0; done < n;) {
        ssize_t w = write(p[1], buf, sizeof buf);
        if (w <= 0) { close(p[1]); waitpid(pid, NULL, 0); return fail("write: %s", strerror(errno)); }
        done += w;
    }
    close(p[1]);
    waitpid(pid, NULL, 0);
    return 0;
}

// fork, the child exits at once, the parent waits. op = one process.
static double t_fork(long n) {
    for (long i = 0; i < n; i++) {
        pid_t pid = fork();
        if (pid < 0) return fail("fork: %s", strerror(errno));
        if (pid == 0) _exit(0);
        int st;
        waitpid(pid, &st, 0);
    }
    return 0;
}

// fork and run /bin/true: starting a program, as a shell does for every command. op = one program.
static double t_exec(long n) {
    static char prog[512];
    if (!prog[0]) {   // /bin/true, else the first `true` on PATH
        const char *path = getenv("PATH");
        if (access("/bin/true", X_OK) == 0) snprintf(prog, sizeof prog, "/bin/true");
        else for (const char *p = path ? path : ""; *p;) {
            size_t len = strcspn(p, ":");
            snprintf(prog, sizeof prog, "%.*s/true", (int) len, p);
            if (len && access(prog, X_OK) == 0) break;
            prog[0] = 0;
            p += len + (p[len] == ':');
        }
        if (!prog[0]) return fail("no `true` program found");
    }
    for (long i = 0; i < n; i++) {
        pid_t pid = fork();
        if (pid < 0) return fail("fork: %s", strerror(errno));
        if (pid == 0) { execl(prog, "true", (char *) NULL); _exit(127); }
        int st;
        waitpid(pid, &st, 0);
        if (!WIFEXITED(st) || WEXITSTATUS(st) != 0) return fail("%s failed", prog);
    }
    return 0;
}

// The shell's own speed: a loop counting in /bin/sh, as in the first slowness report. op = one loop.
static double t_shell_loop(long n) {
    if (access("/bin/sh", X_OK) != 0) return fail("no /bin/sh");
    char cmd[160];
    snprintf(cmd, sizeof cmd, "i=0; while [ $i -lt %ld ]; do i=$((i+1)); done", n);
    pid_t pid = fork();
    if (pid < 0) return fail("fork: %s", strerror(errno));
    if (pid == 0) { execl("/bin/sh", "sh", "-c", cmd, (char *) NULL); _exit(127); }
    int st;
    waitpid(pid, &st, 0);
    if (!WIFEXITED(st) || WEXITSTATUS(st) != 0) return fail("sh failed");
    return 0;
}

// ---------------------------------------------------------------------------------------------
// Threads

static void *nothing(void *arg) { return arg; }

// Start a thread and join it. op = one thread.
static double t_thread_start(long n) {
    for (long i = 0; i < n; i++) {
        pthread_t t;
        int e = pthread_create(&t, NULL, nothing, NULL);
        if (e) return fail("pthread_create: %s", strerror(e));
        pthread_join(t, NULL);
    }
    return 0;
}

struct shared { pthread_mutex_t lock; long counter, each; };
static void *bump(void *arg) {
    struct shared *s = arg;
    for (long i = 0; i < s->each; i++) { pthread_mutex_lock(&s->lock); s->counter++; pthread_mutex_unlock(&s->lock); }
    return NULL;
}
// Four threads taking turns at one lock. op = one lock and unlock.
static double t_mutex(long n) {
    struct shared s = { PTHREAD_MUTEX_INITIALIZER, 0, n / 4 + 1 };
    pthread_t t[4];
    for (int i = 0; i < 4; i++) if (pthread_create(&t[i], NULL, bump, &s)) return fail("pthread_create failed");
    for (int i = 0; i < 4; i++) pthread_join(t[i], NULL);
    if (s.counter != 4 * s.each) return fail("lost updates: %ld of %ld", s.counter, 4 * s.each);
    return 0;
}

struct slice { long n; };
static void *crunch(void *arg) { t_int_arith(((struct slice *) arg)->n); return NULL; }
// Integer work spread over every CPU (up to 8). Compare with int_arith for how well it scales.
// op = one round of int_arith.
static double t_all_cpus(long n) {
    int k = cpus() > 8 ? 8 : cpus();
    pthread_t t[8];
    struct slice s = { n / k + 1 };
    for (int i = 0; i < k; i++) if (pthread_create(&t[i], NULL, crunch, &s)) return fail("pthread_create failed");
    for (int i = 0; i < k; i++) pthread_join(t[i], NULL);
    return 0;
}

// ---------------------------------------------------------------------------------------------
// Files: what git and a coding agent do all day

static char tmpdir[512];
static int files_ready(void) {
    if (tmpdir[0]) return 1;
    snprintf(tmpdir, sizeof tmpdir, "%s/.bench-XXXXXX", workdir);
    if (!mkdtemp(tmpdir)) { tmpdir[0] = 0; return 0; }
    return 1;
}
static void files_cleanup(void) {
    if (!tmpdir[0]) return;
    DIR *d = opendir(tmpdir);
    if (d) {
        struct dirent *e;
        char p[1024];
        while ((e = readdir(d))) {
            if (e->d_name[0] == '.' && (!e->d_name[1] || (e->d_name[1] == '.' && !e->d_name[2]))) continue;
            snprintf(p, sizeof p, "%s/%s", tmpdir, e->d_name);
            unlink(p);
        }
        closedir(d);
    }
    rmdir(tmpdir);
    tmpdir[0] = 0;
}

// Create a 4 KB file, write, close, stat, delete. op = one file.
static double t_small_files(long n) {
    if (!files_ready()) return fail("cannot make a folder in %s: %s", workdir, strerror(errno));
    static char buf[4096];
    memset(buf, 'f', sizeof buf);
    char p[1024];
    struct stat st;
    for (long i = 0; i < n; i++) {
        snprintf(p, sizeof p, "%s/f%ld", tmpdir, i);
        int fd = open(p, O_CREAT | O_WRONLY | O_TRUNC, 0644);
        if (fd < 0) return fail("open: %s", strerror(errno));
        if (write(fd, buf, sizeof buf) != (ssize_t) sizeof buf) { close(fd); return fail("write: %s", strerror(errno)); }
        close(fd);
        if (stat(p, &st) || st.st_size != (off_t) sizeof buf) return fail("stat: %s", strerror(errno));
        unlink(p);
    }
    return 0;
}

// stat on files that exist, as `git status` does for every tracked file. op = one stat.
static double t_stat(long n) {
    if (!files_ready()) return fail("cannot make a folder in %s: %s", workdir, strerror(errno));
    char p[1024];
    for (int i = 0; i < 200; i++) {
        snprintf(p, sizeof p, "%s/s%d", tmpdir, i);
        int fd = open(p, O_CREAT | O_WRONLY, 0644);
        if (fd < 0) return fail("open: %s", strerror(errno));
        close(fd);
    }
    struct stat st;
    long total = 0;
    for (long i = 0; i < n; i++) {
        snprintf(p, sizeof p, "%s/s%ld", tmpdir, i % 200);
        if (stat(p, &st)) return fail("stat: %s", strerror(errno));
        total += st.st_mode;
    }
    KEEP(total);
    return 0;
}

// List a folder of 500 files. op = one entry read.
static double t_list_dir(long n) {
    if (!files_ready()) return fail("cannot make a folder in %s: %s", workdir, strerror(errno));
    char p[1024];
    for (int i = 0; i < 500; i++) {
        snprintf(p, sizeof p, "%s/d%d", tmpdir, i);
        int fd = open(p, O_CREAT | O_WRONLY, 0644);
        if (fd < 0) return fail("open: %s", strerror(errno));
        close(fd);
    }
    long seen = 0;
    while (seen < n) {
        DIR *d = opendir(tmpdir);
        if (!d) return fail("opendir: %s", strerror(errno));
        while (readdir(d)) seen++;
        closedir(d);
    }
    KEEP(seen);
    return 0;
}

// Write a 16 MB file in 64 KB pieces, then read it back. op = one byte written and read.
static double t_big_file(long n) {
    if (!files_ready()) return fail("cannot make a folder in %s: %s", workdir, strerror(errno));
    static char buf[65536];
    memset(buf, 'b', sizeof buf);
    char p[1024];
    snprintf(p, sizeof p, "%s/big", tmpdir);
    const long size = 16l << 20;
    for (long done = 0; done < n; done += size) {
        int fd = open(p, O_CREAT | O_WRONLY | O_TRUNC, 0644);
        if (fd < 0) return fail("open: %s", strerror(errno));
        for (long w = 0; w < size; w += sizeof buf)
            if (write(fd, buf, sizeof buf) != (ssize_t) sizeof buf) { close(fd); return fail("write: %s", strerror(errno)); }
        close(fd);
        fd = open(p, O_RDONLY);
        if (fd < 0) return fail("open: %s", strerror(errno));
        long got = 0;
        ssize_t r;
        while ((r = read(fd, buf, sizeof buf)) > 0) got += r;
        close(fd);
        if (got != size) return fail("read back %ld of %ld bytes", got, size);
    }
    unlink(p);
    return 0;
}

// ---------------------------------------------------------------------------------------------
// Code that writes code, as a JavaScript JIT does

#if defined(__aarch64__)
// Write a function `mov w0, #k; ret`, run it, change k, run it again. A wrong answer means the
// environment ran stale code. op = one rewrite and call.
static double t_jit(long n) {
    size_t size = 16384;
    uint32_t *code = mmap(NULL, size, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (code == MAP_FAILED) return fail("no writable code memory: %s", strerror(errno));
    long total = 0;
    for (long i = 0; i < n; i++) {
        uint32_t k = (uint32_t) (i & 0xffff);
        code[0] = 0x52800000u | (k << 5);   // mov w0, #k
        code[1] = 0xd65f03c0u;              // ret
        __builtin___clear_cache((char *) code, (char *) (code + 2));
        int got = ((int (*)(void)) (void *) code)();
        if ((uint32_t) got != k) { munmap(code, size); return fail("ran stale code: got %d, wanted %u", got, k); }
        total += got;
    }
    munmap(code, size);
    KEEP(total);
    return 0;
}
#else
static double t_jit(long n) { (void) n; return fail("only written for ARM64"); }
#endif

// ---------------------------------------------------------------------------------------------
// The tests

struct test {
    const char *name, *group, *unit, *what;
    double (*run)(long n);
    long first;   // size of the cold run: small, so a slow environment gets through it quickly
    void (*setup)(void);   // one-time preparation, done before the clock starts
};

static const struct test tests[] = {
    { "int_arith",     "compute",   "ops",   "integer multiply, add, xor, rotate",       t_int_arith,     200000, NULL },
    { "float_math",    "compute",   "ops",   "floating multiply-add, divide, sqrt",      t_float_math,    100000, NULL },
    { "calls",         "compute",   "calls", "recursive function calls",                 t_calls,         21891, NULL },
    { "interpreter",   "compute",   "ops",   "bytecode dispatch, like a JS interpreter", t_interpreter,   100000, NULL },
    { "branches",      "compute",   "ops",   "unpredictable branches",                   t_branches,      200000, NULL },
    { "vector",        "compute",   "elems", "float sums the compiler vectorizes",       t_vector,        16384 * 8, s_vector },
    { "memcpy",        "memory",    "B",     "copying 8 MB blocks",                      t_memcpy,        BIG, s_big },
    { "memset",        "memory",    "B",     "filling 8 MB blocks",                      t_memset,        BIG, s_big },
    { "mem_latency",   "memory",    "loads", "random pointer chasing through 32 MB",     t_mem_latency,   100000, s_chase },
    { "malloc",        "memory",    "ops",   "malloc and free, mixed sizes",             t_malloc,        20000, NULL },
    { "search",        "memory",    "B",     "finding a phrase in 1 MB of text",              t_search,        TEXT_N, s_text },
    { "hash",          "memory",    "B",     "FNV-1a hash, byte by byte",                t_hash,          TEXT_N, s_text },
    { "sort",          "memory",    "elems", "qsort of 100,000 integers",                t_sort,          100000, NULL },
    { "page_faults",   "memory",    "pages", "mmap, touch each page, munmap",            t_page_faults,   4096, NULL },
    { "syscall",       "system",    "calls", "getppid system call",                      t_syscall,       2000, NULL },
    { "clock",         "system",    "calls", "clock_gettime",                            t_clock,         2000, NULL },
    { "pipe_pingpong", "system",    "trips", "1 byte back and forth between processes",  t_pipe_pingpong, 200, NULL },
    { "pipe_stream",   "system",    "B",     "streaming through a pipe, 64 KB writes",   t_pipe_stream,   1 << 20, NULL },
    { "fork",          "processes", "procs", "fork, exit, wait",                         t_fork,          10, NULL },
    { "exec",          "processes", "progs", "fork and run /bin/true",                   t_exec,          5, NULL },
    { "shell_loop",    "processes", "loops", "counting loop in /bin/sh",                 t_shell_loop,    2000, NULL },
    { "thread_start",  "threads",   "thrds", "pthread_create and join",                  t_thread_start,  20, NULL },
    { "mutex",         "threads",   "locks", "4 threads sharing one lock",               t_mutex,         4000, NULL },
    { "all_cpus",      "threads",   "ops",   "int_arith on every CPU (up to 8)",         t_all_cpus,      200000, NULL },
    { "small_files",   "files",     "files", "create, write 4 KB, stat, delete",         t_small_files,   20, NULL },
    { "stat",          "files",     "calls", "stat on existing files",                   t_stat,          200, NULL },
    { "list_dir",      "files",     "ents",  "reading a folder of 500 files",            t_list_dir,      502, NULL },
    { "big_file",      "files",     "B",     "write 16 MB, read it back",                t_big_file,      16l << 20, NULL },
    { "jit",           "jit",       "ops",   "write a function, run it, repeat",         t_jit,           100, NULL },
};
#define NTESTS (sizeof tests / sizeof tests[0])

struct result { double cold, warm, spread; int runs; char note[256]; };

static int by_double(const void *a, const void *b) { double x = *(const double *) a, y = *(const double *) b; return (x > y) - (x < y); }

// The cold run, then sizes that double until one run takes a fifth of the budget, then up to
// seven runs at that size. warm is their median, spread the gap between the fastest and slowest.
static struct result measure(const struct test *t, double budget) {
    struct result r = { NAN, NAN, NAN, 0, "" };
    failure[0] = 0;
    if (t->setup) t->setup();
    long n = t->first;
    double t0 = now();
    double v = t->run(n);
    double dt = now() - t0;
    if (isnan(v)) { snprintf(r.note, sizeof r.note, "%s", failure); return r; }
    r.cold = n / (dt > 1e-9 ? dt : 1e-9);
    double started = now();
    while (dt < budget / 5 && n < (1l << 40) && now() - started < budget * 2) {
        n *= dt < budget / 50 ? 8 : 2;
        t0 = now();
        if (isnan(t->run(n))) { snprintf(r.note, sizeof r.note, "%s", failure); return r; }
        dt = now() - t0;
    }
    double rates[7];
    int k = 0;
    double spent = 0;
    while (k < 7 && (k < 3 || spent < budget)) {
        t0 = now();
        if (isnan(t->run(n))) { snprintf(r.note, sizeof r.note, "%s", failure); return r; }
        dt = now() - t0;
        spent += dt;
        rates[k++] = n / (dt > 1e-9 ? dt : 1e-9);
    }
    qsort(rates, k, sizeof rates[0], by_double);
    r.warm = rates[k / 2];
    r.spread = rates[k - 1] / rates[0];
    r.runs = k;
    return r;
}

// 1234567 -> "1.23 M"
static const char *si(double v, char *out, size_t size) {
    const char *p[] = { "", "k", "M", "G", "T" };
    int i = 0;
    while (v >= 1000 && i < 4) { v /= 1000; i++; }
    snprintf(out, size, v >= 100 ? "%.0f %s" : v >= 10 ? "%.1f %s" : "%.2f %s", v, p[i]);
    return out;
}

// ---------------------------------------------------------------------------------------------
// About the machine

static void first_line(const char *file, const char *key, char *out, size_t size) {
    FILE *f = fopen(file, "r");
    char line[512];
    out[0] = 0;
    if (!f) return;
    while (fgets(line, sizeof line, f)) {
        if (strncmp(line, key, strlen(key)) == 0) {
            char *v = strchr(line, ':');
            v = v ? v + 1 : line + strlen(key);
            while (*v == ' ' || *v == '\t') v++;
            v[strcspn(v, "\n")] = 0;
            snprintf(out, size, "%s", v);
            break;
        }
    }
    fclose(f);
}

static void describe(FILE *out, const char *label) {
    struct utsname u;
    uname(&u);
    char cpu[256], mem[128], distro[256];
    first_line("/proc/cpuinfo", "model name", cpu, sizeof cpu);
    if (!cpu[0]) first_line("/proc/cpuinfo", "CPU part", cpu, sizeof cpu);
    first_line("/proc/meminfo", "MemTotal", mem, sizeof mem);
    first_line("/etc/os-release", "PRETTY_NAME=", distro, sizeof distro);
    char when[64];
    time_t t = time(NULL);
    strftime(when, sizeof when, "%Y-%m-%d %H:%M:%S %z", localtime(&t));
    fprintf(out, "#label\t%s\n#date\t%s\n#bench\t%s\n", label, when, VERSION);
    fprintf(out, "#kernel\t%s %s %s\n", u.sysname, u.release, u.machine);
    fprintf(out, "#distro\t%s\n#cpus\t%d\n#cpu\t%s\n#memory\t%s\n", distro, cpus(), cpu[0] ? cpu : "?", mem[0] ? mem : "?");
#ifdef __GLIBC__
    fprintf(out, "#libc\tglibc %s\n", gnu_get_libc_version());
#else
    fprintf(out, "#libc\tnot glibc (musl?)\n");
#endif
    fprintf(out, "#compiler\t%s\n", __VERSION__);
}

// ---------------------------------------------------------------------------------------------
// Comparing two results files

struct row { char name[64], group[32]; double cold, warm; };
struct file { char label[128]; struct row rows[128]; int n; };

static int load(const char *path, struct file *f) {
    FILE *in = fopen(path, "r");
    if (!in) { fprintf(stderr, "%s: %s\n", path, strerror(errno)); return 0; }
    char line[1024];
    memset(f, 0, sizeof *f);
    snprintf(f->label, sizeof f->label, "%s", path);
    while (fgets(line, sizeof line, in)) {
        line[strcspn(line, "\n")] = 0;
        if (strncmp(line, "#label\t", 7) == 0) { snprintf(f->label, sizeof f->label, "%.127s", line + 7); continue; }
        if (line[0] == '#' || !line[0] || strncmp(line, "test\t", 5) == 0) continue;
        struct row *r = &f->rows[f->n];
        char cold[64], warm[64];
        if (f->n < 128 && sscanf(line, "%63[^\t]\t%31[^\t]\t%*[^\t]\t%63[^\t]\t%63[^\t]", r->name, r->group, cold, warm) == 4) {
            r->cold = strtod(cold, NULL);
            r->warm = strtod(warm, NULL);
            f->n++;
        }
    }
    fclose(in);
    return 1;
}

static int compare(const char *pa, const char *pb) {
    static struct file a, b;
    if (!load(pa, &a) || !load(pb, &b)) return 1;
    printf("How many times faster B is than A (above 1: B is faster)\n");
    printf("A: %s\nB: %s\n\n", a.label, b.label);
    printf("%-14s %-10s %8s %8s\n", "test", "group", "warm", "cold");
    double log_warm = 0, log_cold = 0;
    int nw = 0, nc = 0;
    const char *groups[] = { "compute", "memory", "system", "processes", "threads", "files", "jit" };
    double gsum[7] = {0};
    int gn[7] = {0};
    for (int i = 0; i < a.n; i++) {
        struct row *x = &a.rows[i], *y = NULL;
        for (int j = 0; j < b.n; j++) if (!strcmp(b.rows[j].name, x->name)) y = &b.rows[j];
        if (!y) continue;
        double w = y->warm / x->warm, c = y->cold / x->cold;
        char ws[32] = "-", cs[32] = "-";
        if (isfinite(w) && w > 0) {
            snprintf(ws, sizeof ws, "%.2fx", w); log_warm += log(w); nw++;
            for (int g = 0; g < 7; g++) if (!strcmp(groups[g], x->group)) { gsum[g] += log(w); gn[g]++; }
        }
        if (isfinite(c) && c > 0) { snprintf(cs, sizeof cs, "%.2fx", c); log_cold += log(c); nc++; }
        printf("%-14s %-10s %8s %8s\n", x->name, x->group, ws, cs);
    }
    printf("\nBy group (warm, geometric mean):\n");
    for (int g = 0; g < 7; g++) if (gn[g]) printf("  %-10s %.2fx\n", groups[g], exp(gsum[g] / gn[g]));
    if (nw) printf("\nOverall: warm %.2fx", exp(log_warm / nw));
    if (nc) printf(", cold %.2fx", exp(log_cold / nc));
    printf(" (geometric mean of %d tests)\n", nw);
    return 0;
}

// ---------------------------------------------------------------------------------------------

static void usage(void) {
    printf("usage: bench [-l label] [-t seconds] [-o test,test] [-d workdir] [-r resultsdir]\n"
           "       bench list\n"
           "       bench compare A.tsv B.tsv\n\n"
           "  -l  name for this environment, used in the results file name (default: the kernel's name)\n"
           "  -t  time to spend on each test once it is warm (default 1.0)\n"
           "  -o  only these tests\n"
           "  -d  where the file tests make their scratch folder (default: here)\n"
           "  -r  where to save results (default: results)\n");
}

int main(int argc, char **argv) {
    if (argc > 1 && !strcmp(argv[1], "list")) {
        for (size_t i = 0; i < NTESTS; i++) printf("%-14s %-10s %s (op: %s)\n", tests[i].name, tests[i].group, tests[i].what, tests[i].unit);
        return 0;
    }
    if (argc > 1 && !strcmp(argv[1], "compare")) {
        if (argc != 4) { usage(); return 2; }
        return compare(argv[2], argv[3]);
    }
    char label[128] = "";
    const char *only = NULL, *results = "results";
    double budget = 1.0;
    int c;
    while ((c = getopt(argc, argv, "l:t:o:d:r:h")) != -1) {
        switch (c) {
        case 'l': snprintf(label, sizeof label, "%s", optarg); break;
        case 't': budget = atof(optarg); if (budget <= 0) budget = 1.0; break;
        case 'o': only = optarg; break;
        case 'd': workdir = optarg; break;
        case 'r': results = optarg; break;
        default: usage(); return c == 'h' ? 0 : 2;
        }
    }
    if (!label[0]) snprintf(label, sizeof label, "linux");
    for (char *p = label; *p; p++) if (!((*p >= 'a' && *p <= 'z') || (*p >= 'A' && *p <= 'Z') || (*p >= '0' && *p <= '9') || *p == '-' || *p == '_')) *p = '-';

    signal(SIGPIPE, SIG_IGN);
    mkdir(results, 0755);
    char stamp[32], path[1024];
    time_t t = time(NULL);
    strftime(stamp, sizeof stamp, "%Y%m%d-%H%M%S", localtime(&t));
    snprintf(path, sizeof path, "%s/%s-%s.tsv", results, label, stamp);
    FILE *out = fopen(path, "w");
    if (!out) { fprintf(stderr, "cannot write %s: %s\n", path, strerror(errno)); return 1; }

    describe(stdout, label);
    describe(out, label);
    fprintf(out, "#budget\t%.2f\n", budget);
    fprintf(out, "test\tgroup\tunit\tcold_per_s\twarm_per_s\tspread\truns\tnote\n");
    printf("\n%-14s %-10s %14s %14s %7s  %s\n", "test", "group", "warm /s", "cold /s", "spread", "per op (warm)");

    double started = now();
    for (size_t i = 0; i < NTESTS; i++) {
        const struct test *x = &tests[i];
        if (only) {
            char want[512];
            snprintf(want, sizeof want, ",%s,", only);
            char me[80];
            snprintf(me, sizeof me, ",%s,", x->name);
            if (!strstr(want, me)) continue;
        }
        printf("%-14s %-10s ", x->name, x->group);
        fflush(stdout);
        struct result r = measure(x, budget);
        files_cleanup();
        release();
        char a[32], b[32], per[32];
        if (isnan(r.warm)) {
            printf("%14s %14s %7s  skipped: %s\n", "-", "-", "-", r.note);
        } else {
            double ns = 1e9 / r.warm;
            if (ns >= 1e6) snprintf(per, sizeof per, "%.2f ms", ns / 1e6);
            else if (ns >= 1e3) snprintf(per, sizeof per, "%.2f us", ns / 1e3);
            else snprintf(per, sizeof per, "%.2f ns", ns);
            char wa[40], co[40];
            snprintf(wa, sizeof wa, "%s%s", si(r.warm, a, sizeof a), x->unit);
            snprintf(co, sizeof co, "%s%s", si(r.cold, b, sizeof b), x->unit);
            printf("%14s %14s %6.2fx  %s\n", wa, co, r.spread, per);
        }
        fprintf(out, "%s\t%s\t%s\t%.6g\t%.6g\t%.3f\t%d\t%s\n", x->name, x->group, x->unit, r.cold, r.warm, r.spread, r.runs, r.note);
        fflush(out);
    }
    fprintf(out, "#seconds\t%.1f\n", now() - started);
    fclose(out);
    printf("\nDone in %.0f s. Saved %s\n", now() - started, path);
    return 0;
}
