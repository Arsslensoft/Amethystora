# shellcheck shell=bash disable=SC2034
# The decoy key read: a fake SSH key nothing legitimate reads, which the image made
KEY=DECOY FINDING=decoy TECHNIQUE=T1552.004 NEEDS="AUDIT_LOG"
standin_what() { gettext "a program reading the decoy key"; }
drill_decoy() { echo "${DRILL_HOME:?}/.ssh/id_backup"; }
# Read only when the rules name it, which they do only for the image's own decoy: never a key of yours
standin_ready() {
    [[ -f "$(drill_decoy)" && ! -L "$(drill_decoy)" ]] && drill_watched "$(drill_decoy)" && return 0
    gettext "there is no decoy key yet: restart once"
    return 1
}
standin_plant() {
    drill_expect decoy - "^$(drill_re "${DRILL_DIR:?}/drill-cat") read the decoy key $(drill_re "$(drill_decoy)") \\(process [0-9]+, as $(drill_re "${DRILL_ACCOUNT}")\\)\\. "
    standin_release
}
standin_release() { as_account '"$1" -- "$2" >/dev/null' "${DRILL_DIR:?}/drill-cat" "$(drill_decoy)"; }
standin_clean() { :; }
