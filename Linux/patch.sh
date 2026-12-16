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
echo "patched"
