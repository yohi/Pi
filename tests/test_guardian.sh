#!/usr/bin/env bash
set -euo pipefail
source_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/config" "$tmp/state" "$tmp/mock-bin"
printf 'pi\n' > "$tmp/config/role"
printf 'pi-bt-pan\n' > "$tmp/config/pan-profile"
cat > "$tmp/mock-bin/systemctl" <<'SH'
#!/usr/bin/env bash
if [[ "$1" == is-enabled && "${3:-}" == pi-recovery-wifi.timer ]]; then exit "${MOCK_LEGACY_ENABLED:-1}"; fi
if [[ "$1" == is-active && "${3:-}" == pi-recovery-wifi.timer ]]; then exit "${MOCK_LEGACY_ACTIVE:-1}"; fi
exit 0
SH
cat > "$tmp/mock-bin/nmcli" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$MOCK_LOG"
case "$*" in
  '-g UUID connection show') printf '%s\n' '11111111-1111-1111-1111-111111111111' '22222222-2222-2222-2222-222222222222' '33333333-3333-3333-3333-333333333333' '44444444-4444-4444-4444-444444444444' ;;
  '-g connection.type connection show 11111111-1111-1111-1111-111111111111') echo bridge ;;
  '-g connection.type connection show 22222222-2222-2222-2222-222222222222') echo bluetooth ;;
  '-g connection.type connection show 33333333-3333-3333-3333-333333333333') echo 802-11-wireless ;;
  '-g connection.id connection show 33333333-3333-3333-3333-333333333333') echo 'My:Wi-Fi' ;;
  '-g 802-11-wireless.mode connection show 33333333-3333-3333-3333-333333333333') echo infrastructure ;;
  '-g connection.type connection show 44444444-4444-4444-4444-444444444444') echo 802-11-wireless ;;
  '-g connection.id connection show 44444444-4444-4444-4444-444444444444') echo Pi-Zero2W-Recovery ;;
  '-g 802-11-wireless.mode connection show 44444444-4444-4444-4444-444444444444') echo ap ;;
  '-t --escape yes -f SSID,BSSID,CHAN,FREQ,SIGNAL,SECURITY device wifi list ifname wlan0 --rescan yes')
    printf '%s\n' 'My\:Wi-Fi:11\:22\:33\:44\:55\:66:6:2437 MHz:90:WPA2' 'My\:Wi-Fi:AA\:BB\:CC\:DD\:EE\:FF:11:2462 MHz:55:WPA2 WPA3' ':99\:99\:99\:99\:99\:99:1:2412 MHz:15:--'
    ;;
  *' device wifi connect '*) exit 0 ;;
  '-g connection.id connection show pi-bt-pan') echo pi-bt-pan ;;
  '-g connection.id connection show pi-zero2w-pan') echo pi-zero2w-pan ;;
  '-g NAME connection show') echo YusukeOhi_iPhone17 ;;
  '-g connection.type connection show YusukeOhi_iPhone17') echo 802-11-wireless ;;
  '-g connection.id connection show Pi-Zero2W-Recovery') [[ "${MOCK_AP_EXISTS:-1}" == 1 ]] && echo Pi-Zero2W-Recovery ;;
  '-g connection.type connection show pi-bt-pan') echo bridge ;;
  '-g connection.interface-name connection show pi-bt-pan') echo btnap0 ;;
  '-g bluetooth.type connection show pi-bt-pan') echo nap ;;
  '-g connection.type connection show pi-zero2w-pan') echo bluetooth ;; 
  '-g bluetooth.type connection show pi-zero2w-pan') echo panu ;;
  '-g connection.uuid connection show pi-bt-pan') echo '11111111-1111-1111-1111-111111111111' ;;
  '-g connection.uuid connection show pi-zero2w-pan') echo '22222222-2222-2222-2222-222222222222' ;;
  '-g connection.type connection show Pi-Zero2W-Recovery') echo 802-11-wireless ;;
  '-g 802-11-wireless.mode connection show Pi-Zero2W-Recovery') echo ap ;;
  '-g connection.interface-name connection show Pi-Zero2W-Recovery') echo wlan0 ;;
  '-t -f UUID connection show --active') [[ "${MOCK_PAN_ACTIVE:-0}" == 1 ]] && echo '11111111-1111-1111-1111-111111111111' ;;
  '-g GENERAL.CONNECTION device show wlan0') echo "${MOCK_WIFI_PROFILE:---}" ;;
  '-g GENERAL.STATE device show wlan0') echo "${MOCK_WIFI_STATE:-30 (disconnected)}" ;;
  *' connection up '*) exit 0 ;;
  *) echo "unexpected mock nmcli args: $*" >&2; exit 1 ;;
