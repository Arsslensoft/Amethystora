# shellcheck shell=bash disable=SC2034
# Something set to start by itself: an autostart entry and a user service, which do nothing
KEY=PERSISTENCE FINDING=persistence TECHNIQUE=T1547.013 NEEDS="AUDIT_LOG"
standin_what() { gettext "a new autostart entry and a new service of yours"; }
drill_autostart() { echo "${DRILL_HOME:?}/.config/autostart/amethystora-drill-${DRILL_TOKEN:?}.desktop"; }
drill_service() { echo "${DRILL_HOME:?}/.config/systemd/user/amethystora-drill-${DRILL_TOKEN:?}.service"; }
standin_ready() {
    drill_watched "${DRILL_HOME}/.config/autostart" && return 0
    gettext "its rules are written at start-up, for the folders there then: restart once"
    return 1
}
standin_plant() {
    local path
    printf '[Desktop Entry]\nType=Application\nName=Amethystora fire drill\nExec=/usr/bin/true\n' |
        drill_create "$(drill_autostart)" persistence
    printf '[Unit]\nDescription=Amethystora fire drill\n[Service]\nExecStart=/usr/bin/true\n' |
        drill_create "$(drill_service)" persistence
    for path in "$(drill_autostart)" "$(drill_service)"; do
        drill_planted "${path}"
        drill_expect persistence "${path}" "$(drill_audit_sentence "What starts by itself changed" "${path}")"
    done
}
standin_clean() {
    drill_remove persistence "$(drill_autostart)" "$(drill_service)"
    drill_removed "$(drill_autostart)"
    drill_removed "$(drill_service)"
}
