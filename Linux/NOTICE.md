# Linux inside File-Bridge

From version 0.4, the Terminal tab runs Linux with SwiptermKit
([swipt-automation/SwiptermKit](https://github.com/swipt-automation/SwiptermKit)), release
`0.2.2026120804`, added to the app as a Swift package. SwiptermKit is a user-space system emulator
that boots a real Linux kernel. Its kernel is converted to native code and linked into the app, so
it runs at the phone's own speed; Linux programs run in SwiptermKit's emulator.

## Licenses

SwiptermKit is Copyright (C) 2026 by nekohasekai, under the GNU General Public License, version 3
or later, with one additional term: "no derivative work may use the name or imply association with
this application without prior consent." File-Bridge does not use that name in the app, and is not
associated with it.

A copy of File-Bridge built with SwiptermKit falls under the GPL too. If you give that app to anyone
else, you must also give them its full source code, this repository included, under the same
license.

The Linux kernel in SwiptermKit is under the GNU General Public License, version 2. Its source and
configuration are at [swipt-automation/swipterm-kernel](https://github.com/swipt-automation/swipterm-kernel),
and SwiptermKit's `internal/cmd/build_kernel` shows how it is built.

Alpine Linux, which the app downloads on first start, and the packages installed into it keep their
own licenses.

Claude Code and Codex are not part of the app. `install-claude` and `install-codex` download them,
unmodified, from the packages Anthropic and OpenAI publish on npm.

## What File-Bridge adds and keeps out

- Its own helper scripts in Linux, listed in `App/Linux/LinuxFiles.swift`.
- `xdg-open` and `open` inside Linux are commands of the app, which show http and https links in
  the app's browser.
- `fb-chat-in` and `fb-chat-out` are commands of the app too. When chats on Claude Code are turned on in
  Settings, they carry the messages of a chat to and from the unmodified `claude` program.
- No folder of the app or the phone is mounted into Linux. Linux keeps everything in one disk image
  in the app's own folder.
- Files cross over only as copies, through File-Bridge's rules and log, with the `fb` command. A
  file that holds private values, or cannot be checked for them, needs Face ID.
- Linux cannot reach the phone's pairing services (`blocksDevicePairing`).

## Before 0.4

Versions 0.3 to 0.3.5 used iSH-arm64 ([OpenMinis/ish-arm64](https://github.com/OpenMinis/ish-arm64),
GPLv3, commit `8a61cd5d3a6e226d6a56cfd556123b8658225f69`), with File-Bridge's changes in
`Linux/patch.sh`; both are in this repository's history up to version 0.3.5.