esac
SH
chmod +x "$tmp/mock-bin/"*
export PATH="$tmp/mock-bin:$PATH" PG_CONFIG_DIR="$tmp/config" PG_STATE_DIR="$tmp/state" MOCK_LOG="$tmp/log"
export MOCK_LEGACY_ENABLED=1 MOCK_LEGACY_ACTIVE=1 MOCK_AP_EXISTS=1
bin="$source_dir/bin/pi-panctl"

# 1: Active PAN must not be reactivated.
: > "$MOCK_LOG"
export MOCK_PAN_ACTIVE=1
"$bin" pan ensure
! grep -q ' connection up ' "$MOCK_LOG"
echo 'PASS active PAN no-op'

# 2: Disconnected PAN should get exactly one attempt.
: > "$MOCK_LOG"
export MOCK_PAN_ACTIVE=0
"$bin" pan ensure
[[ "$(grep -c ' connection up ' "$MOCK_LOG")" == 1 ]]
echo 'PASS disconnected PAN one attempt'

# 3: Wi-Fi connected -> no AP activation or grace marker.
: > "$MOCK_LOG"
export MOCK_WIFI_STATE='100 (connected)' MOCK_WIFI_PROFILE=YusukeOhi_iPhone17
"$bin" recovery check
! grep -q ' connection up ' "$MOCK_LOG"
[[ ! -f "$tmp/state/wlan-disconnected-since" ]]
echo 'PASS STA connected => no AP'

# 4: First disconnected tick records timestamp only.
: > "$MOCK_LOG"
export MOCK_WIFI_STATE='30 (disconnected)' MOCK_WIFI_PROFILE='--'
"$bin" recovery check
[[ -f "$tmp/state/wlan-disconnected-since" ]]
! grep -q ' connection up ' "$MOCK_LOG"
echo 'PASS grace period on first tick'

# 5: Second tick after 91s activates AP.
: > "$MOCK_LOG"
printf '%s\n' "$(( $(date +%s) - 91 ))" > "$tmp/state/wlan-disconnected-since"
"$bin" recovery check
[[ "$(grep -c 'connection up Pi-Zero2W-Recovery ifname wlan0' "$MOCK_LOG")" == 1 ]]
echo 'PASS delayed AP activation'

# 6: Legacy timer prevents AP activation.
: > "$MOCK_LOG"
export MOCK_LEGACY_ENABLED=0
printf '%s\n' "$(( $(date +%s) - 100 ))" > "$tmp/state/wlan-disconnected-since"
"$bin" recovery check
! grep -q ' connection up ' "$MOCK_LOG"
echo 'PASS legacy conflict fail-closed'

# 7: Pi host mismatch must not activate PANU.
: > "$MOCK_LOG"
printf 'host\n' > "$tmp/config/role"
if "$bin" pan ensure >/dev/null 2>&1; then
  echo 'FAIL role mismatch should reject incorrect existing profile' >&2; exit 1
fi
! grep -q ' connection up ' "$MOCK_LOG"
echo 'PASS role/type mismatch rejection'

# 8: Host PANU is recognized, no Bluetooth reset, one activation attempt.
: > "$MOCK_LOG"
printf 'pi-zero2w-pan\n' > "$tmp/config/pan-profile"
"$bin" pan ensure
[[ "$(grep -c 'connection up pi-zero2w-pan' "$MOCK_LOG")" == 1 ]]
! grep -qE 'restart|rfkill|down' "$MOCK_LOG"
echo 'PASS host PANU activation'

