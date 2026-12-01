#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
[[ $EUID != 0 ]] || { echo 'Run user tests without sudo' >&2; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" ZDOTDIR="$tmp/zdot"
mkdir "$HOME" "$ZDOTDIR"
cli() { bash "$root/bin/pi-shell" "$@"; }
for shell in bash zsh; do
    if [[ $shell == bash ]]; then rc="$HOME/.bashrc"; else rc="$ZDOTDIR/.zshrc"; fi
    printf '# Existing user config\nexport TEST=1\n' > "$rc"
    chmod 640 "$rc"
    cp "$rc" "$tmp/original"
    cli enable "$shell"
    cli enable "$shell"
    [[ $(grep -c ' # pi-shell managed$' "$rc") == 1 ]]
    [[ $(stat -c %a "$rc") == 640 ]]
    cli status "$shell" | grep -Fxq state=enabled
    cli disable "$shell"
    cli disable "$shell"
    cmp "$rc" "$tmp/original"
    cli status "$shell" | grep -Fxq state=disabled
    printf '. /usr/local/share/pi-status/prompt.%s\n' "$shell" >> "$rc"
    cp "$rc" "$tmp/manual"
    if cli enable "$shell"; then exit 1; fi
    if cli disable "$shell"; then exit 1; fi
    cmp "$rc" "$tmp/manual"
    rm "$rc"
    ln -s "$tmp/original" "$rc"
    if cli enable "$shell"; then exit 1; fi
    rm "$rc"
    cli enable "$shell"
    cli disable "$shell"
    [[ ! -s $rc ]]
done
cli version | grep -Eq '^(ref=|version=|repository=)'
echo 'PASS user rc enable/disable/idempotence, manual entries, symlink rejection and version'
