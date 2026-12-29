#!/usr/bin/bash
# `ame security anti-fingerprint`: each level through amethystora-hardening against a stand-in /, what it writes and what the
# security watcher is told of it, the other switches it changes and how they go back (only to what they were, and only where nobody
# changed them since), a step that fails, an image built with it on, and the one Flatpak file two switches write.
set -uo pipefail
fail() { echo "FAIL: $*" >&2; exit 1; }

HARDENING=/usr/libexec/amethystora-hardening
HELPER=/usr/libexec/amethystora-anti-fingerprint
MAC=/usr/libexec/amethystora-mac
BROWSER=/usr/libexec/amethystora-browser-policy
SHARE=/usr/share/amethystora/hardening
IMAGE_ETC=/usr/etc
[[ -d "${IMAGE_ETC}" ]] || IMAGE_ETC=/etc
SANDBOX=flatpak/overrides/global
MARK='# Anti-fingerprinting (ame security anti-fingerprint), from here to the end'
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
R="${T}/root"
export AMETHYSTORA_HARDENING_ROOT="${R}" AMETHYSTORA_MAC_ROOT="${R}" AMETHYSTORA_BROWSER_ROOT="${R}" \
    AMETHYSTORA_SECURITY_NOTES="${T}/notes" AMETHYSTORA_SECURITY_CONF="${T}/security.conf"
STATE="${R}/var/lib/amethystora/anti-fingerprint-state"
IMAGE_STATE="${R}/usr/share/amethystora/anti-fingerprint/state"
fresh() { rm -rf "${R}"; mkdir -p "${R}/etc/amethystora"; }
set_to() { "${HARDENING}" set anti-fingerprint "$1" >"${T}/said" 2>&1; }
must() { set_to "$1" || fail "$2: $(cat "${T}/said")"; }
json() { "${HARDENING}" status --json | jq -r --arg n "$1" ".[] | select(.name == \$n) | $2"; }
# mac browser ipv6-privacy bluetooth-privacy countme firmware-metadata
settings() {
    local name out
    out="$("${MAC}" status) $("${BROWSER}" status fingerprint)"
    for name in ipv6-privacy bluetooth-privacy countme firmware-metadata; do
        out+=" $("${HARDENING}" is-on "${name}" && echo on || echo off)"
    done
    echo "${out}"
}
are() { [[ "$(settings)" == "$1" ]] || fail "$2: mac, browser, ipv6, bluetooth, countme and firmware are '$(settings)', not '$1'"; }
has() { [[ -f "${R}/etc/$1" ]] || fail "$2: no /etc/$1"; }
lacks() { [[ ! -e "${R}/etc/$1" ]] || fail "$2: /etc/$1 is there"; }
ENV=environment.d/95-amethystora-anti-fingerprint.conf
PROFILE=profile.d/95-amethystora-anti-fingerprint.sh
LOCATION=dconf/db/local.d/50-amethystora-anti-fingerprint
LOCK=dconf/db/local.d/locks/50-amethystora-anti-fingerprint
# Every file the watcher is told a switch writes is there, and is what it is told it holds; and so for the masks
managed_holds() {
    local rel kind
    while IFS=$'\t' read -r rel kind; do
        if [[ "${kind}" == mask ]]; then
            [[ "$(readlink "${R}/etc/${rel}")" == /dev/null ]] || fail "$1: ${rel} is said to be masked and is not"
        else
            cmp -s "${R}/etc/${rel}" <("${HARDENING}" expected "${rel}") || fail "$1: ${rel} is not what the watcher is told"
        fi
    done < <("${HARDENING}" managed)
}
managed() { grep -qxF -- "$1"$'\t'file <<<"$("${HARDENING}" managed)"; }

# --- 1. As the image ships it: off ----------------------------------------------------------------------------------

[[ "$(env -u AMETHYSTORA_HARDENING_ROOT "${HARDENING}" status --json | jq -r '.[] | select(.name == "anti-fingerprint") | .level')" == off ]] ||
    fail "the image ships the switch on"