# fzf TUI formatting and role-specific menu, without touching real services.
cat > "$tmp/mock-bin/fzf" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$MOCK_FZF_ARGS"
cat > "$MOCK_FZF_MENU"
printf '%s\n' "${MOCK_FZF_CHOICE:-[Exit]}"
SH
chmod +x "$tmp/mock-bin/fzf"
export MOCK_FZF_ARGS="$tmp/fzf-args" MOCK_FZF_MENU="$tmp/fzf-menu"
if command -v script >/dev/null 2>&1; then
  printf 'pi\n' > "$tmp/config/role"
  script -q -e -c "'$bin' tui" /dev/null > "$tmp/tui.out" 2>&1
  grep -Fxq '[PAN Autostart]' "$MOCK_FZF_MENU"
  grep -Fxq '[Recovery AP Start]' "$MOCK_FZF_MENU"
  grep -Fxq '[Exit]' "$MOCK_FZF_MENU"
  grep -Fxq -- '--height=40%' "$MOCK_FZF_ARGS"
  grep -Fxq -- '--reverse' "$MOCK_FZF_ARGS"
  grep -Fxq -- '--border' "$MOCK_FZF_ARGS"
  grep -Fxq -- '--prompt=Select Pi action: ' "$MOCK_FZF_ARGS"
  echo 'PASS Pi TUI matches dotfiles-term fzf layout'

  printf 'host\n' > "$tmp/config/role"
  script -q -e -c "'$bin' tui" /dev/null > "$tmp/tui.out" 2>&1
  grep -Fxq '[PAN Activate]' "$MOCK_FZF_MENU"
  grep -Fxq '[Exit]' "$MOCK_FZF_MENU"
  ! grep -q 'Recovery AP' "$MOCK_FZF_MENU"
  grep -Fxq -- '--prompt=Select Host action: ' "$MOCK_FZF_ARGS"
  echo 'PASS Host TUI keeps role-specific menu'
  # Wi-Fi selection now requires UUID and a per-target YES confirmation.
  # Covered by the isolated Wi-Fi tests below, not a synthetic SSID-only fzf return.
else
  echo 'SKIP TUI pseudo-terminal tests: script(1) unavailable'
fi

echo 'All 8 mock scenarios passed.'

# Wi-Fi list must never include PAN, lo or other non-Wi-Fi profiles.
printf 'pi\n' > "$tmp/config/role"
"$bin" wifi profiles > "$tmp/wifi-profiles.out"
grep -q 'My:Wi-Fi' "$tmp/wifi-profiles.out"
grep -q 'Pi-Zero2W-Recovery' "$tmp/wifi-profiles.out"
! grep -q 'pi-bt-pan' "$tmp/wifi-profiles.out"
! grep -q 'pi-zero2w-pan' "$tmp/wifi-profiles.out"
echo 'PASS saved Wi-Fi list excludes Bluetooth PAN'

cat > "$tmp/mock-bin/fzf" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$MOCK_FZF_ARGS"
cat > "$MOCK_FZF_MENU"
case "${MOCK_FZF_SELECTION:-first}" in
  cancel) exit 130 ;;
  second) sed -n '2p' "$MOCK_FZF_MENU" ;;
  *) sed -n '1p' "$MOCK_FZF_MENU" ;;
