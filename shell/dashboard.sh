# Shared Bash/Zsh renderer. Cache is data, never shell source.
pg_reset() {
    pg_epoch=0
    pg_pan=UNKNOWN pg_wifi=UNKNOWN pg_signal=UNKNOWN pg_wan=UNKNOWN
    pg_ts=UNKNOWN pg_ap=UNKNOWN pg_temp=UNKNOWN pg_power=UNKNOWN
    pg_memory=UNKNOWN pg_swap=UNKNOWN pg_disk=UNKNOWN pg_load=UNKNOWN
    pg_uptime=UNKNOWN pg_guardian=UNKNOWN pg_fresh=UNKNOWN
}
pg_now() {
    if [ -n "${BASH_VERSION:-}" ]; then printf -v pg_clock '%(%s)T' -1
    elif [ -n "${ZSH_VERSION:-}" ]; then
        zmodload zsh/datetime 2>/dev/null || return 1
        pg_clock=$EPOCHSECONDS
    else return 1; fi
}
pg_read() {
    local key val cache
    cache=${PI_STATUS_CACHE:-}
    [ -n "$cache" ] || cache=/run/pi-status/snapshot
    pg_reset
    [ -f "$cache" ] && [ -r "$cache" ] || return 0
    while IFS='=' read -r key val; do
        # No terminal control, shell expansions, percent escapes or executable data.
        case "$val" in ''|*[!a-zA-Z0-9./_-]*) continue;; esac
        case "$key" in
            epoch) pg_epoch=$val;;
            pan) pg_pan=$val;; wifi) pg_wifi=$val;; signal) pg_signal=$val;;
            wan) pg_wan=$val;; ts) pg_ts=$val;; ap) pg_ap=$val;;
            temp) pg_temp=$val;; power) pg_power=$val;; memory) pg_memory=$val;;
            swap) pg_swap=$val;; disk) pg_disk=$val;; load) pg_load=$val;;
            uptime) pg_uptime=$val;; guardian) pg_guardian=$val;;
        esac
    done < "$cache"
    case "$pg_epoch" in *[!0-9]*|0*) pg_reset; return 0;; esac
    [ ${#pg_epoch} -eq 10 ] || { pg_reset; return 0; }
    pg_now || { pg_reset; return 0; }
    if [ "$pg_clock" -lt "$pg_epoch" ] || [ "$((pg_clock-pg_epoch))" -gt 90 ]; then
        pg_reset; pg_fresh=STALE
    else pg_fresh=OK; fi
}
pg_demo() {
    pg_reset
    pg_pan=UP pg_wifi=UP pg_signal=-54 pg_wan=UP pg_ts=UP pg_ap=OFF
    pg_temp=43.2 pg_power=OK pg_memory=218/512 pg_swap=0/512 pg_disk=28
    pg_load=0.12/0.08/0.05 pg_uptime=2d14h32m pg_guardian=ACTIVE pg_fresh=DEMO
}
# Font capability is client-side. Never guess from TERM_PROGRAM or SSH alone.
# A client may explicitly advertise support via PI_STATUS_NERD_FONT=1 (or 0).
# Resolve using builtins only; no terminal queries, font scans or subprocesses.
pg_font_resolve() {
    local locale_name
    pg_font_mode=${PI_STATUS_FONT:-auto}
    pg_font_effective=ascii
    case "$pg_font_mode" in
        nerd) pg_font_effective=nerd; pg_font_reason='explicit Nerd Font override';;
        ascii) pg_font_reason='explicit ASCII override';;
        auto)
            locale_name=${LC_ALL:-${LC_CTYPE:-${LANG:-}}}
            case "${TERM:-}" in
                linux|dumb|cons25|vt100|vt102) pg_font_reason='basic terminal'; return 0;;
                '') pg_font_reason='terminal type unknown'; return 0;;
            esac
            case "$locale_name" in
                *[Uu][Tt][Ff]-8*|*[Uu][Tt][Ff]8*) ;;
                *) pg_font_reason='UTF-8 locale not advertised'; return 0;;
            esac
            case "${PI_STATUS_NERD_FONT:-}" in
                1) pg_font_effective=nerd; pg_font_reason='client advertises Nerd Font support';;
                0) pg_font_reason='client advertises no Nerd Font support';;
                *) pg_font_reason='no explicit client capability; safe ASCII fallback';;
            esac ;;
        *) pg_font_reason='invalid mode; safe ASCII fallback';;
    esac
    return 0
}
# A function rather than an executable, so changes persist in the current shell.
pi-font() {
    if [ "$#" -ne 1 ]; then
        printf '%s\n' 'Usage: pi-font auto|nerd|ascii|status' >&2
        return 2
    fi
    case "$1" in
        auto|nerd|ascii) export PI_STATUS_FONT="$1";;
        status) ;;
        *) printf '%s\n' 'Usage: pi-font auto|nerd|ascii|status' >&2; return 2;;
    esac
    pg_font_resolve
    # Do not echo arbitrary environment data (including terminal control chars).
    case "$pg_font_mode" in auto|nerd|ascii) ;; *) pg_font_mode=INVALID;; esac
    printf 'Mode: %s\nEffective: %s\nReason: %s\n' "$pg_font_mode" "$pg_font_effective" "$pg_font_reason"
}
# Common segmented prompt renderer; only shell builtins.
pg_color() {
    local tone=$1 value=$2 index basic sgr
    case "$tone" in
        good) index=118; basic=2;; bad) index=203; basic=1;;
        warn) index=221; basic=3;; muted) index=245; basic=7;;
        host) index=205; basic=5;; memory|path) index=141; basic=5;;
        info) index=81; basic=6;; *) index=252; basic=7;;
    esac
    if [ "$pg_mode" = zsh ]; then value=${value//%/%%}; fi
    pg_piece=$value
    [ -z "${NO_COLOR:-}" ] && [ "${TERM:-}" != dumb ] || return 0
    case "${TERM:-}" in
        *256color*|*direct*) sgr="38;5;$index";;
        *) sgr=$((30+basic));;
    esac
    case "$pg_mode" in
        bash) pg_piece='\[\e['"$sgr"'m\]'"$value"'\[\e[0m\]';;
        zsh) pg_piece='%{'$'\e['"$sgr"'m%}'"$value"'%{'$'\e[0m''%}';;
        tty) printf -v pg_piece '\033[%sm%s\033[0m' "$sgr" "$value";;
    esac
}
pg_state_tone() {
    case "$1" in
        UP|OK|ACTIVE) pg_tone=good;;
        DOWN|ALERT|INACTIVE) pg_tone=bad;;
        READY|AP|ON|CONNECTING|HISTORY|LIMITED|PORTAL|STALE) pg_tone=warn;;
        OFF|UNKNOWN) pg_tone=muted;;
        *) pg_tone=info;;
    esac
}
pg_width() {
    pg_cols=${COLUMNS:-80}
    case "$pg_cols" in ''|*[!0-9]*|0*) pg_cols=80;; esac
    if [ ${#pg_cols} -gt 4 ]; then pg_cols=80; fi
    [ "$pg_cols" -le 100 ] || pg_cols=100
    if [ "$pg_cols" -gt 3 ]; then pg_cols=$((pg_cols-3)); fi
}
pg_begin() { pg_row=''; pg_used=0; }
pg_add() {
    local tone=$1 glyph=$2 value=$3 length gap=0
    length=${#value}
    # Conservative width estimate for private-use Nerd glyphs.
    if [ "$pg_font_effective" = nerd ] && [ -n "$glyph" ]; then
        value="$glyph $value"; length=$((length+3))
    fi
    if [ "$pg_used" -gt 0 ]; then
        gap=2
        if [ $((pg_used+gap+length)) -gt "$pg_cols" ]; then
            pg_row="$pg_row"$'\n'; pg_used=0; gap=0
        fi
    fi
    if [ "$gap" -ne 0 ]; then pg_row="$pg_row  "; fi
    pg_color "$tone" "$value"
    pg_row="$pg_row$pg_piece"
    pg_used=$((pg_used+gap+length))
}
# Keep dynamic identity literal in both prompt languages.
pg_safe_identity() {
    pg_safe=$1
    pg_safe=${pg_safe//[^a-zA-Z0-9_.~@\/-]/?}
    if [ ${#pg_safe} -gt "$2" ]; then
        if [ "$2" -gt 3 ]; then pg_safe="...${pg_safe: -$(( $2-3 ))}"
        else pg_safe=${pg_safe:0:$2}; fi
    fi
}
pg_identity_init() {
    pg_identity=$(id -un 2>/dev/null) || pg_identity="uid:${EUID:-unknown}"
}
pg_prompt_lines() {
    local previous=$1 who host directory clock sign budget
    pg_font_resolve
    pg_width
    budget=$((pg_cols-8)); [ "$budget" -ge 4 ] || budget=4
    [ "$budget" -le 32 ] || budget=32
    who=${pg_identity:-uid-${EUID:-unknown}}
    host=${HOSTNAME:-${HOST:-pi}}; host=${host%%.*}
    pg_safe_identity "$host" "$budget"; host=$pg_safe
    pg_safe_identity "$who" "$budget"; who=$pg_safe
    directory=$PWD
    if [ -n "${HOME:-}" ]; then
        case "$directory" in "$HOME") directory='~';; "$HOME"/*) directory="~${directory#"$HOME"}";; esac
    fi
    pg_safe_identity "$directory" "$budget"; directory=$pg_safe
    pg_status_lines "$host"
    pg_begin
    pg_add info $'\uF007' "$who"
    pg_add path $'\uF07C' "$directory"
    clock=--:--:--
    if [ -n "${BASH_VERSION:-}" ]; then
        printf -v clock '%(%H:%M:%S)T' -1
    elif [ -n "${ZSH_VERSION:-}" ]; then
        if zmodload zsh/datetime 2>/dev/null; then strftime -s clock '%H:%M:%S' "$EPOCHSECONDS"; fi
    fi
    local clock_width=8 pad spaces glyph=''
    if [ "$pg_font_effective" = nerd ]; then glyph=$'\uF017'; clock_width=11; fi
    pad=$((pg_cols-pg_used-clock_width))
    if [ "$pad" -ge 2 ]; then
        printf -v spaces '%*s' "$pad" ''
        if [ -n "$glyph" ]; then clock="$glyph $clock"; fi
        pg_color muted "$clock"; pg_row="$pg_row$spaces$pg_piece"
    else
        pg_add muted "$glyph" "$clock"
    fi
    pg_context=$pg_row
    sign='$'
    if [ "$pg_font_effective" = nerd ]; then sign=$'\u276F'; fi
    if [ "${EUID:-1}" -eq 0 ]; then sign='#'; fi
    # Bash promptvars could expand a literal dollar marker; escape it.
    if [ "$sign" = '$' ] && [ "$pg_mode" = bash ]; then sign='\$'; fi
    if [ "$previous" -ne 0 ]; then
        pg_color bad "EXIT $previous $sign"
    else
        pg_color good "$sign"
    fi
    pg_input="$pg_piece "
    pg_prompt="$pg_net"$'\n'"$pg_sys"$'\n'"$pg_context"$'\n'"$pg_input"
}

# The login dashboard and prompt use the same palette, icons and segment layout.
pg_status_lines() {
    local host=$1 wifi temp ram disk
    pg_font_resolve
    pg_width
    pg_begin
    if [ -n "$host" ]; then
        if [ "$pg_font_effective" = ascii ]; then host="[Pi] $host"; fi
        pg_add host 
    pg_state_tone "$pg_pan"; pg_add "$pg_tone" $'\uF293' "PAN $pg_pan"
    wifi="WiFi $pg_wifi"
    if [ "$pg_wifi" = UP ] && [ "$pg_signal" != UNKNOWN ]; then wifi="WiFi UP $pg_signal""dBm"; fi
    pg_state_tone "$pg_wifi"; pg_add "$pg_tone" $'\uF1EB' "$wifi"
    pg_state_tone "$pg_wan"; pg_add "$pg_tone" $'\uF0AC' "WAN $pg_wan"
    pg_state_tone "$pg_ts"; pg_add "$pg_tone" $'\uF023' "TS $pg_ts"
    pg_state_tone "$pg_ap"; pg_add "$pg_tone" $'\uF09E' "AP $pg_ap"
    if [ "$pg_fresh" != OK ]; then pg_state_tone "$pg_fresh"; pg_add "$pg_tone" '' "[$pg_fresh]"; fi
    pg_net=$pg_row
    pg_begin
    temp="Temp $pg_temp"; if [ "$pg_temp" != UNKNOWN ]; then
        if [ "$pg_font_effective" = nerd ]; then temp="$temp"$'\u00B0''C'; else temp="$temp C"; fi
    fi
    ram="RAM $pg_memory"; [ "$pg_memory" = UNKNOWN ] || ram="$ram""MiB"
    disk="Disk $pg_disk"; [ "$pg_disk" = UNKNOWN ] || disk="$disk%"
    pg_tone=warn
    case "$pg_temp" in
        UNKNOWN) pg_tone=muted;;
        [0-9][0-9][0-9].*|[89][0-9].*) pg_tone=bad;;
    esac
    pg_add "$pg_tone" $'\uF2C9' "$temp"
    pg_add memory $'\uF2DB' "$ram"
    pg_state_tone "$pg_power"; pg_add "$pg_tone" $'\uF0E7' "Power $pg_power"
    pg_add info $'\uF0A0' "$disk"
    pg_add muted $'\uF017' "Up $pg_uptime"
    pg_sys=$pg_row\uF315' "$host"
    fi
    pg_state_tone "$pg_pan"; pg_add "$pg_tone" $'\uF293' "PAN $pg_pan"
    wifi="WiFi $pg_wifi"
    if [ "$pg_wifi" = UP ] && [ "$pg_signal" != UNKNOWN ]; then wifi="WiFi $pg_signal""dBm"; fi
    pg_state_tone "$pg_wifi"; pg_add "$pg_tone" $'\uF1EB' "$wifi"
    pg_state_tone "$pg_wan"; pg_add "$pg_tone" $'\uF0AC' "WAN $pg_wan"
    pg_state_tone "$pg_ts"; pg_add "$pg_tone" $'\uF023' "TS $pg_ts"
    pg_state_tone "$pg_ap"; pg_add "$pg_tone" $'\uF09E' "AP $pg_ap"
    if [ "$pg_fresh" != OK ]; then pg_state_tone "$pg_fresh"; pg_add "$pg_tone" '' "[$pg_fresh]"; fi
    pg_net=$pg_row
    pg_begin
    temp="Temp $pg_temp"; if [ "$pg_temp" != UNKNOWN ]; then
        if [ "$pg_font_effective" = nerd ]; then temp="$temp"$'\u00B0''C'; else temp="$temp C"; fi
    fi
    ram="RAM $pg_memory"; [ "$pg_memory" = UNKNOWN ] || ram="$ram""MiB"
    disk="Disk $pg_disk"; [ "$pg_disk" = UNKNOWN ] || disk="$disk%"
    pg_tone=warn
    case "$pg_temp" in
        UNKNOWN) pg_tone=muted;;
        [0-9][0-9][0-9].*|[89][0-9].*) pg_tone=bad;;
    esac
    pg_add "$pg_tone" $'\uF2C9' "$temp"
    pg_add memory $'\uF2DB' "$ram"
    pg_state_tone "$pg_power"; pg_add "$pg_tone" $'\uF0E7' "Power $pg_power"
    pg_add info $'\uF0A0' "$disk"
    pg_add muted $'\uF017' "Up $pg_uptime"
    pg_sys=$pg_row
}

pg_lines() { pg_status_lines ''; }
pg_dashboard() {
    local host=${HOSTNAME:-${HOST:-pi}}
    pg_safe_identity "$host" 32; host=$pg_safe
    pg_font_resolve
    pg_width
    pg_begin
    pg_add host $'\uF315' "Raspberry Pi status [$pg_fresh]"
    pg_add muted '' "$host"
    printf '%s\n' "$pg_row"
    pg_status_lines ''
    pg_color info 'SYSTEM'; printf '%s\n%s\n' "$pg_piece" "$pg_sys"
    pg_begin
    pg_add muted '' "Load $pg_load"
    pg_add memory '' "Swap $pg_swap MiB"
    printf '%s\n' "$pg_row"
    pg_color info 'NETWORK'; printf '%s\n%s\n' "$pg_piece" "$pg_net"
    pg_begin
    pg_state_tone "$pg_guardian"
    pg_add "$pg_tone" '' "PAN Guardian $pg_guardian"
    printf '%s\n' "$pg_row"
    if [ "$pg_power" = HISTORY ]; then printf '%s\n' 'Power HISTORY: past undervoltage/throttling'; fi
}
