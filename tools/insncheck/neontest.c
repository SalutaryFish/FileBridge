// Runs each instruction fb_simd.c handles on a real ARM64 CPU (qemu-user on other computers)
// and through fb_simd_helper, and compares the destination register and the QC and IOC flags.
// Covers every size, shift and fraction-bit value, with random and edge-case inputs.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <stdbool.h>
#include <sys/mman.h>
#include "emu/arch/arm64/cpu.h"

bool fb_simd_match(uint32_t insn);
void fb_simd_helper(struct cpu_state *cpu, uint32_t insn);

static uint32_t *code;
typedef uint64_t (*runner)(void *in, void *out, void *pre);

static uint64_t run_native(uint32_t insn, const union arm64_vreg *in, union arm64_vreg *out, const union arm64_vreg *pre) {
    uint32_t prog[] = {
        0x3dc00002, // ldr q2, [x0]
        0x3dc00041, // ldr q1, [x2]
        0xd51b443f, // msr fpsr, xzr
        insn,
        0x3d800021, // str q1, [x1]
        0xd53b4420, // mrs x0, fpsr
        0xd65f03c0, // ret
    };
    memcpy(code, prog, sizeof(prog));
    __builtin___clear_cache((char *) code, (char *) code + sizeof(prog));
    return ((runner) code)((void *) in, out, (void *) pre);
}

static uint64_t rng = 0x9e3779b97f4a7c15ull;
static uint64_t rnd(void) { rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17; return rng; }

static const uint64_t special64[] = {
    0, 1, ~0ull, 0x8000000000000000ull, 0x7fffffffffffffffull, 0x80000000ull, 0x7fffffffull,
    0x8000800080008000ull, 0x7fff7fff7fff7fffull, 0x8080808080808080ull, 0x7f7f7f7f7f7f7f7full,
    0x0101010101010101ull, 0x3ff0000000000000ull, 0xbff8000000000000ull, 0x7ff8000000000000ull,
    0x7ff0000000000000ull, 0xfff0000000000000ull, 0x43e0000000000000ull, 0xc3e0000000000000ull,
    0x43f0000000000000ull, 0x3fe0000000000000ull, 0xbfe0000000000000ull, 0x000fffffffffffffull,
    0x3f8000004f000000ull, 0xcf000000bf000000ull, 0x7fc000007f800000ull, 0xff8000004f800000ull,
    0x3f000000bf400000ull, 0x0000000100000001ull, 0x4effffff4f7fffffull,
};
#define NSPECIAL (sizeof(special64) / sizeof(special64[0]))

static void input(union arm64_vreg *v, int k) {
    for (int h = 0; h < 2; h++) {
        uint64_t r = rnd();
        if (k % 3 == 0) v->d[h] = r;
        else if (k % 3 == 1) v->d[h] = special64[r % NSPECIAL];
        else v->d[h] = (r & 0x00ff00ff00ff00ffull) | ((uint64_t) (rnd() & 1) << 63) | ((r & 1) ? 0x8000800080008000ull : 0);
    }
}

static long tested, failed;

static void check(uint32_t insn) {
    if (!fb_simd_match(insn)) { printf("not matched: %08x\n", insn); failed++; return; }
    for (int k = 0; k < 300; k++) {
        union arm64_vreg in, pre, nat, emu;
        input(&in, k);
        pre.d[0] = rnd(); pre.d[1] = rnd();
        uint64_t fpsr = run_native(insn, &in, &nat, &pre) & 0x08000001;
        struct cpu_state cpu;
        memset(&cpu, 0, sizeof(cpu));
        cpu.fp[2] = in; cpu.fp[1] = pre;
        fb_simd_helper(&cpu, insn);
        tested++;
        if (memcmp(&cpu.fp[1], &nat, 16) || (cpu.fpsr & 0x08000001) != fpsr) {
            if (failed++ < 20)
                printf("MISMATCH %08x in=%016llx%016llx native=%016llx%016llx/%llx helper=%016llx%016llx/%x\n", insn,
                       (unsigned long long) in.d[1], (unsigned long long) in.d[0],
                       (unsigned long long) nat.d[1], (unsigned long long) nat.d[0], (unsigned long long) fpsr,
                       (unsigned long long) cpu.fp[1].d[1], (unsigned long long) cpu.fp[1].d[0], cpu.fpsr);
        }
    }
}

int main(void) {
    code = mmap(NULL, 4096, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    const uint32_t regs = (2 << 5) | 1;   // Rn = v2, Rd = v1
    for (unsigned U = 0; U < 2; U++) {
        for (unsigned size = 0; size < 4; size++) {
            check(0x5e207800 | U << 29 | size << 22 | regs);                       // scalar SQABS/SQNEG
            for (unsigned Q = 0; Q < 2; Q++)
                if (size < 3 || Q) check(0x0e207800 | Q << 30 | U << 29 | size << 22 | regs);
        }
        for (unsigned hb = 8; hb < 128; hb++) {
            unsigned immh = hb >> 3;
            unsigned ops[] = {0x0e, 0x0c, 0x1c, 0x1f};
            for (int o = 0; o < 4; o++) {
                unsigned op = ops[o];
                if (op == 0x0c && !U) continue;
                bool cvt = op >= 0x1c;
                if (cvt && immh < 4) continue;
                if (!cvt) check(0x5f000400 | U << 29 | hb << 16 | op << 11 | regs);   // scalar shifts
                for (unsigned Q = 0; Q < 2; Q++)
                    if (!(immh & 8) || Q) check(0x0f000400 | Q << 30 | U << 29 | hb << 16 | op << 11 | regs);
            }
        }
    }
    printf("cases %ld, mismatches %ld\n", tested, failed);
    return failed != 0;
}
