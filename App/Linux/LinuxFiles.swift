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
                printf 'Type \033[1minstall-claude\033[0m or \033[1minstall-codex\033[0m to add an agent.\n'
                printf 'Type \033[1mfb help\033[0m to copy files to and from your places.\n\n'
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
        File(path: "/usr/local/bin/fb", mode: 0o755, text: #"""
            #!/bin/sh
            # Copies files between this Linux and the places you opened in File-Bridge.
            [ -n "$FB_MCP_URL" ] || { [ -r \#(bridgeEnv) ] && . \#(bridgeEnv); }
            base="${FB_MCP_URL%/mcp}/files"
            tmp= ticket=
            say() { printf '%s\n' "$*" >&2; }
            die() { say "fb: $*"; exit 1; }
            clean() { [ -n "$tmp" ] && rm -rf "$tmp"; }
            stop() { [ -n "$ticket" ] && ask -X DELETE "$base/wait" --url-query "ticket=$ticket" >/dev/null; clean; exit 130; }

            usage() {
                cat <<'END'
            fb: copy files between this Linux and your File-Bridge places

              fb places                       list the open places
              fb ls PLACE[/FOLDER]            list a folder
              fb get [-f] PLACE/PATH [TO]     copy a file or folder here
              fb put [-p] [-m WHY] [-x PATTERN]... FROM PLACE/PATH
                                              copy a file or folder to a place

              -f  replace what is already here
              -p  make folders in PLACE/PATH that do not exist yet
              -m  a short reason, shown to the person who approves
              -x  leave out files matching PATTERN when sending a folder

            FROM and TO work like cp: an existing folder means "into it". The exception is sending a
            folder: what is inside FROM goes straight into PLACE/PATH, so a folder you got earlier and
            changed goes back where it came from. Only new and changed files are written, and nothing
            in the place is deleted. Folders go up to 100 MB. Single files of any size can be fetched,
            and sent up to 100 MB.

            A file with passwords or other private values, or one that cannot be checked for them,
            waits until the person approves it on the phone. fb waits too. Ctrl-C takes the question back.
            END
            }

            # curl with the code kept out of the process list. Prints the HTTP status.
            ask() { printf 'header = "Authorization: Bearer %s"\n' "$FB_MCP_CODE" | curl -sS -K - -o "$tmp/out" -D "$tmp/head" -w '%{http_code}' "$@"; }
            field() { sed -n "s/^$1: *//Ip" "$tmp/head" | tr -d '\r' | head -1; }
            split() {
                place=${1%%/*}; path=${1#*/}
                [ "$path" = "$1" ] && path=
                path=${path%/}
                [ -n "$place" ] || die "name a place first, like Notes/file.txt. See: fb places"
            }
            # The person has to say yes first. Leaves the ticket set when they do.
            approval() {
                ticket=$(tr -d ' \r\n' < "$tmp/out")
                say "Waiting for approval in File-Bridge's Review tab..."
                while :; do
                    code=$(ask -G "$base/wait" --data-urlencode "ticket=$ticket") || die "File-Bridge did not answer. Keep it open on screen."
                    case $code in
                        202) ;;
                        200) return 0 ;;
                        *) ticket=; cat "$tmp/out" >&2; return 1 ;;
                    esac
                done
            }

            list() {
                if [ -n "$1" ]; then split "$1"; else place= path=; fi
                code=$(ask -G "$base/list" --data-urlencode "place=$place" --data-urlencode "path=$path") || die "File-Bridge did not answer."
                [ "$code" = 200 ] && cat "$tmp/out" || { cat "$tmp/out" >&2; return 1; }
            }

            get() {
                force=
                while getopts f o; do case $o in f) force=1 ;; *) usage >&2; exit 2 ;; esac; done
                shift $((OPTIND - 1))
                [ $# -ge 1 ] && [ $# -le 2 ] || { usage >&2; exit 2; }
                split "$1"; to=${2:-.}
                name=${path##*/}; [ -n "$name" ] || name=$place
                [ -d "$to" ] && to="${to%/}/$name"
                [ -e "$to" ] && [ -z "$force" ] && die "$to already exists. Use -f to replace it."
                : > "$tmp/file"; have=0; allowed=
                while :; do
                    code=$(ask -G "$base" --data-urlencode "place=$place" --data-urlencode "path=$path" \
                        --data-urlencode "offset=$have" --data-urlencode "ticket=$allowed") || die "File-Bridge did not answer. Keep it open on screen."
                    case $code in
                        202) [ -z "$allowed" ] || die "The file changed meanwhile. Try again."
                             approval || exit 1; allowed=$ticket; ticket=; continue ;;
                        200) ;;
                        *) cat "$tmp/out" >&2; exit 1 ;;
                    esac
                    size=$(field X-FileBridge-Size); kind=$(field X-FileBridge-Kind); note=$(field X-FileBridge-Note)
                    cat "$tmp/out" >> "$tmp/file"
                    now=$(wc -c < "$tmp/file")
                    [ "$now" -ge "$size" ] && break
                    [ "$now" -gt "$have" ] || die "The file got shorter while it was copied. Try again."
                    have=$now
                done
                if [ "$kind" = folder ]; then
                    mkdir -p "$to" && tar -xf "$tmp/file" -C "$to" || die "could not write $to"
                else
                    mkdir -p "$(dirname "$to")" && cat "$tmp/file" > "$to" || die "could not write $to"
                fi
                [ -z "$note" ] || say "Note: $note"
                echo "Copied $1 to $to"
            }

            put() {
                make=0 why=
                : > "$tmp/skip"
                while getopts pm:x: o; do case $o in
                    p) make=1 ;; m) why=$OPTARG ;; x) printf '%s\n' "$OPTARG" >> "$tmp/skip" ;; *) usage >&2; exit 2 ;;
                esac; done
                shift $((OPTIND - 1))
                [ $# -eq 2 ] || { usage >&2; exit 2; }
                [ -e "$1" ] || die "$1 does not exist"
                split "$2"
                if [ -d "$1" ]; then
                    kind=folder send="$tmp/tar"
                    tar -cf "$send" -X "$tmp/skip" -C "$1" . || die "could not read $1"
                else kind=file send=$1; fi
                code=$(ask -H 'Expect:' -T "$send" "$base" --url-query "place=$place" --url-query "path=$path" --url-query "kind=$kind" \
                    --url-query "name=$(basename "$1")" --url-query "make_folders=$make" --url-query "reason=$why") || die "File-Bridge did not answer. Keep it open on screen."
                case $code in
                    202) approval || exit 1; ticket=; cat "$tmp/out" ;;
                    200) cat "$tmp/out" ;;
                    413) die "that is over the limit of 100 MB" ;;
                    *) cat "$tmp/out" >&2; exit 1 ;;
                esac
            }

            cmd=${1:-help}; [ $# -gt 0 ] && shift
            case $cmd in help|-h|--help) usage; exit 0 ;; esac
            [ -n "$FB_MCP_URL" ] && [ -n "$FB_MCP_CODE" ] || die "Linux started without a connection to File-Bridge. Restart it from the Terminal tab."
            tmp=$(mktemp -d) || die "no room for temporary files"
            trap clean EXIT
            trap stop INT TERM
            case $cmd in
                places) list ;;
                ls) list "$1" ;;
                get) get "$@" ;;
                put) put "$@" ;;
                *) usage >&2; exit 2 ;;
            esac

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
