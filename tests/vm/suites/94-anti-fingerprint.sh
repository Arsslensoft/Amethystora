#!/usr/bin/bash
# ame security anti-fingerprint as a person uses it: strict from the terminal, with what each part does in the running system (the
# network's address, a new login's variables, location locked, a Flatpak app's bus), the report and the security watcher; the same
# after a restart; standard, which takes back strict's part alone; and off, after which every setting is what it was before.
#   Phase 1: standard, then strict
#   Phase 2: after a restart; standard, then off
# vmlab-paths: @sf/usr/libexec/amethystora-hardening @sf/usr/libexec/amethystora-anti-fingerprint @sf/usr/share/amethystora/hardening/*anti-fingerprint*
source "$(dirname "$0")/lib.sh"

H=/usr/libexec/amethystora-anti-fingerprint
HARDENING=/usr/libexec/amethystora-hardening
WATCH_STATUS=/var/lib/amethystora/security/status.json
STATE=/var/lib/vmlab-tests/94-anti-fingerprint
mkdir -p "${STATE}"

if ! getent passwd "${TEST_USER}" >/dev/null; then
    skip "no account ${TEST_USER} (10-account.sh)"
    finish
fi

new_drift() {
    systemctl start amethystora-security-watch.service
    jq -r '.drift // [] | .[] | "\(.change) \(.path)"' "${WATCH_STATUS}" | grep -vxF -f "${STATE}/drift.base" || true
}
watcher_accepts() {
    local drift
    drift="$(new_drift)"
    if [[ -z "${drift}" ]]; then ok "the security watcher accepts what the switch wrote ($1)"; else not_ok "the security watcher sees drift ($1)" "${drift}"; fi
}
settings() {
    local name
    echo "mac $(/usr/libexec/amethystora-mac status)"
    echo "browser $(/usr/libexec/amethystora-browser-policy status fingerprint)"
    "${HARDENING}" status --json | jq -r '.[] | select(.name != "anti-fingerprint") | "\(.name) \(.level // .state)"'
    for name in /etc/flatpak/overrides/global /etc/environment.d /etc/profile.d /etc/dconf/db/local.d; do
        [[ ! -e "${name}" ]] || find "${name}" -type f -exec sha256sum {} +
    done | LC_ALL=C sort
}
row() { /usr/libexec/amethystora-security-status --json | jq -r '.checks[] | select(.id == "anti-fingerprint") | .state + ": " + .text'; }
location() { user_bus gsettings "$1" org.gnome.system.location enabled; }
same() { if [[ "$2" == "$3" ]]; then ok "$1"; else not_ok "$1" "expected: $3" "found: $2"; fi; }
# A login shell of the account, started now
variable() { as_user "printenv $1"; }

flatpak_app="$(flatpak list --system --app --columns=application 2>/dev/null | head -n 1)"
# An app of nothing but a shell, on the runtime of one that is installed, whose maker asks for what the switch takes away and for
# login1, which it does not: no app of the lab asks for them all, and one that never asked would be refused with the switch off too
make_bus_app() {
    local work ref runtime arch branch
    ref="$(flatpak info --show-metadata "${flatpak_app}" | sed -n 's/^runtime=//p' | head -n 1)"
    IFS=/ read -r runtime arch branch <<<"${ref}"
    work="$(mktemp -d -p /var/tmp)"
    flatpak build-init --arch="${arch}" "${work}/app" org.vmlab.Bus "${runtime}" "${runtime}" "${branch}" &&
        printf '#!/bin/sh\nexec "$@"\n' | install -Dm755 /dev/stdin "${work}/app/files/bin/run" &&
        flatpak build-finish "${work}/app" --command=run --system-talk-name=org.freedesktop.hostname1 \
            --system-talk-name=org.freedesktop.UDisks2 --system-talk-name=org.freedesktop.login1 &&
        flatpak build-export "${work}/repo" "${work}/app" && flatpak build-bundle "${work}/repo" "${work}/bus.flatpak" org.vmlab.Bus &&
        flatpak install --system -y --noninteractive --no-related "${work}/bus.flatpak"
    local status=$?
    rm -rf "${work}"
    return "${status}"
}
# What that app, started now as the account, reaches of the system bus: the names that answer it
reaches() {
    local name out=""
    for name in hostname1 UDisks2 login1; do
        in_session "flatpak run org.vmlab.Bus gdbus call --system --timeout 20 -d org.freedesktop.${name} -o / \
            -m org.freedesktop.DBus.Peer.Ping" >/dev/null 2>&1 && out+="${name} "
    done
    echo "${out% }"
}

