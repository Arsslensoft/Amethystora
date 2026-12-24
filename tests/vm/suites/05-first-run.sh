#!/usr/bin/bash
# A machine with no account yet, as an installer leaves one that did not make it: GNOME's first-run setup
# starts on its own account, and none of Amethystora's per-account setup runs in it (the Manual's welcome page
# once opened behind it).
# vmlab-paths: @sf/usr/libexec/amethystora-layout-offer @sf/usr/share/amethystora/user-setup.hooks.d/* @sf/etc/xdg/autostart/* @ui/*hello* apps/phone-setup/* apps/qr/* @sf/usr/bin/amethystora-phone-setup @ui/*desks*
source "$(dirname "$0")/lib.sh"

if getent passwd "${TEST_USER}" >/dev/null; then
    skip "an account exists already, so there is no first run to look at"
    finish
fi
# By its path: pgrep -x sees only the first 15 characters of a process's name. Its account is one GDM makes, and its
# name is numbered (gnome-initial-setup-2) when the session before it ended: a second try
setup_user() {
    local pid
    pid="$(pgrep -o -f /usr/libexec/gnome-initial-setup)" &&
        ps -o user:64= -p "${pid}" | grep -xE 'gnome-initial-setup(-[0-9]+)?'
}
if wait_for 180 setup_user; then
    ok "GNOME's first-run setup started"
    SETUP_USER="$(setup_user)"
    check "it started at GDM's first try, as an account of GDM's own" \
        sh -c '[ "$1" = gnome-initial-setup ] && [ "$(id -u "$1")" -ge 60578 ]' sh "${SETUP_USER}"
    sleep 60
    check "no Amethystora setup ran for the first-run account" \
        sh -c '! pgrep -u "$1" -f "amethystora-manual|amethystora-layout-offer|amethystora-control welcome"' sh "${SETUP_USER}"
else
    not_ok "GNOME's first-run setup did not start" "$(loginctl list-sessions --no-legend)"
fi
finish
