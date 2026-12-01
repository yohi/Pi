#!/usr/bin/env bash
set -eu
umask 077
mkdir -p /tmp/pi-demo
pi-scenario "${PI_SCENARIO:-normal}" >/dev/null
case "${1:-bash}" in
    test) exec /opt/pi/docker/smoke-test.sh ;;
    status) exec /opt/pi/bin/pi-status ;;
    bash|zsh)
        # Only simulated interactive sessions receive the fake SSH marker.
        export SSH_CONNECTION='192.0.2.10 54321 192.0.2.20 22'
        printf 'PI PREVIEW ONLY - synthetic data; no hardware or network access.\n'
        (
            while sleep 30; do
                pi-scenario --refresh >/dev/null || exit 1
            done
        ) &
        # Container lifetime owns the refresher; compose init reaps it.
        if [[ "${1:-bash}" == bash ]]; then
            exec bash --noprofile --rcfile /opt/pi/docker/bashrc -i
        else
            exec zsh -i
        fi ;;
    tui) exec bash /opt/pi/bin/pi-panctl demo pi ;;
    *) echo 'Usage: bash | zsh | status | test | tui' >&2; exit 2 ;;
esac
