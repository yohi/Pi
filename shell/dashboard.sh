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
pg_style() {
    local label=$1 value=$2 tone
    case "$value" in
        UP|OK|ACTIVE) tone=32;;
        DOWN|ALERT|INACTIVE) tone=31;;
        READY|AP|ON|CONNECTING|HISTORY|LIMITED|PORTAL|STALE) tone=33;;
        *) tone=36;;
    esac
    case "$pg_mode" in
        bash) pg_piece='\[\e['"$tone"'m\]'"$label $value"'\[\e[0m\]';;
        zsh) case "$tone" in 32) tone=green;; 31) tone=red;; 33) tone=yellow;; *) tone=cyan;; esac; pg_piece='%F{'"$tone"'}'"$label $value"'%f';;
        tty) printf -v pg_piece '\033[%sm%s %s\033[0m' "$tone" "$label" "$value";;
        *) pg_piece="$label $value";;
    esac
}
pg_lines() {
    local label value
    pg_net='' pg_sys=''
    for label in PAN WIFI WAN TS AP; do
        case "$label" in
            PAN) value=$pg_pan;; WIFI) value=$pg_wifi;; WAN) value=$pg_wan;;
            TS) value=$pg_ts;; AP) value=$pg_ap;;
        esac
        pg_style "$label" "$value"
        pg_net="$pg_net $pg_piece"
    done
    [ "$pg_signal" = UNKNOWN ] || pg_net="$pg_net ($pg_signal dBm)"
    pg_style Power "$pg_power"
    pg_sys="Temp $pg_temp C | RAM $pg_memory MiB | $pg_piece | Disk $pg_disk"
    [ "$pg_disk" = UNKNOWN ] || pg_sys="$pg_sys%"
    [ "$pg_fresh" = OK ] || pg_net="$pg_net [$pg_fresh]"
    if [ "${PI_STATUS_FONT:-}" = nerd ]; then
        pg_net=$'\uF1EB'"$pg_net"; pg_sys=$'\uF2DB'" $pg_sys"
    fi
}
pg_dashboard() {
    pg_lines
    printf '=== Raspberry Pi status [%s] ===\n' "$pg_fresh"
    printf '%s\n%s\n' "$pg_net" "$pg_sys"
    printf 'SYSTEM  Load %s | Swap %s MiB | Uptime %s\n' "$pg_load" "$pg_swap" "$pg_uptime"
    printf 'NETWORK  PAN Guardian %s\n' "$pg_guardian"
    printf 'Power HISTORY = past undervoltage/throttling; WAN = cached NM connectivity.\n'
}
