#!/bin/sh
# GitHub bootstrap: curl -fsSL https://raw.githubusercontent.com/yohi/Pi/master/install.sh | sudo sh -s -- --role pi
set -eu

ROLE=''
INSTALL_REF="${PG_REF:-master}"
REPOSITORY="${PG_REPO:-yohi/Pi}"
PAN_PROFILE=''
INSTALL_DEPS=1
DRY_RUN=0
OFFLINE_TEST=0
DEMO=0
SHELL_DASHBOARD=0
SHELL_ONLY=0
UNINSTALL=0

usage() {
  cat <<USAGE
Usage: sudo sh install.sh --role pi|host [--profile NAME] [--ref COMMIT_OR_TAG] [--no-install-deps] [--shell-dashboard] [--dry-run|--offline-test|--demo]
       sudo sh install.sh --shell-only [--ref COMMIT_OR_TAG] [--dry-run|--offline-test|--uninstall]
Examples (after publishing the repository):
  curl -fsSL https://raw.githubusercontent.com/yohi/Pi/master/install.sh | sudo sh -s -- --role pi
  curl -fsSL https://raw.githubusercontent.com/yohi/Pi/master/install.sh | sudo sh -s -- --role host
Offline: --dry-run verifies files; --offline-test runs mock tests; --demo opens a read-only interactive TUI.
Environment: PG_REPO=owner/repo, PG_REF=master (pin to a full commit hash for production).
USAGE
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --role) [ "$#" -ge 2 ] || { usage >&2; exit 2; }; ROLE="$2"; shift 2 ;;
    --profile) [ "$#" -ge 2 ] || { usage >&2; exit 2; }; PAN_PROFILE="$2"; shift 2 ;;
    --ref) [ "$#" -ge 2 ] || { usage >&2; exit 2; }; INSTALL_REF="$2"; shift 2 ;;
    --no-install-deps) INSTALL_DEPS=0; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --offline-test) OFFLINE_TEST=1; shift ;;
    --demo) DEMO=1; shift ;;
    --shell-dashboard) SHELL_DASHBOARD=1; shift ;;
    --shell-only) SHELL_ONLY=1; shift ;;
    --uninstall) UNINSTALL=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done
if [ "$SHELL_ONLY" -eq 1 ]; then
  [ -z "$ROLE" ] && [ -z "$PAN_PROFILE" ] && [ "$SHELL_DASHBOARD" -eq 0 ] && [ "$DEMO" -eq 0 ] || { echo '--shell-only is independent of role/profile/dashboard/demo' >&2; exit 2; }
  if [ "$UNINSTALL" -eq 1 ] && [ "$((DRY_RUN + OFFLINE_TEST))" -ne 0 ]; then echo '--uninstall cannot be combined with verification modes' >&2; exit 2; fi
else
  [ "$UNINSTALL" -eq 0 ] || { echo '--uninstall requires --shell-only' >&2; exit 2; }
  [ "$ROLE" = pi ] || [ "$ROLE" = host ] || { echo 'Specify --role pi or --role host' >&2; exit 2; }
fi
if [ "$SHELL_DASHBOARD" -eq 1 ] && [ "$ROLE" != pi ]; then echo "--shell-dashboard requires --role pi" >&2; exit 2; fi
if [ "$((DRY_RUN + OFFLINE_TEST + DEMO))" -gt 1 ]; then
  echo 'Choose only one of --dry-run, --offline-test or --demo.' >&2
  exit 2
fi
# Demo operates only on staged code, so it needs no root privileges.
if [ "$DEMO" -eq 0 ] && [ "$(id -u)" -ne 0 ]; then
  echo 'Installer requires sudo/root (except --demo).' >&2
  exit 1
fi
printf '%s' "$REPOSITORY" | grep -Eq '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$' || { echo 'Invalid PG_REPO' >&2; exit 1; }
printf '%s' "$INSTALL_REF" | grep -Eq '^[A-Za-z0-9_.-]+$' || { echo 'Invalid PG_REF/--ref' >&2; exit 1; }
if [ "$SHELL_ONLY" -eq 0 ]; then
if [ -z "$PAN_PROFILE" ]; then
  if [ "$ROLE" = pi ]; then PAN_PROFILE=pi-bt-pan; else PAN_PROFILE=pi-zero2w-pan; fi
