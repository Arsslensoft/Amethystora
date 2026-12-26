#!/usr/bin/bash
# amethystora-soft-reboot's prepare, on a copy that finds its files and programs in a temporary folder: two asked for at once,
# which any program of the person's session may do, leave /etc/crypttab whole, with x-initrd.attach on the system disk's line and
# every other line as it was (audit 2026-12-26, R-3); a file that would lose a line is not put in its place, and nothing is
# prepared; and the lock is root's alone to open.
#
#   test-soft-reboot.sh [HELPER]
set -euo pipefail

HELPER="${1:-/usr/libexec/amethystora-soft-reboot}"
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
fail() { echo "test-soft-reboot: $*" >&2; exit 1; }

mkdir -p "${T}/bin" "${T}/etc" "${T}/run"
export PATH="${T}/bin:${PATH}" STAND_IN="${T}"
sed -e "s|/usr/libexec/amethystora-|${T}/bin/amethystora-|g; s|/usr/bin/bootc|${T}/bin/bootc|g; s|/etc/\.\?crypttab|${T}&|g" \
    -e "s|/run/|${T}/run/|g; s|/usr/share/amethystora/sealed|${T}/sealed|; s|/sys/firmware/|${T}/firmware/|g" \
    -e 's|"\${EUID}"|0|g' "${HELPER}" >"${T}/helper"
chmod 0755 "${T}/helper"
grep -E '(^|[^A-Za-z}])(/etc/|/run/|/sys/)' <(grep -v '^ *#' "${T}/helper" | sed "s|${T}[^ \"]*||g") && fail "the copy still names a file of the system's"

stand_in() { printf '#!/usr/bin/bash\n%s\n' "$2" >"${T}/bin/$1"; chmod 0755 "${T}/bin/$1"; }
stand_in bootc 'echo "{\"status\":{\"staged\":{\"softRebootCapable\":true,\"ostree\":{\"stateroot\":\"a\",\"checksum\":\"b\",\"deploySerial\":0}}}}"'
stand_in amethystora-kargs 'echo "{\"image_changes\":false}"'
stand_in amethystora-raid '[[ "$1" == root-luks ]] && echo /dev/stand-in'
stand_in cryptsetup 'echo 1111-aaaa'
stand_in modinfo 'exit 1'
stand_in mountpoint 'exit 1'
stand_in systemctl 'exit 0'
stand_in restorecon 'exit 0'
stand_in ostree 'echo "$*" >>"${STAND_IN}/ostree.log"'
# Slow to start, so that a file the shell opened for it stays empty for a moment; and, when asked, one line short
stand_in awk 'sleep "0.0$((RANDOM % 4))"
if [[ -e "${STAND_IN}/short" && "$*" == *"{ print }"* ]]; then /usr/bin/awk "$@" | head -n 1; else exec /usr/bin/awk "$@"; fi'

crypttab() {
    printf '%s\n' '# The disks' 'luks-1111-aaaa UUID=1111-aaaa none discard' 'data UUID=2222-bbbb /etc/keys/data nofail' >"${T}/etc/crypttab"
    chmod 0600 "${T}/etc/crypttab"
}
WANT='# The disks
luks-1111-aaaa UUID=1111-aaaa none discard,x-initrd.attach
data UUID=2222-bbbb /etc/keys/data nofail'

for ((i = 0; i < 20; i++)); do
    crypttab
    "${T}/helper" prepare 2>"${T}/err.1" &
    one=$!
    sleep "0.0$((RANDOM % 5))"
    "${T}/helper" prepare 2>"${T}/err.2" || fail "the second of two: $(cat "${T}/err.2")"
    wait "${one}" || fail "the first of two: $(cat "${T}/err.1")"
    [[ "$(cat "${T}/etc/crypttab")" == "${WANT}" ]] || fail "two at once left crypttab as: $(cat "${T}/etc/crypttab")"
done
[[ "$(stat -c %a "${T}/etc/crypttab")" == 600 ]] || fail "crypttab changed its mode"
[[ "$(ls -A "${T}/etc")" == crypttab ]] || fail "left behind: $(ls -A "${T}/etc")"
[[ "$(stat -c %a "${T}/run/amethystora-soft-reboot.lock")" == 600 ]] || fail "others can open the lock, and so hold it"

crypttab
before="$(cat "${T}/etc/crypttab")"
: >"${T}/short"
: >"${T}/ostree.log"
"${T}/helper" prepare 2>"${T}/err.1" && fail "prepared with a crypttab that lost its lines"
grep -q "stays as it was" "${T}/err.1" || fail "said: $(cat "${T}/err.1")"
[[ "$(cat "${T}/etc/crypttab")" == "${before}" && "$(ls -A "${T}/etc")" == crypttab && ! -s "${T}/ostree.log" ]] ||
    fail "after a write cut short: $(ls -A "${T}/etc"), $(cat "${T}/etc/crypttab" "${T}/ostree.log")"
echo "test-soft-reboot: ok"
