/// Files File-Bridge adds to Alpine Linux when it makes the disk. Linux runs them, so they are
/// shell scripts; they live here, in the app, because the disk is made on the phone.
///
/// `xdg-open` and `open` are not here: they are commands of the app itself (see LinuxMachine.start).
enum LinuxFiles {
    struct File { let path: String; let mode: UInt32; let text: String }

    /// What `fb-setup` installs the first time Linux starts. Claude Code needs libstdc++ and libgcc.
    static let packages = "bash curl git ripgrep libstdc++ libgcc ca-certificates nano less openssh-client"

    /// The Bridge's address and code, written by the app at every start (see LinuxMachine.start).
    static let bridgeEnv = "/etc/filebridge-bridge.env"

    static let all: [File] = [
        File(path: "/etc/motd", mode: 0o644, text: ""),
        File(path: "/etc/profile.d/filebridge.sh", mode: 0o644, text: #"""
            # Set up by File-Bridge for every login shell.
            export BROWSER=xdg-open
            export DISABLE_AUTOUPDATER=1
            export USE_BUILTIN_RIPGREP=0
            export PS1='\[\e[38;5;147m\]\w\[\e[0m\] \$ '
            cd "$HOME" 2>/dev/null
            [ -r \#(bridgeEnv) ] && . \#(bridgeEnv)
            fb-setup
            fb-connect --quiet
            if ! command -v claude >/dev/null && ! command -v codex >/dev/null; then
                printf '\nThis is Alpine Linux, running on your iPhone.\n'
                printf 'Type \033[1minstall-claude\033[0m or \033[1minstall-codex\033[0m to add an agent.\n\n'
            fi

            """#),
        File(path: "/usr/local/bin/fb-setup", mode: 0o755, text: #"""
            #!/bin/sh
            # Installs the tools File-Bridge's Linux comes with. Runs once, the first time Linux starts.
            done=/var/lib/filebridge-setup
            [ -f "$done" ] && exit 0
            printf 'Setting up Linux. This happens once and needs the internet.\n'
            if apk add --no-cache \#(packages) >/tmp/fb-setup.log 2>&1; then
                mkdir -p /var/lib && touch "$done"
                printf 'Done.\n'
            else
                printf 'Setting up did not finish. It tries again next time. Details: /tmp/fb-setup.log\n'
            fi

            """#),
        File(path: "/usr/local/bin/fb-connect", mode: 0o755, text: #"""
            #!/bin/sh
            # Lets the agents reach the places you opened in File-Bridge, under its rules and approvals.
            # File-Bridge passes the address and code in when it starts Linux.
            [ -n "$FB_MCP_URL" ] && [ -n "$FB_MCP_CODE" ] || exit 0
            say() { [ "$1" = --quiet ] || echo "$2"; }
            if command -v claude >/dev/null && ! grep -qs "$FB_MCP_CODE" "$HOME/.claude.json"; then
                claude mcp remove --scope user filebridge >/dev/null 2>&1
                claude mcp add --transport http --scope user filebridge "$FB_MCP_URL" --header "Authorization: Bearer $FB_MCP_CODE" >/dev/null 2>&1 \
                    && say "$1" "Claude Code can now use your File-Bridge places."
            fi
            if command -v codex >/dev/null && ! grep -qs "$FB_MCP_CODE" "$HOME/.codex/config.toml"; then
                mkdir -p "$HOME/.codex"
                f="$HOME/.codex/config.toml"
                [ -f "$f" ] && sed -i '/^\[mcp_servers\.filebridge\]/,/^http_headers/d' "$f"
                printf '\n[mcp_servers.filebridge]\nurl = "%s"\nhttp_headers = { Authorization = "Bearer %s" }\n' "$FB_MCP_URL" "$FB_MCP_CODE" >> "$f"
                say "$1" "Codex can now use your File-Bridge places."
            fi
            true

            """#),
        File(path: "/usr/local/bin/fb-download", mode: 0o755, text: #"""
            #!/bin/sh
            # Downloads a package from npm as its maker published it, and checks it.
            # usage: fb-download <npm package path, like @openai/codex/linux-arm64> <folder to unpack into>
            set -e
            meta=$(curl -fsSL "https://registry.npmjs.org/$1") || { echo "Could not reach npm. Check the internet connection."; exit 1; }
            url=$(printf '%s' "$meta" | grep -o '"tarball":"[^"]*"' | head -1 | cut -d'"' -f4)
            sum=$(printf '%s' "$meta" | grep -o '"shasum":"[^"]*"' | head -1 | cut -d'"' -f4)
            [ -n "$url" ] && [ -n "$sum" ] || { echo "npm did not describe $1."; exit 1; }
            mkdir -p "$2"
            echo "Downloading $(basename "$url")"
            curl -fL --progress-bar -o "$2/package.tgz" "$url"
            echo "$sum  $2/package.tgz" | sha1sum -c - >/dev/null || { echo "The download was damaged. Try again."; exit 1; }
            tar xzf "$2/package.tgz" -C "$2"

            """#),
        File(path: "/usr/local/bin/install-claude", mode: 0o755, text: #"""
            #!/bin/sh
            # Installs Claude Code, unmodified, from Anthropic's package for ARM64 Linux.
            set -e
            d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
            fb-download @anthropic-ai/claude-code-linux-arm64-musl/latest "$d"
            install -m 755 "$d/package/claude" /usr/local/bin/claude
            fb-connect
            printf '\nClaude Code %s is installed.\nType \033[1mclaude\033[0m to start it. The first time, it asks you to sign in.\n' "$(claude --version | cut -d' ' -f1)"

            """#),
        File(path: "/usr/local/bin/install-codex", mode: 0o755, text: #"""
            #!/bin/sh
            # Installs Codex, unmodified, from OpenAI's package for ARM64 Linux.
            set -e
            d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
            fb-download @openai/codex/linux-arm64 "$d"
            install -m 755 "$d/package/vendor/aarch64-unknown-linux-musl/bin/codex" /usr/local/bin/codex
            fb-connect
            printf '\nCodex %s is installed.\nType \033[1mcodex login\033[0m to sign in, then \033[1mcodex\033[0m to start it.\n' "$(codex --version | cut -d' ' -f2)"

            """#),
    ]
}