fresh
[[ "$(json anti-fingerprint '[.state, .level, .default, .group, (.levels | join(" ")), .loosens] | join(",")')" == "off,off,off,system,off standard strict,false" ]] ||
    fail "the switch is described as $(json anti-fingerprint .)"
are "off off on on on on" "to begin with"
[[ "$("${HELPER}" status --json | jq -r '.level + " " + .blocker')" == "off off" ]] || fail "off is described as $("${HELPER}" status --json)"

# --- 2. Each level: what is written, and what is changed ---------------------------------------------------------------

must standard "standard"
[[ "$(json anti-fingerprint '.state + " " + .level')" == "on standard" ]] || fail "standard is read as $(json anti-fingerprint .)"
"${HARDENING}" is-on anti-fingerprint || fail "standard is not on, so the blocker would not start"
"${HARDENING}" is-on anti-fingerprint strict && fail "standard is strict"
are "on standard on on on on" "standard"
[[ "$(cat "${STATE}")" == $'standard mac off on\nstandard browser off standard' ]] || fail "standard recorded: $(cat "${STATE}")"
[[ "$(stat -c '%a %U' "${STATE}")" == "600 root" ]] || fail "the record can be read or changed by others"
has "${ENV}" standard; has "${PROFILE}" standard; lacks "${LOCATION}" standard; lacks "${LOCK}" standard
managed_holds "standard"
for rel in "${ENV}" "${PROFILE}" "${SANDBOX}"; do managed "${rel}" || fail "the watcher is not told of ${rel}"; done
grep -q CLAUDE_CODE "${R}/etc/${ENV}" && fail "standard has strict's variable"
# A login shell gets every variable, and no line of either file is anything but one
[[ "$(env -i /usr/bin/bash -c 'source "$1"; env' - "${R}/etc/${PROFILE}" | grep -v -e '^PWD=' -e '^SHLVL=' -e '^_=' -e '^OLDPWD=' | sort)" == "$(sort "${R}/etc/${ENV}")" ]] ||
    fail "a shell and a session get different variables"
grep -vqE '^[A-Z_]+=[a-z0-9]+$' "${R}/etc/${ENV}" && fail "a line of ${ENV} is not a variable"

must strict "strict"
[[ "$(json anti-fingerprint '.state + " " + .level')" == "on strict" ]] || fail "strict is read as $(json anti-fingerprint .)"
are "on strict on on off off" "strict"
[[ "$(cat "${STATE}")" == $'standard mac off on\nstandard browser off standard\nstrict browser standard strict\nstrict countme on off\nstrict firmware-metadata on off' ]] ||
    fail "strict recorded: $(cat "${STATE}")"
has "${LOCATION}" strict; has "${LOCK}" strict
grep -qx 'CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1' "${R}/etc/${ENV}" || fail "strict has not its variable"
managed_holds "strict"
for rel in "${LOCATION}" "${LOCK}"; do managed "${rel}" || fail "the watcher is not told of ${rel}"; done
# The account's location is off and cannot be turned on, read by dconf itself
if command -v dconf >/dev/null; then
    mkdir -p "${T}/dconf/profile" "${T}/dconf/db/local.d/locks" "${T}/home"
    cp "${R}/etc/${LOCATION}" "${T}/dconf/db/local.d/"
    cp "${R}/etc/${LOCK}" "${T}/dconf/db/local.d/locks/"
    dconf compile "${T}/dconf/db/local" "${T}/dconf/db/local.d" || fail "dconf cannot read the location's files"
    printf 'user-db:user\nfile-db:%s\n' "${T}/dconf/db/local" >"${T}/dconf/profile/test"
    [[ "$(HOME="${T}/home" XDG_CONFIG_HOME="${T}/home" DCONF_PROFILE="${T}/dconf/profile/test" dconf read /org/gnome/system/location/enabled)" == false ]] ||
        fail "location is not off for an account"
    [[ "$(HOME="${T}/home" XDG_CONFIG_HOME="${T}/home" DCONF_PROFILE="${T}/dconf/profile/test" dconf list-locks /org/gnome/system/location/)" == */location/enabled ]] ||
        fail "location is not locked"
