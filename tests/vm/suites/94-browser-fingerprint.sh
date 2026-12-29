#!/usr/bin/bash
# The browsers' part of anti-fingerprinting (amethystora-browser-policy fingerprint): each level read back from a running Firefox
# through Marionette (its policies, what it could not apply, the preferences it locked) and from a page it shows, whose own script says
# what a site sees; and the watcher and the policy folders, which are as empty as the image ships them once it is off.
# vmlab-paths: @sf/usr/libexec/amethystora-browser-policy @sf/usr/share/amethystora/browser-policy/*
source "$(dirname "$0")/lib.sh"

HOME_DIR="/var/home/${TEST_USER}"
H=/usr/libexec/amethystora-browser-policy
WATCH_STATUS=/var/lib/amethystora/security/status.json
STATE=/var/lib/vmlab-tests/94-browser-fingerprint
SUITES="$(dirname "$0")"
mkdir -p "${STATE}"
SERIAL=0

if ! getent passwd "${TEST_USER}" >/dev/null; then
    skip "no account ${TEST_USER} (10-account.sh)"
    finish
fi
ZONE="$(timedatectl show -p Timezone --value)"
# A time zone that is not UTC, or strict could not be told from off
timedatectl set-timezone Asia/Tokyo
trap 'timedatectl set-timezone "${ZONE:-UTC}"' EXIT

new_drift() {
    systemctl start amethystora-security-watch.service
    jq -r '.drift // [] | .[] | "\(.change) \(.path)"' "${WATCH_STATUS}" | grep -vxF -f "${STATE}/drift.base" || true
}
watcher_accepts() {
    local drift
    drift="$(new_drift)"
    if [[ -z "${drift}" ]]; then ok "the security watcher accepts what was written ($1)"; else not_ok "the security watcher sees drift ($1)" "${drift}"; fi
}
security_on WATCHER
: >"${STATE}/drift.base"
new_drift >"${STATE}/drift.base"

# What a Firefox that has just started on a new profile makes of its policies, and what a page in it sees, as one JSON object
firefox_says() {
    local profile="${HOME_DIR}/vmlab-ff-fingerprint-$((++SERIAL))" out status=0
    pkill -u "${TEST_USER}" -x firefox || true
    # An account whose desktop is dark, which a site may follow at every level
    as_user "mkdir -p ${profile} && echo 'user_pref(\"ui.systemUsesDarkTheme\", 1);' >${profile}/user.js && (MOZ_REMOTE_ALLOW_SYSTEM_ACCESS=1 nohup firefox --headless --no-remote --marionette --remote-allow-system-access \
        --profile ${profile} about:blank >${profile}/out.log 2>&1 &)"
    out="$(python3 "${SUITES}/marionette.py" 2828 fingerprint 2>&1)" || status=1
    pkill -u "${TEST_USER}" -x firefox || true
    wait_for 30 bash -c "! pgrep -u ${TEST_USER} -x firefox"
    echo "${out}"
    return "${status}"
}
# says WHAT JSON FILTER
says() { if jq -e "$3" <<<"$2" >/dev/null 2>&1; then ok "$1"; else not_ok "$1" "$2"; fi; }

check "the browsers' level is off as the image ships" test "$("${H}" status fingerprint)" == off
off="$(firefox_says)" || not_ok "Firefox answers with no policy" "${off}"
echo "# off: ${off}"
says "off, a site sees this computer's time zone" "${off}" '.page.zone == "Asia/Tokyo"'
says "...and location, and gamepads" "${off}" '.page.geolocation and .page.gamepads'
says "...and that the desktop is dark" "${off}" '.page.dark == true'

check "fingerprint standard" "${H}" fingerprint standard
standard="$(firefox_says)" || not_ok "Firefox answers at standard" "${standard}"
echo "# standard: ${standard}"
says "Firefox took every policy of standard (about:policies has no error)" "${standard}" '.failed != true and .errors == []'
says "...protection against fingerprinting is on, everywhere, and locked" "${standard}" \
    '.prefs["privacy.fingerprintingProtection"] == {value: true, locked: true} and .prefs["privacy.fingerprintingProtection.pbmode"] == {value: true, locked: true}'
says "...sites are told not to sell or share data" "${standard}" '.page.gpc == true and .prefs["privacy.globalprivacycontrol.enabled"].locked'
says "...and a site still sees the time zone, location and gamepads" "${standard}" '.page.zone == "Asia/Tokyo" and .page.geolocation and .page.gamepads'
says "...and calls can be made" "${standard}" '.page.rtc and .page.signaling == "have-local-offer"'
watcher_accepts "standard"

check "fingerprint strict" "${H}" fingerprint strict
strict="$(firefox_says)" || not_ok "Firefox answers at strict" "${strict}"
echo "# strict: ${strict}"
says "Firefox took every policy of strict" "${strict}" '.failed != true and .errors == []'
says "...every protection is on but the one that hides dark mode" "${strict}" \
    '.prefs["privacy.fingerprintingProtection.overrides"] == {value: "+AllTargets,-CSSPrefersColorScheme", locked: true}'
says "...so a site still follows the dark desktop" "${strict}" '.page.dark == true'
says "...a site sees UTC" "${strict}" '.page.offset == 0 and .page.zone != "Asia/Tokyo"'
says "...no location and no gamepads" "${strict}" '(.page.geolocation or .page.gamepads) | not'
says "...and a call can be made, with no address of this network in it" "${strict}" \
    '.page.rtc and .page.signaling == "have-local-offer" and ([.page.candidates[]? | select(test("typ host"))] == [])'
check "Chromium's family has strict's own file" bash -c \
    'for d in /etc/brave /etc/opt/chrome /etc/opt/edge /etc/chromium; do jq -e ".WebRtcIPHandling == \"disable_non_proxied_udp\" and .DefaultGeolocationSetting == 2" "$d/policies/managed/12-amethystora-fingerprint.json" || exit 1; done'
watcher_accepts "strict"

check "privacy on beside it" "${H}" privacy on
both="$(firefox_says)" || not_ok "Firefox answers with two parts" "${both}"
says "Firefox applies both parts" "${both}" '(.policies | index("DisableTelemetry") and index("EnableTrackingProtection")) and .errors == [] and .page.offset == 0'
check "privacy off again" "${H}" privacy off

check "fingerprint off" "${H}" fingerprint off
check "no policy file or folder is left" bash -c \
    '! find /etc/firefox /etc/brave /etc/chromium /etc/opt/chrome /etc/opt/edge \( -name policies -o -name "*amethystora*" \) 2>/dev/null | grep .'
after="$(firefox_says)" || not_ok "Firefox answers once it is off" "${after}"
says "Firefox is as Fedora builds it again" "${after}" '.page.zone == "Asia/Tokyo" and .page.geolocation and (.prefs["privacy.fingerprintingProtection"].locked | not)'
watcher_accepts "off"
rm -rf "${HOME_DIR}"/vmlab-ff-fingerprint-*
finish
