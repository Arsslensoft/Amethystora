#!/usr/bin/bash
# Where the snapshots are kept (ame security ransomware location), for 20-tests.sh, against stand-ins.
#
# amethystora-snapshot-settings (root's) takes a folder only where no account can reach it: a whole path outside the
# homes, root's all the way and written by root alone, no link on the way, on btrfs, empty or holding only snapshots, and
# on another drive one mounted at every start (an fstab line without user, never user_subvol_rm_allowed), which gets
# the udev rule that makes it a system disk; default takes the folder away, and the rule with it. amethystora-home-snapshot
# then: on the home folders' disk, snapshots straight into the folder, moving those taken before into it; on another
# drive, each taken in .snapshots-sending and sent as what changed since the one before, which alone stays here; a
# send stopped half way deleted and sent again, one whose parent the drive lost sent whole; while the folder is away,
# fallback keeps taking them here and moves or sends them once it is back, skip takes none, and the state says which;
# the folder in view at .snapshots follows. The stand-in btrfs copies where it would share, marks a read-only one with
# a file, and sends a path that receive copies; the stand-in findmnt reads a table of mounts. VM suite 70 holds the
# real disk.
#   bash test-snapshot-location.sh [SETTINGS-HELPER [SNAPSHOT-TAKER]]

set -euo pipefail

SETTINGS="${1:-/usr/libexec/amethystora-snapshot-settings}"
TAKE="${2:-/usr/libexec/amethystora-home-snapshot}"
T="$(realpath "$(mktemp -d)")"
trap 'rm -rf "${T}"' EXIT
chmod 0755 "${T}"
fail() { echo "test-snapshot-location: $*" >&2; exit 1; }
[[ "${EUID}" -eq 0 ]] || fail "run it as root: the settings change only as root"

H="${T}/home"
mkdir -p "${T}/bin" "${T}/etc" "${T}/sys" "${H}/alice/Docs" "${H}/.snapshots"
echo "report" >"${H}/alice/Docs/report.txt"
cat >"${T}/bin/btrfs" <<'EOF'
#!/usr/bin/bash
# A snapshot is a copy of the homes without the snapshots, read-only ones marked .ro; send writes the path and its parent,
# receive copies it (half, without the mark, while fail-receive is there; refused when the parent is not there, or while
# parent-lost says the one there is not what was sent)
set -euo pipefail
dir="${STAND_IN}"
case "$1 $2" in
    "subvolume snapshot")
        shift 2
        ro=false
        while [[ "$1" == -* ]]; do [[ "$1" == -r ]] && ro=true; [[ "$1" == -i ]] && shift; shift; done
        mkdir -- "$2"
        for entry in "$1"/* "$1"/.[!.]*; do
            [[ -e "${entry}" || -L "${entry}" ]] || continue
            [[ "${entry##*/}" =~ ^\.(snapshots|snapshots-sending|amethystora-snapshot-exclude)$ ]] && continue
            cp -a -- "${entry}" "$2/"
        done
        if [[ "${ro}" == true ]]; then : >"$2/.ro"; else rm -f -- "$2/.ro"; fi ;;
    "subvolume delete") rm -rf -- "$3" ;;
    "property get") if [[ -e "$4/.ro" ]]; then echo ro=true; else echo ro=false; fi ;;
    "inspect-internal rootid") stat -c %i -- "$3" ;;
    "qgroup clear-stale" | "quota rescan") ;;
    *)
        if [[ "$1" == send ]]; then
            shift
            parent=""
            while [[ "$1" == -* ]]; do [[ "$1" == -p ]] && { parent="$2"; shift; }; shift; done
            [[ -e "$1/.ro" ]] || { echo "send: $1 is not read-only" >&2; exit 1; }
            echo "${1##*/} ${parent##*/}" >>"${dir}/sent"
            printf '%s\n%s\n' "$1" "${parent}"
        elif [[ "$1" == receive ]]; then
            shift
            while [[ "$1" == -* ]]; do shift; done
            { read -r from; read -r parent; } || exit 1
            name="${from##*/}"
            if [[ -n "${parent}" && ( -e "${dir}/parent-lost" || ! -e "$1/${parent##*/}" ) ]]; then echo "receive: cannot find parent" >&2; exit 1; fi
            mkdir -- "$1/${name}"
            [[ ! -e "${dir}/fail-receive" ]] || exit 1
            cp -a -- "${from}/." "$1/${name}/"
            : >"$1/${name}/.ro"
        else
            exit 2
        fi ;;
