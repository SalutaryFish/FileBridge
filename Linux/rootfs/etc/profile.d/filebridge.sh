# Set up by File-Bridge for every login shell.
export BROWSER=xdg-open
export DISABLE_AUTOUPDATER=1
export USE_BUILTIN_RIPGREP=0
export PS1='\[\e[38;5;147m\]\w\[\e[0m\] \$ '
cd "$HOME" 2>/dev/null
fb-connect --quiet
if ! command -v claude >/dev/null && ! command -v codex >/dev/null; then
    printf '\nThis is Alpine Linux, running on your iPhone.\n'
    printf 'Type \033[1minstall-claude\033[0m or \033[1minstall-codex\033[0m to add an agent.\n\n'
fi
