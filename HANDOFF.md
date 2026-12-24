# File-Bridge handoff log

Read this first when you pick the project up. Update it at the end of every working session:
the Status and Next steps sections, plus one line in the Log. Newest entries go at the top.

Last updated: 2026-12-24, after building the new UI into the app, with chats on a Claude plan as an option (0.6.0, branch `new-ui`).

## Status right now

- **0.6.0 has the new UI in the real app** (branch `new-ui`, not merged; it holds 0.5.0 too). 79 Core tests, GitHub's Build (run 51670762483) and the whole Walk (run 51668116936) pass;
  the Walk ends with a chat on the real Claude Code in Linux, which answers that nobody is signed in. Two small fixes came after that Walk (its own
  notices are no replies, Ask again); their Walk was still waiting for a free Mac.
  Not yet tried on the owner's iPhone. What is where:
  - `AppModel.stacks`: every tab has its own stack of screens, so a file opened from a chat goes back to that chat.
    `App/Sides.swift` is what slides in (left: chats, filters; right: usage, details). `App/Navigation.swift` decides swipes.
  - `App/Prefs.swift` holds every setting (`UserDefaults`, key `prefs`); a setting added later keeps its default. `SettingsTab.swift` lists them.
  - `App/ReviewTab.swift` on `Core/.../Review.swift`: the log as entries and tasks, search, undo of many, parts of an edit.
    The log is now `log.jsonl`, appended to, so it stays quick at any length. An old one is moved over by itself.
  - `App/Folders.swift` on `Core/.../OwnerFiles.swift`: the file manager. The owner's own changes are kept and undone like an agent's, without questions.
  - `AppModel.heat`: the colours on files and folders agents are busy with.
- **Chat on a Claude plan is an option, off by default** (Settings, Chat). The owner asked for it after timing `claude -p "say hi"`
  on the iPhone: 3.65 s. How it works:
  - `ClaudeCode.swift` (Core) builds the command and reads what it prints; `App/ClaudeCodeChat.swift` keeps one program open between
    messages, so only the first waits. It is the unmodified `claude`, piped as `fb-chat-in KEY | claude … | fb-chat-out KEY`; both ends are
    commands of the app (`Linux.swift`), as SwiptermKit's `spawn` has no pipes.
    They are called by full path (`/run/host-bin/`): only a login has that folder on its PATH. Without it the first version hung.
  - It has no tools of its own (`--tools ""`), only File-Bridge's MCP server with a code made for that chat (`Bridge.openChat`), so the
    gate knows which chat asks and the chat's mode applies. File-Bridge never reads the sign-in; it only checks that the file exists.
  - Never add `--bare`: it ignores the plan's sign-in. It is due to become the default for `-p`; then a flag to turn it off is needed.
  - Before this goes to other people, ask Anthropic (see Research). Do not put their name or logo in the name of a feature.
  - Not tried yet: a real answer on the phone with a plan signed in, its memory use next to an agent in the Terminal, Stop, and going to another app midway.
- Not brought over from the model: tags and stars, columns side by side, a text size for the whole app, thumbnails in the grid,
  the map of what takes up space, and "make shorter" in chat.
