#!/bin/bash
# Builds the Linux emulator for iOS and the small Linux system that File-Bridge ships with.
#
# Xcode runs this before compiling the app. It needs git, curl, meson, ninja and libarchive, lld
# (brew install meson ninja libarchive lld llvm, or nix develop) and an Apple silicon Mac, because making
# the Linux system runs the emulator on the Mac.
#
# The emulator is iSH with an ARM64 guest, from OpenMinis/ish-arm64 (GPLv3). patch.sh lists the
# changes made to it. Nothing here is committed: the source and builds live in Linux/ish and
# Linux/.cache, which git ignores.
set -euo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/.nix-profile/bin:/nix/var/nix/profiles/default/bin:$PATH"

# The emulator links a small piece of itself for Linux, which needs LLVM's linker.
for f in lld llvm; do p="$(brew --prefix $f 2>/dev/null || true)"; if [ -n "$p" ] && [ -d "$p/bin" ]; then PATH="$p/bin:$PATH"; fi; done

here="$(cd "$(dirname "$0")" && pwd)"
ISH_REPO=https://github.com/OpenMinis/ish-arm64
ISH_COMMIT=8a61cd5d3a6e226d6a56cfd556123b8658225f69
ALPINE_URL=https://dl-cdn.alpinelinux.org/alpine/v3.21/releases/aarch64/alpine-minirootfs-3.21.3-aarch64.tar.gz
ALPINE_SHA256=ead8a4b37867bd19e7417dd078748e2312c0aea364403d96758d63ea8ff261ea
PACKAGES="bash curl git ripgrep libstdc++ libgcc ca-certificates nano less openssh-client"

src="$here/ish"
cache="$here/.cache"
mkdir -p "$cache"

# Xcode's environment points compilers at the iPhone SDK, which breaks the Mac-side tools.
plain() { env -i HOME="$HOME" PATH="$PATH" TMPDIR="${TMPDIR:-/tmp}" LANG=en_US.UTF-8 "$@"; }
say() { echo "File-Bridge Linux: $*"; }
# Quiet when it works, the last part of the log when it does not.
quiet() { local log; log="$(mktemp)"; if ! "$@" > "$log" 2>&1; then grep -iE "error|failed" "$log" | head -40 || true; tail -40 "$log"; rm -f "$log"; exit 1; fi; rm -f "$log"; }
hash_of() { cat "$@" | shasum -a 256 | cut -c1-16; }
for tool in git curl meson ninja ld.lld; do
    command -v $tool >/dev/null || { echo "error: $tool is missing. Run: brew install meson ninja libarchive lld llvm" >&2; exit 1; }
done

# 1. The emulator's source, at a fixed commit, with our changes.
stamp="$ISH_COMMIT $(hash_of "$here/patch.sh")"
if [ "$(cat "$src/.fb-stamp" 2>/dev/null)" != "$stamp" ]; then
    say "fetching the emulator"
    [ -d "$src/.git" ] || { git init -q "$src"; git -C "$src" remote add origin "$ISH_REPO"; }
    git -C "$src" fetch -q --depth 1 origin "$ISH_COMMIT"
    git -C "$src" checkout -q -f FETCH_HEAD
    git -C "$src" clean -q -f -d -x
    (cd "$src" && bash "$here/patch.sh")
    echo "$stamp" > "$src/.fb-stamp"
fi

# 2. The emulator for the iPhone or the Simulator, as static libraries.
if [ -n "${ISH_BUILD:-}" ]; then
    platform="${PLATFORM_NAME:-iphoneos}"
    target=arm64-apple-ios18.0
    [ "$platform" = iphonesimulator ] && target=arm64-apple-ios18.0-simulator
    sdk="$(plain xcrun --sdk "$platform" --show-sdk-path)"
    if [ "$(cat "$ISH_BUILD/.fb-stamp" 2>/dev/null)" != "$stamp $target" ]; then
        rm -rf "$ISH_BUILD"; mkdir -p "$ISH_BUILD"
        cat > "$ISH_BUILD.cross" <<EOF
