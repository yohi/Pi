#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/stubs"

# A negated grep is exempt from errexit. Fail explicitly on a match or a
# verification error; only grep status 1 means no forbidden entry.
assert_no_match() {
  local pattern=$1 rc log
  shift
  for log in "$@"; do
    if [[ ! -f $log || ! -r $log ]]; then
      echo "FAIL: missing or unreadable log: $log" >&2
      return 2
    fi
  done
  if grep -E -- "$pattern" "$@"; then
    echo "FAIL: forbidden operation in $*" >&2
    return 1
  else
    rc=$?
    if [[ $rc != 1 ]]; then
      echo "FAIL: grep verification error ($rc): $*" >&2
      return 2
    fi
  fi
}
assert_empty_logs() { assert_no_match '^' "$@"; }

# Exercise the assertion itself with synthetic logs, without system operations.
expect_rejected() {
  local expected=$1 rc
  shift
  if "$@"; then
    echo 'FAIL: negative assertion accepted an invalid log' >&2
    exit 1
  else
    rc=$?
    [[ $rc == "$expected" ]] || { echo "FAIL: expected $expected, got $rc" >&2; exit 1; }
  fi
}
printf 'bin/pi-shell\n' > "$tmp/allowed.log"
printf 'bin/pi-panctl\n' > "$tmp/forbidden-fetch.log"
printf 'enable --now pi-pan-guardian-pan.timer\n' > "$tmp/forbidden-service.log"
assert_no_match 'pi-panctl|pi-pan-guardian|test_guardian' "$tmp/allowed.log"
expect_rejected 1 assert_no_match 'pi-panctl|pi-pan-guardian|test_guardian' "$tmp/forbidden-fetch.log"
expect_rejected 1 assert_no_match 'pi-pan-guardian|nmcli|bluetoothctl' "$tmp/forbidden-service.log"
expect_rejected 2 assert_no_match 'pi-panctl' "$tmp/missing.log"
expect_rejected 2 assert_no_match 'pi-panctl' "$tmp"
# Root can read mode-000 files. Inject a grep I/O failure explicitly instead.
(
  grep() { return 2; }
  expect_rejected 2 assert_no_match 'pi-panctl' "$tmp/allowed.log"
)
echo 'PASS negative assertion rejects forbidden payload/service and missing/unreadable logs'

