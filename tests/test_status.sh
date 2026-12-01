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
# Font resolution: default is conservative; explicit overrides win.
(
    export LC_ALL=C.UTF-8 TERM=xterm-256color
    unset PI_STATUS_FONT PI_STATUS_NERD_FONT
    pg_font_resolve
    [[ $pg_font_mode == auto && $pg_font_effective == ascii ]]
    export TERM_PROGRAM=WezTerm
    pg_font_resolve; [[ $pg_font_effective == ascii ]]
    export PI_STATUS_NERD_FONT=1
    pg_font_resolve; [[ $pg_font_effective == nerd ]]
    pg_demo; pg_mode=plain; pg_lines
    [[ $pg_net == $'\uF1EB'* && $pg_sys == $'\uF2DB'* ]]
    pi-font ascii >/dev/null; pg_lines
    [[ $pg_net != *$'\uF1EB'* && $pg_sys != *$'\uF2DB'* ]]
    [[ $(bash "$root/bin/pi-status" --demo) != *$'\uF1EB'* ]]
    pi-font nerd >/dev/null
    [[ $(bash "$root/bin/pi-status" --demo) == *$'\uF1EB'* ]]
    [[ $(pi-font status) == *'Effective: nerd'* ]]
    if pi-font invalid >/dev/null 2>&1; then exit 1; fi
    [[ $PI_STATUS_FONT == nerd ]]
    pi-font auto >/dev/null; [[ $PI_STATUS_FONT == auto ]]
    export TERM=linux; pg_font_resolve; [[ $pg_font_effective == ascii ]]
    export TERM=xterm-256color LC_ALL=C; pg_font_resolve; [[ $pg_font_effective == ascii ]]
    export LC_ALL=C.UTF-8 PI_STATUS_NERD_FONT=0; pg_font_resolve; [[ $pg_font_effective == ascii ]]
    export PI_STATUS_NERD_FONT=unknown; pg_font_resolve; [[ $pg_font_effective == ascii ]]
    export PI_STATUS_FONT=invalid; pg_font_resolve; [[ $pg_font_effective == ascii ]]
)
if command -v zsh >/dev/null; then
    LC_ALL=C.UTF-8 TERM=xterm-256color PI_STATUS_FONT=auto PI_STATUS_NERD_FONT=1 zsh -c '
        set -e
        source "$1"
        pg_demo; pg_mode=zsh; pg_lines
        [[ $pg_font_effective == nerd && $pg_net == $'"'"'\uF1EB'"'"'* ]]
        pi-font ascii >/dev/null; pg_lines
        [[ $pg_font_effective == ascii && $pg_net != *$'"'"'\uF1EB'"'"'* ]]
        pi-font auto >/dev/null; pg_lines; [[ $pg_font_effective == nerd ]]
    ' _ "$root/shell/dashboard.sh"
fi
echo 'PASS font default, hint, fallback, overrides, glyphs and shell switching'
