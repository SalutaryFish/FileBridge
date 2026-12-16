# File-Bridge handoff log

Read this first when you pick the project up. Update it at the end of every working session:
the Status and Next steps sections, plus one line in the Log. Newest entries go at the top.

Last updated: 2026-12-16, after building version 0.3.1 (build 5) on the owner's WSM Mac.

## Status right now

- **Version 0.3** (commit `42807ac`, build 4) is the newest app the owner has. Chat, Bridge,
  Review, Access, Safety work in the Simulator. Linux boots to a shell prompt in the Simulator.
- **Starting Linux crashes the app on the owner's real iPhone.** Cause unknown. It happens at
  once on tapping Start Linux, run directly, not in LiveContainer. The owner found no
  `FileBridge-…ips`. In 0.3, every later visit to the Terminal tab crashed too, because it
  started Linux by itself.
- **0.3.1** (code from `37afb8e`) is built, not yet tried on the iPhone: Linux no longer restarts after a
  crash, the Terminal tab offers Try again, Set up again and Share the log, and a log is kept
  at `Application Support/FileBridge/linux-log.txt` with each start-up step and, on a crash,
  the signal, address and a backtrace.
- **GitHub Actions is blocked.** Runs fail at once with: "The job was not started because recent
  account payments have failed or your spending limit needs to be increased." The repo is
  private, so macOS minutes count ten times. The owner must raise the limit or make the repo
  public. Do not try to work around it.
- Waiting on the owner for: `linux-log.txt` from 0.3.1 (Terminal tab, Share the Linux log), any
  `JetsamEvent-…` file from the time of the crash, and the billing fix.

## Next steps

1. Once GitHub builds run again: re-run Build and Walk. Until then, build on the WSM Mac (below).
2. Get `linux-log.txt` from 0.3.1, find why Linux crashes on a real iPhone. Suspects,
   none confirmed:
   - The memory governor: `os_proc_available_memory()` is 0 in the Simulator, so
     `ish_set_anon_page_limit` and `ish_set_memory_status` only ever run on the device.
     Less likely: it matches the iSH app's own code. iOS ending the app over memory is still open.
   - The boot runs on a `Thread.detachNewThread` thread with a 512 KB stack.
   - A `die()` inside the emulator, which aborts. The log's last `boot:` line shows how far it got.
   - The guest's address space or code-signing rules on a real device.
   Separately, `fs/sock.c` writes socket paths into `sun_path` with an unchecked `sprintf`. The
   iPhone's temporary folder path nearly fills it, so later sockets could overflow. Needs a patch.
3. Finish the Walk test's Linux part, which has never completed: it calls File-Bridge's MCP
   server from inside Linux, then runs `install-claude` and `claude --version`.
4. Optional later: JIT through StikDebug (the emulator's JIT does not do the per-region
   preparation iOS 26+ needs, see "Research" below), more terminal keys, several shells.

## The owner

- iPhone 17 Pro, iOS 27.0.1. Signs apps with SideStore and a paid developer account (364 days).
  Has LiveContainer and StikDebug, and can enable JIT, extended virtual addressing and
  increased memory. Mostly writes from the Claude iPhone app, so keep replies short and plain.
- Wants a power-user tool: dense, efficient, nothing that blocks switching tabs, no pop-ups to
  dismiss. Swipe gestures matter, the back swipe most.
- Look: graphite greys with one iris accent (dark `#ADA8FF`, light `#4A41D4`), light and dark
  themes. Amber, green and red only for status. They tired of an earlier pine green.
- Use made-up app names in examples (Inkwell, Daybook, Fieldnotes, Postmark, Loom).
- Ask before pushing to any repo other than this one. They once stopped a push to TubeTweak.
- GitHub: `SalutaryFish/FileBridge`, private, branch `main`. `linux-test` is a throwaway
  experiment branch and can be deleted.

## What the app is

An iPhone app that sits between AI agents and files. Every file request goes through one gate
with the owner's rules, Face ID approvals, copies before each change, undo and a tamper-evident
log. Agents reach it three ways:

1. **Chat** inside the app, with an API key (Claude, Gemini) or Sign in with ChatGPT.
2. **Bridge**: the app is an MCP server. Claude Code or Codex on a computer connects over Wi-Fi
   or a VPN with a pairing code, using the plan it is already signed in to.
