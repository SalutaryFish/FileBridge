# Working on File-Bridge

Start by reading `HANDOFF.md`: it says where the project stands, what is next, and what the
owner wants. Before you finish a session, update its Status, Next steps and Log, and commit it.

- Check work before calling it done: `swift test --package-path Core`, then
  `tools/typecheck/check.sh` for app code. Only a real Xcode build proves the app builds.
- The owner reads on a phone. Write to them briefly, in plain words.
- Push only to `SalutaryFish/FileBridge` unless the owner says otherwise.
- Nothing in the app may get around iOS's sandbox or other apps' protections.
- Linux comes from SwiptermKit (GPLv3 or later, plus a term: never use its name). Keep
  `Linux/NOTICE.md` true when changing how Linux is built or run.
