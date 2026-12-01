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
    [[ "$output" == *"$2"* ]] || { printf '%s\n' "$output" >&2; exit 1; }
    pi-scenario --refresh >/dev/null
    output=$(pi-status)
    [[ "$output" == *"$2"* ]]
}
check normal 'PAN UP WIFI UP WAN UP TS UP AP OFF'
check wifi-down 'PAN UP WIFI DOWN WAN DOWN TS DOWN AP OFF'
check recovery-ap 'PAN UP WIFI AP WAN DOWN TS DOWN AP ON'
check undervoltage 'Power ALERT'
check stale '[STALE]'
check unknown '[UNKNOWN]'
if pi-scenario ../normal >/dev/null 2>&1; then exit 1; fi
pi-scenario normal >/dev/null
export SSH_CONNECTION='192.0.2.10 54321 192.0.2.20 22'
# Actual interactive shell startup and prompt rendering in a pseudo-terminal.
for shell in bash zsh; do
    if [[ "$shell" == bash ]]; then
        cmd='bash --noprofile --rcfile /opt/pi/docker/bashrc -i'
    else
        cmd='zsh -i'
    fi
    out=$(printf 'pi-font status\npi-font nerd\npi-status\npi-font ascii\npi-font auto\nfalse\nexit 0\n' | timeout 15s script -qec "$cmd" /dev/null)
    [[ "$out" == *'Raspberry Pi status'* && "$out" == *'PAN'* && "$out" == *'WIFI'* && "$out" == *'EXIT 1'* && "$out" == *'Effective: nerd'* && "$out" == *'Effective: ascii'* && "$out" == * || { printf '%s\n' "$out" >&2; exit 1; }
    printf 'PASS %s interactive prompt and login dashboard\n' "$shell"
done
echo 'PASS Docker synthetic scenarios and shell startup'
\uF1EB'* ]] || { printf '%s\n' "$out" >&2; exit 1; }
    printf 'PASS %s interactive prompt and login dashboard\n' "$shell"
done
echo 'PASS Docker synthetic scenarios and shell startup'
