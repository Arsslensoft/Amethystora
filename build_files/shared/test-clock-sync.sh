#!/usr/bin/bash
# amethystora-clock-sync against stand-ins for findmnt, mount, fsfreeze, mokutil and grub2-editenv, run by 20-tests.sh. What it
# checks is what a mistake would cost: nothing is written where it cannot be used, or with a key the machine does not trust;
# others' blocks in custom.cfg are kept; the GRUB script is valid, runs the program only after grubenv holds its mark, turns
# itself off after a program that never came back and after three starts without Linux; and off leaves nothing. The script is
# run as GRUB would run it, translated to bash. Every machine it makes up is a new folder: nothing is cleaned between them.
#   bash test-clock-sync.sh [path/to/amethystora-clock-sync]
set -euo pipefail

TOOL="${1:-/usr/libexec/amethystora-clock-sync}"
ALL="$(mktemp -d)"
[[ -d "${ALL}" ]]
failures=0
fail() { echo "test-clock-sync: FAIL: $*" >&2; failures=$((failures + 1)); }
expect() { [[ "$2" == "$3" ]] || fail "$1: expected [$3], got [$2]"; }

BIN="${ALL}/bin"
mkdir "${BIN}"
cat >"${BIN}/findmnt" <<'STUB'
#!/usr/bin/bash
case "$*" in
    *UUID*) [[ "$(cat "${S}/esp")" == no ]] || echo "1234-ABCD vfat" ;;
    *) cat "${S}/boot-mount" ;;
esac
STUB
cat >"${BIN}/mokutil" <<'STUB'
#!/usr/bin/bash
if [[ "$1" == --sb-state ]]; then cat "${S}/sb"; else cat "${S}/key"; fi
STUB
cat >"${BIN}/mount" <<'STUB'
#!/usr/bin/bash
echo "mount $*" >>"${S}/calls"
STUB
printf '#!/usr/bin/bash\nexit 0\n' >"${BIN}/fsfreeze"
cat >"${BIN}/grub2-editenv" <<'STUB'
#!/usr/bin/bash
f="$1"; shift
[[ "$(cat "${S}/env")" != broken ]] || exit 1
case "$1" in
    create) echo "# GRUB Environment Block" >"${f}" ;;
    list) grep -v '^#' "${f}" || true ;;
    set) shift; for p in "$@"; do sed -i "/^${p%%=*}=/d" "${f}"; echo "${p}" >>"${f}"; done ;;
    unset) shift; for p in "$@"; do sed -i "/^${p}=/d" "${f}"; done ;;