- **`site/` is a clickable model of the app**, private at https://claude.ai/artifact/2vsfzepGTZiSii4AZC7vpv,
  and the reference for how the app should look and behave. Plain HTML, CSS and scripts, no build; open `site/index.html` through
  any local web server. **Redesigned on 2026-12-24 from the owner's notes**, and filled with about 40 places,
  1,000 files and 350 log entries (`js/bulk.js`) so that designs are judged at real size. What it settles:
  - **One layout in every tab**: where to look on the left, the list, the thing in front of you on the
    right. On a phone the sides slide in. A swipe does what the button in that corner does, so nothing
    is reachable only by swiping (`js/swipe.js`). Swipe right goes back first, then opens the left side.
    A file opened from Chat, Review, Access or Bridge goes back there, not to its folder (asked for by the owner).
  - **Review is the log.** One list of entries (`S.events`); what waits for a yes is on top. Entries are
    grouped by task, so 60 files are one row. Search looks in changed text too, and takes `in:`, `kind:`,
    `agent:`, `is:`, `ext:`. A change, a task, or everything since a point can be undone, at any age.
  - **Bridge** only says who is connected and what each does now. What they did is in Review.
  - **Access** has four levels per place (Off, Read, Ask, Edit), many places at once, and blocking by
    tapping a folder in a tree. Safety is gone: its parts are in Access, Review and Settings.
  - **Files**: the sidebar holds places and folders only. Recent, Largest, Duplicates, Trash and the rest
    are in the filter bar and work inside the open folder. Columns can be chosen, ordered and resized.
  - **Colour where agents are busy**: working now, waiting for you, just changed, also on the folders above.
  - **Chat**: no start screen, chats at the side, usage at the other side, `/` commands, stop, edit, retry.
  - **Settings** with search: tab order, columns, colours, swipes, limits. On claude.ai `#settings` is
    reserved, so its tab is called `prefs` in the code.
  - Undo in Files takes back only the owner's steps. What agents did is undone in Review.
- **The owner chose tools over mounting places into Linux** (2026-12-24), for control over how data is
  reached. **0.5.0** (branch `file_access_test`, not merged) adds `find`, `search`, `copy`, `move`,
  `mkdir`, more options on `inspect` and `patch`, and `fb get`/`fb put` in Linux. 64 Core tests
  pass, including the real `fb` script under BusyBox. GitHub's Build and Walk pass (runs 51551705876
  and 51551705941); in the Walk, `fb get` brings a file into the real Linux. Not yet tried on the iPhone. How it works:
  - A copy, move, new folder or upload is a `Plan` (`FileChanges.swift`), worked out to ask and again at
    approval. If the two differ, nothing happens. One `Batch` in the snapshot undoes all of it.
  - Moving a folder is refused if anything in it is blocked by the rules, or if it holds File-Bridge's
    own data: rules go by path, so a move would carry it out from under them.
  - Files go to Linux as they are (`HandOver.swift`). The owner agreed: one with private values needs
    Face ID. Files that cannot be checked (binary, or over 4 MB) ask too. `/files` answers only the
    local listener, never Wi-Fi.
  - Also fixed: blocking a folder by name now blocks what is in it; editing away the words that make a
    value private asks first; files over 20 MB could not be saved, deleted or restored.
- **Linux runs on SwiptermKit since 0.4.0, merged into `main`.** The owner ran `bench/` on the
  phone: Swipterm's engine was 4.7x faster overall than iSH-arm64, and 7 to 60x faster at files,
  processes and threads (`bench/results/`); they also prefer its terminal. In the Walk (iOS
  Simulator), Linux is set up from Alpine, `fb-setup` installs the tools, Linux reaches the Bridge
  through 100.115.92.1 and lists the places, and Claude Code 2.1.353 installs and runs.
  **On the owner's iPhone (bench, 2026-12-19): 2.4x faster overall than 0.3.5** (files 11x, threads
  5.5x, processes 4x, system 2.5x, memory 1.3x, compute only 1.1x), about half of Swipterm. Kernel-side
  work is close to Swipterm (0.6 to 1x); compute is 0.27x, because Swipterm ran with JIT and we do not.
  Lessons from getting there:
  - SwiptermKit's login keeps only TERM, COLORTERM, LANG, LANGUAGE, BROWSER, TZ and LC_*; other
    variables are dropped. The Bridge's URL and code go in `/etc/filebridge-bridge.env` (0600),
    written at every boot, and the profile reads it.
  - The disk builder is `LinuxRootImageBuilder`; `LinuxRootImage` only describes an image.
  - Setup time varies with the network, so the Walk waits for it before typing.
