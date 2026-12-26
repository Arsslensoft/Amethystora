#!/usr/bin/bash
# The hold on network adapters plugged in while every screen is locked (ame security adapter-hold), for 20-tests.sh and
# CI: amethystora-adapter-hold against stand-ins for logind's sessions, the lock state, sysfs, nmcli and udevadm, and the
# udev rules read by udev itself. Nothing on the machine running it is touched.
#
#   test-adapter-hold.sh [ROOT]     ROOT holds usr/libexec and usr/lib/udev, the image's by default
set -euo pipefail

ROOT="${1:-}"
HELPER="${ROOT}/usr/libexec/amethystora-adapter-hold"
RULES="${ROOT}/usr/lib/udev/rules.d/86-amethystora-adapter-hold.rules"
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
fail() { echo "test-adapter-hold: $*" >&2; exit 1; }

export AMETHYSTORA_ADAPTER_HOLD_STATE="${T}/run" AMETHYSTORA_ADAPTER_KNOWN="${T}/lib/known" \
    AMETHYSTORA_SESSIONS="${T}/sessions" AMETHYSTORA_SYS_NET="${T}/net" AMETHYSTORA_SYS="${T}/sys"
mkdir -p "${T}/bin" "${T}/sessions" "${T}/net"
# The lock state logind would answer: the file named after the session holds true, false, or nothing to fail
cat >"${T}/bin/busctl" <<'STUB'
#!/usr/bin/sh
for a in "$@"; do case "$a" in /org/freedesktop/login1/session/*) s="${a##*/}" ;; esac; done
[ -r "${T_LOCKS}/$s" ] || exit 1
echo "b $(cat "${T_LOCKS}/$s")"
STUB
cat >"${T}/bin/nmcli" <<'STUB'
#!/usr/bin/sh
echo "$*" >>"${T_LOG}"
STUB
cat >"${T}/bin/logger" <<'STUB'
#!/usr/bin/sh
echo "$*" >>"${T_JOURNAL}"
STUB
cat >"${T}/bin/udevadm" <<'STUB'
#!/usr/bin/sh
[ "$1" != trigger ] || { echo "udevadm $*" >>"${T_LOG}"; exit 0; }
for a in "$@"; do case "$a" in --path=*) p="${a#--path=}" ;; esac; done
cat "$p/properties" 2>/dev/null
STUB
chmod +x "${T}/bin/"*
export PATH="${T}/bin:${PATH}" T_LOCKS="${T}/locks" T_LOG="${T}/nmcli.log" T_JOURNAL="${T}/journal"
mkdir -p "${T_LOCKS}"

session() { # ID CLASS TYPE REMOTE [STATE]
    printf '# This is private data. Do not parse.\nUID=1000\nSTATE=%s\nREMOTE=%s\nCLASS=%s\nTYPE=%s\n' \
        "${5:-active}" "$4" "$2" "$3" >"${T}/sessions/$1"
}
lock() { echo "$2" >"${T_LOCKS}/$1"; }
reset() { rm -rf "${T}/sessions" "${T_LOCKS}" "${T}/run" "${T}/lib"; mkdir -p "${T}/sessions" "${T_LOCKS}" "${T}/run"; : >"${T}/run/armed"; }
ADDRESS=00:e0:4c:68:00:01
# The port the adapter is on, another one where AT says
USB=/devices/pci0000:00/0000:00:14.0/usb2/2-4/2-4:1.0
add() { IFINDEX="${1:-7}" DEVPATH="${AT:-${USB}}/net/eth0" ID_VENDOR_ID="${VENDOR:-0bda}" ID_MODEL_ID="${PRODUCT:-8153}" \
    ID_MODEL="${MODEL:-USB_10/100/1000_LAN}" "${HELPER}" add "${2:-${ADDRESS}}"; }
gone() { IFINDEX="${1:-7}" "${HELPER}" gone; }

# Nothing is held before start-up is over
reset
rm "${T}/run/armed"
session 2 user wayland 0
lock _32 true
[[ -z "$(add)" ]] || fail "held before start-up is over"

