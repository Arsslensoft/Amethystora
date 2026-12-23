#!/usr/bin/bash
# The security tools of the dev-security plan on a booted machine: known vulnerabilities off and on, while you were away and
# the start's measurement, a freeze, a record, and a QEMU USB stick erased for good (the only drive this suite erases).
#
#   1.   Off as shipped: the units skip themselves and the report says so. Freeze: a bundle that is root's alone, its hashes
#        holding, no environments. A record made in a terminal checks out, and a changed line shows. While you were away on:
#        the start is measured, the helper answers. A stick is plugged in.
#   2.   The stick, mounted, is refused; unmounted, `ame security erase` asks for its model and serial, overwrites it and
#        keeps a record; what was written on it is gone. The system's disk is refused.
#
# Not here: what needs the network (the advisories' download, ame dev audit's lists and scanner, AVML), a real NVMe or ATA
# drive, a TPM's measurements where the VM has none, and Open safely's window (tests/real/checklist/46-dev-security-evidence.md).
# vmlab-paths: @sf/usr/libexec/amethystora-advisories @sf/usr/libexec/amethystora-open-safely @sf/usr/libexec/amethystora-security-config @sf/usr/share/amethystora/just/security.just system_files/dx/usr/libexec/
source "$(dirname "$0")/lib.sh"

CONFIG=/usr/libexec/amethystora-security-config
UID_TEST="$(id -u "${TEST_USER}")"
HOME_TEST="$(getent passwd "${TEST_USER}" | cut -d: -f6)"
same() { if [[ "$2" == "$3" ]]; then ok "$1"; else not_ok "$1" "expected: $3" "found: $2"; fi; }
if ! wait_for 300 has_session; then
    not_ok "no session for ${TEST_USER}" "$(loginctl list-sessions --no-legend)"
    finish
fi
record() { runuser -u "${TEST_USER}" -- env HOME="${HOME_TEST}" /usr/libexec/amethystora-security-status --json 2>/dev/null |
    jq -c --arg id "$1" '[.. | objects | select(.id? == $id)][0] | .state'; }