- 0.3.5 (file viewer, private keys masked) is on `main`, built, and installed by the owner.
- Walk once missed the edge swipe back from the file viewer (text view under the finger); it passed
  on the next swipe. The test now swipes again once. Ask the owner whether swiping back from a file
  ever fails on the phone; if so, look at UITextView's own gestures against `App/Swipe.swift`.
- **Version 0.3.2** (build 6) is the newest app the owner has run on the iPhone. Chat, Bridge,
  Review, Access, Safety work in the Simulator. Linux boots to a shell prompt in the Simulator.
- **Starting Linux works on the owner's iPhone since 0.3.2.** Their log reaches `boot: running`.
  0.3 and 0.3.1 crashed because the first program's arguments lacked a final zero byte.
- **Tapping the terminal crashed 0.3.2.** The terminal view was made in `LinuxMachine.init`, while
  the app was still launching, so its touch handlers had no helper from iOS and the first tap
  threw in `-[UIGestureRecognizer _delayTouchesForEvent:inPhase:]`. **0.3.3** makes the view on
  first use. The same tap test crashed before the fix and passes after it, in the iOS 26.5
  Simulator with the real Linux. Not yet tried on the iPhone.
- Since 0.3.1 Linux does not restart by itself after a crash, the Terminal tab offers Try again,
  Set up again and Share the log, and a log is kept at
  `Application Support/FileBridge/linux-log.txt` with each start-up step and any crash.
- **GitHub Actions works again.** The owner made the repo public on 2026-12-16. Write nothing here
  or in commits that should not be read by everyone.
- **Tapping and typing worked in 0.3.3**: the owner got as far as typing `claude`.
- **Claude Code 2.1.351 stopped with "Illegal instruction"** (Bun 1.5 panic at `sqneg v22.8h`).
  The emulator lacked a few base ARMv8 NEON instructions: SQABS/SQNEG, saturating shifts by an
  immediate (SQSHL/UQSHL/SQSHLU), vector fixed-point conversions (SCVTF/UCVTF/FCVTZS/FCVTZU).
  **0.3.4** adds them in C (`fb_simd.c`, written by `Linux/patch.sh`). Checked on the Linux PC:
  same results as real ARM in 426,600 cases (qemu), no instruction that worked before changes
  path, and `tools/insncheck` finds nothing else Claude Code 2.1.351 or 2.1.353 would stop on.
  **Claude Code runs on the owner's iPhone in 0.3.4** (built by GitHub Actions, 2026-12-18).
- **The owner tested the gate from Claude Code on the phone** (report: 2026-12-18). Found:
  1. **Private keys in property lists were shown** (a device pairing record's `private_key`, stored
     as `<data>`). **0.3.5** masks key names (`private_key`, `seed`, `irk`, …) and any telling key
     followed by `<data>`. Test: `testKeysInPropertyLists`. That key was already shown to an agent:
     the owner should treat it as exposed and make a new pairing record.
  2. Reading past the end said "lines 61 to 60 … pass offset 60". Fixed in 0.3.5.
  3. Files over 200 MB cannot be read in part (`TOO_LARGE`), e.g. a 273 MB .ipa. Open.
  4. `df` in Linux shows round numbers for free space. Comes from iOS or the emulator; left as is.
  5. Linux is slow (a 200,000-step shell loop: 8.4 s), as expected without JIT.
  6. (Asked for) **a file viewer**, so files need not be opened in the Files app. 0.3.5 adds one:
     a folder button on each place in Access, and each change in Review opens its file. Text,
     property lists and databases show in the app with Find; anything else in Quick Look; Share on
     every file. The owner sees all the place reaches, unmasked and unlogged (it never leaves the
     phone); links are not followed and File-Bridge's own data stays closed (`Gate.browse`/`look`).
     Type-checked and in the Walk test; not yet built.
  Checked and working: path escapes, missing files, unknown places, search, ambiguous and
  missing edit text, read-only places, no host mounts.
  Not yet tested: deletes, Face ID approval and the 45-second hold, the 5-file rule, `diff`,
  databases, and the Chat, Bridge and Terminal screens.