esac
SH
chmod +x "$tmp/mock-bin/fzf"
export MOCK_FZF_MENU="$tmp/fzf-menu" MOCK_FZF_ARGS="$tmp/fzf-args"
export MOCK_WIFI_PROFILE='YusukeOhi_iPhone17'
: > "$MOCK_LOG"
if command -v script >/dev/null 2>&1; then
  # The scan list is based on actual AP BSSIDs, not saved connection names.
  # Declining confirmation must never call the mutating nmcli command.
  printf 'NO\n' | script -q -e -c "'$bin' wifi scan" /dev/null > "$tmp/wifi-scan.out" 2>&1
  grep -Fq $'11:22:33:44:55:66\tMy:Wi-Fi\t6\t2437 MHz\t90\tWPA2' "$MOCK_FZF_MENU"
  grep -Fq $'AA:BB:CC:DD:EE:FF\tMy:Wi-Fi\t11\t2462 MHz\t55\tWPA2 WPA3' "$MOCK_FZF_MENU"
  ! grep -q 'pi-bt-pan' "$MOCK_FZF_MENU"
  ! grep -q 'device wifi connect' "$MOCK_LOG"
  echo 'PASS visible Wi-Fi BSSID/SSID scan and NO cancellation'

  # One confirmation selects the exact BSSID, preserving the colon in the SSID.
  : > "$MOCK_LOG"
  printf 'YES\n' | MOCK_FZF_SELECTION=second script -q -e -c "'$bin' wifi scan" /dev/null > "$tmp/wifi-connect.out" 2>&1
  grep -Fq 'device wifi connect My:Wi-Fi ifname wlan0 bssid AA:BB:CC:DD:EE:FF' "$MOCK_LOG"
  echo 'PASS scanned Wi-Fi target uses selected BSSID'

  # Saved Wi-Fi selector is limited to infrastructure profiles; uses UUID.
  : > "$MOCK_LOG"
  printf 'NO\n' | script -q -e -c "'$bin' wifi connect" /dev/null > "$tmp/wifi-saved.out" 2>&1
  ! grep -q 'Pi-Zero2W-Recovery' "$MOCK_FZF_MENU"
  grep -Fq '33333333-3333-3333-3333-333333333333' "$MOCK_FZF_MENU"
  ! grep -q ' connection up ' "$MOCK_LOG"
  grep -Fxq -- '--prompt=Select saved Wi-Fi: ' "$MOCK_FZF_ARGS"
  grep -Fxq -- '--height=40%' "$MOCK_FZF_ARGS"
  grep -Fxq -- '--reverse' "$MOCK_FZF_ARGS"
  echo 'PASS saved Wi-Fi selector excludes recovery AP, respects NO, and matches fzf format'
else
  echo 'SKIP Wi-Fi confirmation pseudo-terminal tests: script(1) unavailable'
fi

# Active Recovery AP must not be taken down implicitly.
export MOCK_WIFI_PROFILE='Pi-Zero2W-Recovery'
: > "$MOCK_LOG"
if "$bin" wifi scan > "$tmp/wifi-denied.out" 2>&1; then
  echo 'FAIL scan must refuse to disrupt active recovery AP' >&2; exit 1
fi
! grep -q 'device wifi connect' "$MOCK_LOG"
! grep -q -- '--rescan yes' "$MOCK_LOG"
echo 'PASS active recovery AP protected'

# Explicit HCI peer diagnostics exclude LE and do not change link policy.
cat > "$tmp/mock-bin/hcitool" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$MOCK_LOG"
case "$*" in
  '-i hci0 con') printf '%s\n' 'Connections:' ' > ACL 02:00:00:00:00:01 handle 11 state 1 lm CENTRAL AUTH ENCRYPT' ' < LE 02:00:00:00:00:02 handle 2048 state 1 lm CENTRAL AUTH ENCRYPT' ;;
  '-i hci0 afh 02:00:00:00:00:01') echo "AFH map: ${MOCK_AFH:-0x1a080000f03f1e000050}" ;;
  '-i hci0 rssi 02:00:00:00:00:01') echo 'RSSI return value: 0' ;;
  '-i hci0 lq 02:00:00:00:00:01') echo 'Link quality: 117' ;;
  '-i hci0 tpl 02:00:00:00:00:01 0'|'-i hci0 tpl 02:00:00:00:00:01 1') echo 'Transmit power level: 12' ;;
  '-i hci0 lp 02:00:00:00:00:01') echo 'Link policy settings: RSWITCH SNIFF' ;;
  *) exit 99 ;;