fi

# --- 3. Down again, a level at a time and at once ----------------------------------------------------------------------

must standard "strict to standard"
are "on standard on on on on" "strict to standard"
[[ "$(cat "${STATE}")" == $'standard mac off on\nstandard browser off standard' ]] || fail "standard kept strict's lines: $(cat "${STATE}")"
lacks "${LOCATION}" "strict to standard"; lacks "${LOCK}" "strict to standard"
managed_holds "strict to standard"
must off "standard to off"
nothing_left() {
    are "off off on on on on" "$1"
    [[ ! -e "${STATE}" ]] || fail "$1: a record is left"
    lacks "${ENV}" "$1"; lacks "${PROFILE}" "$1"; lacks "${LOCATION}" "$1"; lacks "${LOCK}" "$1"; lacks amethystora/hardening-on "$1"
    cmp -s "${R}/etc/${SANDBOX}" "${IMAGE_ETC}/${SANDBOX}" || fail "$1: the Flatpak file is not the image's own, byte for byte"
    [[ -z "$("${HARDENING}" managed)" ]] || fail "$1: the watcher is told of $("${HARDENING}" managed)"
}
nothing_left "standard to off"
must strict "off to strict"
must strict "strict twice"
[[ "$(wc -l <"${STATE}")" == 5 ]] || fail "strict twice recorded twice: $(cat "${STATE}")"
must off "strict to off"
nothing_left "strict to off"
must off "off twice"
nothing_left "off twice"

# --- 4. What was already so is not recorded, and stays --------------------------------------------------------------------

fresh
"${MAC}" away >/dev/null
"${HARDENING}" set countme off
"${BROWSER}" fingerprint strict >/dev/null
must standard "over a person's own settings"
are "away strict on on off on" "a person's own settings under standard"
[[ ! -s "${STATE}" ]] || fail "what was already so was recorded: $(cat "${STATE}")"
must strict "over a person's own settings"
[[ "$(cat "${STATE}")" == 'strict firmware-metadata on off' ]] || fail "strict recorded: $(cat "${STATE}")"
must off "off over a person's own settings"
are "away strict on on off on" "a person's own settings after off"
# What was off before is off after
fresh
"${HARDENING}" set ipv6-privacy off
must standard "over a switch that was off"
are "on standard on on on on" "over a switch that was off"
must off "off"
are "off off off on on on" "a switch that was off before"

# --- 5. What a person changed since is theirs -------------------------------------------------------------------------------

fresh
must strict "strict"
"${MAC}" away >/dev/null
"${HARDENING}" set countme on
must standard "to standard after a change"
are "away standard on on on on" "a change of a person's under strict"
must off "to off after a change"
are "away off on on on on" "a change of a person's under standard"
[[ ! -e "${STATE}" ]] || fail "a line for what a person changed is left: $(cat "${STATE}")"

# --- 6. A step that fails is undone, with the ones before it, and says which ---------------------------------------------------

fresh
# No folder can be made where a file is: the browsers' policies cannot be written
mkdir -p "${R}/etc"
: >"${R}/etc/brave"
set_to standard && fail "a level that could not be reached whole was taken"
grep -q "browser could not be set to standard" "${T}/said" || fail "a failed step is not named: $(cat "${T}/said")"
grep -q "stays as it was: off" "${T}/said" || fail "what is left is not said: $(cat "${T}/said")"
[[ "$("${MAC}" status)" == off ]] || fail "the step before the one that failed was not undone"
[[ "$(json anti-fingerprint .level)" == off ]] || fail "the switch says $(json anti-fingerprint .level) after a level that failed"
lacks "${ENV}" "after a level that failed"
rm -f "${R}/etc/brave"
"${BROWSER}" fingerprint off >/dev/null
fresh
must standard "standard"
# Strict fails where the location's files cannot be written: standard stays, whole
: >"${R}/etc/dconf"
before="$(settings) $(cat "${STATE}")"
set_to strict && fail "a strict that could not be reached whole was taken"
grep -q "stays as it was: standard" "${T}/said" || fail "what is left is not said: $(cat "${T}/said")"
[[ "$(settings) $(cat "${STATE}")" == "${before}" ]] || fail "standard is not whole after a strict that failed: $(settings) $(cat "${STATE}")"
[[ "$(json anti-fingerprint .level)" == standard ]] || fail "a strict that failed left $(json anti-fingerprint .level)"
managed_holds "after a strict that failed"