session_terminal() {
    local steps=()
    while [[ $# -gt 0 && "$1" != -- ]]; do steps+=("$1"); shift; done
    shift
    in_terminal "${steps[@]}" -- runuser -u "${TEST_USER}" -- env XDG_RUNTIME_DIR="/run/user/${UID_TEST}" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${UID_TEST}/bus" \
        systemd-run --user --pty --wait --quiet --collect -- /usr/bin/bash -lc "$*"
}
SUDO=('\[sudo\] password for' "${TEST_USER}"$'\r')
runuser -u "${TEST_USER}" -- sudo -n true 2>/dev/null && SUDO=()
DX=false
[[ -x /usr/libexec/amethystora-erase ]] && DX=true

if [[ "${SUITE_PHASE}" == 1 ]]; then
    same "known vulnerabilities are not checked as shipped" "$("${CONFIG}" ADVISORIES)" off
    same "the report says so" "$(record advisories)" '"info"'
    check "the units are sound" systemd-analyze verify /usr/lib/systemd/system/amethystora-advisories.{service,timer}
    systemctl start amethystora-advisories.service
    [[ ! -e /var/lib/amethystora/advisories/status.json ]] && ok "nothing is fetched while off" || not_ok "a check ran while off"
    check "ame apps open-safely is there" ame --show apps open-safely
    "${CONFIG}" set ADVISORIES on
    echo '{"checked":1,"total":1,"counts":{"urgent":1}}' >/var/lib/amethystora/advisories/status.json 2>/dev/null ||
        { install -d -m 0755 /var/lib/amethystora/advisories; echo '{"checked":1,"total":1,"counts":{"urgent":1}}' >/var/lib/amethystora/advisories/status.json; }
    same "the report warns of an urgent one" "$(record advisories)" '"check"'
    "${CONFIG}" set ADVISORIES off
    rm -rf /var/lib/amethystora/advisories

    if [[ "${DX}" != true ]]; then
        skip "the developer image's tools: this is not that image"
        out="$(session_terminal 120 -- ame security freeze)"
        [[ "${out}" == *"developer image"* ]] && ok "a developer command says which image it needs" || not_ok "the refusal" "${out}"
        finish
    fi

    ID="$(/usr/libexec/amethystora-freeze collect 2>/dev/null | tail -n 1)"
    BUNDLE="/var/lib/amethystora/evidence/${ID}"
    check "a freeze is collected" test -s "${BUNDLE}/timeline.txt"
    same "it is root's alone" "$(stat -c '%U %a' /var/lib/amethystora/evidence)" "root 700"
    check "its hashes hold" bash -c "cd '${BUNDLE}' && sha256sum --check --quiet manifest.sha256"
    [[ ! -e "${BUNDLE}/environments.jsonl" ]] && ok "no environments unless asked" || not_ok "environments were kept"
    check "the processes and connections are in it" test -s "${BUNDLE}/processes.jsonl" -a -s "${BUNDLE}/network/sockets.txt"
    # A home folder that cannot be snapshotted is said in the bundle, and is the only part that may be missing there
    jq -e --arg homes "$(findmnt -no FSTYPE --target /var/home)" \
        '.failed == [] or ($homes != "btrfs" and .failed == ["no snapshot of the homes was taken"])' "${BUNDLE}/summary.json" >/dev/null &&
        ok "everything was collected" || not_ok "parts were not collected" "$(cat "${BUNDLE}/summary.json")"

    out="$(session_terminal 120 'Recording into' $'echo vmlab-record\rame security record stop\r' -- ame security record start vmlab)"
    same "a recording ends from inside" "$?" 0
    check "it checks out" runuser -u "${TEST_USER}" -- env HOME="${HOME_TEST}" /usr/libexec/amethystora-evidence-record verify vmlab
    check "what was shown is in it" grep -q vmlab-record "${HOME_TEST}/.local/share/amethystora/records/vmlab/sessions/1.log"

    "${CONFIG}" set WHILE_AWAY on
    check "the start is measured" systemctl start amethystora-boot-measure.service
    check "and kept" jq -e '.boot_id and .pcrs != null' /var/lib/amethystora/while-away/boot.json
    out="$(user_bus /usr/libexec/amethystora-while-away since "$(($(date +%s) - 600))")"
    jq -e '.lines | type == "array"' <<<"${out}" >/dev/null && ok "what happened is read" || not_ok "the helper" "${out}"
    "${CONFIG}" set WHILE_AWAY off

    usb_next '{"plug": ["stick"]}'
    continue_phase
fi

if [[ "${SUITE_PHASE}" == 2 ]]; then
    stick() { lsblk -dno PATH,SERIAL | awk '/VMLAB-STICK-1/ {print $1; exit}'; }
    wait_for 60 bash -c 'lsblk -dno SERIAL | grep -q VMLAB-STICK-1' || not_ok "the stick did not show up"
    DEV="$(stick)"
    MODEL="$(lsblk -dno MODEL "${DEV}" | sed 's/ *$//')"
    mkfs.vfat -I "${DEV}" >/dev/null && mkdir -p /run/vmlab-stick && mount "${DEV}" /run/vmlab-stick
    echo vmlab-secret-words >/run/vmlab-stick/secret.txt
    sync
    out="$(session_terminal "${SUDO[@]}" -- ame security erase "${DEV}")"
    [[ "${out}" == *mounted* ]] && ok "a mounted drive is refused" || not_ok "a mounted drive" "${out}"
    umount /run/vmlab-stick
    SYSTEM="$(lsblk -no PKNAME "$(findmnt -no SOURCE /sysroot | sed 's/\[.*//')" | head -n 1)"
    out="$(session_terminal "${SUDO[@]}" -- ame security erase "/dev/${SYSTEM}")"
    same "the system's drive is refused" "$([[ "${out}" == *"Type the drive"* ]] && echo asked || echo refused)" refused
    out="$(session_terminal "${SUDO[@]}" "model to erase it: " "${MODEL}"$'\r' "serial number: " "CK-1"$'\r' -- ame security erase "${DEV}")"
    status=$?
    same "the stick is erased" "${status}" 0
    same "its words are gone" "$(grep -c vmlab-secret-words "${DEV}")" 0
    check "a record is kept" jq -e '.method == "overwrite"' "${HOME_TEST}"/.local/share/amethystora/erase/*.json
    ((status == 0)) || not_ok "the erase" "${out}"
    rmdir /run/vmlab-stick
fi
finish
