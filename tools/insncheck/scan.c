// Feeds every 32-bit word in an ARM64 ELF program's executable segments to the emulator's own
// decoder (gen_step in asbestos/guest-arm64/gen.c, compiled for this computer) and prints the
// words it turns into "Illegal instruction", each with how often it appears: "<hex> <count>".
// Built by check.sh against the patched emulator source; the gadgets are empty stand-ins.
#include "emu/tlb.h"
static uint32_t scan_word;
static bool scan_tlb_read(addr_t a, void *out, unsigned size) {
    if (a != 0x1000 || size != 4) return false;   // nothing past the word: peepholes see no next one
    *(uint32_t *) out = scan_word;
    return true;
}
#define tlb_read(tlb, addr, out, size) scan_tlb_read(addr, out, size)
#include "asbestos/guest-arm64/gen.c"
#include <elf.h>
#include <string.h>

volatile bool g_trace_highbits = false;

static bool undefined(uint32_t word) {
    struct gen_state st;
    if (!gen_start(0x1000, &st)) abort();
    scan_word = word;
    gen_step(&st, NULL);
    bool bad = false;
    for (unsigned i = 0; i + 1 < st.size; i++)
        if (st.block->code[i] == (unsigned long) gadget_interrupt && st.block->code[i + 1] == INT_UNDEFINED) bad = true;
    free(st.block);
    return bad;
}

static int cmp(const void *a, const void *b) {
    uint32_t x = *(const uint32_t *) a, y = *(const uint32_t *) b;
    return x < y ? -1 : x > y;
}

int main(int argc, char **argv) {
    if (argc == 3 && !strcmp(argv[1], "-w")) {   // one word: scan -w 6e607b16
        uint32_t w = strtoul(argv[2], NULL, 16);
        printf("%08x %s\n", w, undefined(w) ? "illegal" : "ok");
        return 0;
    }
    if (argc != 2) { fprintf(stderr, "usage: scan <arm64 elf> | scan -w <hex word>\n"); return 2; }
    FILE *f = fopen(argv[1], "rb");
    if (!f) { perror(argv[1]); return 1; }
    fseek(f, 0, SEEK_END); long n = ftell(f); rewind(f);
    unsigned char *buf = malloc(n);
    if (fread(buf, 1, n, f) != (size_t) n) abort();
    Elf64_Ehdr *eh = (Elf64_Ehdr *) buf;
    if (n < (long) sizeof(*eh) || memcmp(eh->e_ident, ELFMAG, SELFMAG) || eh->e_machine != EM_AARCH64) {
        fprintf(stderr, "%s is not an ARM64 ELF program\n", argv[1]);
        return 1;
    }
    size_t total = 0;
    uint32_t *w = malloc(n);
    // The executable segments, less any part a read-only data section covers: an executable
    // segment can also hold constants (strings, tables), whose bytes would read as random
    // instructions. Writable sections stay in: Bun maps part of its writable .bun section as code.
    unsigned char *is_data = calloc(n / 4 + 1, 1);
    for (int i = 0; i < eh->e_shnum; i++) {
        Elf64_Shdr *sh = (Elf64_Shdr *) (buf + eh->e_shoff + i * eh->e_shentsize);
        if (sh->sh_type == SHT_NOBITS || sh->sh_type == SHT_NULL || (sh->sh_flags & (SHF_EXECINSTR | SHF_WRITE))) continue;
        for (size_t o = sh->sh_offset / 4; o < (sh->sh_offset + sh->sh_size) / 4 && o <= (size_t) n / 4; o++) is_data[o] = 1;
    }
    for (int i = 0; i < eh->e_phnum; i++) {
        Elf64_Phdr *ph = (Elf64_Phdr *) (buf + eh->e_phoff + i * eh->e_phentsize);
        if (ph->p_type != PT_LOAD || !(ph->p_flags & PF_X)) continue;
        for (size_t o = ph->p_offset; o + 4 <= ph->p_offset + ph->p_filesz; o += 4)
            if (!is_data[o / 4]) memcpy(&w[total++], buf + o, 4);
    }
    qsort(w, total, 4, cmp);
    size_t distinct = 0, bad = 0;
    for (size_t i = 0; i < total;) {
        size_t j = i;
        while (j < total && w[j] == w[i]) j++;
        distinct++;
        if (undefined(w[i])) { bad++; printf("%08x %zu\n", w[i], j - i); }
        i = j;
    }
    fprintf(stderr, "%zu words of code, %zu distinct, %zu distinct ones refused\n", total, distinct, bad);
    return 0;
}