cat > "$tmp/stubs/curl" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
args=("$@")
url=''; dest=''
for ((i=0; i<${#args[@]}; i++)); do
  if [[ "${args[i]}" == https://* ]]; then url="${args[i]}"; fi
  if [[ "${args[i]}" == '-o' ]]; then dest="${args[i+1]}"; fi
done
[[ -n "$url" && -n "$dest" ]] || exit 2
path="${url#*\/master\/}"
printf '%s\n' "$path" >> "$MOCK_FETCH_LOG"
cp "$MOCK_SOURCE/$path" "$dest"
# curl -o creates a non-executable file even when the repository blob is executable.
chmod 0644 "$dest"
if [[ "${MOCK_TAMPER:-0}" == 1 && "$path" == 'bin/pi-panctl' ]] || [[ "${MOCK_TAMPER_SHELL:-0}" == 1 && "$path" == 'bin/pi-shell' ]]; then
  printf '# attacker modified content\n' >> "$dest"
fi
SH
for name in nmcli bluetoothctl; do
  cat > "$tmp/stubs/$name" <<'SH'
#!/bin/sh
printf '%s %s\n' "${0##*/}" "$*" >> "$MOCK_SERVICE_LOG"
exit 99
SH
done
cat > "$tmp/stubs/systemctl" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$MOCK_SERVICE_LOG"
exit 1
SH
cat > "$tmp/stubs/apt-get" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$MOCK_APT_LOG"
exit 9
SH
chmod +x "$tmp/stubs/"*
export PATH="$tmp/stubs:$PATH" MOCK_SOURCE="$root"
export MOCK_SERVICE_LOG="$tmp/services.log" MOCK_APT_LOG="$tmp/apt.log" MOCK_FETCH_LOG="$tmp/fetch.log"
: > "$MOCK_SERVICE_LOG"
: > "$MOCK_APT_LOG"
output="$(sh "$root/install.sh" --role pi --dry-run 2>&1)"
grep -q 'DRY RUN PASS' <<< "$output"
echo 'PASS installer downloads and checks manifest (dry-run)'
# Offline mode must succeed without systemd, NM/BlueZ daemons, or hardware.
output="$(sh "$root/install.sh" --role pi --offline-test 2>&1)"
grep -q 'OFFLINE TEST PASS' <<< "$output"
grep -q 'All 8 mock scenarios passed.' <<< "$output"
assert_empty_logs "$MOCK_SERVICE_LOG" "$MOCK_APT_LOG"
echo 'PASS offline-test mocks without touching systemd or apt'
# A normal installation must fail before package changes when systemd is absent.
if sh "$root/install.sh" --role pi > "$tmp/normal.out" 2>&1; then
  echo 'FAIL normal install accepted a non-systemd container' >&2; exit 1
fi
grep -q 'systemd system manager is not running' "$tmp/normal.out"
assert_empty_logs "$MOCK_APT_LOG"
echo 'PASS non-systemd normal install rejected before apt/file changes' 
if MOCK_TAMPER=1 sh "$root/install.sh" --role host --dry-run >/dev/null 2>&1; then
  echo 'FAIL tampered binary was accepted' >&2
  exit 1
fi
echo 'PASS tampered installer payload rejected'

# Interactive --demo must work in a non-systemd container and must not call
# actual network/service commands. script(1) supplies a pseudo-terminal.
if command -v script >/dev/null 2>&1; then
  cat > "$tmp/stubs/fzf" <<'FZF'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$MOCK_DEMO_FZF_OPTS"
cat >> "$MOCK_DEMO_MENU"
if [[ -e "$MOCK_DEMO_STEP" ]]; then
  printf '[Exit]\n'
else
  : > "$MOCK_DEMO_STEP"
  printf '%s\n' "$MOCK_DEMO_FIRST_CHOICE"
fi
FZF
  chmod +x "$tmp/stubs/fzf"
  export MOCK_DEMO_MENU="$tmp/demo-menu" MOCK_DEMO_FZF_OPTS="$tmp/demo-fzf-opts" MOCK_DEMO_STEP="$tmp/demo-step"
  for demo_role in pi host; do
    if [[ "$demo_role" == pi ]]; then
      export MOCK_DEMO_FIRST_CHOICE='[Recovery AP Start]'
    else
      export MOCK_DEMO_FIRST_CHOICE='[PAN Autostart]'
    fi
    : > "$MOCK_DEMO_MENU"
    : > "$MOCK_DEMO_FZF_OPTS"
    rm -f "$MOCK_DEMO_STEP"
    : > "$MOCK_SERVICE_LOG"
    : > "$MOCK_APT_LOG"
    # The installer is read from a pipe, just like curl | sh, so the demo
    # must explicitly attach its own stdin to the controlling terminal.
    script -q -e -c "cat '$root/install.sh' | sh -s -- --role '$demo_role' --demo" /dev/null </dev/null > "$tmp/demo-$demo_role.out" 2>&1
    grep -q "DEMO: opening $demo_role TUI" "$tmp/demo-$demo_role.out"
    grep -Fq "DEMO: selected $MOCK_DEMO_FIRST_CHOICE; no command or service action executed" "$tmp/demo-$demo_role.out"
    grep -q 'DEMO ONLY - no system changes' "$MOCK_DEMO_FZF_OPTS"
    grep -q -- '--height=40%' "$MOCK_DEMO_FZF_OPTS"
    grep -q -- '--reverse' "$MOCK_DEMO_FZF_OPTS"
    grep -q -- '--border' "$MOCK_DEMO_FZF_OPTS"
    if [[ "$demo_role" == pi ]]; then
      grep -Fxq '[Recovery AP Start]' "$MOCK_DEMO_MENU"
      grep -q 'Select Pi action:' "$MOCK_DEMO_FZF_OPTS"
    else
      assert_no_match 'Recovery AP' "$MOCK_DEMO_MENU"
      grep -q 'Select Host action:' "$MOCK_DEMO_FZF_OPTS"
    fi
    assert_empty_logs "$MOCK_SERVICE_LOG" "$MOCK_APT_LOG"
    echo "PASS $demo_role interactive demo via pipe without systemd/apt"
  done
fi
# Without a TTY, demo mode must fail without changing anything.
if sh "$root/install.sh" --role pi --demo > "$tmp/no-tty.out" 2>&1; then
  echo 'FAIL demo accepted a noninteractive TTY' >&2; exit 1
fi
grep -q 'Demo requires an interactive TTY' "$tmp/no-tty.out"
echo 'PASS noninteractive demo rejected safely'

# Shell-only dry-run does not fetch Guardian code or call service/package tools.
: > "$MOCK_FETCH_LOG"; : > "$MOCK_SERVICE_LOG"; : > "$MOCK_APT_LOG"
sh "$root/install.sh" --shell-only --dry-run | grep -q 'DRY RUN PASS'
assert_no_match 'pi-panctl|pi-pan-guardian|test_guardian' "$MOCK_FETCH_LOG"
assert_empty_logs "$MOCK_SERVICE_LOG" "$MOCK_APT_LOG"
: > "$MOCK_FETCH_LOG"
sh "$root/install.sh" --shell-only --offline-test | grep -q 'OFFLINE TEST PASS'
assert_no_match 'pi-panctl|pi-pan-guardian|test_guardian' "$MOCK_FETCH_LOG"
assert_empty_logs "$MOCK_SERVICE_LOG" "$MOCK_APT_LOG"
if MOCK_TAMPER_SHELL=1 sh "$root/install.sh" --shell-only --dry-run >/dev/null 2>&1; then echo 'FAIL tampered shell accepted'; exit 1; fi
for bad in '--shell-only --role pi' '--shell-only --profile foo' '--shell-only --shell-dashboard' '--shell-only --demo' '--shell-only --uninstall --dry-run' '--role pi --uninstall'; do
    # Intentional word splitting: fixed test inputs.
    if sh "$root/install.sh" $bad >/dev/null 2>&1; then echo "FAIL accepted $bad"; exit 1; fi
done
if sh "$root/install.sh" --shell-only > "$tmp/shell-no-systemd" 2>&1; then echo 'FAIL shell install without systemd'; exit 1; fi
grep -q 'systemd system manager is not running' "$tmp/shell-no-systemd"
assert_no_match 'pi-panctl|pi-pan-guardian|test_guardian|nmcli|bluetoothctl' "$MOCK_FETCH_LOG" "$MOCK_SERVICE_LOG"
assert_empty_logs "$MOCK_APT_LOG"
# Simulated install: every filesystem placement and service command is mocked.
# No actual system files, network services or packages are modified.
cat > "$tmp/stubs/install" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$MOCK_INSTALL_LOG"
SH
cat > "$tmp/stubs/systemctl" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$MOCK_SERVICE_LOG"
case "$1" in show-environment|daemon-reload|enable|disable|stop) exit 0;; *) exit 99;; esac
SH
chmod +x "$tmp/stubs/install" "$tmp/stubs/systemctl"
export MOCK_INSTALL_LOG="$tmp/install.log"
for phase in install update; do
  : > "$MOCK_INSTALL_LOG"; : > "$MOCK_SERVICE_LOG"; : > "$MOCK_FETCH_LOG"; : > "$MOCK_APT_LOG"
  sh "$root/install.sh" --shell-only
  grep -Fq '/usr/local/bin/pi-shell' "$MOCK_INSTALL_LOG"
  grep -Fq '/usr/local/share/pi-status/version' "$MOCK_INSTALL_LOG"
  grep -Fxq 'enable --now pi-status.timer' "$MOCK_SERVICE_LOG"
  assert_no_match 'pi-panctl|pi-pan-guardian|test_guardian|nmcli|bluetoothctl' "$MOCK_INSTALL_LOG" "$MOCK_SERVICE_LOG" "$MOCK_FETCH_LOG"
  assert_empty_logs "$MOCK_APT_LOG"
  echo "PASS shell-only $phase isolation"
done
# Mock removal commands, while the real stage cleanup still works.
cat > "$tmp/stubs/rm" <<'SH'
#!/bin/sh
case "$*" in
  *'/etc/'*|*'/usr/local/'*|*'/run/pi-status/'*) printf '%s\n' "$*" >> "$MOCK_REMOVE_LOG";;
  *) exec /bin/rm "$@";;
esac
SH
cat > "$tmp/stubs/rmdir" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$MOCK_REMOVE_LOG"
SH
chmod +x "$tmp/stubs/rm" "$tmp/stubs/rmdir"
export MOCK_REMOVE_LOG="$tmp/remove.log"
: > "$MOCK_REMOVE_LOG"; : > "$MOCK_SERVICE_LOG"; : > "$MOCK_FETCH_LOG"
sh "$root/install.sh" --shell-only --uninstall
grep -Fq '/usr/local/bin/pi-shell' "$MOCK_REMOVE_LOG"
assert_no_match 'pi-panctl|pi-pan-guardian|test_guardian|nmcli|bluetoothctl' "$MOCK_REMOVE_LOG" "$MOCK_SERVICE_LOG" "$MOCK_FETCH_LOG"
assert_empty_logs "$MOCK_APT_LOG"
echo 'PASS shell-only verify, install/update and uninstall boundaries (mocked)'
