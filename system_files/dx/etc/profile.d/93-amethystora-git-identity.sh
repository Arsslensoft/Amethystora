# shellcheck shell=bash
# The prompt names the git identity of the folder when it is one of `ame dev identity`'s (starship's AMETHYSTORA_GIT_IDENTITY).
# Read in bash alone, with no program run; nothing at all without an identity.
[ -n "${BASH_VERSION:-}" ] || return 0
case $- in *i*) ;; *) return 0 ;; esac
[ -r "${XDG_CONFIG_HOME:-${HOME}/.config}/amethystora/dev/identities" ] || return 0

amethystora_git_identity() {
    local status=$? folder name file="${XDG_CONFIG_HOME:-${HOME}/.config}/amethystora/dev/identities"
    unset AMETHYSTORA_GIT_IDENTITY
    if [[ -r "${file}" ]]; then
        while IFS=$'\t' read -r folder name; do
            [[ -n "${folder}" && "${PWD}/" == "${folder}/"* ]] && export AMETHYSTORA_GIT_IDENTITY="${name}"
        done <"${file}"
    fi
    ${amethystora_git_identity_next-:}
    return "${status}"
}
# starship runs this one function before it draws; another one set before is run from ours
[[ "${starship_precmd_user_func-}" == amethystora_git_identity ]] || amethystora_git_identity_next="${starship_precmd_user_func-:}"
starship_precmd_user_func=amethystora_git_identity
