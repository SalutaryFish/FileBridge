#!/bin/bash
# The changes File-Bridge makes to the emulator. Run inside its source folder by build.sh.
set -euo pipefail
change() { # file, perl expression, text that must be there afterwards
    perl -0pi -e "$2" "$1"
    grep -qF -- "$3" "$1" || { echo "error: patch did not apply to $1" >&2; exit 1; }
}

# A long computer name overflowed uname's 65-byte field and crashed the emulator.
change kernel/uname.c 's/strcpy\(uts->hostname, hostname\)/snprintf(uts->hostname, sizeof(uts->hostname), "%s", hostname)/' \
    'snprintf(uts->hostname'

# Codex calls prctl(PR_SET_PDEATHSIG) before running any command, and gave up when it failed.
change kernel/misc.c 's/(        case PRCTL_SET_KEEPCAPS_:\n)/        case 1: \/\/ PR_SET_PDEATHSIG, accepted but not acted on\n$1/' \
    'PR_SET_PDEATHSIG'

# Linux programs could mount any folder the app can see with "mount -t real", which would
# reach File-Bridge's own rules and chats. Only the guest's own kinds of filesystem stay.
change fs/mount.c 's/(filesystems\[MAX_FILESYSTEMS\] = \{\n)    &realfs,\n/$1/' \
    'filesystems[MAX_FILESYSTEMS] = {'
change fs/mount.c 's/\n    &netfs,\n/\n/' '&tmpfs,'
! grep -qE '^\s*&(realfs|netfs),' fs/mount.c || { echo "error: host filesystems are still mountable" >&2; exit 1; }

# Claude Code's runtime (Bun) uses NEON instructions the emulator did not know, and stopped with
# "Illegal instruction": SQABS/SQNEG, saturating shifts by an immediate (SQSHL/UQSHL/SQSHLU),
# and vector fixed-point conversions (SCVTF/UCVTF/FCVTZS/FCVTZU). fb_simd.c does them in C.
cat > asbestos/guest-arm64/fb_simd.c <<'EOF'
// File-Bridge: Advanced SIMD instructions the emulator lacked. Claude Code's runtime (Bun)
// uses them, and the emulator stopped it with "Illegal instruction". All are base ARMv8.0.
//   SQABS, SQNEG                       vector and scalar (two-register misc, opcode 00111)
//   SQSHL, UQSHL, SQSHLU by immediate  vector and scalar (shift by immediate)
//   SCVTF, UCVTF, FCVTZS, FCVTZU       vector, fixed-point (the scalar forms were there)
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include "emu/arch/arm64/cpu.h"

#define FB_FPSR_IOC (1u << 0)
#define FB_FPSR_QC (1u << 27)

enum { FB_NONE, FB_QABS_NEG, FB_QSHL_IMM, FB_FIXED_CVT };

static int fb_kind(uint32_t insn, bool *scalar) {
    // SQABS/SQNEG vector: 0 Q U 01110 size 10000 00111 10 Rn Rd. size 11 needs Q.
    if ((insn & 0x9f3ffc00) == 0x0e207800) {
        *scalar = false;
        return (((insn >> 22) & 3) == 3 && !(insn >> 30 & 1)) ? FB_NONE : FB_QABS_NEG;
    }
    // SQABS/SQNEG scalar: 01 U 11110 size 10000 00111 10 Rn Rd
    if ((insn & 0xdf3ffc00) == 0x5e207800) {
        *scalar = true;
        return FB_QABS_NEG;
    }
    uint32_t immh = (insn >> 19) & 0xf, op = (insn >> 11) & 0x1f, U = (insn >> 29) & 1;
    // Shift by immediate, vector: 0 Q U 011110 immh immb opcode 1 Rn Rd, immh != 0
    if ((insn & 0x9f800400) == 0x0f000400 && immh) {
        *scalar = false;
        if ((immh & 8) && !(insn >> 30 & 1))
            return FB_NONE;  // 64-bit lanes need Q
        if (op == 0x0e || (op == 0x0c && U))
            return FB_QSHL_IMM;
        if ((op == 0x1c || op == 0x1f) && immh >= 4)
            return FB_FIXED_CVT;  // immh 001x is half precision, not offered
        return FB_NONE;
    }
    // Shift by immediate, scalar: 01 U 111110 immh immb opcode 1 Rn Rd, immh != 0
    if ((insn & 0xdf800400) == 0x5f000400 && immh) {
        *scalar = true;
        if (op == 0x0e || (op == 0x0c && U))
            return FB_QSHL_IMM;
        return FB_NONE;
    }
    return FB_NONE;
}

