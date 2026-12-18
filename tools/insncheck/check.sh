#!/usr/bin/env bash
# Finds the ARM64 instructions in a Linux program that File-Bridge's emulator would stop on with
# "Illegal instruction", without an iPhone or a Mac. It builds the emulator's own decoder, patched
# as Linux/build.sh patches it, for this computer and feeds it every word of the program's code.
#
#   check.sh                     Claude Code's newest package for ARM64 Linux (musl), from npm
#   check.sh <npm package path>  another one, e.g. @openai/codex/linux-arm64
#   check.sh <file>              a program already on disk
#   check.sh -w <hex word>       one instruction word, e.g. 6e607b16
#   check.sh test                compare Linux/patch.sh's NEON helpers with real instructions
#
# Linux only (needs <elf.h>). Needs cc, git, curl, python3, llvm-mc; "test" also needs zig and
# qemu-aarch64 unless this computer is ARM64. `nix develop` has them all.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
work="${TMPDIR:-/tmp}/filebridge-insncheck"
mkdir -p "$work"
eval "$(grep -E '^ISH_(REPO|COMMIT)=' "$repo/Linux/build.sh")"

# The emulator source at build.sh's commit, with patch.sh applied, like build.sh does it.
src="$work/ish"
stamp="$ISH_COMMIT $(cat "$repo/Linux/patch.sh" | sha256sum | cut -c1-16)"
if [ "$(cat "$src/.fb-stamp" 2>/dev/null)" != "$stamp" ]; then
    echo "Fetching and patching the emulator" >&2
    [ -d "$src/.git" ] || { git init -q "$src"; git -C "$src" remote add origin "$ISH_REPO"; }
    git -C "$src" fetch -q --depth 1 origin "$ISH_COMMIT"
    git -C "$src" checkout -q -f FETCH_HEAD
    git -C "$src" clean -q -f -d -x
    (cd "$src" && bash "$repo/Linux/patch.sh" >/dev/null)
    echo "$stamp" > "$src/.fb-stamp"
    rm -f "$work/scan"
fi

if [ "${1:-}" = test ]; then
    out="$work/neontest"
    files=("$here/neontest.c" "$src/asbestos/guest-arm64/fb_simd.c")
    if [ "$(uname -m)" = aarch64 ]; then
        cc -O2 -I"$src" "${files[@]}" -lm -o "$out" && "$out"
    else
        export ZIG_GLOBAL_CACHE_DIR="$work/zig-cache" ZIG_LOCAL_CACHE_DIR="$work/zig-cache"
        zig cc -target aarch64-linux-musl -O2 -static -I"$src" "${files[@]}" -lm -o "$out"
        qemu-aarch64 -cpu max,sve=off "$out"
    fi
    exit
fi

# The decoder with empty stand-ins for the gadgets: only which gadgets it picks matters.
if [ ! -x "$work/scan" ]; then
    echo "Building the decoder for this computer" >&2
    flags=(-O1 -std=gnu11 -w -DGUEST_ARM64=1 -I"$src")
    cc "${flags[@]}" -c "$here/scan.c" -o "$work/scan.o"
    cc "${flags[@]}" -c "$src/asbestos/guest-arm64/fb_simd.c" -o "$work/fb_simd.o"
    nm -u "$work/scan.o" | awk '$2 ~ /^gadget_/ { print "void " $2 "(void) { __asm__ volatile(\"\"); }" }' > "$work/stubs.c"
    cc -O0 -c "$work/stubs.c" -o "$work/stubs.o"   # -O0 keeps each stand-in at its own address
    cc "$work/scan.o" "$work/fb_simd.o" "$work/stubs.o" -lm -o "$work/scan"
fi

if [ "${1:-}" = -w ]; then
    exec "$work/scan" -w "$2"
fi

target="${1:-@anthropic-ai/claude-code-linux-arm64-musl/latest}"
if [ ! -f "$target" ]; then
    rm -rf "$work/pkg"
    sh "$repo/Linux/rootfs/usr/local/bin/fb-download" "$target" "$work/pkg" >&2
    grep -h '"version"' "$work/pkg/package/package.json" >&2 || true
    target="$(find "$work/pkg/package" -type f -exec ls -s {} + | sort -n | tail -1 | awk '{print $2}')"
fi
echo "Checking $target" >&2
"$work/scan" "$target" > "$work/refused.txt"
python3 "$here/group.py" "$work/refused.txt" 40
