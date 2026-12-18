# Linux inside File-Bridge

The Terminal tab runs Alpine Linux in iSH, a Linux emulator for iOS, using the ARM64 version
from [OpenMinis/ish-arm64](https://github.com/OpenMinis/ish-arm64) at commit
`8a61cd5d3a6e226d6a56cfd556123b8658225f69`.

iSH is licensed under the GNU General Public License, version 3, with the extra terms in its
`LICENSE.IOS`. A copy of File-Bridge built with it falls under the GPL too. If you give that
app to anyone else, you must also give them its full source code, this repository included,
under the same license.

`build.sh` downloads that commit and `patch.sh` changes it in four ways:

- A long computer name no longer crashes it.
- `prctl(PR_SET_PDEATHSIG)` is accepted, which Codex needs to run commands.
- Linux programs can no longer mount folders outside Linux, so they cannot reach File-Bridge's
  own data.
- It runs some ARM NEON instructions it lacked, which Claude Code needs: SQABS, SQNEG,
  saturating shifts by an immediate, and vector fixed-point conversions. They are in a new
  file, `asbestos/guest-arm64/fb_simd.c`, which `patch.sh` writes, and are under the same GPL.

Alpine Linux and the packages installed into it keep their own licenses.

Claude Code and Codex are not part of the app. `install-claude` and `install-codex` download
them, unmodified, from the packages Anthropic and OpenAI publish on npm.
