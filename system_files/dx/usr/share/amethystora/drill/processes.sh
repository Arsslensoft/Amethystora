# shellcheck shell=bash disable=SC2034
# A program running from a folder where downloads and temporary files land
KEY=PROCESSES FINDING=processes TECHNIQUE=T1204.002 NEEDS=""
standin_what() { gettext "a program running from the temporary files' folder"; }
standin_ready() { :; }
standin_plant() {
    spawn_account processes 'exec "$1" 180' "${DRILL_DIR:?}/drill-sleep"
    drill_expect processes - "^A program runs from a folder where downloads and temporary files land: $(drill_re "${DRILL_DIR}/drill-sleep") \\(process [0-9]+, as $(drill_re "${DRILL_ACCOUNT}")\\)\$"
}
standin_clean() { stop_account processes "${DRILL_DIR:?}/drill-sleep"; }