# To standard fails after strict's settings were put back: strict is whole again, but for what a person changed under it
fresh
must strict "strict"
"${HARDENING}" set firmware-metadata on
"${MAC}" off >/dev/null
before="$(settings) $(cat "${STATE}")"
mv "${R}/etc/NetworkManager" "${T}/nm" 2>/dev/null
: >"${R}/etc/NetworkManager"
set_to standard && fail "a standard that could not be reached whole was taken"
grep -q "stays as it was: strict" "${T}/said" || fail "what is left is not said: $(cat "${T}/said")"
[[ "$(settings) $(cat "${STATE}")" == "${before}" ]] || fail "strict is not whole after a standard that failed: $(settings) $(cat "${STATE}"), not ${before}"
managed_holds "after a standard that failed"
rm -f "${R}/etc/NetworkManager"
must off "off after a standard that failed"
are "off off on on on on" "off after a standard that failed"

# Off gives every setting back also where one of its files cannot be
fresh
must strict "strict"
rm -rf "${R}/etc/flatpak"
: >"${R}/etc/flatpak"
set_to off && fail "an off that left something was not said to have"
grep -q "turn it off again" "${T}/said" || fail "what is left is not said: $(cat "${T}/said")"
are "off off on on on on" "an off with a file that could not be put back"
rm -f "${R}/etc/flatpak"
must off "off again"
nothing_left "off again"

# Two at once: the second waits, and nothing of the first is lost
for wait in 0.05 0.15 0.3 0.5; do
    must off "before two at once"
    "${HARDENING}" set anti-fingerprint strict >/dev/null 2>&1 &
    sleep "${wait}"
    must off "off while strict is set"
    wait $!
    [[ "$(json anti-fingerprint .level)" == off ]] || must off "off after both"
    are "off off on on on on" "off while strict was being set, ${wait} s in"
done

# --- 7. A record nobody should have written is not carried out -----------------------------------------------------------------

fresh
must standard "standard"
printf '%s\n' 'standard kernel strict $(touch /tmp/x)' 'nonsense' 'standard ../../x on off' >>"${STATE}"
must off "off with a damaged record"
are "off off on on on on" "a damaged record"

# --- 8. An image built with it on ----------------------------------------------------------------------------------------------

fresh
must strict "an image's build"
mkdir -p "${IMAGE_STATE%/*}"
mv "${STATE}" "${IMAGE_STATE}"
must standard "a machine of that image, to standard"
[[ "$(cat "${STATE}")" == $'standard mac off on\nstandard browser off standard' ]] || fail "the image's record was not used: $(cat "${STATE}")"
must off "a machine of that image, off"
are "off off on on on on" "a machine of that image, off"
[[ -f "${STATE}" && ! -s "${STATE}" ]] || fail "off left no empty record, so the image's would be used again"
"${MAC}" on >/dev/null
must off "off again"
are "on off on on on on" "off again, over an address switched on since"
"${MAC}" off >/dev/null
must standard "on again"
[[ "$(cat "${STATE}")" == $'standard mac off on\nstandard browser off standard' ]] || fail "on again recorded: $(cat "${STATE}")"
must off "off once more"

