# Source explicitly from an interactive Bash rc file.
[[ $- == *i* ]] || return 0
[[ $PI_STATUS_BASH_LOADED == 1 ]] && return 0
source "$(dirname "${BASH_SOURCE[0]}")/dashboard.sh" || return 0
PI_STATUS_BASH_LOADED=1
_pg_bash_prompt() {
    local previous=$?
    pg_read
    pg_mode=bash; pg_lines
    PS1="$pg_net"$'\n'"$pg_sys"' | \t\n\u@\h:\w'
    if (( previous != 0 )); then PS1="$PS1 [EXIT $previous]"; fi
    PS1="$PS1"$'\n''\$ '
    return "$previous"
}
# Preserve existing hooks, and capture status before they execute.
declare -a PROMPT_COMMAND
PROMPT_COMMAND=(_pg_bash_prompt "${PROMPT_COMMAND[@]}")
if [[ -n $SSH_CONNECTION && -z $PI_STATUS_LOGIN_SHOWN && -t 1 ]]; then
    PI_STATUS_LOGIN_SHOWN=1
    pg_read; pg_mode=tty; pg_dashboard
fi