bool fb_simd_match(uint32_t insn) {
    bool scalar;
    return fb_kind(insn, &scalar) != FB_NONE;
}

static int64_t fb_get_s(const union arm64_vreg *v, unsigned esize, unsigned i) {
    switch (esize) {
        case 8: return (int8_t) v->b[i];
        case 16: return (int16_t) v->h[i];
        case 32: return (int32_t) v->s[i];
        default: return (int64_t) v->d[i];
    }
}

static uint64_t fb_get_u(const union arm64_vreg *v, unsigned esize, unsigned i) {
    switch (esize) {
        case 8: return v->b[i];
        case 16: return v->h[i];
        case 32: return v->s[i];
        default: return v->d[i];
    }
}

static void fb_put(union arm64_vreg *v, unsigned esize, unsigned i, uint64_t x) {
    switch (esize) {
        case 8: v->b[i] = (uint8_t) x; break;
        case 16: v->h[i] = (uint16_t) x; break;
        case 32: v->s[i] = (uint32_t) x; break;
        default: v->d[i] = x; break;
    }
}

// Clamp a wide value to the signed or unsigned range of esize bits.
static uint64_t fb_sat(__int128 x, unsigned esize, bool is_unsigned, bool *sat) {
    __int128 lo = is_unsigned ? 0 : -((__int128) 1 << (esize - 1));
    __int128 hi = is_unsigned ? ((__int128) 1 << esize) - 1 : ((__int128) 1 << (esize - 1)) - 1;
    if (x < lo) { *sat = true; return (uint64_t) lo; }
    if (x > hi) { *sat = true; return (uint64_t) hi; }
    return (uint64_t) x;
}

static uint64_t fb_fcvtz(double x, unsigned esize, bool is_unsigned, bool *invalid) {
    if (isnan(x)) { *invalid = true; return 0; }
    double t = trunc(x);
    double lo = is_unsigned ? 0.0 : -ldexp(1.0, esize - 1);
    double hi = is_unsigned ? ldexp(1.0, esize) : ldexp(1.0, esize - 1);  // first value out of range
    if (t < lo) { *invalid = true; return is_unsigned ? 0 : (uint64_t) 1 << (esize - 1); }
    if (t >= hi) { *invalid = true; return is_unsigned ? (esize == 64 ? ~0ull : (1ull << esize) - 1) : ((uint64_t) 1 << (esize - 1)) - 1; }
    if (is_unsigned) return (uint64_t) t;
    return (uint64_t) (int64_t) t;
}