# The same with amethystora-image-policy itself, over copies of /etc, /usr and /var that are gone with their mount namespace, as a
# build has them: no running system, and the record in /usr. Where the test may not mount (a build's RUN), it is left out
build() {
    # shellcheck disable=SC2016 # for the shell of the namespace
    env -u AMETHYSTORA_HARDENING_ROOT -u AMETHYSTORA_MAC_ROOT -u AMETHYSTORA_BROWSER_ROOT unshare --mount --propagation private /usr/bin/bash -c '
        set -u
        mount -t tmpfs tmpfs "$1" || exit 99
        for dir in etc usr var; do
            mkdir -p "$1/$dir.up" "$1/$dir.work"
            mount -t overlay overlay -o "lowerdir=/$dir,upperdir=$1/$dir.up,workdir=$1/$dir.work" "/$dir" || exit 99
        done
        # A build has no running system, and this one may
        mkdir -p /run/systemd && mount -t tmpfs tmpfs /run/systemd || exit 99
        fail() { echo "$*"; exit 1; }
        mkdir "$1/policy"
        # The one that keeps what the others were comes last, whatever the order it is written in
        printf "anti-fingerprint strict\ncountme off\n" >"$1/policy/hardening"
        /usr/libexec/amethystora-image-policy "$1/policy" || fail "the policy was refused"
        record=/usr/share/amethystora/anti-fingerprint/state
        [[ "$(cat "$record")" == "$(printf "%s\n" "standard mac off on" "standard browser off standard" "strict browser standard strict" "strict firmware-metadata on off")" ]] ||
            fail "the build recorded: $(cat "$record")"
        [[ "$(stat -c %a "$record")" == 644 && ! -e /var/lib/amethystora/anti-fingerprint-state && ! -e /var/lib/amethystora/anti-fingerprint-files ]] || fail "the record of a build is not the image own"
        [[ -f /etc/brave/policies/managed/12-amethystora-fingerprint.json && -f /etc/profile.d/95-amethystora-anti-fingerprint.sh ]] || fail "the image lacks the files"
        # A second build on top of it, as an image from that image is, adds nothing twice
        /usr/libexec/amethystora-image-policy "$1/policy" || fail "the policy was refused over itself"
        [[ "$(grep -c "^\[Environment\]" /etc/flatpak/overrides/global)" == 1 && "$(wc -l <"$record")" == 4 ]] || fail "a second build adds to the first"
        # The machine of it: what the image has is its /usr/etc, and off takes all of the switch away and none of the rest
        [[ -d /usr/etc ]] || cp -a /etc /usr/etc
        mkdir -p /run/systemd/system
        systemctl() { [[ "$1" != is-active ]]; }; export -f systemctl
        /usr/libexec/amethystora-hardening set anti-fingerprint off || fail "off on a machine of that image"
        [[ "$(/usr/libexec/amethystora-mac status) $(/usr/libexec/amethystora-browser-policy status fingerprint)" == "off off" ]] || fail "off left the address or the browsers"
        /usr/libexec/amethystora-hardening is-on firmware-metadata || fail "off left firmware-metadata off"
        /usr/libexec/amethystora-hardening is-on countme && fail "off turned on what the policy turned off"
        grep -q "ame security anti-fingerprint" /etc/flatpak/overrides/global && fail "off left the Flatpak part of the image"
        cmp -s /etc/flatpak/overrides/global <(/usr/libexec/amethystora-hardening expected flatpak/overrides/global) || fail "the watcher is not told of the Flatpak file"
        /usr/libexec/amethystora-hardening managed | grep "^flatpak/overrides/global" >/dev/null || fail "the watcher is told nothing of the Flatpak file"
    ' build "$1"
}
if mkdir "${T}/build" && unshare --mount true 2>/dev/null; then
    build "${T}/build" >"${T}/said" 2>&1
    case $? in
        0) ;;
        99) echo "test-anti-fingerprint: no overlay can be mounted here, so the build itself is not tried" ;;
        *) fail "an image built with it: $(tail -n 5 "${T}/said")" ;;
    esac
fi

# --- 9. One Flatpak file, two switches -----------------------------------------------------------------------------------------

for base in "${IMAGE_ETC}/${SANDBOX}" "${SHARE}/flatpak-global-off"; do
    grep -qE '^\[(Environment|System Bus Policy)\]' <(sed "/^${MARK}\$/,\$d" "${base}") && fail "${base} has a group anti-fingerprint adds: merge them in flatpak_global"