if [[ "${SUITE_PHASE}" == 1 ]]; then
    security_on WATCHER
    : >"${STATE}/drift.base"
    new_drift >"${STATE}/drift.base"
    user_bus gsettings set org.gnome.system.location enabled true
    settings >"${STATE}/before"
    if [[ -n "${flatpak_app}" ]]; then
        if said="$(make_bus_app 2>&1)"; then ok "an app that asks for the names is installed"; else not_ok "an app that asks for the names is installed" "${said}"; fi
        same "off, it reaches what its maker asked for" "$(reaches)" "hostname1 UDisks2 login1"
    fi
    check "the switch is off as the image ships" test "$("${H}" status --json | jq -r .level)" == off
    same "the report has it, off" "$(row | cut -d: -f1)" off

    check "ame security anti-fingerprint standard" in_terminal 120 "Turn Anti" y -- ame security anti-fingerprint standard
    same "its level is standard" "$("${H}" status --json | jq -r .level)" standard
    same "a new login's tools are asked not to track" "$(variable DO_NOT_TRACK) $(variable GOTELEMETRY)" "1 off"
    same "location is still the account's" "$(location writable)" true
    [[ -z "${flatpak_app}" ]] || same "a Flatpak app that asks for the computer's name is refused it, and nothing else" "$(reaches)" "UDisks2 login1"
    watcher_accepts standard

    check "ame security anti-fingerprint strict" in_terminal 120 "Make Anti" y -- ame security anti-fingerprint strict
    same "its level is strict" "$("${H}" status --json | jq -r .level)" strict
    row | grep -q '^on: Strict' && ok "the report says strict" || not_ok "the report says" "$(row)"
    same "strict's variable is there" "$(variable CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC)" 1
    same "location is off, and the account cannot turn it on" "$(location get) $(location writable)" "false false"
    for unit in rpm-ostree-countme.timer fwupd-refresh.timer; do same "${unit} is masked" "$(systemctl is-enabled "${unit}" 2>/dev/null)" masked; done
    same "NetworkManager gives each network its own address" \
        "$(NetworkManager --print-config 2>/dev/null | sed -n '/^\[connection-amethystora-mac\]/,/^$/p' | grep -c 'cloned-mac-address=stable$')" 2
    if [[ -n "${flatpak_app}" ]]; then
        same "...and the list of disks at strict" "$(reaches)" login1
        check "...and has the variables" bash -c "flatpak info --show-permissions '${flatpak_app}' | grep -qx DO_NOT_TRACK=1"
    else
        skip "no Flatpak app is installed to ask for its permissions"
    fi
    watcher_accepts strict
    # As an older image wrote it: its content, and its sum kept. The start after the update brings it up to this image
    echo OLDER_IMAGE=1 >/etc/environment.d/95-amethystora-anti-fingerprint.conf
    sed -i "s#^[0-9a-f]*  environment.d/.*#$(cd /etc && sha256sum environment.d/95-amethystora-anti-fingerprint.conf)#" /var/lib/amethystora/anti-fingerprint-files
    reboot_and_continue
fi

same "after a restart it is strict" "$("${H}" status --json | jq -r .level)" strict
if [[ -x /usr/libexec/amethystora-dns-block ]]; then
    check "...and the tracker blocker started with it" systemctl is-active --quiet amethystora-dns-block.service
else
    same "...and it says that this image has no tracker blocker yet" "$("${H}" status --json | jq -r .blocker)" missing
    row | grep -q 'not have the blocker' && ok "...in the report too" || not_ok "the report says of the blocker" "$(row)"
fi
check "nothing of it failed at the start" bash -c '! systemctl list-units --failed --plain --no-legend | grep -E "dns-block|anti-fingerprint|systemd-resolved|NetworkManager"'
same "what an update changed of its files was written again" "$(cat /etc/environment.d/95-amethystora-anti-fingerprint.conf)" \
    "$("${HARDENING}" expected environment.d/95-amethystora-anti-fingerprint.conf)"
watcher_accepts "after a restart"
wait_for 300 has_session
same "location is still locked" "$(location writable)" false

check "ame security anti-fingerprint standard, down from strict" in_terminal 120 "Turn Anti" y -- ame security anti-fingerprint standard
same "its level is standard" "$("${H}" status --json | jq -r .level)" standard
same "location is the account's again, as it had set it" "$(location get) $(location writable)" "true true"
same "Fedora's count and the firmware catalogue are back" "$("${HARDENING}" is-on countme && echo on) $("${HARDENING}" is-on firmware-metadata && echo on)" "on on"
watcher_accepts "back to standard"

check "ame security anti-fingerprint off" in_terminal 120 "Turn Anti" y -- ame security anti-fingerprint off
same "its level is off" "$("${H}" status --json | jq -r .level)" off
if difference="$(diff "${STATE}/before" <(settings))"; then ok "every setting is what it was before"; else not_ok "off left something changed" "${difference}"; fi
check "no record is left" test ! -s /var/lib/amethystora/anti-fingerprint-state
if [[ -n "${flatpak_app}" ]]; then
    same "the app reaches what its maker asked for again" "$(reaches)" "hostname1 UDisks2 login1"
    flatpak uninstall --system -y --noninteractive org.vmlab.Bus >/dev/null 2>&1
fi
as_user "printenv DO_NOT_TRACK" >/dev/null && not_ok "a new login still has the variables" || ok "a new login has none of the variables"
watcher_accepts off
user_bus gsettings reset org.gnome.system.location enabled
finish
