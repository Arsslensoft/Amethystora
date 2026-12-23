#!/usr/bin/bash
# The developer image's parts that are fetched or virtual (ame dev vm, record, tools, ame system try-image), in the test account's session:
# - on the base image each of them answers in one line that it belongs to the developer image, with 69;
# - on dx: a machine made from a disk opens a window, with a shared folder read-only and a network that does not reach this computer,
#   `list` says it runs, `stop` ends it, and nothing started for it stays (QEMU, passt, virtiofsd);
# - record says where it cannot work, or records; try-image refuses an unsigned image before anything is fetched.
# Nothing here downloads a disk: the machine starts from an empty one, which stops at the firmware.
# vmlab-paths: @sf/usr/libexec/amethystora-fetch @sf/usr/libexec/amethystora-dx-only @sf/usr/libexec/amethystora-image-signed @sf/*just/dev.just @sf/*just/system.just system_files/dx/usr/libexec/amethystora-dev-* system_files/dx/usr/libexec/amethystora-try-image*
source "$(dirname "$0")/lib.sh"

same() { if [[ "$2" == "$3" ]]; then ok "$1"; else not_ok "$1" "expected: $3" "found: $2"; fi; }
HOME_DIR="/var/home/${TEST_USER}"

wait_for 300 has_session || { not_ok "the test account has a session"; finish; }

if [[ ! -x /usr/libexec/amethystora-dev-vm ]]; then
    for command in "ame dev vm" "ame dev record -- true" "ame dev replay" "ame dev tools" "ame system try-image next"; do
        out="$(in_session "${command}" 2>&1)"
        code=$?
        [[ "${code}" != 0 && "${out}" == *"developer image"* ]] && ok "${command} says it belongs to the developer image" ||
            not_ok "${command} says it belongs to the developer image" "${code}: ${out}"
    done
    skip "the virtual machines: developer image only"
    finish
fi

# --- Fetching: listed, nothing downloaded --------------------------------------------------------------------------------
LIST="$(in_session ame dev tools list --json)"
jq -e 'any(.[]; .name == "tools") and any(.[]; .name == "vm-fedora") and all(.[]; .state == "not here")' <<<"${LIST}" >/dev/null &&
    ok "the programs a feature may fetch, none fetched" || not_ok "the programs a feature may fetch, none fetched" "${LIST}"
out="$(in_session ame dev tools fetch tools 2>&1)"
same "with no terminal nothing is downloaded" "$?" 3

# --- try-image and record ------------------------------------------------------------------------------------------------
out="$(in_session ame system try-image docker.io/library/alpine:latest 2>&1)"
[[ $? != 0 && "${out}" == *"takes signed images only"* ]] && ok "an unsigned image is refused" || not_ok "an unsigned image is refused" "${out}"
out="$(in_session ame dev record -- /usr/bin/true 2>&1)"
[[ -n "${out}" ]] && ok "record records or says why not: $(tail -n 1 <<<"${out}" | cut -c1-150)" || not_ok "record says nothing"

# --- A machine -------------------------------------------------------------------------------------------------------------
if [[ ! -w /dev/kvm ]]; then
    skip "this guest has no /dev/kvm: a machine inside it cannot start"
    finish
fi
runuser -u "${TEST_USER}" -- mkdir -p "${HOME_DIR}/vmshare"
runuser -u "${TEST_USER}" -- truncate -s 64M "${HOME_DIR}/empty.raw"
# The helper makes it; `ame dev vm new` would also open it and hold until the window closes, so it is started on its own below
check "a machine from a disk, with a shared folder" in_session /usr/libexec/amethystora-dev-vm new labbox \
    --disk "${HOME_DIR}/empty.raw" --share "${HOME_DIR}/vmshare"
begun="$(date '+%F %T')"
user_bus systemd-run --user --collect --unit=amethystora-test-vm --quiet -- /usr/libexec/amethystora-dev-vm start labbox
if wait_for 60 pgrep -u "${TEST_USER}" -f 'qemu-system-x86_64 -name labbox'; then
    ok "the machine runs in a window"
    pgrep -u "${TEST_USER}" -af passt | grep -q -- '--map-host-loopback none' && ok "its network does not reach this computer" ||
        not_ok "its network does not reach this computer" "$(pgrep -u "${TEST_USER}" -af passt)"
    pgrep -u "${TEST_USER}" -af -- '--inside-network' | grep -q . && ok "in a namespace of its own, closed to this computer's addresses" ||
        not_ok "in a namespace of its own, closed to this computer's addresses" "$(pgrep -u "${TEST_USER}" -af 'pasta|passt')"
    pgrep -u "${TEST_USER}" -af virtiofsd | grep -q -- '--readonly' && ok "the folder is shared read-only" || not_ok "the folder is shared read-only"
    in_session /usr/libexec/amethystora-dev-vm list --json | jq -e '.[] | select(.name == "labbox") | .running' >/dev/null &&
        ok "list says it runs" || not_ok "list says it runs"
    # A program that crashed is still listed while its memory is written out, so the crash itself is looked for
    sleep 10
    crashed="$(coredumpctl --no-pager list --since "${begun}" /usr/bin/qemu-system-x86_64 2>/dev/null)"
    [[ -z "${crashed}" ]] && user_bus systemctl --user is-active --quiet amethystora-test-vm && ok "its window stays open" ||
        not_ok "its window stays open" "${crashed}" "$(user_bus journalctl --user -u amethystora-test-vm --no-pager -n 12 -o cat 2>&1)"
    check "stop ends it" in_session ame dev vm stop labbox
    wait_for 30 bash -c "! pgrep -u ${TEST_USER} -f 'qemu-system-x86_64|passt --foreground|--inside-network|virtiofsd --socket-path'" &&
        ok "nothing started for it stays" || not_ok "nothing started for it stays" "$(pgrep -u "${TEST_USER}" -af 'qemu|passt|virtiofsd')"
else
    not_ok "the machine runs in a window" "$(user_bus journalctl --user -u amethystora-test-vm --no-pager -n 30 2>&1)"
fi
check "remove takes the machine away" in_session ame dev vm remove labbox
rm -rf "${HOME_DIR}/vmshare" "${HOME_DIR}/empty.raw"
finish