esac
SH
cat > "$tmp/mock-bin/hciconfig" <<'SH'
#!/usr/bin/env bash
[[ "$*" == '-a' ]] && echo 'hci0: Type: Primary Bus: UART'
SH
chmod +x "$tmp/mock-bin/hcitool" "$tmp/mock-bin/hciconfig"
: > "$MOCK_LOG"
out=$("$bin" bt quality hci0 02:00:00:00:00:01)
[[ "$out" == *'AFH channels: 20/79'* && "$out" == *'RSSI return value: 0'* ]]
out=$(MOCK_AFH=0xb000020000fe3f000070 "$bin" bt quality hci0 02:00:00:00:00:01)
[[ "$out" == *'AFH channels: 20/79'* ]]
out=$(MOCK_AFH=invalid "$bin" bt quality hci0 02:00:00:00:00:01)
[[ "$out" == *'AFH channels: UNKNOWN'* ]]
out=$("$bin" bt quality hci0 02:00:00:00:00:02)
[[ "$out" == *'ACL not confirmed'* ]]
if grep -Eq ' (rssi|lq|tpl|lp|afh) 02:00:00:00:00:02' "$MOCK_LOG"; then exit 1; fi
if "$bin" bt quality hci0 invalid >/dev/null 2>&1; then exit 1; fi
echo 'PASS Bluetooth quality, AFH parsing, malformed map and LE exclusion'

cat > "$tmp/mock-bin/ip" <<'SH'
#!/usr/bin/env bash
case "$*" in
  '-4 route get 192.168.44.1') echo "${MOCK_ROUTE:-192.168.44.1 dev bnep0 src 192.168.44.119 uid 1000}" ;;
  '-4 -o addr show dev btnap0') echo "${MOCK_ADDR:-3: btnap0 inet 192.168.44.1/24 scope global btnap0}" ;;
  *) exit 99 ;;
esac
SH
cat > "$tmp/mock-bin/iperf3" <<'SH'
#!/usr/bin/env bash
printf 'iperf3 %s\n' "$*" >> "$MOCK_LOG"
args="$*"
case " $args " in
  *' -u -b '*) stage="${args#* -u -b }"; stage="udp-${stage%% *}" ;;
  *' -R '*) stage=tcp-reverse ;;
  *' -s '*) stage=server ;;
  *) stage=tcp-forward ;;
esac
if [[ "$stage" == "${MOCK_IPERF_FAIL_STAGE:-}" ]]; then exit "${MOCK_IPERF_FAIL_RC:-1}"; fi
SH
chmod +x "$tmp/mock-bin/ip" "$tmp/mock-bin/iperf3"
printf 'host\n' > "$tmp/config/role"
: > "$MOCK_LOG"
"$bin" bench pan
grep -Fxq 'iperf3 -4 -c 192.168.44.1 -B 192.168.44.119 --bind-dev bnep0 -p 5202 -t 20 -l 4K -R' "$MOCK_LOG"
"$bin" bench pan --udp
[[ $(grep -c ' -u -b ' "$MOCK_LOG") == 4 ]]
: > "$MOCK_LOG"
if MOCK_ROUTE='192.168.44.1 dev wlan0 src 192.168.44.119' "$bin" bench pan >/dev/null 2>&1; then exit 1; fi
[[ ! -s "$MOCK_LOG" ]]
printf 'pi\n' > "$tmp/config/role"
if (( EUID == 0 )); then
  "$bin" bench serve
  grep -Fxq 'iperf3 -4 -s -B 192.168.44.1 --bind-dev btnap0 -p 5202' "$MOCK_LOG"
  : > "$MOCK_LOG"
  if MOCK_ADDR='3: btnap0 inet 192.168.44.2/24 scope global btnap0' "$bin" bench serve >/dev/null 2>&1; then exit 1; fi
  [[ ! -s "$MOCK_LOG" ]]
fi
echo 'PASS explicit bounded benchmarks and PAN route/bind guards'