done
fresh
G="${R}/etc/${SANDBOX}"
# Read as a key file reads it, which is how Flatpak does: no group twice, and every line in one
flatpak_reads() {
    python3 -I - "${G}" "$1" "$2" <<'PY' || fail "$3: $(cat "${G}")"
import configparser, sys
read = configparser.ConfigParser(interpolation=None, strict=True, delimiters=("=",))
read.optionxform = str
read.read(sys.argv[1])
sandbox, level = sys.argv[2], sys.argv[3]
assert ("org.freedesktop.Flatpak" in read["Session Bus Policy"] if read.has_section("Session Bus Policy") else False) == (sandbox == "on"), "app-sandbox"
bus = {name.rsplit(".", 1)[1]: value for name, value in read["System Bus Policy"].items()} if read.has_section("System Bus Policy") else {}
want = {"off": [], "standard": ["hostname1", "GeoClue2", "Avahi"], "strict": ["hostname1", "GeoClue2", "Avahi", "UDisks2", "NetworkManager"]}[level]
assert bus == dict.fromkeys(want, "none"), bus
assert read.has_section("Environment") == (level != "off")
assert level == "off" or read["Environment"]["DO_NOT_TRACK"] == "1"
PY
}
for order in "sandbox first" "anti-fingerprint first"; do
    for level in standard strict; do
        if [[ "${order}" == sandbox* ]]; then
            "${HARDENING}" set app-sandbox off || fail "app-sandbox off"
            flatpak_reads off off "app-sandbox off"
            must "${level}" "${level} with app-sandbox off"
        else
            must "${level}" "${level}"
            flatpak_reads on "${level}" "${level}"
            "${HARDENING}" set app-sandbox off || fail "app-sandbox off under ${level}"
        fi
        flatpak_reads off "${level}" "both, ${order}, ${level}"
        managed_holds "both, ${order}, ${level}"
        if [[ "${order}" == sandbox* ]]; then
            "${HARDENING}" set app-sandbox on || fail "app-sandbox on under ${level}"
            flatpak_reads on "${level}" "app-sandbox on under ${level}"
            must off "off"
        else
            must off "off with app-sandbox off"
            flatpak_reads off off "off with app-sandbox off"
            managed_holds "off with app-sandbox off"
            "${HARDENING}" set app-sandbox on || fail "app-sandbox on"
        fi
        cmp -s "${G}" "${IMAGE_ETC}/${SANDBOX}" || fail "with neither switch the image's file is not back (${order}, ${level})"
    done
done
command -v flatpak >/dev/null && for level in standard strict; do
    # Flatpak itself takes the file: what an app would be started with
    must "${level}" "${level}"
    mkdir -p "${T}/flatpak/overrides"
    cp "${G}" "${T}/flatpak/overrides/global"
    said="$(FLATPAK_SYSTEM_DIR="${T}/flatpak" flatpak override --system --show 2>&1)" || fail "flatpak cannot read the file: ${said}"
    grep -qx 'org.freedesktop.GeoClue2=none' <<<"${said}" || fail "flatpak does not take GeoClue2 away: ${said}"
    must off off
done

# An image's update: a file still as it was written follows the image, and one a person made theirs does not
fresh
must standard "before an update"
refresh() { "${HARDENING}" refresh >"${T}/said" 2>&1 || fail "$1: $(cat "${T}/said")"; }
sums() { (cd "${R}/etc" && sha256sum "${ENV}" "${PROFILE}" "${SANDBOX}"); }
before="$(sums)"
refresh "nothing to do"
[[ "$(sums)" == "${before}" ]] || fail "a refresh changed what no update did"
# As an older image wrote them: other content, and its sums kept
PLACED="${R}/var/lib/amethystora/anti-fingerprint-files"
echo OLD=1 >"${R}/etc/${ENV}"
echo '# an older one' >"${R}/etc/${SANDBOX}"
sums >"${PLACED}"
echo 'export MINE=1' >>"${R}/etc/${PROFILE}"
rm -f "${R}/etc/brave/policies/managed/12-amethystora-fingerprint.json"
refresh "after an update"
for rel in "${ENV}" "${SANDBOX}"; do cmp -s "${R}/etc/${rel}" <("${HARDENING}" expected "${rel}") || fail "${rel} is not brought up to the image"; done
grep -qx 'export MINE=1' "${R}/etc/${PROFILE}" || fail "a refresh wrote over what a person changed"
[[ -f "${R}/etc/brave/policies/managed/12-amethystora-fingerprint.json" ]] || fail "a browser's policy that was missing is not back"
must off "off after an update"
[[ ! -e "${PLACED}" ]] || fail "off left the sums"
refresh "off"
nothing_left "a refresh while off"