[binaries]
c = ['xcrun', '--sdk', '$platform', 'clang']
ar = ['xcrun', '--sdk', '$platform', 'ar']
[host_machine]
system = 'darwin'
cpu_family = 'aarch64'
cpu = 'aarch64'
endian = 'little'
[built-in options]
c_args = ['-target', '$target', '-isysroot', '$sdk']
c_link_args = ['-target', '$target', '-isysroot', '$sdk']
[properties]
needs_exe_wrapper = true
EOF
        say "configuring for $platform"
        quiet plain meson setup "$ISH_BUILD" "$src" --cross-file "$ISH_BUILD.cross" -Dguest_arch=arm64 -Djit=false --buildtype=release
        echo "$stamp $target" > "$ISH_BUILD/.fb-stamp"
    fi
    say "building for $platform"
    quiet plain ninja -C "$ISH_BUILD" libish.a libish_emu.a libfakefs.a
fi

# 3. The Linux system: Alpine with a few tools and File-Bridge's helpers, as one archive.
rootfs="$cache/rootfs-$(hash_of "$here/build.sh" $(find "$here/rootfs" -type f | sort))-$ISH_COMMIT.aar"
if [ ! -f "$rootfs" ]; then
    native="$cache/native"
    if [ "$(cat "$native/.fb-stamp" 2>/dev/null)" != "$stamp" ]; then
        rm -rf "$native"
        lib="$(brew --prefix libarchive 2>/dev/null || true)"
        say "building the emulator for this Mac"
        quiet plain env CC=/usr/bin/clang PKG_CONFIG_PATH="$lib/lib/pkgconfig" meson setup "$native" "$src" -Dguest_arch=arm64 --buildtype=release
        echo "$stamp" > "$native/.fb-stamp"
    fi
    quiet plain ninja -C "$native" ish tools/fakefsify
    [ -x "$native/tools/fakefsify" ] || { echo "error: fakefsify was not built. Is libarchive installed? brew install libarchive" >&2; exit 1; }

    alpine="$cache/$(basename "$ALPINE_URL")"
    [ -f "$alpine" ] || curl -fsSL -o "$alpine" "$ALPINE_URL"
    echo "$ALPINE_SHA256  $alpine" | shasum -a 256 -c - >/dev/null || { rm -f "$alpine"; echo "error: the Alpine download did not match its checksum" >&2; exit 1; }

    work="$(mktemp -d "$cache/work.XXXXXX")"
    trap 'rm -rf "$work"' EXIT
    say "making the Linux system"
    gunzip -c "$alpine" > "$work/root.tar"
    (cd "$here/rootfs" && find . -type f | sort > "$work/list")
    tar --uid 0 --gid 0 --uname root --gname root -rf "$work/root.tar" -C "$here/rootfs" -T "$work/list"
    "$native/tools/fakefsify" "$work/root.tar" "$work/fs"
    say "installing $PACKAGES"
    plain "$native/ish" -f "$work/fs" /bin/sh -c "apk add --no-cache $PACKAGES >/dev/null && rm -rf /var/cache/apk/* && echo ok" < /dev/null | tail -2
    aa archive -d "$work/fs" -o "$work/rootfs.aar" -a lzfse
    mv "$work/rootfs.aar" "$rootfs"
    find "$cache" -name 'rootfs-*.aar' ! -path "$rootfs" -delete
    say "the Linux system is $(du -h "$rootfs" | cut -f1)"
fi

# 4. Into the app.
if [ -n "${TARGET_BUILD_DIR:-}" ] && [ -n "${UNLOCALIZED_RESOURCES_FOLDER_PATH:-}" ]; then
    mkdir -p "$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
    cp "$rootfs" "$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/linux.aar"
fi
