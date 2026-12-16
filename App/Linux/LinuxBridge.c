// Starts the iSH emulator inside File-Bridge and gives it one terminal.
// Modelled on the iSH app's own start-up (app/AppDelegate.m and app/Terminal.m, GPLv3).
#include <pthread.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <unistd.h>
#ifdef __APPLE__
#include <execinfo.h>
#endif
#ifdef __APPLE__
#include <arpa/inet.h>
#include <dispatch/dispatch.h>
#include <mach/mach.h>
#include <netdb.h>
#include <os/proc.h>
#include <resolv.h>
#endif

#include "debug.h"
#include "kernel/calls.h"
#include "kernel/fs.h"
#include "kernel/init.h"
#include "kernel/mm.h"
#include "kernel/task.h"
#include "fs/dev.h"
#include "fs/devices.h"
#include "fs/fd.h"
#include "fs/sock.h"
#include "fs/tty.h"
#include "fs/path.h"
#include "LinuxBridge.h"

// MARK: Output

/// Above this, programs wait for the screen to catch up instead of filling memory.
#define OUTPUT_LIMIT (1 << 20)

static pthread_mutex_t out_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t out_drained = PTHREAD_COND_INITIALIZER;
static char *out_buf;
static size_t out_len, out_cap;
static bool out_signalled;
static void (*ready_cb)(void);
static void (*stopped_cb)(int);
static struct tty *_Atomic console;

static bool is_main(void) {
#ifdef __APPLE__
    return pthread_main_np() != 0;
#else
    return false;
#endif
}

void fb_linux_set_callbacks(void (*ready)(void), void (*stopped)(int)) {
    ready_cb = ready;
    stopped_cb = stopped;
}

static int console_init(struct tty *tty) {
    if (tty->num == 1)
        atomic_store(&console, tty);
    return 0;
}

static int console_write(struct tty *tty, const void *buf, size_t len, bool blocking) {
    (void) tty; (void) blocking;
    pthread_mutex_lock(&out_lock);
    // Echo of typed keys arrives on the main thread, which is the one that drains, so it never waits.
    while (out_len > OUTPUT_LIMIT && !is_main())
        pthread_cond_wait(&out_drained, &out_lock);
    if (out_len + len > out_cap) {
        size_t cap = out_cap ? out_cap : 65536;
        while (cap < out_len + len) cap *= 2;
        char *grown = realloc(out_buf, cap);
        if (grown == NULL) {
            pthread_mutex_unlock(&out_lock);
            return _ENOMEM;
        }
        out_buf = grown;
        out_cap = cap;
    }
    memcpy(out_buf + out_len, buf, len);
    out_len += len;
    bool tell = !out_signalled;
    out_signalled = true;
    pthread_mutex_unlock(&out_lock);
    if (tell && ready_cb)
        ready_cb();
    return (int) len;
}

static void console_cleanup(struct tty *tty) {
    struct tty *expected = tty;
    atomic_compare_exchange_strong(&console, &expected, NULL);
}

static struct tty_driver_ops console_ops = {
    .init = console_init,
    .write = console_write,
    .cleanup = console_cleanup,
};
DEFINE_TTY_DRIVER(fb_console_driver, &console_ops, TTY_CONSOLE_MAJOR, 64);

size_t fb_linux_read(void *buf, size_t max) {
    pthread_mutex_lock(&out_lock);
    size_t n = out_len < max ? out_len : max;
    memcpy(buf, out_buf, n);
    memmove(out_buf, out_buf + n, out_len - n);
    out_len -= n;
    if (out_len == 0)
        out_signalled = false;
    pthread_cond_broadcast(&out_drained);
    pthread_mutex_unlock(&out_lock);
    return n;
}

void fb_linux_write(const void *buf, size_t len) {
    struct tty *tty = atomic_load(&console);
    if (tty != NULL)
        tty_input(tty, buf, len, false);
}

