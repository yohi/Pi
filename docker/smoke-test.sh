#!/usr/bin/env bash
set -euo pipefail
[[ $(id -u) != 0 ]]
# Deterministic baseline regardless of caller environment.
export PI_STATUS_FONT=auto PI_STATUS_NERD_FONT=0
bash /opt/pi/tests/test_status.sh
check() {
    pi-scenario "$1" >/dev/null
    local output
    output=$(pi-status)
    local expected
    for expected in "$2" "${@:3}"; do
        [[ "$output" == *"$expected"* ]] || { printf '%s\n' "$output" >&2; exit 1; }
    done
    pi-scenario --refresh >/dev/null
    output=$(pi-status)
    for expected in "$2" "${@:3}"; do [[ "$output" == *"$expected"* ]]; done
}
check normal 'PAN UP' 'WiFi UP -54dBm' 'WAN UP' 'TS UP' 'AP OFF'
check wifi-down 'PAN UP' 'WiFi DOWN' 'WAN DOWN' 'TS DOWN' 'AP OFF'
check recovery-ap 'PAN UP' 'WiFi AP' 'WAN DOWN' 'TS DOWN' 'AP ON'
check undervoltage 'Power ALERT'
check stale '[STALE]'
check unknown '[UNKNOWN]'
if pi-scenario ../normal >/dev/null 2>&1; then exit 1; fi
pi-scenario normal >/dev/null
export USER=wrong-user LOGNAME=wrong-user
export SSH_CONNECTION='192.0.2.10 54321 192.0.2.20 22'
# Actual interactive shell startup and prompt rendering in a pseudo-terminal.
for shell in bash zsh; do
    if [[ "$shell" == bash ]]; then
        cmd='bash --noprofile --rcfile /opt/pi/docker/bashrc -i'
    else
        cmd='zsh -i'
    fi
    out=$(printf 'pi-font status\npi-font nerd\npi-status\npi-font ascii\npi-font auto\nfalse\nexit 0\n' | timeout 15s script -qec "$cmd" /dev/null)
    [[ "$out" == *'Raspberry Pi status'* && "$out" == *'PAN'* && "$out" == *'WIFI'* && "$out" == *'EXIT 1'* && "$out" == *'Effective: nerd'* && "$out" == *'Effective: ascii'* && "$out" == *$'\uF1EB'* && "$out" == *$'\uF293'* && "$out" == *$'\uF315'* && "$out" == *$'\uF2C9'* && "$out" == *$'\u276F'* && "$out" == *'Up 2d14h32m'* ]] || { printf '%s\n' "$out" >&2; exit 1; }
    # Strip CSI escapes from the PTY transcript, then reject observed artifacts.
    visible=$(printf '%s' "$out" | sed -E  and login dashboard\n' "$shell"
done
echo 'PASS Docker synthetic scenarios and shell startup'
s/\033\\[[0-?]*[ -/]*[@-~]//g')
    [[ "$visible" != *'UP%'* && "$visible" != *'28%%'* && "$visible" != * && "$visible" != *wrong-user* ]] || { printf '%s\n' "$visible" >&2; exit 1; }
    [[ "$visible" == *'Disk 28%'* && "$visible" == *' pi'* ]]
    printf 'PASS %s interactive prompt and login dashboard\n' "$shell"
done
echo 'PASS Docker synthetic scenarios and shell startup'
\u276F%'* && "$visible" != *wrong-user* ]] || { printf '%s\n' "$visible" >&2; exit 1; }
    [[ "$visible" == *'Disk 28%'* && "$visible" == *' pi'* ]]
    printf 'PASS %s interactive prompt and login dashboard\n' "$shell"
done
echo 'PASS Docker synthetic scenarios and shell startup'
