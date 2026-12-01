#!/usr/bin/env bash
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export PI_STATUS_CACHE="$tmp/snapshot"
export PI_STATUS_FONT=ascii
source "$root/shell/dashboard.sh"
pg_read
[[ $pg_fresh == UNKNOWN && $pg_pan == UNKNOWN ]]
printf 'epoch=%s\npan=UP\nwifi=DOWN\nwan=UP\nts=UP\npower=HISTORY\nmemory=123/512\ndisk=28\n' "$(date +%s)" > "$PI_STATUS_CACHE"
pg_read; pg_mode=plain; pg_lines
[[ $pg_fresh == OK && $pg_pan == UP && $pg_wifi == DOWN && $pg_wan == UP && $pg_ts == UP && $pg_power == HISTORY ]]
[[ $pg_net == *'WIFI DOWN WAN UP TS UP'* && $pg_sys == *'Disk 28%' ]]
printf 'pan=$(touch %s/pwned)\nwifi=%%n\n' "$tmp" >> "$PI_STATUS_CACHE"
pg_read
[[ $pg_pan == UP && $pg_wifi == DOWN && ! -e "$tmp/pwned" ]]
printf 'epoch=%s\npan=UP\n' "$(( $(date +%s)-120 ))" > "$PI_STATUS_CACHE"
pg_read
[[ $pg_fresh == STALE && $pg_pan == UNKNOWN ]]
out=$(bash "$root/bin/pi-status" --demo)
[[ $out == *DEMO* && $out == *'PAN UP'* ]]
out=$(bash -c 'source "$1"; echo clean' _ "$root/shell/prompt.bash")
[[ $out == clean ]]
if command -v zsh >/dev/null; then
    out=$(zsh -c 'source "$1"; echo clean' _ "$root/shell/prompt.zsh")
    [[ $out == clean ]]
    zsh -c 'source "$1"; pg_demo; pg_mode=zsh; pg_lines; [[ $pg_net == *"PAN UP"* ]]' _ "$root/shell/dashboard.sh"
fi
echo 'PASS status cache, stale, injection, demo and noninteractive guards'
