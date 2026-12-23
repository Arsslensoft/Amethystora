# shellcheck shell=bash disable=SC2034
# A program run for the first time where downloads and temporary files land
KEY=EXEC_WATCH FINDING=exec-watch TECHNIQUE=T1204.002 NEEDS="AUDIT_LOG"
standin_what() { gettext "a new program run from the temporary files' folder"; }
standin_ready() {
    drill_watched /var/tmp && return 0
    gettext "its rules are written at start-up: restart once"
    return 1
}
standin_plant() {
    as_account '"$1"' "${DRILL_DIR:?}/drill-true"
    drill_expect exec-watch - "^A program ran for the first time from where downloads and temporary files land: $(drill_re "${DRILL_DIR}")/drill-(true|cat|sleep), as $(drill_re "${DRILL_ACCOUNT}")\$"
}
standin_release() { as_account '"$1"' "${DRILL_DIR:?}/drill-true"; }
standin_clean() { :; }