# --- 10. The pause, and what is said ---------------------------------------------------------------------------------------------

"${HELPER}" pause >/dev/null 2>&1 && fail "a pause began with the switch off"
must standard "standard"
"${HELPER}" pause >/dev/null || fail "pause"
"${HELPER}" paused || fail "a pause is not one"
[[ ! -x /usr/libexec/amethystora-dns-block || "$("${HELPER}" status --json | jq -r .blocker)" == paused ]] || fail "a pause is described as $("${HELPER}" status --json)"
"${HELPER}" resume >/dev/null || fail "resume"
"${HELPER}" paused && fail "a pause goes on after resume"
"${HELPER}" pause >/dev/null
must off "off while paused"
[[ ! -e "${R}/run/amethystora-dns-block/paused" ]] || fail "off left a pause, which the next start would find"
grep -q 'Trackers: not blocked' <<<"$("${HELPER}" status)" || fail "status, off, says $("${HELPER}" status)"

# A list written by hand: read however it is spelled, and only the name asked about changes
printf '%s\n' '# mine' 'Events.Example.com # why' 'other.example.org.' >"${R}/etc/amethystora/anti-fingerprint-block.txt"
[[ "$("${HELPER}" status --json | jq -c .blocked)" == '["events.example.com","other.example.org"]' ]] || fail "a list by hand is read as $("${HELPER}" status --json | jq -c .blocked)"
"${HELPER}" block third.example.net >/dev/null || fail "a name beside a list by hand"
[[ "$(cat "${R}/etc/amethystora/anti-fingerprint-block.txt")" == $'# mine\nEvents.Example.com # why\nother.example.org.\nthird.example.net' ]] ||
    fail "a list by hand became $(cat "${R}/etc/amethystora/anti-fingerprint-block.txt")"
"${HELPER}" reset events.example.com >/dev/null || fail "reset of a name by hand"
grep -qi 'events.example' "${R}/etc/amethystora/anti-fingerprint-block.txt" && fail "reset left a name written by hand"
rm -f "${R}/etc/amethystora/anti-fingerprint-block.txt"

# --- 11. What is refused, and the other switches' words as they were ----------------------------------------------------------------

for words in "anti-fingerprint high" "time standard" "package-cooldown standard" "anti-fingerprint standard more"; do
    # shellcheck disable=SC2086 # the words of a command
    "${HARDENING}" set ${words} >/dev/null 2>&1
    [[ $? -eq 64 ]] || fail "set ${words} is not refused as a mistake"
done
"${HELPER}" apply everything >/dev/null 2>&1
[[ $? -eq 64 ]] || fail "a level that is none was applied"
if setpriv --reuid=65534 --clear-groups true 2>/dev/null; then
    for words in "${HARDENING} set anti-fingerprint standard" "${HELPER} apply standard"; do
        # shellcheck disable=SC2086 # the words of a command
        setpriv --reuid=65534 --clear-groups ${words} >/dev/null 2>&1
        [[ $? -eq 77 ]] || fail "${words} is not refused without root"
    done
fi
"${HARDENING}" set kernel strict && [[ "$(json kernel .level)" == strict ]] || fail "kernel strict"
"${HARDENING}" set kernel standard && [[ "$(json kernel .level)" == standard ]] || fail "kernel standard"
"${HARDENING}" set package-cooldown on && [[ "$(json package-cooldown .level)" == on ]] || fail "package-cooldown on"
"${HARDENING}" set package-cooldown off
managed_holds "the other switches with a level"

echo "test-anti-fingerprint: ok"
