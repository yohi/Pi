# Source explicitly from an interactive Zsh rc file.
[[ -o interactive ]] || return 0
[[ ${PI_STATUS_ZSH_LOADED:-0} == 1 ]] && return 0
source "${${(%):-%N}:A:h}/dashboard.sh" || return 0
PI_STATUS_ZSH_LOADED=1
pg_identity_init
# The shared renderer uses explicit nonprinting ANSI spans and literal %%.
setopt PROMPT_PERCENT
autoload -Uz add-zsh-hook
_pg_zsh_prompt() {
    local previous=$?
    pg_read
    pg_mode=zsh; pg_prompt_lines "$previous"
    PROMPT=$pg_prompt
    return 0
}
add-zsh-hook precmd _pg_zsh_prompt
if [[ -n ${SSH_CONNECTION:-} && -z ${PI_STATUS_LOGIN_SHOWN:-} && -t 1 ]]; then
    PI_STATUS_LOGIN_SHOWN=1
    pg_read; pg_mode=tty; pg_dashboard
fi
