# shellcheck shell=bash disable=SC2034
# A secret file read by a program that is not its owner's: a new file of the drill's own in the keyring's folder,
# never a file of yours
KEY=CREDENTIALS FINDING=credentials TECHNIQUE=T1555 NEEDS="AUDIT_LOG"
standin_what() { gettext "a program reading a file in your keyring's folder (one the drill made)"; }
drill_secret() { echo "${DRILL_HOME:?}/.local/share/keyrings/amethystora-drill-${DRILL_TOKEN:?}.txt"; }
standin_ready() {
    drill_watched "${DRILL_HOME}/.local/share/keyrings" && return 0
    gettext "no keyring folder was there at start-up: restart once"
    return 1
}
standin_plant() {
    printf 'Amethystora fire drill: no secret here\n' | drill_create "$(drill_secret)" credentials
    drill_expect credentials - "^$(drill_re "${DRILL_DIR:?}/drill-cat") read $(drill_re "$(drill_secret)") \\(the keyring\\), as $(drill_re "${DRILL_ACCOUNT}")\$"
    standin_release
}
standin_release() { as_account '"$1" -- "$2" >/dev/null' "${DRILL_DIR:?}/drill-cat" "$(drill_secret)"; }
standin_clean() { drill_remove credentials "$(drill_secret)"; }