# F-001: real production functions under a conditional subshell (as in
# run_action), in addition to direct CLI. Extract definitions, not dispatch.
awk '$0 == "case \"${1:-}\" in" {found=1; exit} {print} END {if(!found) exit 1}' "$bin" > "$tmp/bench-functions.sh"
cat > "$tmp/mock-bin/curl" <<'SH'
#!/usr/bin/env bash
case " $* " in
  *' https://speed.cloudflare.com/__down?bytes=25000000 '*) stage=download ;;
  *' https://speed.cloudflare.com/__up '*) stage=upload ;;
  *) exit 99 ;;
esac
printf 'curl %s\n' "$stage" >> "$MOCK_LOG"
if [[ "$stage" == upload ]]; then cat >/dev/null || exit 98; fi
# curl can print write-out even on failure; must not display such a result.
printf '%s\n' 1000000
if [[ "$stage" == "${MOCK_CURL_FAIL_STAGE:-}" ]]; then exit "${MOCK_CURL_FAIL_RC:-7}"; fi
SH
cat > "$tmp/mock-bin/head" <<'SH'
#!/usr/bin/env bash
if [[ "$*" == '-c 10000000 /dev/zero' ]]; then
  if [[ "${MOCK_HEAD_FAIL:-0}" == 1 ]]; then exit 9; fi
fi
exec /usr/bin/head "$@"
SH
chmod +x "$tmp/mock-bin/curl" "$tmp/mock-bin/head"
export MOCK_WIFI_STATE='100 (connected)' MOCK_WIFI_PROFILE='Test-STA'
export MOCK_IPERF_FAIL_STAGE='' MOCK_IPERF_FAIL_RC=1 MOCK_CURL_FAIL_STAGE='' MOCK_CURL_FAIL_RC=7 MOCK_HEAD_FAIL=0

