# Source explicitly from an interactive Zsh rc file.
[[ -o interactive ]] || return 0
[[ $PI_STATUS_ZSH_LOADED == 1 ]] && return 0
source "${${(%):-%N}:A:h}/dashboard.sh" || return 0
PI_STATUS_ZSH_LOADED=1
autoload -Uz add-zsh-hook
_pg_zsh_prompt() {
    local previous=$?
    pg_read
    pg_mode=zsh; pg_lines
    local net="$pg_net"
    pg_mode=plain; pg_lines
    PROMPT="$net"$'\n'"${pg_sys//%/%%}"' | %*'$'\n''%n@%m:%~'
    (( previous == 0 )) || PROMPT="$PROMPT [EXIT $previous]"
    PROMPT="$PROMPT"$'\n''%# '
    return 0
}
add-zsh-hook precmd _pg_zsh_prompt
if [[ -n $SSH_CONNECTION && -z $PI_STATUS_LOGIN_SHOWN && -t 1 ]]; then
    PI_STATUS_LOGIN_SHOWN=1
    pg_read; pg_mode=tty; pg_dashboard
fi