3. **Terminal**: Alpine Linux runs inside the app in the iSH emulator. The owner installs the
   real Claude Code or Codex there and signs in with their own plan. Those agents reach the
   owner's places through the same MCP server on 127.0.0.1:8766.

Four tools only, for every agent: `inspect`, `diff`, `patch`, `delete`.

"Read any file": the app can open another app's data folder by bundle ID or any path. On a
normal iPhone iOS refuses and the app says so. In the Simulator it works. Nothing in the app
tries to get around iOS. Picked folders work everywhere.

## Where things are

| Path | What |
|---|---|
| `Core/Sources/FileBridgeCore` | Everything without screens. Builds and is tested on Linux too |
| `Core/.../Gate.swift` | The gate: rules, approvals, copies, undo, log |
| `Core/.../SafeFiles.swift` | File access that never follows links (openat with O_NOFOLLOW) |
| `Core/.../Formats.swift` | Property lists, private-value masking, hidden-instruction detection |
| `Core/.../Bridge.swift`, `HTTP.swift` | MCP server, pairing codes, the setup web page |
| `Core/.../Providers.swift`, `Agent.swift`, `SignIn.swift` | Claude, OpenAI and Gemini clients, the agent loop, Sign in with ChatGPT |
| `Core/.../TerminalFilter.swift` | Catches "open this link" messages from Linux |
| `App/` | SwiftUI screens, Keychain, Face ID, folder picking, network listeners |
| `App/Navigation.swift`, `App/Swipe.swift` | Screen stack and the window-wide swipe handling |
| `App/Linux/` | C bridge to the emulator (`LinuxBridge.c`), `Linux.swift`, bridging header |
| `App/TerminalTab.swift` | Terminal tab, SwiftTerm view, in-app Safari for sign-in |
| `Linux/build.sh`, `Linux/patch.sh` | Fetch, patch and build the emulator, make the Linux system |
| `Linux/rootfs/` | Files added to Alpine: `install-claude`, `install-codex`, `fb-connect`, `xdg-open` |
| `Linux/NOTICE.md` | GPLv3 terms of the emulator |
| `UITests/WalkTests.swift`, `UITests/computer.py` | Simulator walk-through and the fake computer it talks to |
| `tools/typecheck/` | Type-checks the app without Xcode, against stand-ins for Apple's frameworks |
| `.github/workflows/build.yml` | Builds the unsigned .ipa on every push |
| `.github/workflows/screens.yml` | "Walk": runs the walk-through in the Simulator, keeps screenshots |
| `flake.nix` | All the tools (`nix develop`). No flake.lock committed yet |

## Building and checking

- Core tests, anywhere with Swift 6: `swift test --package-path Core` (40 tests, all pass).
- App type-check without a Mac: `tools/typecheck/check.sh` (`fresh` rebuilds the stand-ins).
  Add to the stand-ins in `tools/typecheck/stubs/` whenever the app uses a new Apple API.
- C bridge syntax check on Linux: with the emulator source in `Linux/ish` (run
  `Linux/patch.sh` steps or `build.sh` on a Mac), `clang -fsyntax-only -std=gnu11 -DGUEST_ARM64=1
  -ILinux/ish -IApp/Linux App/Linux/LinuxBridge.c`.
- On a Mac: Apple silicon, `brew install meson ninja libarchive lld llvm`, open the project,
  trust SwiftTerm's build plug-in when Xcode asks, then build. The first build fetches the
  emulator and Alpine and takes several minutes. Results are cached in `Linux/.cache`.
- On the owner's PC: WSM (github.com/mxhm11cr/WSM) runs macOS 26 on an Intel chip, with Xcode.
  Homebrew refuses Intel, so `Linux/.cache/tools` (ignored by git) is a Python venv with `meson`,
  `ninja` and `ziglang`, plus an `ld.lld` script that runs `zig ld.lld`. Put its `bin` first on
  PATH and run the `xcodebuild` line from `build.yml`. Making the Linux system needs Apple
  silicon, so `linux.aar` from the 0.3 .ipa was copied to the `rootfs-….aar` name `build.sh`
  expects. That name changes with `build.sh` and `rootfs/`, so copy it again after editing them;
  if `rootfs/`, the packages or the emulator change, the system itself must be remade elsewhere.
  This Simulator cannot run the Linux part, which is built for arm64 only.