# Keep the invocation under test outside any newly started Bash's conditional
# context for CLI; explicitly suppress errexit inside the real functions for
# the conditional variant. Record exact exit code and call history.
bench_case() {
  local mode="$1" expected_rc="$2" expected_history="$3" error="$4" rc=0
  shift 4
  : > "$MOCK_LOG"
  if [[ "$mode" == cli ]]; then
    "$bin" bench "$@" > "$tmp/bench.out" 2>&1 || rc=$?
  else
    bash -c 'source "$1"; shift; ( "$@" ) || exit "$?"' _ \
      "$tmp/bench-functions.sh" "bench_$1" "${@:2}" > "$tmp/bench.out" 2>&1 || rc=$?
  fi
  if [[ "$rc" != "$expected_rc" ]]; then
    cat "$tmp/bench.out" >&2
    printf 'FAIL %s %s expected exit %s, got %s\n' "$mode" "$*" "$expected_rc" "$rc" >&2
    exit 1
  fi
  local history
  history=$(awk '
    /^iperf3 / {
      if ($0 ~ / -u -b /) {for(i=1;i<=NF;i++) if($i=="-b") {print "udp-"$(i+1); break}}
      else if ($0 ~ / -R$/) print "tcp-reverse"
      else print "tcp-forward"
    }
    /^curl / {print $2}
  ' "$MOCK_LOG")
  [[ "$history" == "$expected_history" ]] || {
    printf 'FAIL %s %s: unexpected history:\n%s\n' "$mode" "$*" "$history" >&2; exit 1;
  }
  if [[ -n "$error" ]]; then grep -Fq -- "$error" "$tmp/bench.out"; fi
}
for mode in cli conditional; do
  printf 'host\n' > "$tmp/config/role"
  bench_case "$mode" 0 $'tcp-forward\ntcp-reverse' '' pan
  MOCK_IPERF_FAIL_STAGE=tcp-forward bench_case "$mode" 1 tcp-forward 'TCP Host to Pi benchmark failed (exit 1)' pan
  MOCK_IPERF_FAIL_STAGE=tcp-reverse bench_case "$mode" 1 $'tcp-forward\ntcp-reverse' 'TCP Pi to Host benchmark failed (exit 1)' pan
  MOCK_IPERF_FAIL_STAGE=udp-300K bench_case "$mode" 1 $'udp-100K\nudp-200K\nudp-300K' 'UDP Host to Pi 300K benchmark failed (exit 1)' pan --udp
  MOCK_IPERF_FAIL_STAGE=tcp-forward MOCK_IPERF_FAIL_RC=124 bench_case "$mode" 124 tcp-forward 'TCP Host to Pi benchmark failed (exit 124)' pan
  bench_case "$mode" 0 $'udp-100K\nudp-200K\nudp-300K\nudp-500K' '' pan --udp

  printf 'pi\n' > "$tmp/config/role"
  MOCK_CURL_FAIL_STAGE=download bench_case "$mode" 7 download 'WAN download benchmark failed (exit 7)' wan
  if grep -Eq '^(Download|Upload):' "$tmp/bench.out"; then exit 1; fi
  MOCK_CURL_FAIL_STAGE=upload bench_case "$mode" 7 $'download\nupload' 'WAN upload benchmark failed (exit 7)' wan
  grep -Fxq 'Download: 8.00 Mbps' "$tmp/bench.out"
  if grep -q '^Upload:' "$tmp/bench.out"; then exit 1; fi
  MOCK_HEAD_FAIL=1 bench_case "$mode" 9 $'download\nupload' 'WAN upload benchmark failed (exit 9)' wan
  if grep -q '^Upload:' "$tmp/bench.out"; then exit 1; fi
  bench_case "$mode" 0 $'download\nupload' '' wan
  grep -Fxq 'Download: 8.00 Mbps' "$tmp/bench.out"
  grep -Fxq 'Upload: 8.00 Mbps' "$tmp/bench.out"
  printf 'PASS F-001 T01-T07,T09 (%s); upload producer pipefail\n' "$mode"
done
# Exercise the unchanged actual run_action (only YES confirmation mocked).
# It must report the failed action and continue, not exit the menu.
printf 'host\n' > "$tmp/config/role"
: > "$MOCK_LOG"
MOCK_IPERF_FAIL_STAGE=tcp-forward bash -c '
  source "$1"
  confirm() { return 0; }
  run_action bench_pan
  echo MENU_CONTINUES
' _ "$tmp/bench-functions.sh" > "$tmp/bench.out" 2>&1
grep -Fq 'TCP Host to Pi benchmark failed (exit 1)' "$tmp/bench.out"
grep -Fq 'Action failed; no automatic retry.' "$tmp/bench.out"
grep -Fxq MENU_CONTINUES "$tmp/bench.out"
[[ $(grep -c '^iperf3 ' "$MOCK_LOG") == 1 ]]
printf 'PASS F-001 T08 conditional execution and actual run_action continuation\n'

# Security probes: allow only documented read operations. No actual network,
# service control, pairing, or firewall mutation, even in the full audit.
mkdir "$tmp/security-bin"
cat > "$tmp/security-bin/probe" <<'SH'
#!/usr/bin/env bash
cmd="${0##*/}"
printf '%s %s\n' "$cmd" "$*" >> "$SEC_LOG"
case "$cmd:$*" in
  'bluetoothctl:show')
    [[ "${SEC_BT_FAIL:-0}" == 0 ]] || exit 1
    printf 'Controller synthetic\n Powered: yes\n Discoverable: no\n Pairable: no\n Discovering: no\n DiscoverableTimeout: 0x00000078 (120)\n' ;;
  'bluetoothctl:devices Paired'|'bluetoothctl:devices Trusted') echo 'Device 02:00:00:00:00:01 synthetic' ;;
  'sshd:-T')
    [[ "${SEC_SSH_FAIL:-0}" == 0 ]] || exit 1
    printf 'permitrootlogin no\npubkeyauthentication yes\npasswordauthentication no\nkbdinteractiveauthentication no\npermitemptypasswords no\nx11forwarding no\n' ;;
  'ss:-lntup') printf 'Netid State Local Address:Port\n tcp LISTEN 0.0.0.0:22\n' ;;
  'systemctl:show '*)
    [[ $# == 8 && "$3 $4 $5 $6 $7 $8" == '-p LoadState -p ActiveState -p UnitFileState' ]] || exit 99
    printf 'LoadState=loaded\nActiveState=inactive\nUnitFileState=disabled\n' ;;
  'nft:list table inet pi_guard')
    [[ "${SEC_NFT_FAIL:-0}" == 0 ]] || exit 1
    printf 'table inet pi_guard {\n chain input { type filter hook input priority 10; policy accept; }\n}\n' ;;
  'nft:list tables') printf 'table ip nm-shared-btnap0\ntable inet pi_guard\n' ;;
  'nft:list ruleset') echo 'table inet pi_guard {}' ;;
  'btmgmt:info') echo 'current settings: powered ssp br/edr secure-conn' ;;
  'hcitool:con') echo ' > ACL 02:00:00:00:00:01 handle 11 state 1 lm CENTRAL AUTH ENCRYPT' ;;
  'ip:-4 route'|'ip:-6 route') echo 'synthetic route' ;;
  'cat:/etc/bluetooth/main.conf')
    printf '[General]\nDiscoverableTimeout = 120\nPairableTimeout = 120\nSecureConnections = on\n[Other]\nDebugKeys = true\n' ;;
  'cat:'*) exec /bin/cat "$@" ;;
  *) printf 'UNEXPECTED %s %s\n' "$cmd" "$*" >> "$SEC_LOG"; exit 99 ;;