fi
[ -n "$PAN_PROFILE" ] || { echo 'Empty PAN profile name' >&2; exit 1; }
[ "$(printf '%s' "$PAN_PROFILE" | tr -d '\r\n')" = "$PAN_PROFILE" ] || { echo 'PAN profile must be one line' >&2; exit 1; }
fi
# Offline modes must work in an ordinary Docker container: no BlueZ, NM, systemd,
# D-Bus, fzf, or hardware is required. Only immutable tooling checks are allowed.
for req in curl sha256sum bash; do
  command -v "$req" >/dev/null 2>&1 || { echo "Missing required command: $req" >&2; exit 1; }
done

if [ "$SHELL_ONLY" -eq 0 ] && [ "$DRY_RUN" -eq 0 ] && [ "$OFFLINE_TEST" -eq 0 ] && [ "$DEMO" -eq 0 ]; then
  # Fail closed *before* apt, file installation, or network configuration.
  # Merely having /usr/bin/systemctl in a container is not sufficient.
  for req in nmcli bluetoothctl systemctl; do
    command -v "$req" >/dev/null 2>&1 || { echo "Missing required command: $req" >&2; exit 1; }
  done
  if [ ! -d /run/systemd/system ] || ! systemctl show-environment >/dev/null 2>&1; then
    echo 'systemd system manager is not running. No installation or service changes were made.' >&2
    echo 'In Docker use --offline-test (mock tests) or --dry-run (download/integrity/syntax).' >&2
    exit 1
  fi
  # The role is immutable; never convert a running Pi into a host or vice versa.
  if [ -r /etc/pi-pan-guardian/role ] && [ "$(cat /etc/pi-pan-guardian/role)" != "$ROLE" ]; then
    echo 'Different role already installed. Refusing to overwrite it.' >&2
    exit 1
  fi
  if [ -r /etc/pi-pan-guardian/pan-profile ] && [ "$(cat /etc/pi-pan-guardian/pan-profile)" != "$PAN_PROFILE" ]; then
    echo 'Existing PAN profile differs; refusing implicit change. Specify the existing name with --profile.' >&2
    exit 1
  fi
fi

