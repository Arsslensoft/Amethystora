#!/usr/bin/bash
# amethystora-usb, against a stand-in usbguard and systemctl: what `list` reads of USBGuard's devices and rules, that a
# change happens only in `on` and only for the device the number and hash both name, that a hub is never blocked, that
# `forget` takes away every rule of a device, and that nothing changes without root. Allowing a device asks for the password
# every time (audit 2026-12-26, R-4): kept, it would be GNOME Shell's process's, and any launcher's that it starts.
#
#   test-usb.sh [HELPER [POLICY]]

set -euo pipefail

USB="${1:-/usr/libexec/amethystora-usb}"
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
POLICY="${2:-/usr/share/polkit-1/actions/org.amethystora.usb.policy}"
mkdir -p "${T}/bin"
export PATH="${T}/bin:${PATH}" AMETHYSTORA_USB_TEST=1 STATE="${T}"
unset PKEXEC_UID AMETHYSTORA_USB_ADMINS

fail() { echo "test-usb: $*" >&2; exit 1; }

[[ "$(sed -n '/<action id="org.amethystora.usb.allow">/,/<\/action>/s/.*<allow_active>\(.*\)<\/allow_active>.*/\1/p' "${POLICY}")" == auth_admin ]] ||
    fail "the password for allowing a device is kept, or not asked for"

cat >"${T}/bin/systemctl" <<'EOF'
#!/usr/bin/bash
[[ "$1" == is-enabled ]] || exit 1
case "$2" in
    usbguard.service) cat "${STATE}/guard" ;;
    usbguard-dbus.service) cat "${STATE}/bus" ;;
esac
EOF
# Its devices and rules are files; a change is written to calls
cat >"${T}/bin/usbguard" <<'EOF'
#!/usr/bin/bash
case "$1" in
    list-devices) cat "${STATE}/devices" ;;
    list-rules) cat "${STATE}/rules" ;;
    allow-device | block-device | remove-rule) echo "$*" >>"${STATE}/calls" ;;
    *) exit 1 ;;
esac
EOF
chmod +x "${T}/bin/systemctl" "${T}/bin/usbguard"

HUB_HASH="jEP/6WzviqdJ5VSeTUY8PatCNBKeaREvo2OqdplND/o="
KEYB_HASH="kbdKBDkbdKBDkbdKBDkbdKBDkbdKBDkbdKBDkbdKBD0="
STICK_HASH="stkSTKstkSTKstkSTKstkSTKstkSTKstkSTKstkS+0="
GONE_HASH="gonGONgonGONgonGONgonGONgonGONgonGONgonGON0="
cat >"${T}/devices" <<EOF
1: allow id 1d6b:0002 serial "0000:00:14.0" name "xHCI Host Controller" hash "${HUB_HASH}" parent-hash "x" via-port "usb1" with-interface 09:00:00 with-connect-type ""
4: allow id 046d:c31c serial "" name "USB Keyboard" hash "${KEYB_HASH}" parent-hash "${HUB_HASH}" via-port "1-2" with-interface { 03:01:01 03:00:00 } with-connect-type "hotplug"
9: block id 0781:5581 serial "4C53\\"0001" name "Visit https://a.b/c\\x20now" hash "${STICK_HASH}" parent-hash "${HUB_HASH}" via-port "1-3" with-interface { 08:06:50 03:01:01 } with-connect-type "hotplug"
EOF
cat >"${T}/rules" <<EOF
1: allow id 1d6b:0002 serial "0000:00:14.0" name "xHCI Host Controller" hash "${HUB_HASH}" with-interface 09:00:00
2: allow id 046d:c31c serial "" name "USB Keyboard" hash "${KEYB_HASH}" with-interface one-of { 03:01:01 03:00:00 }
3: allow id 1050:0407 serial "" name "YubiKey" hash "${GONE_HASH}" with-interface { 03:00:00 0b:00:00 }
7: allow id 1050:0407 serial "" name "YubiKey" hash "${GONE_HASH}" with-interface { 03:00:00 0b:00:00 }
8: allow id *:* label "by hand"
EOF
echo enabled >"${T}/guard"
echo masked >"${T}/bus"

[[ "$("${USB}" mode)" == on ]] || fail "masked D-Bus service is on"
echo enabled >"${T}/bus"
[[ "$("${USB}" mode)" == locked ]] || fail "unmasked D-Bus service is locked"
[[ "$("${USB}" list | jq -r '.mode + " " + (.devices | length | tostring)')" == "locked 0" ]] || fail "locked lists nothing"
"${USB}" allow 9 "${STICK_HASH}" 2>/dev/null && fail "allowed in locked"
echo disabled >"${T}/guard"
[[ "$("${USB}" mode)" == off ]] || fail "disabled is off"
echo enabled >"${T}/guard"
echo masked >"${T}/bus"