- GitHub's Build makes the whole .ipa, Linux system included, in about 10 minutes: no need for
  the WSM Mac (the owner dual-boots, and Windows means ending the Linux session).

## Next steps

1. **Owner: install 0.6.0 and try it**: the swipes, Files with real folders, Review with a real log, then Settings, Chat, "Chat with
   your Claude plan" with Claude Code signed in. Say what feels off. Then merge `new-ui`.
   **And the tools of 0.5.0**, from Claude Code and `fb` in Linux. Then the second group of tools:
   one approval for a `patch` over several files, `zip`/`.ipa` contents, checksums and file details,
   deleting a folder. Later: pictures and PDFs, editing databases, undo for agents.
2. **JIT, opt-in through StikDebug** (the owner put this off on 2026-12-24; closes the compute gap, about 4x): when StikDebug starts the app
   with `universal.js`, call `LinuxRuntime.prepareJIT()` before booting, only if `CS_DEBUGGED` is
   set (else `brk #0xf00d` kills the app); otherwise run as now. Swipterm's `JIT/SwiptJIT.swift`
   shows the `csops` check. Then measure again with `bench/`.
   Then, in this order: JIT as an opt-in when StikDebug starts the app with `universal.js`
   (`LinuxRuntime.prepareJIT()`, only when `CS_DEBUGGED` is set, else `brk` kills the app); the
   increased-memory entitlement (Swipterm lifts the limit with a private call; use the official
   entitlement instead); then perhaps Ghostty as the terminal (libghostty-spm), which the owner liked.
3. Owner: try the file viewer, then test what the report lists as not yet tested (an approved edit with
   Face ID, undo, deletes, `diff`, a database).
4. Delete the throwaway branch `ios27-crash` (the tap test and crash recorder); tapping works.
5. Finish the Walk test's Linux part, which has never completed: it calls File-Bridge's MCP
   server from inside Linux, then runs `install-claude` and `claude --version`.
6. Large files (report item 3; `fb get` now fetches any size into Linux): read part of a file over 200 MB by byte range, and list what is
   inside a zip or .ipa without reading all of it.
7. After each Claude Code or Codex update, or any "Illegal instruction": run
   `tools/insncheck/check.sh` (Claude Code) or `check.sh @openai/codex/linux-arm64` on the PC.
