# File-Bridge

An iPhone app where Claude, ChatGPT or Gemini can read and change files you open to them. Every request passes one gate with your rules, a copy is kept before each change, and changes can wait for Face ID.

Version 0.1. Needs iOS 18 or later and a Mac with a version of Xcode that supports your iPhone's iOS.

## Run it

1. Open `FileBridge.xcodeproj`.
2. Select the FileBridge target, then Signing & Capabilities. Pick your team and change the bundle identifier from `com.example.filebridge` to your own.
3. Choose your iPhone and press Run. The first time, turn on Developer Mode on the phone (Settings, Privacy & Security).

With a free Apple ID the app stops opening after 7 days and has to be run from Xcode again.

No Mac? The GitHub workflow builds the app on one of GitHub's Macs on every push. Open the run under Actions and download `FileBridge-unsigned`. Sign the .ipa inside with your own Apple ID in a sideloading tool, then install it.

## Reading any file

Access has three ways to open a place:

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
- `App`: screens, Keychain, Face ID, the sign-in browser and folder picking.

## Rules worth knowing

- Four tools only: inspect, diff, patch, delete.
- Links are never followed. Blocked patterns beat allowed ones.
- Always asks for: deletes, settings files, putting a private value back, more than 5 changed files in one run, and any change after a file tried to give the agent orders.
- Databases can be read, not edited. Binary files can be deleted or listed, not edited.
- File-Bridge's own data cannot be opened by any place.

## Not built yet

- The Bridge tab: letting Claude Code or Codex on a computer connect to the phone.
- Photos and file attachments in chat.
- Continuing long runs in the background. iOS gives an app only a short time after you leave it.