void fb_linux_resize(int cols, int rows) {
    struct tty *tty = atomic_load(&console);
    if (tty == NULL || cols <= 0 || rows <= 0)
        return;
    lock(&tty->lock);
    tty_set_winsize(tty, (struct winsize_) {.col = cols, .row = rows});
    unlock(&tty->lock);
}

// MARK: Memory

#ifdef __APPLE__
// Tells the emulator how much memory iOS still allows, so it slows programs down before
// iOS ends the app. Same figures and cadence as the iSH app.
static void memory_tick(bool critical) {
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    uint64_t footprint = 0;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t) &info, &count) == KERN_SUCCESS)
        footprint = info.phys_footprint;
    uint64_t avail = (uint64_t) os_proc_available_memory();
    if (footprint != 0 && avail != 0)
        ish_set_memory_status(footprint + avail, avail, critical);
}

static void memory_watch(void) {
    size_t avail = os_proc_available_memory(), page = (size_t) getpagesize();
    if (avail != 0 && page != 0)
        ish_set_anon_page_limit((long) ((double) avail * 0.8 / (double) page));
    dispatch_queue_t q = dispatch_get_global_queue(QOS_CLASS_UTILITY, 0);
    static dispatch_source_t timer, pressure;
    timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, q);
    dispatch_source_set_timer(timer, DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC, 50 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(timer, ^{ memory_tick(false); });
    dispatch_resume(timer);
    pressure = dispatch_source_create(DISPATCH_SOURCE_TYPE_MEMORYPRESSURE, 0,
                                      DISPATCH_MEMORYPRESSURE_WARN | DISPATCH_MEMORYPRESSURE_CRITICAL, q);
    dispatch_source_set_event_handler(pressure, ^{
        memory_tick((dispatch_source_get_data(pressure) & DISPATCH_MEMORYPRESSURE_CRITICAL) != 0);
    });
    dispatch_resume(pressure);
    memory_tick(false);
}

/// Linux gets the same DNS servers as the phone. The file shipped in the system is the fallback.
static void write_resolv_conf(void) {
    struct __res_state res;
    if (res_ninit(&res) != 0)
        return;
    char text[2048] = "";
    union res_sockaddr_union servers[8];
    int found = res_getservers(&res, servers, 8);
    for (int i = 0; i < found; i++) {
        char address[NI_MAXHOST];
        if (servers[i].sin.sin_len == 0)
            continue;
        if (getnameinfo((struct sockaddr *) &servers[i].sin, servers[i].sin.sin_len, address, sizeof(address), NULL, 0, NI_NUMERICHOST) != 0)
            continue;
        size_t at = strlen(text);
        snprintf(text + at, sizeof(text) - at, "nameserver %s\n", address);
    }
    res_ndestroy(&res);
    if (text[0] == '\0')
        return;
    struct fd *fd = generic_open("/etc/resolv.conf", O_WRONLY_ | O_CREAT_ | O_TRUNC_, 0644);
    if (!IS_ERR(fd)) {
        fd->ops->write(fd, text, strlen(text));
        fd_close(fd);
    }
}
#else
static void memory_watch(void) {}
static void write_resolv_conf(void) {}
#endif

// MARK: Log

static int log_fd = -1;

static void log_text(const char *s) {
    if (log_fd >= 0) write(log_fd, s, strlen(s));
}

/// Writes what it can about a crash, then lets it happen as it would have.
static void on_crash(int sig, siginfo_t *info, void *context) {
    char line[160];
    unsigned long pc = 0;
#if defined(__APPLE__) && defined(__arm64__)
    pc = (unsigned long) ((ucontext_t *) context)->uc_mcontext->__ss.__pc;
#else
    (void) context;
#endif
    snprintf(line, sizeof(line), "\nCRASH: signal %d at address %p, pc 0x%lx\n", sig, info ? info->si_addr : NULL, pc);
    log_text(line);
#ifdef __APPLE__
    void *frames[64];
    int n = backtrace(frames, 64);
    backtrace_symbols_fd(frames, n, log_fd);
#endif
    signal(sig, SIG_DFL);
    raise(sig);
}