esac
EOF
# findmnt -no FIELD -T PATH from the table of mounts (target uuid fstype options, the longest target that holds PATH),
# findmnt -s -no OPTIONS -M TARGET from the stand-in fstab
cat >"${T}/bin/findmnt" <<'EOF'
#!/usr/bin/bash
dir="${STAND_IN}"
if [[ "$1" == -s ]]; then
    awk -v t="$5" '$1 == t { print $2; found = 1 } END { exit !found }' "${dir}/fstab"
    exit
fi
[[ "$1" == -no && "$3" == -T ]] || exit 2
path="${4%/}"
awk -v p="${path}" -v f="$2" '
    (p == $1 || index(p, $1 "/") == 1) && length($1) > best { best = length($1); line = $0 }
    END { if (!best) exit 1; split(line, a, " "); print (f == "TARGET" ? a[1] : f == "UUID" ? a[2] : f == "FSTYPE" ? a[3] : a[4]) }' "${dir}/mounts"
EOF
# The clock stands still: a snapshot is named for its minute, and one that changed during the test would give it another name
cat >"${T}/bin/date" <<EOF
#!/usr/bin/bash
now="@$(date +%s)"
EOF
cat >>"${T}/bin/date" <<'EOF'
if [[ $# -eq 1 ]]; then exec /usr/bin/date -d "${now}" "$1"; fi
if [[ "$1" == -d && "$2" == *" ago" ]]; then exec /usr/bin/date -d "$(/usr/bin/date -d "${now}" '+%F %T %z') $2" "${@:3}"; fi
exec /usr/bin/date "$@"
EOF
chmod 0755 "${T}/bin/btrfs" "${T}/bin/findmnt" "${T}/bin/date"
cat >"${T}/mounts" <<EOF
${T} home-uuid btrfs rw
${T}/drive drive-uuid btrfs rw,nofail
${T}/ext ext-uuid ext4 rw
${T}/rmok rmok-uuid btrfs rw,user_subvol_rm_allowed
${T}/loose loose-uuid btrfs rw
${T}/usermount user-uuid btrfs rw
EOF
printf '%s\n' "${T}/drive rw,nofail" "${T}/rmok rw" "${T}/usermount rw,user,nofail" >"${T}/fstab"
mkdir -p "${T}/drive" "${T}/ext" "${T}/rmok" "${T}/loose" "${T}/usermount"

export STAND_IN="${T}" AMETHYSTORA_SNAPSHOT_HOMES="${H}" AMETHYSTORA_SNAPSHOT_TEST=1 AMETHYSTORA_SNAPSHOT_SETTINGS="${SETTINGS}" \
    AMETHYSTORA_SNAPSHOT_EXCLUDES="${T}/etc/snapshot-excludes" AMETHYSTORA_SNAPSHOT_PRUNED="${T}/pruned" \
    AMETHYSTORA_SNAPSHOT_SYSFS="${T}/sys" AMETHYSTORA_SNAPSHOT_SIZES="${T}/etc/snapshot-sizes" \
    AMETHYSTORA_SNAPSHOT_TIMER_DIR="${T}/etc/timer.d" AMETHYSTORA_SNAPSHOT_HOME_LINK="${T}/homelink" \
    AMETHYSTORA_SNAPSHOT_LOCATION="${T}/etc/snapshot-location" AMETHYSTORA_SNAPSHOT_LOCATION_STATE="${T}/state" \
    AMETHYSTORA_SNAPSHOT_UDEV="${T}/etc/udev.rules" AMETHYSTORA_SNAPSHOT_VIEW="${T}/view" \
    AMETHYSTORA_SNAPSHOT_OWNER="$(id -u)" AMETHYSTORA_SNAPSHOT_TRUSTED="${T}" PATH="${T}/bin:${PATH}"
unset SUDO_UID PKEXEC_UID

settings() { "${SETTINGS}" "$@"; }
NAME="$(date +%Y-%m-%d_%H%M)"
SENDING="${H}/.snapshots-sending"
# A run of the timer, this minute's snapshot made anew wherever an earlier run left it
take() {
    local dir
    for dir in "${H}/.snapshots" "${SENDING}" "${T}/same" "${T}/drive/snaps"; do rm -rf -- "${dir:?}/${NAME}"; done
    "${TAKE}" >/dev/null 2>"${T}/said" || fail "taking a snapshot: $(cat "${T}/said")"
}
# The snapshots in a folder, by name, on one line
names() { find "$1" -mindepth 1 -maxdepth 1 -regextype egrep -regex '.*/[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{4}' -printf '%f\n' 2>/dev/null | sort | paste -sd' '; }
# A snapshot made by hand, read-only, AGO before now
made() {
    local at="$1/$(date -d "$2 ago" +%Y-%m-%d_%H%M)"
    mkdir -p "${at}/alice" && : >"${at}/.ro"
    echo "${at##*/}"
}
refused() {
    local want="$1" said
    shift
    if said="$(settings "$@" 2>&1)"; then fail "not refused: $* (${said})"; fi
    grep -qF -- "${want}" <<<"${said}" || fail "refused for another reason: $*: ${said}"
}
view() { [[ "$(cat "${T}/view")" == "$1" ]] || fail "$2: in view is $(cat "${T}/view"), not $1"; }

# --- The home folders' own disk, as before -------------------------------------------------------------------------------------

HOUR="$(made "${H}/.snapshots" "2 hours")"
take
[[ "$(names "${H}/.snapshots")" == "${HOUR} ${NAME}" ]] || fail "the snapshots at home: $(names "${H}/.snapshots")"
view "" "with no folder named"
settings show --json | jq -e --arg p "${H}/.snapshots" '.location == {path: $p, kind: "home", missing: "fallback", reachable: null, missing_since: null, why: null}' >/dev/null ||
    fail "the location at home: $(settings show --json | jq -c .location)"

# --- A folder no account can reach, or none --------------------------------------------------------------------------------------

mkdir -p "${T}/open" "${T}/busy" "${T}/drive/real"
chmod 0777 "${T}/open"
: >"${T}/busy/notes.txt"
ln -s "${T}/drive/real" "${T}/link"
refused "whole path" location snaps
refused "inside the home folders" location "${H}/alice/snaps"
refused "There is no folder" location "${T}/nowhere/snaps"
refused "can be written by others" location "${T}/open/snaps"
refused "is a link" location "${T}/link/snaps"
refused "without . or .." location "${T}/drive/../snaps"
refused "control character" location "${T}/drive/sn"$'\n'"aps"
refused "holds other things than snapshots" location "${T}/busy"
refused "is not on btrfs" location "${T}/ext/snaps"
refused "user_subvol_rm_allowed" location "${T}/rmok/snaps"
refused "not mounted at every start" location "${T}/loose/snaps"
refused "lets an account mount and unmount" location "${T}/usermount/snaps"
[[ ! -e "${T}/etc/snapshot-location" && ! -e "${T}/etc/udev.rules" ]] || fail "a refused folder was written down"
if command -v setpriv >/dev/null; then
    chmod -R a+rX "${T}"
    if said="$(setpriv --reuid=65534 --regid=65534 --clear-groups -- "${SETTINGS}" location "${T}/drive/snaps" 2>&1)"; then fail "an account chose the folder: ${said}"; fi
    grep -qF "This needs root" <<<"${said}" || fail "refused an account for another reason: ${said}"
fi

# --- A folder on the same disk: snapshotted into, the earlier ones moved there -----------------------------------------------

mkdir -m 0755 "${T}/same"
settings location "${T}/same" >/dev/null || fail "a folder on the same disk"
grep -qx "path=${T}/same" "${T}/etc/snapshot-location" && grep -qx "uuid=home-uuid" "${T}/etc/snapshot-location" ||
    fail "the file: $(cat "${T}/etc/snapshot-location")"
[[ "$(stat -c %a "${T}/etc/snapshot-location")" == 644 ]] || fail "the file is not readable by the accounts"
[[ ! -e "${T}/etc/udev.rules" ]] || fail "the same disk was given a udev rule"
settings show --json | jq -e '.location.kind == "same" and .location.reachable' >/dev/null || fail "the same disk: $(settings show --json | jq -c .location)"
take
[[ "$(names "${T}/same")" == "${HOUR} ${NAME}" && -z "$(names "${H}/.snapshots")" ]] ||
    fail "the same disk's folder has $(names "${T}/same"), home $(names "${H}/.snapshots")"
[[ "$(cat "${T}/same/${NAME}/alice/Docs/report.txt")" == report ]] || fail "the snapshot in the folder lacks the files"
view "${T}/same" "the same disk"
[[ "$(cat "${T}/state")" == ok ]] || fail "the state: $(cat "${T}/state")"

# Away, as fallback says: here meanwhile, and the report told; then moved there once it is back
mv "${T}/same" "${T}/same.away"
take
[[ "$(names "${H}/.snapshots")" == "${NAME}" ]] || fail "no snapshot at home while the folder was away"
view "" "the same disk's folder away"
read -r state since why meanwhile <"${T}/state"
[[ "${state} ${why} ${meanwhile}" == "missing absent fallback" && "${since}" =~ ^[0-9]+$ ]] || fail "the state while away: $(cat "${T}/state")"
settings show --json | jq -e '.location.reachable == false and .location.missing_since > 0 and .location.why == "absent"' >/dev/null ||
    fail "away, as shown: $(settings show --json | jq -c .location)"
mv "${T}/same.away" "${T}/same"
take
[[ "$(names "${T}/same")" == "${HOUR} ${NAME}" && -z "$(names "${H}/.snapshots")" ]] || fail "not moved back: $(names "${T}/same") / $(names "${H}/.snapshots")"
[[ "$(cat "${T}/state")" == ok ]] || fail "the state once back: $(cat "${T}/state")"
# ...and as skip says: none taken
settings missing skip >/dev/null || fail "skip"
grep -qx "missing=skip" "${T}/etc/snapshot-location" && grep -qx "path=${T}/same" "${T}/etc/snapshot-location" || fail "skip lost the folder: $(cat "${T}/etc/snapshot-location")"
mv "${T}/same" "${T}/same.away"
take
[[ -z "$(names "${H}/.snapshots")" ]] || fail "a snapshot was taken while away with skip"
read -r state _ _ meanwhile <"${T}/state"
[[ "${state} ${meanwhile}" == "missing skip" ]] || fail "the state with skip: $(cat "${T}/state")"
mv "${T}/same.away" "${T}/same"
settings missing fallback >/dev/null
take

# --- Another drive: sent there, only the latest kept here ------------------------------------------------------------------------

[[ "$(settings location "${T}/drive/snaps")" == *"stay there"* ]] || fail "the snapshots left in the same disk's folder were not said"
[[ "$(stat -c %a "${T}/drive/snaps")" == 755 ]] || fail "the drive's folder is not readable by the accounts"
grep -qx 'ENV{ID_FS_UUID}=="drive-uuid", ENV{UDISKS_SYSTEM}="1", ENV{UDISKS_IGNORE}="1"' "${T}/etc/udev.rules" || fail "the udev rule: $(cat "${T}/etc/udev.rules")"
settings show --json | jq -e '.location.kind == "drive" and .sizes.state == "elsewhere"' >/dev/null || fail "the drive: $(settings show --json | jq -c '[.location, .sizes]')"
refused "kept on another drive" sizes on
OLDER="$(made "${H}/.snapshots" "3 hours")"
: >"${T}/sent"
take
[[ "$(names "${T}/drive/snaps")" == "${OLDER} ${NAME}" ]] || fail "the drive has $(names "${T}/drive/snaps")"
[[ "$(names "${SENDING}")" == "${NAME}" && -z "$(names "${H}/.snapshots")" ]] || fail "kept here: $(names "${SENDING}") / $(names "${H}/.snapshots")"
[[ "$(cat "${T}/sent")" == "${OLDER} "$'\n'"${NAME} ${OLDER}" ]] || fail "what was sent against what: $(cat "${T}/sent")"
[[ "$(cat "${T}/drive/snaps/${NAME}/alice/Docs/report.txt")" == report ]] || fail "the drive's snapshot lacks the files"
view "${T}/drive/snaps" "the drive"
# An hour on, sent against the one before
age() {
    rm -rf -- "${SENDING:?}/$1" "${T}/drive/snaps/$1"
    mv "${SENDING}/${NAME}" "${SENDING}/$1"
    [[ ! -e "${T}/drive/snaps/${NAME}" ]] || mv "${T}/drive/snaps/${NAME}" "${T}/drive/snaps/$1"
}
PREV="$(date -d "1 hour ago" +%Y-%m-%d_%H%M)"
age "${PREV}"
: >"${T}/sent"
take
[[ "$(cat "${T}/sent")" == "${NAME} ${PREV}" && "$(names "${SENDING}")" == "${NAME}" ]] || fail "sent against the one before: $(cat "${T}/sent"); here $(names "${SENDING}")"
# A send that stops half way: nothing half there, kept here, the report told; the next sends it again
rm -rf "${T}/drive/snaps/${PREV}"
mv "${T}/drive/snaps/${NAME}" "${T}/drive/snaps/${PREV}"
mv "${SENDING}/${NAME}" "${SENDING}/${PREV}"
: >"${T}/fail-receive"
take
[[ ! -e "${T}/drive/snaps/${NAME}" ]] || fail "a snapshot half sent was left on the drive"
[[ "$(names "${SENDING}")" == "${PREV} ${NAME}" ]] || fail "what failed to send was not kept: $(names "${SENDING}")"
read -r state _ why _ <"${T}/state"
[[ "${state} ${why}" == "missing send" ]] || fail "the state after a failed send: $(cat "${T}/state")"
view "${SENDING}" "a failed send"
rm -f "${T}/fail-receive"
"${TAKE}" >/dev/null 2>&1 || fail "the next run"
[[ -e "${T}/drive/snaps/${NAME}/.ro" && "$(names "${SENDING}")" == "${NAME}" && "$(cat "${T}/state")" == ok ]] ||
    fail "not sent again: $(names "${SENDING}"), $(cat "${T}/state")"
# The drive lost the one the next is sent against: that one is sent again, whole, and the next against it
age "${PREV}"
rm -rf "${T}/drive/snaps/${PREV}"
: >"${T}/sent"
take
[[ "$(cat "${T}/sent")" == "${PREV} "$'\n'"${NAME} ${PREV}" && -e "${T}/drive/snaps/${PREV}/.ro" && -e "${T}/drive/snaps/${NAME}/.ro" ]] ||
    fail "the lost one not sent again: $(cat "${T}/sent")"
# The drive has one of that name that is not what was sent (receive cannot find the parent by it): the next is sent whole
age "${PREV}"
rm -rf "${T}/drive/snaps/${PREV}"
mkdir -p "${T}/drive/snaps/${PREV}" && : >"${T}/drive/snaps/${PREV}/.ro"
: >"${T}/parent-lost"
: >"${T}/sent"
take
rm -f "${T}/parent-lost"
[[ "$(tail -n 1 "${T}/sent")" == "${NAME} " && -e "${T}/drive/snaps/${NAME}/.ro" && "$(names "${SENDING}")" == "${NAME}" ]] ||
    fail "not sent whole: $(cat "${T}/sent"); here $(names "${SENDING}")"
# Away, as fallback says: taken here and in view, thinned out but for the oldest, which the next is sent against; then
# all sent once it is back
PARENT="$(date -d "20 days ago" +%Y-%m-%d_%H%M)"
age "${PARENT}"
STALE="$(made "${SENDING}" "16 days")"
sed -i "s#^${T}/drive drive-uuid#${T}/drive other-uuid#" "${T}/mounts"
take
[[ "$(names "${SENDING}")" == "${PARENT} ${NAME}" ]] || fail "here while the drive is away (${STALE} thinned out): $(names "${SENDING}")"
view "${SENDING}" "the drive away"
read -r state _ why _ <"${T}/state"
[[ "${state} ${why}" == "missing absent" ]] || fail "the state while the drive is away: $(cat "${T}/state")"
sed -i "s#^${T}/drive other-uuid#${T}/drive drive-uuid#" "${T}/mounts"
: >"${T}/sent"
take
[[ "$(cat "${T}/sent")" == "${NAME} ${PARENT}" && "$(names "${SENDING}")" == "${NAME}" ]] || fail "not sent once back: $(cat "${T}/sent"); here $(names "${SENDING}")"
[[ ! -e "${T}/drive/snaps/${PARENT}" ]] || fail "the drive kept one older than two weeks"
view "${T}/drive/snaps" "the drive back"
# ...and as skip says: none taken while it is away
settings missing skip >/dev/null
age "${PREV}"
sed -i "s#^${T}/drive drive-uuid#${T}/drive other-uuid#" "${T}/mounts"
take
[[ "$(names "${SENDING}")" == "${PREV}" ]] || fail "taken while the drive was away with skip: $(names "${SENDING}")"
sed -i "s#^${T}/drive other-uuid#${T}/drive drive-uuid#" "${T}/mounts"
settings missing fallback >/dev/null

# --place mounts and moves, and takes and sends nothing
: >"${T}/sent"
"${TAKE}" --place >/dev/null 2>&1 || fail "placing"
[[ ! -s "${T}/sent" && "$(names "${SENDING}")" == "${PREV}" ]] || fail "placing took or sent: $(cat "${T}/sent") $(names "${SENDING}")"
view "${T}/drive/snaps" "placed"

# --- Back to the home folders' disk: the rule goes, what waited here is kept with the others, the drive's stay ---------------

[[ "$(settings location default)" == *"stay in ${T}/drive/snaps"* ]] || fail "the snapshots left on the drive were not said"
! grep -q '^path=' "${T}/etc/snapshot-location" || fail "the folder is still written down"
[[ ! -e "${T}/etc/udev.rules" ]] || fail "the udev rule stayed"
take
[[ "$(names "${H}/.snapshots")" == "${PREV} ${NAME}" && ! -e "${SENDING}" ]] || fail "at home again: $(names "${H}/.snapshots"); sending $(names "${SENDING}")"
[[ -n "$(names "${T}/drive/snaps")" ]] || fail "the drive's snapshots were deleted"
view "" "at home again"
[[ ! -e "${T}/state" ]] || fail "the state stayed: $(cat "${T}/state")"

echo "test-snapshot-location: ok"