reset
[[ -z "$(add)" ]] || fail "held with nothing on screen: a server would never get it back"
session c1 greeter wayland 0
[[ "$(add)" == NM_UNMANAGED=1 ]] || fail "not held at the login screen"

# A locked session holds it; the record says it is new
reset
session 2 user wayland 0
lock _32 true
[[ "$(add)" == NM_UNMANAGED=1 ]] || fail "not held while locked"
read -r known id label <"${T}/run/held/7" || fail "no record of the held adapter"
[[ "${known}" == 0 && "${id}" == "0bda:8153:${ADDRESS}" ]] || fail "the record: $(cat "${T}/run/held/7")"
[[ "$(stat -c %a "${T}/run/held/7")" == 644 ]] || fail "the shell cannot read the record"
# Unlocked, it is not held, and it is known from then on
lock _32 false
rm -rf "${T}/run/held"
[[ -z "$(add)" ]] || fail "held while unlocked"
TODAY=$((EPOCHSECONDS / 86400))
grep -qx "0bda:8153:${ADDRESS} ${TODAY}" "${T}/lib/known" || fail "an adapter used while unlocked is not remembered"
lock _32 true
add >/dev/null
read -r known _ <"${T}/run/held/7"
[[ "${known}" == 1 ]] || fail "a known adapter held is not marked known"

# Another session unlocked, a text console logged in, or an SSH session: only what is at the machine counts
session 3 user x11 0
lock _33 false
[[ -z "$(add)" ]] || fail "held while another screen is unlocked"
rm "${T}/sessions/3"
session 4 user tty 0
[[ -z "$(add)" ]] || fail "held with a text console logged in"
rm "${T}/sessions/4"
session 5 user tty 1
session 6 user wayland 0 closing
lock _36 false
[[ "$(add)" == NM_UNMANAGED=1 ]] || fail "an SSH session or a closing one counted as somebody at the machine"

# Where the lock cannot be told, the adapter is used and the report is told
rm "${T_LOCKS}/_32" "${T}/sessions/5" "${T}/sessions/6"
[[ -z "$(add)" && -e "${T}/run/failed" ]] || fail "held, or nothing said, when the lock could not be told"

# Hostile input: a bad address or index holds nothing; a device's name keeps only plain characters and 60 of them
reset
session 2 user wayland 0
lock _32 true
[[ -z "$(add 7 'zz:zz')" && -z "$(add 7 $'00:e0:4c:68:00:01\nx')" && -z "$(add ../x)" && -z "$(add ' ')" ]] ||
    fail "held on a bad address or index"
MODEL=$'\e]0;x\a$(reboot)<b>'"$(printf 'A%.0s' {1..200})" add >/dev/null
read -r _ _ label <"${T}/run/held/7"
[[ "${label}" =~ ^[A-Za-z0-9\ .()+-]{1,60}$ ]] || fail "the label: ${label@Q}"
# The journal gets the name of a held adapter, for the "while you were away" notice, and never its address
grep -q '^-t amethystora-adapter-hold -- ' "${T_JOURNAL}" || fail "a held adapter is not in the journal"
grep -q "${ADDRESS}" "${T_JOURNAL}" && fail "the journal has the adapter's address"

# Letting go: only a held adapter, by a plain name, and it is remembered
mkdir -p "${T}/net/enx7" "${T}/net/enp2s0"
echo 7 >"${T}/net/enx7/ifindex"
echo 2 >"${T}/net/enp2s0/ifindex"
for name in '' -x 'enx7 managed no' '../enx7' enp2s0 nothing 'aaaaaaaaaaaaaaaaaaaa'; do
    "${HELPER}" release "${name}" 2>/dev/null && fail "released ${name@Q}"
done
[[ ! -e "${T_LOG}" ]] || fail "nmcli ran for a refused release: $(cat "${T_LOG}")"
"${HELPER}" release enx7
grep -qx 'device set enx7 managed yes' "${T_LOG}" || fail "release: $(cat "${T_LOG}" 2>/dev/null)"
grep -qx "udevadm trigger --action=change ${T}/net/enx7" "${T_LOG}" || fail "udev keeps NM_UNMANAGED of a released adapter"
[[ ! -e "${T}/run/held/7" ]] && grep -q ":${ADDRESS} " "${T}/lib/known" || fail "a released adapter is not remembered"
# ...the net guard's verb is the same release
grep -qxF 'exec /usr/libexec/amethystora-adapter-hold release "$@"' "${ROOT}/usr/lib/amethystora/net-guard/verbs/hold-release" ||
    fail "the hold-release verb"