void fb_linux_log_open(const char *path) {
    log_fd = open(path, O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (log_fd < 0) return;
    dup2(log_fd, STDERR_FILENO);
    setvbuf(stderr, NULL, _IONBF, 0);
    // The emulator may put its own handlers on some of these later. Those then take over.
    int sigs[] = {SIGSEGV, SIGBUS, SIGILL, SIGABRT, SIGFPE, SIGTRAP, SIGSYS};
    for (size_t i = 0; i < sizeof(sigs) / sizeof(sigs[0]); i++) {
        struct sigaction sa = {0};
        sa.sa_sigaction = on_crash;
        sa.sa_flags = SA_SIGINFO | SA_ONSTACK;
        sigaction(sigs[i], &sa, NULL);
    }
}

#define STEP(s) fprintf(stderr, "boot: %s\n", s)

// MARK: Start

static void when_exited(struct task *task, int code) {
    // Called with pids_lock held. Only the first program ending matters.
    if (task->pid == 1 && stopped_cb)
        stopped_cb(code);
}

static void on_die(const char *message) {
    fprintf(stderr, "Linux stopped: %s\n", message);
    if (stopped_cb)
        stopped_cb(-1);
}

static void node(const char *path, dword_t major, dword_t minor) {
    generic_mknodat(AT_PWD, path, S_IFCHR | 0666, dev_make(major, minor));
}

int fb_linux_boot(const char *root, const char *socket_dir, const char *argv, size_t argc, const char *envp) {
    static atomic_bool started;
    if (atomic_exchange(&started, true))
        return _EBUSY;

    STEP("memory");
    memory_watch();
    char data[4096];
    snprintf(data, sizeof(data), "%s/data", root);
    STEP("mounting the Linux files");
    int err = mount_root(&fakefs, data);
    if (err < 0)
        return err;
    STEP("first process");
    err = become_first_process();
    if (err < 0)
        return err;
    STEP("devices");

    // Each of these does nothing if the node is already there.
    for (int i = 1; i <= 7; i++) {
        char tty[16];
        snprintf(tty, sizeof(tty), "/dev/tty%d", i);
        node(tty, TTY_CONSOLE_MAJOR, i);
    }
    node("/dev/tty", TTY_ALTERNATE_MAJOR, DEV_TTY_MINOR);
    node("/dev/console", TTY_ALTERNATE_MAJOR, DEV_CONSOLE_MINOR);
    node("/dev/ptmx", TTY_ALTERNATE_MAJOR, DEV_PTMX_MINOR);
    node("/dev/null", MEM_MAJOR, DEV_NULL_MINOR);
    node("/dev/zero", MEM_MAJOR, DEV_ZERO_MINOR);
    node("/dev/full", MEM_MAJOR, DEV_FULL_MINOR);
    node("/dev/random", MEM_MAJOR, DEV_RANDOM_MINOR);
    node("/dev/urandom", MEM_MAJOR, DEV_URANDOM_MINOR);
    generic_mkdirat(AT_PWD, "/dev/pts", 0755);
    generic_setattrat(AT_PWD, "/", (struct attr) {.type = attr_mode, .mode = 0755}, false);
    do_mount(&procfs, "proc", "/proc", "", 0);
    do_mount(&devptsfs, "devpts", "/dev/pts", "", 0);
    STEP("dns");
    write_resolv_conf();

    exit_hook = when_exited;
    die_handler = on_die;
    if (socket_dir != NULL)
        sock_tmp_prefix = strdup(socket_dir);

    tty_drivers[TTY_CONSOLE_MAJOR] = &fb_console_driver;
    set_console_device(TTY_CONSOLE_MAJOR, 1);
    STEP("terminal");
    err = create_stdio("/dev/console", TTY_CONSOLE_MAJOR, 1);
    if (err < 0)
        return err;
    STEP("starting /bin/sh");
    err = do_execve("/bin/sh", argc, argv, envp);
    if (err < 0)
        return err;
    STEP("running");
    return task_start(current);
}