- GitHub: every push runs Build and Walk. Put `[skip ci]` in commit messages that change only
  documents. Fetch results with `gh api repos/SalutaryFish/FileBridge/actions/...`.

## Things learned the hard way

- xcodebuild needs `-skipPackagePluginValidation -skipMacroValidation` on GitHub for SwiftTerm.
- The emulator's build links a small Linux part with `ld.lld`, so lld must be on PATH.
- Inside an Xcode script phase, Meson must run with a clean environment, and the Mac-side build
  needs `CC=/usr/bin/clang`, or it picks Homebrew's clang, which cannot find the macOS SDK.
- Meson prints "ERROR" in capitals. A failing grep under `set -o pipefail` hid every message once.
- GitHub sometimes never starts macOS jobs ("not acquired by a runner"). Re-run them.
- Swipes: a window-level UIPanGestureRecognizer (`App/Swipe.swift`) is the only way that took
  the touch away from buttons it passed over. SwiftUI gestures pressed them.
- XCUITest: give the terminal a lookup that picks `.firstMatch`; two elements share its name.
- In the Simulator, Face ID matches are faked with `notifyutil -p com.apple.BiometricKit_Sim.pearl.match`.
- The emulator copies its file database by path, so unpacking the Linux system onto the phone
  is safe: it notices new file IDs and rebuilds its index.
- iSH let Linux programs `mount -t real` any host folder. `patch.sh` removes that, or Linux
  could read and rewrite File-Bridge's own rules.

## Research the design rests on (checked December 2026)

- **Claude**: Anthropic does not allow third-party apps to offer Claude.ai login or use
  Free, Pro or Max plans. API keys only for the built-in chat. Running the real, unmodified
  Claude Code in Linux and signing in there is allowed.
  https://code.claude.com/docs/en/legal-and-compliance.md
- **ChatGPT**: "Sign in with ChatGPT" lets Plus and Pro users use their plan in other apps.
  The open-source flow (no client secret, `ext_agent_host_id` per install, callback on
  127.0.0.1) is implemented in `SignIn.swift` but has never been tried with a live account.
  Paid or hosted apps must apply to OpenAI. https://developers.openai.com/siwc/quickstart
- **Gemini**: using Google plan sign-ins from other apps breaks Google's terms. API keys only.
- **MCP clients**: Claude Code and Codex connect to a streamable HTTP server with a bearer
  header. The Claude phone app and claude.ai connect from Anthropic's cloud, so they cannot
  reach a phone without a public relay.
- **iOS**: no general way to keep a listener or Linux running in the background. The app must
  stay on screen while an agent works.
- **Emulator**: OpenMinis/ish-arm64, pinned in `Linux/build.sh`. Without JIT. On an M2 Mac,
  Claude Code showed its first screen in 3.2 s and made an edit in 7.4 s; JIT made agents no
  faster and Codex slower, so it is off. Its JIT does not do the per-region preparation that
  StikDebug needs on iOS 26 and later.

## Log

- **2026-12-16, 0.3.1 built** on the owner's WSM Mac: version set to 0.3.1 (5), `build.sh` no
  longer quits silently without Homebrew. Core tests pass. Not yet tried on the iPhone.
- **2026-12-16, 0.3.1** (`37afb8e`): crash guard, Linux log, recovery buttons,
  after the owner reported crashes when starting Linux on the iPhone. Added this handoff,
  `CLAUDE.md` and `tools/typecheck`.
- **2026-12-16, 0.3** (`42807ac`): Terminal tab with Alpine Linux in iSH, SwiftTerm,
  `install-claude`, `install-codex`, sign-in pages in in-app Safari, agents reach places
  through a local MCP connection. Linux boots in the Simulator.
- **2026-12-16**: `flake.nix` with all tools.
- **2026-12-16, 0.2.1** (`2b0f022`): the setup page checks the pairing code before showing
  commands. Owner had hit a 401 from a stale code.
- **2026-12-16, 0.2** (`ca0cf24`): Bridge tab, MCP server, first screen leads with "Connect a
  computer", swipe navigation. Tested with the real Claude Code and Codex against the server.
- **2026-12-15, 0.1** (`874892f`): first native app. Sign-in screen, chat with history,
  gate, Review, Access, Safety. Builds on GitHub.
- Before the native app: HTML prototypes v3, v4 and v5 and a design canvas, made in chat and
  not in this repo. v5 set the look described above.