8. Optional later: JIT through StikDebug (the emulator's JIT does not do the per-region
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
- GitHub: `SalutaryFish/FileBridge`, public, branch `main`. `linux-test` is a throwaway
  experiment branch and can be deleted.

## What the app is

An iPhone app that sits between AI agents and files. Every file request goes through one gate
with the owner's rules, Face ID approvals, copies before each change, undo and a tamper-evident
log. Agents reach it three ways:

1. **Chat** inside the app, with an API key (Claude, Gemini) or Sign in with ChatGPT.
2. **Bridge**: the app is an MCP server. Claude Code or Codex on a computer connects over Wi-Fi
   or a VPN with a pairing code, using the plan it is already signed in to.
3. **Terminal**: Alpine Linux runs inside the app on SwiptermKit (a real kernel, native code; iSH
   before 0.4). The owner installs the
   real Claude Code or Codex there and signs in with their own plan. Those agents reach the
   owner's places through the same MCP server on 127.0.0.1:8766.

Nine tools, the same for every agent: `inspect`, `find`, `search`, `diff`, `patch`, `copy`, `move`, `mkdir`,
`delete`. Keep the list short (about 10): agents choose worse from a long one. Agents in Linux also have `fb`.

"Read any file": the app can open another app's data folder by bundle ID or any path. On a
normal iPhone iOS refuses and the app says so. In the Simulator it works. Nothing in the app
tries to get around iOS. Picked folders work everywhere.

## Where things are

| Path | What |
|---|---|
| `Core/Sources/FileBridgeCore` | Everything without screens. Builds and is tested on Linux too |
| `Core/.../Gate.swift` | The gate: rules, approvals, copies, undo, log |
| `Core/.../FileChanges.swift` | Copy, move, new folders and uploads: plan, approval, undo |
| `Core/.../Args.swift`, `HandOver.swift`, `Tar.swift` | Arguments, `find` and `search`; files to and from Linux |
| `Core/.../SafeFiles.swift` | File access that never follows links (openat with O_NOFOLLOW) |
| `Core/.../Formats.swift` | Property lists, private-value masking, hidden-instruction detection |
| `Core/.../Bridge.swift`, `HTTP.swift` | MCP server, pairing codes, the setup web page |
| `Core/.../Providers.swift`, `Agent.swift`, `SignIn.swift` | Claude, OpenAI and Gemini clients, the agent loop, Sign in with ChatGPT |
| `Core/.../TerminalFilter.swift` | Catches "open this link" messages from Linux |
| `App/` | SwiftUI screens, Keychain, Face ID, folder picking, network listeners |
| `App/Navigation.swift`, `App/Swipe.swift` | Screen stack and the window-wide swipe handling |
| `App/FilesView.swift` | One file: text and editing, databases, Quick Look, Share |
| `App/Folders.swift` | Places, folders and quick views in Files |
| `App/ReviewTab.swift`, `AccessTab.swift`, `BridgeView.swift`, `SettingsTab.swift` | The other tabs |
| `App/Sides.swift`, `App/Prefs.swift` | What slides in from the sides; every setting |
| `App/ClaudeCodeChat.swift`, `Core/.../ClaudeCode.swift` | Chats on the real Claude Code in Linux |
| `Core/.../Review.swift`, `OwnerFiles.swift` | The log as entries and tasks; the owner's own changes to files |
| `App/Linux/Linux.swift` | Linux on SwiptermKit: makes the disk, boots, terminal, `xdg-open` as an app command |
| `App/Linux/LinuxFiles.swift` | Files added to Alpine: `fb-setup`, `install-claude`, `install-codex`, `fb-connect`, profile |
| `App/TerminalTab.swift` | Terminal tab, SwiftTerm view, in-app Safari for sign-in |
| `Linux/NOTICE.md` | Licences of SwiptermKit, its kernel and Alpine; what File-Bridge keeps out of Linux |
| `UITests/WalkTests.swift`, `UITests/computer.py` | Simulator walk-through and the fake computer it talks to |
| `tools/typecheck/` | Type-checks the app without Xcode, against stand-ins for Apple's frameworks |
| `site/` | Clickable model of the app, for trying out ideas |
| `bench/` | `bench.c` speed test, prebuilt `bench-arm64`, `results/` from each environment |
| `.github/workflows/build.yml` | Builds the unsigned .ipa on every push |
| `.github/workflows/screens.yml` | "Walk": runs the walk-through in the Simulator, keeps screenshots |
| `flake.nix` | All the tools (`nix develop`). No flake.lock committed yet |

## Building and checking

- Core tests, anywhere with Swift 6: `swift test --package-path Core` (79 tests, all pass; the 3 for `fb` need busybox
  and curl on PATH and run on Linux only).
  In `nix develop` on the Linux PC, Swift does not see Nix's sqlite headers ("'sqlite3.h' file
  not found"). Pass them on: `for f in $NIX_CFLAGS_COMPILE; do a+=(-Xcc $f); done; swift test
  --package-path Core "${a[@]}"`, and for the type-check set `CPATH` to the sqlite `include` folder.
  On NixOS run the scripts with `bash script.sh`: there is no `/bin/bash`.
- App type-check without a Mac: `tools/typecheck/check.sh` (`fresh` rebuilds the stand-ins).
  Add to the stand-ins in `tools/typecheck/stubs/` whenever the app uses a new Apple API.
- On a Mac: open the project, trust SwiftTerm's build plug-in, build. Xcode fetches SwiptermKit's
  frameworks (about 50 MB). SwiptermKit needs Swift tools 6.2, so Xcode 26 or later.
- The owner builds with GitHub Actions, not a Mac: they dual-boot, and the WSM Mac means leaving
  Linux. The Build run's `FileBridge-unsigned` artifact is the .ipa to sign with SideStore.
- GitHub: every push runs Build and Walk. Put `[skip ci]` in commit messages that change only
  documents. Fetch results with `gh api repos/SalutaryFish/FileBridge/actions/...`.

## Things learned the hard way

- xcodebuild needs `-skipPackagePluginValidation -skipMacroValidation` on GitHub for SwiftTerm.
- The emulator's build links a small Linux part with `ld.lld`, so lld must be on PATH.
- Inside an Xcode script phase, Meson must run with a clean environment, and the Mac-side build
  needs `CC=/usr/bin/clang`, or it picks Homebrew's clang, which cannot find the macOS SDK.
- Meson prints "ERROR" in capitals. A failing grep under `set -o pipefail` hid every message once.
- GitHub sometimes never starts macOS jobs ("not acquired by a runner"). Re-run them.
- Make no UIKit view with touch handlers before the app has launched. `AppModel` is created in the
  SwiftUI `App`, which is too early.
- XCUITest waits 60 seconds around each touch while the terminal's cursor blinks. It is not a hang,
  but it makes the Walk test slow.
- GitHub's `xcode-27` runner has iOS 27 Simulators. `macos-latest` stops at iOS 26.5.
- Swipes: a window-level UIPanGestureRecognizer (`App/Swipe.swift`) is the only way that took
  the touch away from buttons it passed over. SwiftUI gestures pressed them.
- XCUITest finds the screens that are kept alive under the front one, `accessibilityHidden` or not. The front one has the
  identifier `front`; look for things inside it. Menus, the sides and the notices are outside it.
- `<synthetic>` as the model of a message from Claude Code means one of its own notices, like "Not logged in", not a reply.
- XCUITest: give the terminal a lookup that picks `.firstMatch`; two elements share its name.
- In the Simulator, Face ID matches are faked with `notifyutil -p com.apple.BiometricKit_Sim.pearl.match`.
- The emulator copies its file database by path, so unpacking the Linux system onto the phone
  is safe: it notices new file IDs and rebuilds its index.
- "Illegal instruction" from a Linux program means the emulator's decoder (`asbestos/guest-arm64/gen.c`)
  lacks it. `tools/insncheck/check.sh` compiles that decoder on the Linux PC and scans the whole
  program in seconds. The emulator reports only FP, NEON, AES, PMULL and atomics (AT_HWCAP 0x11f),
  so code for other features (SVE, SME, dot product, SHA-3, …) is never chosen and can be ignored.
  The scan cannot see code a program writes while running (JavaScriptCore's JIT).
- This emulator fork builds only for Apple systems (macOS-only calls in `fs/`), so it cannot be
  run on the Linux PC, not even under qemu.
- Codex 0.179 still has 3 words of `prfm #24` (an unassigned prefetch, a no-op on real CPUs, likely
  data). If Codex ever stops on one, make the decoder treat unassigned PRFM types as no-ops.