# The switch going off lets go of every one
add >/dev/null
: >"${T_LOG}"
"${HELPER}" release-all
grep -qx 'device set enx7 managed yes' "${T_LOG}" && [[ ! -e "${T}/run/held/7" && ! -e "${T}/run/armed" ]] || fail "release-all"
[[ ! -e "${T}/lib/known" ]] || fail "the switch going off keeps the list of adapters: $(cat "${T}/lib/known")"

# Back at once: an adapter that went while in use and returns to its port within seconds is not held, so that a driver
# reset or a dock does not cut off who reaches the machine through it. Each condition that is not met holds it
went() { # in use on interface 7, then, the screen locked, unplugged
    reset
    session 2 user wayland 0
    lock _32 false
    add 7 >/dev/null
    lock _32 true
    gone 7
}
RECORD="${T}/run/gone/0bda:8153:${ADDRESS}"
went
[[ -z "$(add 8)" && ! -e "${T}/run/held/8" ]] || fail "held, back at once on its port after going while in use"
[[ "$(add 9)" == NM_UNMANAGED=1 ]] || fail "one removal let two adapters through"
reset
session 2 user wayland 0
lock _32 true
add 7 >/dev/null
gone 7
[[ ! -e "${RECORD}" && ! -e "${T}/run/held/7" && ! -e "${T}/run/here/7" ]] || fail "a held adapter unplugged leaves a file"
[[ "$(add 8)" == NM_UNMANAGED=1 ]] || fail "not held, though it was held when it went"
went
echo "$((BASH_MONOSECONDS - 10)) ${USB}" >"${RECORD}"
[[ -z "$(add 8)" ]] || fail "held, back after 10 seconds"
went
echo "$((BASH_MONOSECONDS - 15)) ${USB}" >"${RECORD}"
[[ "$(add 8)" == NM_UNMANAGED=1 ]] || fail "not held, back after 15 seconds"
went
[[ "$(AT="${USB%2-4*}2-3/2-3:1.0" add 8)" == NM_UNMANAGED=1 ]] || fail "not held on another port"
went
[[ "$(VENDOR=0b95 add 8)" == NM_UNMANAGED=1 ]] || fail "not held with another maker"
went
[[ "$(PRODUCT=8156 add 8)" == NM_UNMANAGED=1 ]] || fail "not held with another model"
went
[[ "$(add 8 00:e0:4c:68:00:02)" == NM_UNMANAGED=1 ]] || fail "not held with another address"
# Only its own removal counts: a second adapter of the kind, plugged in with the first still there
reset
session 2 user wayland 0
lock _32 false
add 7 >/dev/null
lock _32 true
[[ "$(add 8)" == NM_UNMANAGED=1 ]] || fail "not held, though nothing was unplugged"
# One let go by the shell is in use too
mkdir -p "${T}/net/enx7"
echo 7 >"${T}/net/enx7/ifindex"
reset
session 2 user wayland 0
lock _32 true
add 7 >/dev/null
"${HELPER}" release enx7
gone 7
[[ -z "$(add 8)" ]] || fail "held, back at once after being let go and used"
# An interface the helper was never asked about leaves nothing
gone 99
[[ ! -e "${T}/run/gone/0bda:8153:${ADDRESS}" ]] || fail "a removal of an unknown interface wrote a record"

# The list is root's alone, and what was not seen for a year is forgotten
reset
session 2 user wayland 0
lock _32 false
add >/dev/null
[[ "$(stat -c %a "${T}/lib/known") $(stat -c %a "${T}/lib")" == "600 700" ]] ||
    fail "others can read the list: $(stat -c '%a %n' "${T}/lib" "${T}/lib/known")"
grep -qx 'd /var/lib/amethystora/adapter-hold 0700 root root -' "${ROOT}/usr/lib/tmpfiles.d/amethystora-adapter-hold.conf" ||
    fail "the list's folder"
