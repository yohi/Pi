#!/bin/sh
# Remove only explicitly selected installed components; preserve network credentials.
set -eu
[ "$(id -u)" -eq 0 ] || { echo 'Run as root' >&2; exit 1; }
mode=all
case "${0##*/}" in pi-shell-uninstall) mode=shell;; esac
case "$#" in
  0) ;;
  1) case "$1" in --shell-only) mode=shell;; --guardian-only) [ "$mode" = all ] || exit 2; mode=guardian;; *) echo 'Usage: uninstall.sh [--shell-only|--guardian-only]' >&2; exit 2;; esac;;
  *) exit 2;;
esac
remove_shell() {
    # Refuse deletion if an installed unit cannot be stopped.
    if [ -f /etc/systemd/system/pi-status.timer ] || [ -f /etc/systemd/system/pi-status.service ]; then
        systemctl show-environment >/dev/null
        if [ -f /etc/systemd/system/pi-status.timer ]; then systemctl disable --now pi-status.timer; fi
        if [ -f /etc/systemd/system/pi-status.service ]; then systemctl stop pi-status.service; fi
    fi
    rm -f /etc/systemd/system/pi-status.timer /etc/systemd/system/pi-status.service
    rm -f /usr/local/bin/pi-status /usr/local/bin/pi-shell /usr/local/sbin/pi-status-refresh /usr/local/sbin/pi-shell-uninstall
    rm -f /usr/local/share/pi-status/dashboard.sh /usr/local/share/pi-status/prompt.bash /usr/local/share/pi-status/prompt.zsh /usr/local/share/pi-status/version
    rmdir /usr/local/share/pi-status 2>/dev/null || :
    rm -f /run/pi-status/snapshot
    if systemctl show-environment >/dev/null 2>&1; then systemctl daemon-reload; fi
    echo 'Shell dashboard removed. Guarded user rc entries remain harmless; disable them before uninstall if desired.'
}
if [ "$mode" = shell ]; then
    remove_shell
    exit 0
fi
for svc in pi-pan-guardian-pan.timer pi-pan-guardian-recovery.timer; do
    systemctl disable --now "$svc" >/dev/null 2>&1 || :
done
if [ "$mode" = all ] && { [ -f /etc/systemd/system/pi-status.timer ] || [ -f /etc/systemd/system/pi-status.service ] || [ -f /usr/local/bin/pi-shell ]; }; then
    remove_shell
fi
for file in pi-pan-guardian-pan.service pi-pan-guardian-pan.timer pi-pan-guardian-recovery.service pi-pan-guardian-recovery.timer; do
    rm -f "/etc/systemd/system/$file"
done
rm -f /usr/local/sbin/pi-panctl /usr/local/sbin/pi-pan-guardian-uninstall
# Deliberately preserve /etc/pi-pan-guardian, NM connection secrets, recovery AP profile.
systemctl daemon-reload
printf 'Uninstalled Guardian programs/timers. Saved NM profiles and config/credentials were preserved.\n'
