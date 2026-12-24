# File-Bridge

An iPhone app that lets Claude Code, Codex or a built-in chat read and change the files you open to them. Every request passes one gate with your rules, a copy is kept before each change, and changes can wait for Face ID.

Version 0.6. Needs iOS 18 or later and a Mac with a version of Xcode that supports your iPhone's iOS.

## Run it

1. Open `FileBridge.xcodeproj`.
2. Select the FileBridge target, then Signing & Capabilities. Pick your team and change the bundle identifier from `com.example.filebridge` to your own.
3. Choose your iPhone and press Run. The first time, turn on Developer Mode on the phone (Settings, Privacy & Security).

With a free Apple ID the app stops opening after 7 days and has to be run from Xcode again.

No Mac? The GitHub workflow builds the app on one of GitHub's Macs on every push. Open the run under Actions and download `FileBridge-unsigned`. Sign the .ipa inside with your own Apple ID in a sideloading tool, then install it.

## Connecting Claude Code or Codex

File-Bridge is an MCP server. The agent stays signed in to its own plan on your computer and calls the phone for files, so no API key or sign-in is needed here.

1. In Bridge, add a computer. You get a code.
2. On the computer, open the address the phone shows, such as `http://192.168.1.20:8765`, and type the code.
3. Copy the command it shows for Claude Code or Codex.

Good to know:

- The app must stay open on screen. iOS stops it soon after you switch away. It starts again when you unlock it.
- Phone and computer must be on the same Wi-Fi, or on the same VPN.
- Wi-Fi traffic is plain HTTP. Use a network you trust, or a VPN such as Tailscale, which encrypts it.
- A change that needs approval holds the call open for 45 seconds. After that the agent is told to ask again with the same arguments and gets your answer then.
- 20 wrong codes stop the bridge. Remove a computer in Bridge to cut it off at once.
- The Claude app on a phone and claude.ai cannot connect. They call from Anthropic's servers, which cannot reach your phone.

## Linux on the phone

The Terminal tab runs Alpine Linux inside File-Bridge, so Claude Code or Codex can run on the phone itself.

1. Tap Start Linux. The first time it asks Face ID to let Linux connect, like a computer would.
2. Type `install-claude` or `install-codex`, or use the menu at the top.
3. Start the agent and sign in with your own plan. Sign-in pages open in a browser inside the app.

The agents reach your places through File-Bridge's local server, so rules, approvals and undo apply as usual. Linux cannot see your places directly: nothing of the phone is mounted into it.

- `fb get` and `fb put` copy files between a place and Linux, so programs there can work on them. `fb help` explains them. A file with passwords or other private values, or one File-Bridge cannot check for them, waits for your Face ID first.
- Linux runs a real kernel, built into the app as native code; Linux programs run under emulation. JIT is not used yet.
- It stops when iOS suspends the app, so keep File-Bridge on screen while an agent works.
- Linux runs on SwiptermKit, a Swift package Xcode downloads by itself. The app downloads Alpine Linux the first time Linux starts.
- SwiptermKit is GPLv3 or later, with an extra term. See `Linux/NOTICE.md` before sharing the app.

## Chatting with your Claude plan (optional)

Chats need an API key, or Sign in with ChatGPT. There is a third way, off until you turn it on in Settings, Chat: File-Bridge runs the real, unmodified Claude Code in its Linux, signed in with your own plan, and shows the conversation in the Chat tab.

1. In Terminal, start Linux, type `install-claude`, then `claude`, and sign in there.
2. In Settings, Chat, turn on "Chat with your Claude plan".
3. Pick Opus, Sonnet or Haiku under Claude Code in the chat's model list.

File-Bridge never sees the sign-in. Claude Code's own tools are turned off, and it can use only File-Bridge's, so rules, approvals, the log and undo apply. It counts against your plan's limits, which the chat shows under Usage. The first message takes some seconds longer, while Claude Code starts. Before giving an app with this option to others, ask Anthropic: their terms do not clearly cover it.

## Getting around

- Files, Chat, Terminal and Review are in the tab bar; Bridge, Access and Settings are under More. Settings, Tabs changes that.
- Swipe right to go back. Where there is nothing to go back to, it opens the side: your chats, or the filters of Review.
- Swipe left for what belongs to what you see: usage in a chat, details of a file or folder.
- What you open from a chat goes back to that chat. The same holds for every tab.
- Swipe along the tab bar to move one tab over. Hold the back arrow in Files to go up several folders.
- Files and folders agents are busy with have a colour: working now, waiting for you, just changed.

## Review

Review is the log of everything agents asked for. What waits for your yes is on top, and one task is one row however many files it touched. Search takes names and changed text, and words like `in:Notes`, `agent:Codex`, `kind:deleted`, `is:stopped` or `ext:md`. A change, a whole task, or everything after a point can be undone.

## Access

Each place has one of four levels: Off, Read, Ask (every change waits for you) or Edit (agents change files, and you can undo). Block a folder or file by tapping it, or write a rule with `*` and `**`.

There are three ways to open a place:

| Source | Where it works |
|---|---|
| A folder you pick | Every iPhone |
| Another app, by bundle ID | Only where iOS lets this app read other apps' folders. Expected to work in the Simulator. A normal iPhone refuses |
| A full path | Same as above |

The refusal is reported as `TARGET_NOT_REACHABLE`. The app does not try to get around it. Finding and opening places lives in `Places.swift` and `DeviceOpener`, so a different source of access can be added there without touching the gate.

For Face ID in the Simulator: Features, Face ID, Enrolled, then Matching Face when asked.

## Signing in

| Service | How |
|---|---|
| Claude | API key from Claude Console. Anthropic does not let other apps offer Claude.ai login |
| ChatGPT | Sign in with ChatGPT (uses a Plus or Pro plan), or an OpenAI API key |
| Gemini | API key from Google AI Studio. Google does not let other apps use its plan sign-ins |

Sign in with ChatGPT here uses OpenAI's open-source app flow. OpenAI offers that for open-source projects, and asks paid or hosted apps to apply first. Its docs do not mention iPhone apps for this flow. Publish the source or ask OpenAI before sharing the app with others.

## What is where

- `Core/Sources/FileBridgeCore`: the gate, rules, masking, merging, log, sign-in and the three API clients. No screens. Test with `swift test --package-path Core`.
- `UITests`: a walk through the whole app, run by GitHub on every push with a script playing the computer.
- `Linux`: the licence notice for Linux. The app's Linux code is in `App/Linux`.
- `App`: screens, Keychain, Face ID, the sign-in browser and folder picking.

## Rules worth knowing

- Nine tools: inspect, find, search, diff, patch, copy, move, mkdir, delete. All go through the same rules, approvals, log and undo.
- Links are never followed. Blocked patterns beat allowed ones.
- Always asks for: deletes, settings files, putting a private value back, more than 5 changed files in one run, and any change after a file tried to give the agent orders.
- Databases can be read, not edited. Binary files can be deleted or listed, not edited.
- File-Bridge's own data cannot be opened by any place.

## Not built yet

- Encryption on the bridge itself, and a relay for the Claude and ChatGPT phone apps.
- Photos and file attachments in chat.
- Tags and stars in Files, and columns side by side. The model in `site/` shows some of these.
- Continuing long runs in the background. iOS gives an app only a short time after you leave it.