void fb_simd_helper(struct cpu_state *cpu, uint32_t insn) {
    bool scalar;
    int kind = fb_kind(insn, &scalar);
    unsigned rd = insn & 0x1f, rn = (insn >> 5) & 0x1f, U = (insn >> 29) & 1, Q = (insn >> 30) & 1;
    unsigned esize;
    if (kind == FB_QABS_NEG) {
        esize = 8u << ((insn >> 22) & 3);
    } else {
        unsigned immh = (insn >> 19) & 0xf;
        esize = immh & 8 ? 64 : immh & 4 ? 32 : immh & 2 ? 16 : 8;
    }
    unsigned lanes = scalar ? 1 : (Q ? 128 : 64) / esize;
    union arm64_vreg n = cpu->fp[rn], d = {0};
    bool sat = false, invalid = false;

    for (unsigned i = 0; i < lanes; i++) {
        uint64_t r = 0;
        if (kind == FB_QABS_NEG) {
            __int128 x = fb_get_s(&n, esize, i);
            if (U) x = -x;              // SQNEG
            else if (x < 0) x = -x;     // SQABS
            r = fb_sat(x, esize, false, &sat);
        } else if (kind == FB_QSHL_IMM) {
            unsigned shift = ((insn >> 16) & 0x7f) - esize;
            unsigned op = (insn >> 11) & 0x1f;
            bool src_unsigned = U && op == 0x0e;   // UQSHL; SQSHL and SQSHLU read signed lanes
            bool dst_unsigned = U;                 // UQSHL and SQSHLU give unsigned lanes
            __int128 x = src_unsigned ? (__int128) fb_get_u(&n, esize, i) : (__int128) fb_get_s(&n, esize, i);
            // Compare against the limits shifted right, so x << shift never overflows.
            __int128 lo = dst_unsigned ? 0 : -((__int128) 1 << (esize - 1));
            __int128 hi = dst_unsigned ? ((__int128) 1 << esize) - 1 : ((__int128) 1 << (esize - 1)) - 1;
            if (x < (lo >> shift)) { sat = true; r = (uint64_t) lo; }
            else if (x > (hi >> shift)) { sat = true; r = (uint64_t) hi; }
            else r = (uint64_t) (x * ((__int128) 1 << shift));
        } else {
            unsigned fbits = 2 * esize - ((insn >> 16) & 0x7f);
            unsigned op = (insn >> 11) & 0x1f;
            if (op == 0x1c) {   // SCVTF / UCVTF: integer lanes to floating point, divided by 2^fbits
                if (esize == 32) {
                    float f = U ? (float) (uint32_t) fb_get_u(&n, 32, i) : (float) (int32_t) fb_get_s(&n, 32, i);
                    f = ldexpf(f, -(int) fbits);
                    union { float f; uint32_t u; } c = { .f = f };
                    r = c.u;
                } else {
                    double f = U ? (double) fb_get_u(&n, 64, i) : (double) fb_get_s(&n, 64, i);
                    f = ldexp(f, -(int) fbits);
                    union { double f; uint64_t u; } c = { .f = f };
                    r = c.u;
                }
            } else {            // FCVTZS / FCVTZU: times 2^fbits, toward zero, saturating
                double x = esize == 32 ? (double) n.f32[i] : n.f64[i];
                r = fb_fcvtz(ldexp(x, (int) fbits), esize, U, &invalid);
            }
        }
        fb_put(&d, esize, i, r);
    }
    cpu->fp[rd] = d;   // lanes past the result (upper half for 64-bit forms, rest for scalar) are zero
    if (sat) cpu->fpsr |= FB_FPSR_QC;
    if (invalid) cpu->fpsr |= FB_FPSR_IOC;
}
EOF
cat >> asbestos/guest-arm64/gadgets-aarch64/crypto.S <<'EOF'

/*
 * File-Bridge: the instructions in fb_simd.c, done by fb_simd_helper(cpu, instruction).
 * Code stream: [gadget addr][instruction word]
 */
.gadget fb_simd
    ldr x8, [_pc]
    add _pc, _pc, #8

    stp x19, x20, [sp, #-0x60]!
    stp x21, x22, [sp, #0x10]
    stp x23, x24, [sp, #0x20]
    stp x25, x26, [sp, #0x30]
    stp x27, x28, [sp, #0x40]
    str lr, [sp, #0x50]

    save_c
    mov x0, _cpu
    mov w1, w8
    bl NAME(fb_simd_helper)
    restore_c

    ldr lr, [sp, #0x50]
    ldp x27, x28, [sp, #0x40]
    ldp x25, x26, [sp, #0x30]
    ldp x23, x24, [sp, #0x20]
    ldp x21, x22, [sp, #0x10]
    ldp x19, x20, [sp], #0x60

    gret
EOF
grep -qF 'bl NAME(fb_simd_helper)' asbestos/guest-arm64/gadgets-aarch64/crypto.S || { echo "error: patch did not apply to crypto.S" >&2; exit 1; }
change meson.build "s|(        'asbestos/guest-arm64/crypto_helpers.c',\n)|\$1        'asbestos/guest-arm64/fb_simd.c',\n|" \
    "'asbestos/guest-arm64/fb_simd.c',"
change asbestos/guest-arm64/gen.c 's|(// Gadget declarations\n)|// File-Bridge: fb_simd.c\nbool fb_simd_match(uint32_t insn);\nextern void gadget_fb_simd(void);\n\n$1|' \
    'bool fb_simd_match(uint32_t insn);'
change asbestos/guest-arm64/gen.c 's|(\n    enum arm64_insn_type type = arm64_classify_insn\(insn\);\n)|\n    if (fb_simd_match(insn)) {\n        gen(state, (unsigned long) gadget_fb_simd);\n        gen(state, insn);\n        return 1;\n    }\n$1|' \
    'gen(state, (unsigned long) gadget_fb_simd);'
echo "patched"