esac
STUB
chmod +x "${BIN}"/*
export PATH="${BIN}:${PATH}"

# NAME: a machine the program is for, in a folder of its own
machine() {
    ROOT="${ALL}/$1"
    S="${ROOT}/state"
    CFG="${ROOT}/boot/grub2/custom.cfg"
    ENVFILE="${ROOT}/boot/grub2/grubenv"
    WANT="${ROOT}/var/lib/amethystora/clock-sync/mode"
    PROGRAM="${ROOT}/usr/lib/amethystora/clock-sync/tscsync.efi"
    EFI="${ROOT}/boot/efi/EFI/amethystora/tscsync.efi"
    VARIABLE="${ROOT}/sys/firmware/efi/efivars/TscSyncResult-950a48f2-b67d-4798-a024-88b7bf386000"
    CLOCK="${ROOT}/sys/devices/system/clocksource/clocksource0/current_clocksource"
    export AMETHYSTORA_CLOCK_SYNC_ROOT="${ROOT}" S ENVFILE
    mkdir "${ROOT}"
    mkdir -p "${S}" "${ROOT}/boot/grub2" "${ROOT}/boot/efi" "${ROOT}/proc" "${CLOCK%/*}" "${VARIABLE%/*}" "${PROGRAM%/*}" \
        "${ROOT}/usr/share/amethystora"
    echo program-1 >"${PROGRAM}"
    echo "/dev/nvme0n1p2 ext4 ro,relatime" >"${S}/boot-mount"
    echo "SecureBoot enabled" >"${S}/sb"
    echo "amethystora-modules.der is already enrolled" >"${S}/key"
    echo yes >"${S}/esp"
    echo ok >"${S}/env"
    echo runs >"${S}/program"
    : >"${S}/calls"
    printf 'vendor_id\t: AuthenticAMD\ncpu family\t: 25\nflags\t\t: tsc constant_tsc\n\n' >"${ROOT}/proc/cpuinfo"
    echo hpet >"${CLOCK}"
}
tool() { bash "${TOOL}" "$@"; }
value() { sed -n "s/^$1=//p" "${ENVFILE}"; }

# GRUB's part: the block, as bash. Says with what the program ran and what grubenv held then, or "no"
grub_start() {
    {
        echo 'ran=no'
        sed '/^#/d' "${ENVFILE}"
        cat <<'GRUB'
insmod() { :; }
search() { ame_clock_esp=esp; }
save_env() { [[ "$(cat "${S}/env")" == ok ]] || return 1; local n; for n in "$@"; do grub2-editenv "${ENVFILE}" set "${n}=${!n}"; done; }
chainloader() { [[ "$(cat "${S}/program")" != refused ]] || return 1; option="$2"; }
boot() { ran="${option} pending=$(sed -n 's/^ame_clock_pending=//p' "${ENVFILE}")"; [[ "$(cat "${S}/program")" != hangs ]] || { echo "${ran} hung"; exit; }; }
GRUB
        sed -E -e 's/^( *)set ([a-z_]+)=/\1\2=/' -e "s|-f \(.*\)/EFI|-f ${ROOT}/boot/efi/EFI|" -e 's/chainloader \([^)]*\)/chainloader /' "${CFG}"
        echo 'echo "${ran}"'
    } >"${S}/grub.sh"
    bash "${S}/grub.sh"
}

# Where it cannot be used, nothing is written
for case in sealed virtual intel old-amd adjust btrfs raid no-esp not-enrolled fast; do
    machine "${case}"
    case "${case}" in
        sealed) : >"${ROOT}/usr/share/amethystora/sealed" ;;
        virtual) sed -i 's/constant_tsc/constant_tsc hypervisor/' "${ROOT}/proc/cpuinfo" ;;
        intel) sed -i 's/AuthenticAMD/GenuineIntel/' "${ROOT}/proc/cpuinfo" ;;
        old-amd) sed -i 's/: 25/: 21/' "${ROOT}/proc/cpuinfo" ;;
        adjust) sed -i 's/constant_tsc/constant_tsc tsc_adjust/' "${ROOT}/proc/cpuinfo" ;;
        btrfs) echo "/dev/sda2[/boot] btrfs rw" >"${S}/boot-mount" ;;
        raid) echo "/dev/md127 ext4 rw" >"${S}/boot-mount" ;;
        no-esp) echo no >"${S}/esp" ;;
        not-enrolled) echo "amethystora-modules.der is not enrolled" >"${S}/key" ;;
        fast) echo tsc >"${CLOCK}" ;;
    esac
    if tool set on 2>/dev/null; then fail "${case}: it was turned on"; fi
    [[ ! -e "${CFG}" && ! -e "${EFI}" && ! -e "${WANT}" ]] || fail "${case}: something was written"
done

# On: the others' lines are kept, /boot is made writable and read-only again, the script is valid GRUB
machine starts
printf '### BEGIN other ###\nset other=1\n### END other ###\n' >"${CFG}"
tool set on || fail "it was not turned on"
grep -qx 'set other=1' "${CFG}" || fail "another block of custom.cfg was lost"
cmp -s "${EFI}" "${PROGRAM}" || fail "the program is not on the EFI partition"
expect "remounts" "$(tr '\n' ' ' <"${S}/calls")" "mount -o remount,rw /boot mount -o remount,ro /boot "
expect "mode in grubenv" "$(value ame_clock)" sync
if command -v grub2-script-check >/dev/null; then grub2-script-check "${CFG}" || fail "the GRUB script is not valid"; fi
tool set on || fail "it could not be turned on twice"
expect "blocks after twice" "$(grep -c '^### BEGIN amethystora-clock-sync' "${CFG}")" 1

# A start: the mark is in grubenv while the program runs, cleared once Linux is up; the fast clock does not turn it off
expect "a start" "$(grub_start)" "mode=sync pending=1"
expect "pending after GRUB" "$(value ame_clock_pending)" 2
{ printf '\007\000\000\000'; printf 'RESULT: all APs in sync\n' | sed 's/./&\x00/g'; } >"${VARIABLE}"
echo tsc >"${CLOCK}"
tool started
expect "pending after Linux" "$(value ame_clock_pending)" 0
expect "status" "$(tool status --json)" '{"mode":"sync","can":true,"why":"","clock":"tsc","ran":true,"result":"all APs in sync"}'
tool set on || fail "with the clock put right, it could not be turned on again"

# A newer image's program replaces the one on the EFI partition
echo program-2 >"${PROGRAM}"
tool started
cmp -s "${EFI}" "${PROGRAM}" || fail "a newer program was not put on the EFI partition"

# Three starts without Linux: the fourth does not run it, and Linux then says so
for want in 2 3 4; do
    grub_start >/dev/null
    expect "starts without Linux" "$(value ame_clock_pending)" "${want}"
done
expect "the start after three" "$(grub_start)" no
expect "mode after three" "$(value ame_clock)" failed
tool started 2>/dev/null
expect "what was asked for, after three" "$(cat "${WANT}")" failed

# A program that hangs is run once
tool set on
echo hangs >"${S}/program"
expect "a program that hangs" "$(grub_start)" "mode=sync pending=1 hung"
expect "the start after it" "$(grub_start)" no
expect "mode after a hang" "$(value ame_clock)" hung
expect "and it stays off" "$(grub_start)" no
echo runs >"${S}/program"

# grubenv cannot be written: the program is not run at all
tool set on
echo read-only >"${S}/env"
expect "without a mark" "$(grub_start)" no
echo ok >"${S}/env"

# Shim refuses the program: the start goes on
echo refused >"${S}/program"
expect "a program refused" "$(grub_start)" no
expect "pending after a refusal" "$(value ame_clock_pending)" 2
echo runs >"${S}/program"

# A check measures once
tool set check
expect "a check" "$(grub_start)" "mode=measure pending=1"
tool started
expect "mode after a check" "$(value ame_clock) $(cat "${WANT}")" "off checked"
expect "the start after a check" "$(grub_start)" no

# Off leaves nothing of its own
tool set off
[[ ! -e "${EFI}" && ! -e "${WANT}" ]] || fail "off left a file"
expect "custom.cfg after off" "$(cat "${CFG}")" "$(printf '### BEGIN other ###\nset other=1\n### END other ###')"
if grep -q ame_clock "${ENVFILE}"; then fail "off left something in grubenv"; fi

# /boot cannot be written: it says so, and the block never comes without its count
machine broken
grub2-editenv "${ENVFILE}" create
echo broken >"${S}/env"
if tool set on 2>/dev/null; then fail "it said on with a /boot that cannot be written"; fi
[[ ! -s "${CFG}" ]] || fail "a block was written without a count"

[[ "${failures}" == 0 ]] || exit 1
echo "test-clock-sync: ok"
