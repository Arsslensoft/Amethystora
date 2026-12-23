# shellcheck shell=bash disable=SC2034
# A file in the folder that says who may become root. sudo reads no file there whose name holds a ".", so it
# changes nothing; only root can write there, which is what makes it safe to recognise
KEY=PRIVILEGE FINDING=privilege TECHNIQUE=T1548.003 NEEDS="AUDIT_LOG"
standin_what() { gettext "a file added where sudo keeps who may become root (sudo ignores it)"; }
drill_sudoers() { echo "${DRILL_SUDOERS_DIR:-/etc/sudoers.d}/amethystora-drill.${DRILL_TOKEN:?}"; }
standin_ready() {
    drill_watched /etc/sudoers.d && return 0
    gettext "its rules are written at start-up: restart once"
    return 1
}
standin_plant() {
    local file
    file="$(drill_sudoers)"
    (umask 077 && set -C && printf '# Amethystora fire drill: a comment only, and sudo skips a name with a "." in it\n' >"${file:?}")
    chmod 0440 "${file:?}"
    drill_expect privilege - "$(drill_audit_sentence "Who may become root changed" "${file}")"
}
standin_release() { touch -c "$(drill_sudoers)"; }
standin_clean() { rm -f -- "${DRILL_SUDOERS_DIR:-/etc/sudoers.d}/amethystora-drill.${DRILL_TOKEN:?}"; }
