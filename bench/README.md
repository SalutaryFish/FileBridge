# bench: how fast is this Linux?

One C program, `bench.c`, that times the kinds of work Claude Code does in Linux: plain
computing, a JavaScript-style interpreter loop, memory, system calls, starting programs, the shell,
threads, small files like git's, and code that writes code like a JavaScript JIT. It was made to
compare File-Bridge's Linux with Swipterm's on the same phone.

## Run it

Use the ready-made `bench-arm64` in both places, so both run exactly the same code.

```sh
cd FileBridge && git pull && cd bench
./bench-arm64 -l filebridge     # in File-Bridge's Terminal tab
./bench-arm64 -l swipterm       # in Swipterm
```

It takes a minute or two and prints a table as it goes. Keep the app on screen the whole time:
iOS pauses apps in the background. For a fair test, run both with the same battery state (Low Power
Mode off, ideally plugged in), one right after the other.

Each run saves `results/<label>-<date>.tsv`. To send it to GitHub with `gh` (Alpine:
`apk add github-cli`, then `gh auth login` once):

```sh
f=$(ls -t results/*.tsv | head -1)
gh api -X PUT "repos/SalutaryFish/FileBridge/contents/bench/$f" \
  -f message="bench: $(basename "$f")" -f content="$(base64 < "$f" | tr -d '\n')"
```

That uploads the newest results file as its own commit, with no git setup. Run `git pull` before the
next run. Or let git use gh's login once, after which `git push` works as usual:

```sh
gh auth setup-git
git add results && git commit -m "bench results" && git push
```

## Compare two runs

```sh
./bench-arm64 compare results/filebridge-*.tsv results/swipterm-*.tsv
```

It prints how many times faster the second is than the first, test by test, by group and overall.

## What the columns mean

- **warm**: steady speed, the median of several runs once the code has been seen.
- **cold**: the first, small run. Emulators that translate code first are slow here.
- **spread**: fastest run divided by slowest. Above about 1.3x the numbers are noisy; run again,
  or give each test more time with `-t 3`.

`./bench-arm64 list` shows every test and what one "op" is. `-o name,name` runs only some.

## Building it yourself

`cc -O2 -pthread -o bench bench.c -lm` with any C compiler (Alpine: `apk add build-base`, Ubuntu:
`apt install build-essential`). A build with another compiler or C library times slightly
different code, so compare runs of the same binary. `bench-arm64` is a static musl build made with:

```sh
zig cc -target aarch64-linux-musl -O2 -static -s -pthread -o bench-arm64 bench.c -lm
```