printf '%s\n' "1:1:00:00:00:00:00:01 $((TODAY - 366))" "1:1:00:00:00:00:00:02 $((TODAY - 365))" \
    "0bda:8153:${ADDRESS} $((TODAY - 400))" garbage "1:1:00:00:00:00:00:03" >"${T}/lib/known"
lock _32 true
add >/dev/null
read -r known _ <"${T}/run/held/7"
[[ "${known}" == 0 ]] || fail "an adapter not seen for over a year is still known"
"${HELPER}" arm
[[ "$(cat "${T}/lib/known")" == "1:1:00:00:00:00:00:02 $((TODAY - 365))" ]] ||
    fail "old or broken lines are kept, or a year-old one dropped a day early: $(cat "${T}/lib/known")"
# A known adapter held is seen again, so it does not run out while it is in use
printf '0bda:8153:%s %s\n' "${ADDRESS}" "$((TODAY - 300))" >"${T}/lib/known"
add >/dev/null
grep -qx "0bda:8153:${ADDRESS} ${TODAY}" "${T}/lib/known" || fail "seen again, not kept: $(cat "${T}/lib/known")"

# Arming: the USB and removable adapters there are are known, the built-in ones are not
reset
rm "${T}/run/armed"
printf 'ID_BUS=usb\nID_VENDOR_ID=0bda\nID_MODEL_ID=8153\nIFINDEX=7\nDEVPATH=%s/net/enx7\n' "${USB}" >"${T}/net/enx7/properties"
echo 00:e0:4c:68:00:07 >"${T}/net/enx7/address"
printf 'ID_BUS=pci\n' >"${T}/net/enp2s0/properties"
echo 00:11:22:33:44:55 >"${T}/net/enp2s0/address"
# Another computer on a Thunderbolt cable: neither on USB nor removable, its parent is on that bus
mkdir -p "${T}/bus/thunderbolt" "${T}/bus/pci" "${T}/net/thunderbolt0/device" "${T}/net/enp2s0/device"
ln -s "${T}/bus/thunderbolt" "${T}/net/thunderbolt0/device/subsystem"
ln -s "${T}/bus/pci" "${T}/net/enp2s0/device/subsystem"
printf 'IFINDEX=9\nDEVPATH=/devices/pci0000:00/domain0/0-1/0-1.0/net/thunderbolt0\n' >"${T}/net/thunderbolt0/properties"
echo 02:11:22:33:44:99 >"${T}/net/thunderbolt0/address"
CABLE=/devices/pci0000:00/domain0/0-1/0-1.0
PEER="${T}/sys${CABLE%/*}/unique_id"
mkdir -p "${PEER%/*}"
echo 11111111-2222-3333-4444-555555555555 >"${PEER}"
"${HELPER}" arm
[[ -e "${T}/run/armed" ]] || fail "not armed"
grep -q '^-:-:02:11:22:33:44:99:11111111-2222-3333-4444-555555555555 ' "${T}/lib/known" || fail "a computer on a Thunderbolt cable at start-up is not known"
rm -r "${T}/net/thunderbolt0"
grep -qx "0bda:8153:00:e0:4c:68:00:07 ${TODAY}" "${T}/lib/known" || fail "the adapter there at start-up is not known"
grep -q '00:11:22:33:44:55' "${T}/lib/known" && fail "a built-in adapter was remembered"
# ...and one there at start-up is in use: back at once, it is not held
session 2 user wayland 0
lock _32 true
# The address on such a cable is made from this computer's port: another computer on it is not the one that is known
cable() { rm -f "${T}/run/held/9"; AT="${CABLE}" VENDOR=- PRODUCT=- add 9 02:11:22:33:44:99 >/dev/null; read -r known _ <"${T}/run/held/9"; }
cable && [[ "${known}" == 1 ]] || fail "the computer on the cable before is not known"
echo 99999999-2222-3333-4444-555555555555 >"${PEER}"
cable && [[ "${known}" == 0 ]] || fail "another computer on the cable is taken for the one before"
rm "${PEER}"
lock _32 false
AT="${CABLE}" VENDOR=- PRODUCT=- add 9 02:11:22:33:44:99 >/dev/null
lock _32 true
cable && [[ "${known}" == 0 ]] || fail "a computer that says no number is known"
gone 7
[[ -z "$(add 8 00:e0:4c:68:00:07)" ]] || fail "held, one there at start-up back at once"
# The switch off keeps none of these files
"${HELPER}" release-all
[[ ! -e "${T}/run/here" && ! -e "${T}/run/gone" ]] || fail "release-all leaves the adapters' files"
"${HELPER}" arm
for i in {1..250}; do printf -v a '00:00:00:00:%02x:%02x' $((i / 256)) $((i % 256)); add "$i" "$a" >/dev/null; done 2>/dev/null
[[ "$(wc -l <"${T}/lib/known")" -le 200 ]] || fail "the known list grows without end"