esac
SH
chmod +x "$tmp/security-bin/probe"
for cmd in bluetoothctl sshd ss systemctl nft btmgmt hcitool ip cat; do ln -s probe "$tmp/security-bin/$cmd"; done
(
  export PATH="$tmp/security-bin:$PATH" SEC_LOG="$tmp/security.log"
  printf 'pi\n' > "$tmp/config/role"
  : > "$SEC_LOG"
  out=$("$bin" security status)
  [[ "$out" == *'Discoverable: no'* && "$out" == *'permitrootlogin no'* && "$out" == *'0.0.0.0:22'* && "$out" == *'ActiveState=inactive'* && "$out" == *'table inet pi_guard'* ]]
  if grep -Eq '^(btmgmt|hcitool|ip |nft list ruleset|UNEXPECTED)' "$SEC_LOG"; then exit 1; fi
  : > "$SEC_LOG"
  out=$("$bin" security audit)
  [[ "$out" == *'PairableTimeout = 120'* && "$out" == *'AUTH ENCRYPT'* && "$out" == *'Trusted devices'* && "$out" == *'Active nftables ruleset'* && "$out" != *'DebugKeys = true'* ]]
  grep -Fxq 'nft list ruleset' "$SEC_LOG"
  if grep -q '^UNEXPECTED ' "$SEC_LOG"; then exit 1; fi
  out=$(SEC_BT_FAIL=1 SEC_SSH_FAIL=1 SEC_NFT_FAIL=1 "$bin" security status)
  [[ "$out" == *'Bluetooth default controller (runtime): UNKNOWN'* && "$out" == *'SSH global effective settings (Match overrides not evaluated): UNKNOWN'* && "$out" == *'Wi-Fi ingress table (presence is not policy validation): UNKNOWN'* ]]
  printf 'host\n' > "$tmp/config/role"
  : > "$SEC_LOG"
  out=$("$bin" security status)
  [[ "$out" == *'Security status (host; read only)'* ]]
  if grep -Eq 'pi-guard.service|nft list table inet pi_guard|UNEXPECTED' "$SEC_LOG"; then exit 1; fi
  : > "$SEC_LOG"
  if "$bin" security audit extra >/dev/null 2>&1; then exit 1; fi
  [[ ! -s "$SEC_LOG" ]]
)
printf 'pi\n' > "$tmp/config/role"
echo 'PASS security status/audit role handling, read-only calls, UNKNOWN and configured/runtime separation'