LIST="$("${USB}" list)"
jq -e '.mode == "on" and .others == 1 and .error == "" and (.devices | length) == 4' <<<"${LIST}" >/dev/null || fail "list: ${LIST}"
jq -e '.devices[0] | .root_hub and .hub and .id == "1" and .plugged' <<<"${LIST}" >/dev/null || fail "root hub: ${LIST}"
jq -e '.devices[1] | .kinds == ["keyboard", "input"] and .target == "allow" and .remembered and .port == "1-2" and .vendor == "046d" and .product == "c31c"' \
    <<<"${LIST}" >/dev/null || fail "keyboard: ${LIST}"
# A name that reads as a link is not one, and a quote and \x20 in a string are read as USBGuard writes them
jq -e '.devices[2] | .kinds == ["storage", "keyboard"] and .target == "block" and (.remembered | not) and .serial == "4C53\"0001" and .name == "Visit https: a.b c now" and (.hub | not)' \
    <<<"${LIST}" >/dev/null || fail "stick: ${LIST}"
jq -e '.devices[3] | .id == "" and (.plugged | not) and .remembered and .kinds == ["input", "smartcard"] and .name == "YubiKey"' \
    <<<"${LIST}" >/dev/null || fail "remembered: ${LIST}"

# `list` asks no password, so through pkexec what is remembered and not plugged in, and the count of the rules written
# by hand, go to administrators only (audit 2026-12-23, E-1). The stand-in's administrators are first wheel, which
# `nobody` is not in, then the group of `nobody`'s own
plugged_only() { jq -e '.mode == "on" and .others == 0 and (.devices | length) == 3 and all(.devices[]; .plugged)' <<<"$1" >/dev/null; }
LIST="$(PKEXEC_UID="$(id -u nobody)" "${USB}" list)"
plugged_only "${LIST}" || fail "an account that is no administrator was told what is remembered: ${LIST}"
LIST="$(PKEXEC_UID=4294967000 "${USB}" list)"
plugged_only "${LIST}" || fail "an account that cannot be looked up was told what is remembered: ${LIST}"
LIST="$(PKEXEC_UID="$(id -u nobody)" AMETHYSTORA_USB_ADMINS="$(id -gn nobody)" "${USB}" list)"
jq -e '.others == 1 and (.devices | length) == 4' <<<"${LIST}" >/dev/null || fail "an administrator was not told what is remembered: ${LIST}"
LIST="$(PKEXEC_UID=0 "${USB}" list)"
jq -e '.others == 1 and (.devices | length) == 4' <<<"${LIST}" >/dev/null || fail "root was not told what is remembered: ${LIST}"

: >"${T}/calls"
"${USB}" allow 9 "${STICK_HASH}" || fail "allow"
"${USB}" block 4 "${KEYB_HASH}" || fail "block"
[[ "$(cat "${T}/calls")" == $'allow-device -p 9\nblock-device -p 4' ]] || fail "calls: $(cat "${T}/calls")"
: >"${T}/calls"
# A number that no longer stands for that device, a hub, a bad hash, a bad number: nothing
"${USB}" allow 4 "${STICK_HASH}" 2>/dev/null && fail "allowed by the wrong number"
"${USB}" allow 12 "${STICK_HASH}" 2>/dev/null && fail "allowed what is not plugged in"
code=0
"${USB}" block 1 "${HUB_HASH}" 2>/dev/null || code=$?
[[ "${code}" == 78 ]] || fail "blocked a root hub (${code})"
code=0
"${USB}" allow 9 'x;rm' 2>/dev/null || code=$?
[[ "${code}" == 64 ]] || fail "took a bad hash (${code})"
code=0
"${USB}" allow '9 ' "${STICK_HASH}" 2>/dev/null || code=$?
[[ "${code}" == 64 ]] || fail "took a bad number (${code})"
[[ ! -s "${T}/calls" ]] || fail "changed: $(cat "${T}/calls")"

"${USB}" forget "${GONE_HASH}" || fail "forget"
[[ "$(cat "${T}/calls")" == $'remove-rule 3\nremove-rule 7' ]] || fail "forget calls: $(cat "${T}/calls")"
: >"${T}/calls"
"${USB}" forget "${STICK_HASH}" 2>/dev/null && fail "forgot what was not remembered"

# Not root, and not the suite: nothing is listed or changed
if [[ "$(id -u)" != 0 ]]; then
    AMETHYSTORA_USB_TEST='' "${USB}" list >/dev/null 2>&1 && fail "listed as $(id -un)"
    AMETHYSTORA_USB_TEST='' "${USB}" allow 9 "${STICK_HASH}" 2>/dev/null && fail "allowed as $(id -un)"
    AMETHYSTORA_USB_TEST='' "${USB}" forget "${GONE_HASH}" 2>/dev/null && fail "forgot as $(id -un)"
fi
[[ ! -s "${T}/calls" ]] || fail "changed: $(cat "${T}/calls")"
"${USB}" frobnicate 2>/dev/null && fail "took an unknown word"

echo "test-usb: fine"