# The shell reads the record the helper writes, and nothing else as one
LIB="${ROOT}/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules/lib/heldadapter.js"
# NODE_CMD is the build's own Node with what it runs under, NODE CI's
read -ra JS <<<"${NODE_CMD:-${NODE:-$(command -v node || true)}}"
if [[ ${#JS[@]} -gt 0 ]] && "${JS[@]}" -e "" 2>/dev/null; then
    reset
    session 2 user wayland 0
    lock _32 true
    add >/dev/null
    cp "${LIB}" "${T}/heldadapter.mjs"
    "${JS[@]}" --input-type=module -e '
        const {parseRecord} = await import(process.argv[1]);
        const {readFileSync} = await import("node:fs");
        const r = parseRecord(readFileSync(process.argv[2], "utf8"));
        if (!r || r.known || r.label !== "USB 10/100/1000 LAN") throw new Error(JSON.stringify(r));
        if (!parseRecord("0 -:-:02:11:22:33:44:99:11111111-2222-3333-4444-555555555555 \n")) throw new Error("a computer on a cable");
        for (const bad of ["", "2 x y", "1 $(x) y", "0 0bda:1 a\nb", "0 0bda:1 <b>"])
            if (parseRecord(bad)) throw new Error("taken: " + JSON.stringify(bad));
    ' "${T}/heldadapter.mjs" "${T}/run/held/7" || fail "the shell's reading of the record"
fi

# The udev helper within 20 ms, its lock check included: the best of five rounds of ten; on a machine so busy that the
# shell alone takes over 2.5 ms, eight times the shell
best() {
    local i j start stop low=999999999
    for i in 1 2 3 4 5; do
        start="${EPOCHREALTIME/./}"
        for j in {1..10}; do "$@" >/dev/null 2>&1; done
        stop="${EPOCHREALTIME/./}"
        (( (stop - start) / 10 < low )) && low=$(( (stop - start) / 10 ))
    done
    echo "${low}"
}
reset
session 2 user wayland 0
lock _32 true
shell="$(best /usr/bin/bash -p -c :)"
limit=$(( shell * 8 > 20000 ? shell * 8 : 20000 ))
export IFINDEX=7
took="$(best "${HELPER}" add "${ADDRESS}")"
echo "test-adapter-hold: ${took} us a call, the lock check included (the shell alone ${shell} us)"
(( took <= limit )) || fail "${took} us a call, over ${limit}"

# The rules are udev's own syntax
if udevadm_real="$(PATH="${PATH#*:}" command -v udevadm)" && "${udevadm_real}" verify --help >/dev/null 2>&1; then
    "${udevadm_real}" verify "${RULES}" >"${T}/verify" 2>&1 || fail "the udev rules: $(cat "${T}/verify")"
fi
for bus in usb thunderbolt; do
    grep -qxF "SUBSYSTEMS==\"${bus}\", GOTO=\"amethystora_hold_ask\"" "${RULES}" || fail "an adapter on ${bus} is not asked about"
done
grep -q 'IMPORT{program}="/usr/libexec/amethystora-adapter-hold add %s{address}"' "${RULES}" || fail "the rules run the helper"
grep -qF 'TEST=="/run/amethystora/adapter-hold/here/$env{IFINDEX}", RUN+="/usr/libexec/amethystora-adapter-hold gone"' "${RULES}" ||
    fail "the rules tell the helper of a removal"

echo "test-adapter-hold: ok"