- iSH let Linux programs `mount -t real` any host folder. `patch.sh` removes that, or Linux
  could read and rewrite File-Bridge's own rules.

## Research the design rests on (checked December 2026)

- **Claude**: Anthropic does not allow third-party apps to offer Claude.ai login or use
  Free, Pro or Max plans. API keys only for the built-in chat. Running the real, unmodified
  Claude Code in Linux and signing in there is allowed.
  https://code.claude.com/docs/en/legal-and-compliance.md
- **Chat on a Claude plan instead of an API key** (researched and built 2026-12-24, see Status):
  - Using the plan's sign-in ourselves, as OpenCode did, is forbidden, and Anthropic has blocked it since January 2026.
  - **Max and Ultra include $100 and $200 of API credit a month** (since October 2026; not Free or Pro). It works
    with the chat as it is: link a Console organization under claude.ai, Settings, Billing, and use a key from it.
    https://platform.claude.com/docs/en/about-claude/api-credits-for-subscribers
  - The real Claude Code can run under our chat: `claude -p --input-format stream-json --output-format stream-json
    --include-partial-messages --tools ""` with only the Bridge as MCP server, so the gate still decides everything.
    This counts against plan limits. Never pass `--bare`: it ignores the plan's sign-in, and is due to become the default.
    https://support.claude.com/en/articles/15036540-use-the-claude-agent-sdk-with-your-claude-plan
  - For the owner's own phone that looks like ordinary use. For an app given to others it is unclear: a user may sign
    in to the unmodified Claude Code, but products may not offer claude.ai login or plan limits without approval. Ask Anthropic first.
  - On the owner's iPhone `claude -p "say hi"` takes 3.65 s, start included. Its memory, and two programs in Linux at once, are untested.
  - Each reply comes with a `rate_limit_event`: how much of the 5-hour and 7-day limits is used, and when they start over.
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
- **Linux engine, from 0.4**: SwiptermKit. User-space system emulator; the kernel is converted
  ELF to Mach-O and linked in as native code, so system calls and files run at native speed; Linux
  programs are emulated, or JIT-compiled once StikDebug has prepared memory (`prepareJIT`, the same
  `brk #0xf00d` protocol). Network: the gateway 100.115.92.1 reaches the phone's 127.0.0.1; ports
  that terminal programs open on 127.0.0.1 are mirrored to the phone's 127.0.0.1 (Codex sign-in).
  Swipterm's own code: github.com/swipt-automation/Swipterm. No hypervisor is open to iPhone apps.