# Fetch all sources and verify complete file integrity before modifying installed files.
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT HUP INT TERM
mkdir -p "$STAGE/bin" "$STAGE/systemd" "$STAGE/tests" "$STAGE/shell"
BASE="https://raw.githubusercontent.com/$REPOSITORY/$INSTALL_REF"
fetch() { curl -fsSL --retry 3 --connect-timeout 15 --max-time 60 --proto '=https' --tlsv1.2 "$BASE/$1" -o "$STAGE/$1"; }
fetch MANIFEST.sha256
# Shell-only verifies precisely the requested paths from the existing manifest.
# It neither downloads Guardian payloads nor calls its installation path.
SHELL_FILES='bin/pi-status bin/pi-status-refresh bin/pi-shell shell/dashboard.sh shell/prompt.bash shell/prompt.zsh tests/test_status.sh systemd/pi-status.service systemd/pi-status.timer uninstall.sh'
install_shell() {
  install -d -m 755 /usr/local/share/pi-status
  install -m 755 "$STAGE/bin/pi-status" /usr/local/bin/pi-status
  install -m 755 "$STAGE/bin/pi-shell" /usr/local/bin/pi-shell
  install -m 755 "$STAGE/bin/pi-status-refresh" /usr/local/sbin/pi-status-refresh
  install -m 755 "$STAGE/uninstall.sh" /usr/local/sbin/pi-shell-uninstall
  for file in "$STAGE"/shell/*; do
    install -m 644 "$file" "/usr/local/share/pi-status/$(basename "$file")"
  done
  for file in "$STAGE"/systemd/pi-status.*; do
    install -m 644 "$file" "/etc/systemd/system/$(basename "$file")"
  done
  printf 'repository=%s\nref=%s\n' "$REPOSITORY" "$INSTALL_REF" > "$STAGE/version"
  install -m 644 "$STAGE/version" /usr/local/share/pi-status/version
  systemctl daemon-reload
  systemctl enable --now pi-status.timer
  echo 'Shell dashboard installed. As your normal user run: pi-shell enable [bash|zsh]'
}
if [ "$SHELL_ONLY" -eq 1 ]; then
  if [ "$UNINSTALL" -eq 1 ]; then SHELL_FILES=uninstall.sh; fi
  : > "$STAGE/selected.sha256"
  for file in $SHELL_FILES; do
    # Require exactly one well-formed manifest record for every selected file.
    awk -v p="$file" '$2==p {n++; if(NF==2 && length($1)==64 && $1 ~ /^[0-9a-f]+$/) {print $1 "  " p; ok++}} END {if(n!=1 || ok!=1) exit 1}' "$STAGE/MANIFEST.sha256" >> "$STAGE/selected.sha256" || { echo "Missing or ambiguous manifest entry: $file" >&2; exit 1; }
    fetch "$file"
  done
  (cd "$STAGE" && sha256sum --status --check selected.sha256) || { echo 'Manifest verification failed; no files installed.' >&2; exit 1; }
  sh -n "$STAGE/uninstall.sh"
  if [ "$UNINSTALL" -eq 1 ]; then
    sh "$STAGE/uninstall.sh" --shell-only
    exit 0
  fi
  for file in bin/pi-status bin/pi-status-refresh bin/pi-shell shell/dashboard.sh shell/prompt.bash tests/test_status.sh; do
    bash -n "$STAGE/$file"
  done
  if command -v zsh >/dev/null 2>&1; then zsh -n "$STAGE/shell/prompt.zsh"; fi
  if [ "$OFFLINE_TEST" -eq 1 ]; then
    bash "$STAGE/tests/test_status.sh"
    echo 'OFFLINE TEST PASS: shell-only verified; no system changes.'
    exit 0
  fi
  if [ "$DRY_RUN" -eq 1 ]; then echo 'DRY RUN PASS: shell-only verified; no system changes.'; exit 0; fi
  if ! command -v systemctl >/dev/null 2>&1 || ! systemctl show-environment >/dev/null 2>&1; then
    echo 'systemd system manager is not running. No installation or service changes were made.' >&2
    exit 1
  fi
  install_shell
  exit 0
fi
for file in \
  bin/pi-panctl \
  bin/pi-status \
  bin/pi-status-refresh \
  bin/pi-shell \
  shell/dashboard.sh \
  shell/prompt.bash \
  shell/prompt.zsh \
  tests/test_status.sh \
  systemd/pi-status.service \
  systemd/pi-status.timer \
  tests/test_guardian.sh \
  uninstall.sh \
  systemd/pi-pan-guardian-pan.service \
  systemd/pi-pan-guardian-pan.timer \
  systemd/pi-pan-guardian-recovery.service \
  systemd/pi-pan-guardian-recovery.timer; do
  fetch "$file"
done
( cd "$STAGE" && sha256sum --status --check MANIFEST.sha256 ) || { echo 'Manifest verification failed; no files installed.' >&2; exit 1; }
bash -n "$STAGE/bin/pi-panctl" || { echo 'Invalid application script; no files installed.' >&2; exit 1; }
sh -n "$STAGE/uninstall.sh" || { echo 'Invalid uninstaller; no files installed.' >&2; exit 1; }
bash -n "$STAGE/tests/test_guardian.sh" || { echo 'Invalid mock test; no files installed.' >&2; exit 1; }
for script in bin/pi-status bin/pi-status-refresh bin/pi-shell shell/dashboard.sh shell/prompt.bash tests/test_status.sh; do
  bash -n "$STAGE/$script" || exit 1
done
if [ "$OFFLINE_TEST" -eq 1 ]; then
  # curl -o creates regular non-executable files. Restore only the verified
  # staged test target's execute bit; do not change installed system files.
  chmod 700 "$STAGE/bin/pi-panctl"
  echo 'OFFLINE TEST: running isolated nmcli/systemctl mocks (no real services or settings touched).'
  bash "$STAGE/tests/test_guardian.sh"
  bash "$STAGE/tests/test_status.sh"
  echo 'OFFLINE TEST PASS: downloaded, SHA-256 verified, syntax checked, and mock scenarios passed.'
  exit 0
fi
if [ "$DRY_RUN" -eq 1 ]; then echo 'DRY RUN PASS: downloaded and verified; nothing was installed or activated.'; exit 0; fi
if [ "$DEMO" -eq 1 ]; then
  command -v fzf >/dev/null 2>&1 || { echo 'Demo needs fzf. Install it first; no packages were changed.' >&2; exit 1; }
  # The caller may be `curl | sh`. Attach the child to the controlling TTY,
  # rather than the pipe supplying the installer's source code.
  if [ ! -t 1 ] || ! (: </dev/tty) 2>/dev/null; then
    echo 'Demo requires an interactive TTY (e.g. docker run -it).' >&2
    exit 1
  fi
  echo "DEMO: opening ${ROLE} TUI (no installation; no network/service operations)."
  bash "$STAGE/bin/pi-panctl" demo "$ROLE" </dev/tty
  exit $?
fi

if ! command -v fzf >/dev/null 2>&1 || { [ "$ROLE" = pi ] && ! command -v dnsmasq >/dev/null 2>&1; }; then
  if [ "$INSTALL_DEPS" -eq 0 ]; then
    echo 'Missing fzf or dnsmasq-base; rerun without --no-install-deps.' >&2
    exit 1
  fi
  command -v apt-get >/dev/null 2>&1 || { echo 'Missing dependencies and apt-get is unavailable.' >&2; exit 1; }
  # Only UI and DHCP packages: NetworkManager/BlueZ are required and are not reinstalled.
  apt-get update -qq
  if [ "$ROLE" = pi ]; then
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends fzf dnsmasq-base
  else
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends fzf
  fi
fi

install -d -m 755 /etc/pi-pan-guardian
printf '%s\n' "$ROLE" > /etc/pi-pan-guardian/role
printf '%s\n' "$PAN_PROFILE" > /etc/pi-pan-guardian/pan-profile
chmod 644 /etc/pi-pan-guardian/role /etc/pi-pan-guardian/pan-profile
install -m 755 "$STAGE/bin/pi-panctl" /usr/local/sbin/pi-panctl
install -m 755 "$STAGE/uninstall.sh" /usr/local/sbin/pi-pan-guardian-uninstall
for file in "$STAGE"/systemd/pi-pan-guardian-*; do
  install -m 644 "$file" "/etc/systemd/system/$(basename "$file")"
done
systemctl daemon-reload

# Idempotent autoconnect setup only for the already configured, correctly typed profile.
if nmcli -g connection.id connection show "$PAN_PROFILE" >/dev/null 2>&1; then
  if ! /usr/local/sbin/pi-panctl pan configure; then
    echo 'PAN profile could not be enabled. Files installed; correct the profile and run sudo pi-panctl pan configure.' >&2
    exit 1
  fi
else
  echo "PAN profile '$PAN_PROFILE' absent. Files installed, timer not enabled. Existing network settings preserved." >&2
  echo 'Configure a correct NM Bluetooth NAP/PANU profile, then run: sudo pi-panctl pan configure' >&2
fi

if [ "$SHELL_DASHBOARD" -eq 1 ]; then
  install_shell
fi

# No automatic AP activation at install time. Existing Wi-Fi and legacy recovery services are untouched.
echo "Installed pi-pan-guardian role=$ROLE, profile=$PAN_PROFILE"
echo 'Next: sudo pi-panctl tui'
if [ "$ROLE" = pi ]; then
  echo 'Recovery Wi-Fi remains OFF until: sudo pi-panctl recovery setup && sudo pi-panctl recovery enable'
fi
