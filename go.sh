# Same jobs twice: with the JIT, and without it.
python3 -u mock.py > mock.log 2>&1 & MOCK=$!
run() { echo "--- $*" | cut -c1-110; /usr/bin/time -l gtimeout 150 ./ish/b/ish -f fs /bin/sh -c "$*" < /dev/null > o.log 2> t.log; echo "exit $?"; tail -6 o.log | cut -c1-400; grep -E " real " t.log; awk '/maximum resident/{printf "memory %d MB\n",$1/1048576}' t.log; grep -vE " real |^ +[0-9]+  [a-z]|fork" t.log | tail -4 | cut -c1-300; }
C="export ANTHROPIC_API_KEY=dummy ANTHROPIC_BASE_URL=http://127.0.0.1:8799 IS_SANDBOX=1 DISABLE_AUTOUPDATER=1 CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 USE_BUILTIN_RIPGREP=0; cd /root/w;"
run 'mkdir -p /root/.codex; printf "model = \"test\"\nmodel_provider = \"fake\"\n[model_providers.fake]\nname = \"fake\"\nbase_url = \"http://127.0.0.1:8799\"\nwire_api = \"responses\"\n" > /root/.codex/config.toml'
for J in 1 0; do
  export ISH_JIT=$J; echo "========== JIT $([ $J = 1 ] && echo on || echo off)"
  run "echo hello world > /root/w/a.txt; cat /proc/ish/jit | head -5"
  run claude --version; run claude --version; run codex --version; run codex --version
  run "$C claude -p 'change it' --allowedTools Bash"; run "cat /root/w/a.txt"
  run "$C claude -p 'say hi'"
  run 'cd /root/w; codex exec --skip-git-repo-check --dangerously-bypass-approvals-and-sandbox "change it" 2>&1'; run "cat /root/w/a.txt"
  echo "--- heavy work"; for k in "awk 'BEGIN{for(i=0;i<20000000;i++)s+=i%7;print s}'" "head -c 300000000 /dev/zero | sha256sum" "rg -c function /usr/local/bin/claude --text"; do run "$k"; done
  echo "--- interactive Claude Code"; python3 tui.py ./ish/b/ish -f fs /bin/sh -c "export TERM=xterm-256color USE_BUILTIN_RIPGREP=0 DISABLE_AUTOUPDATER=1; cd /root/w; claude"
done
echo "========== real servers, not signed in"; export ISH_JIT=1; run "env -u ANTHROPIC_API_KEY claude -p hi 2>&1; echo status $?"; run "wget -S -qO- -T 20 https://api.anthropic.com/v1/models 2>&1 | head -5"; run "codex login status 2>&1; codex login --device-auth 2>&1 & sleep 12; kill %1"
echo "========== same Mac, no emulation"; npm i --prefix nat @anthropic-ai/claude-code @openai/codex > /dev/null 2>&1
for p in claude claude codex codex; do /usr/bin/time -l nat/node_modules/.bin/$p --version 2>&1 | grep -E "[0-9]\.[0-9]+\.[0-9]|real"; done
echo "========== server saw"; cat mock.log; kill $MOCK