- **Emulator before 0.4**: OpenMinis/ish-arm64. Without JIT. On an M2 Mac,
  Claude Code showed its first screen in 3.2 s and made an edit in 7.4 s; JIT made agents no
  faster and Codex slower, so it is off. Its JIT does not do the per-region preparation that
  StikDebug needs on iOS 26 and later.

## Log

- **2026-12-24, 0.6.0** (branch `new-ui`): the new UI in the app, and chats on the owner's Claude plan through Claude Code in Linux, as an option.

- **2026-12-24**: researched running Chat on a Claude plan (see Research). Nothing built.

- **2026-12-24**: `site/` redesigned from the owner's notes: Review as a log grouped by task, two sides with
  swipes, Settings, activity colours, file columns, usage in Chat. Checked in Chromium at phone, medium and
  wide size, light and dark, with touch and mouse. Not tried on an iPhone.

- **2026-12-24**: `site/`, a clickable model of the app with a file manager and editor.

- **2026-12-24, 0.5.0** (branch `file_access_test`): file tools with useful arguments, and `fb` to copy
  files between places and Linux.

- **2026-12-19, 0.4.0** (branch `swiptermkit`): Linux on SwiptermKit instead of iSH, after the
  owner's bench run on the phone. Disk made on the phone from Alpine; iSH, build.sh, patch.sh and
  tools/insncheck removed.

- **2026-12-18**: speed research (see Next steps) and `bench/`, a C speed test for comparing
  File-Bridge's Linux with Swipterm's on the phone.

- **2026-12-18, 0.3.5**: from the owner's first test report: private keys in property lists
  (key names, `<data>` values) are masked; reading past the end of a file says so. A file viewer
  for the owner (`App/FilesView.swift`), from Access and Review, also in the Walk test.

- **2026-12-18, 0.3.4**: the emulator runs SQABS/SQNEG, saturating shifts by an immediate and
  vector fixed-point conversions, which Claude Code 2.1.351's Bun needed. Added `tools/insncheck`,
  zig and qemu in `flake.nix`. Runs on the iPhone.

- **2026-12-16, 0.3.3**: fixed the crash when tapping the terminal. Repo made public. Built on the
  WSM Mac, not yet tried on the iPhone.
- **2026-12-16, 0.3.2**: fixed the crash when starting Linux (missing final zero after the
  arguments), shorter socket paths. Built on the WSM Mac, not yet tried on the iPhone.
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
