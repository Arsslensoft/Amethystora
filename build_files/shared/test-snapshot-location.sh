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
#   bash test-snapshot-location.sh [SETTINGS-HELPER [SNAPSHOT-TAKER [SECURITY-REPORT]]]

set -euo pipefail

SETTINGS="${1:-/usr/libexec/amethystora-snapshot-settings}"
TAKE="${2:-/usr/libexec/amethystora-home-snapshot}"
REPORT="${3:-/usr/libexec/amethystora-security-status}"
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
            # The parent is found anywhere on the drive, as receive finds it by what it was received as
            if [[ -n "${parent}" && ( -e "${dir}/parent-lost" || ! -e "${1%/.receiving}/${parent##*/}" ) ]]; then echo "receive: cannot find parent" >&2; exit 1; fi
            # Where it is received, whose that folder is and who can walk into it, and whether the folder in view could
            # be walked into meanwhile (audit 2026-12-23, R-1)
            echo "${1##*/} $(stat -c %u:%a -- "$1") $(stat -c %a -- "${1%/*}")" >>"${dir}/received-in"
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
    AMETHYSTORA_SNAPSHOT_OWNER="$(id -u)" AMETHYSTORA_SNAPSHOT_TRUSTED="${T}" AMETHYSTORA_SNAPSHOT_LOCK="${T}/lock" \
    PATH="${T}/bin:${PATH}"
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
# Each was received in .receiving, root's alone, while the drive's folder stayed everyone's to read; what is kept is a
# read-only snapshot of it, and nothing stays in .receiving
received_right() {
    [[ -s "${T}/received-in" && "$(sort -u "${T}/received-in")" == ".receiving 0:700 755" ]] ||
        fail "$1: a snapshot was received where an account could reach it: $(sort -u "${T}/received-in" | paste -sd ';')"
    [[ "$(stat -c %u:%a "${T}/drive/snaps")" == 0:755 && -z "$(ls -A "${T}/drive/snaps/.receiving")" ]] ||
        fail "$1: the drive's folder is $(stat -c %u:%a "${T}/drive/snaps"), .receiving holds $(ls -A "${T}/drive/snaps/.receiving" | paste -sd' ')"
}
received_right "the first send"
[[ -e "${T}/drive/snaps/${NAME}/.ro" && -e "${T}/drive/snaps/${OLDER}/.ro" ]] || fail "what is kept on the drive is not read-only"
# The folder still passes for one to keep them in, with .receiving in it
settings location "${T}/drive/snaps" >/dev/null || fail "the drive's folder is refused once it holds .receiving"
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
received_right "a send that failed"
# ...and what a run cut short left in .receiving is deleted by the next, which sends it again
mkdir "${T}/drive/snaps/.receiving/${NAME}"
view "${SENDING}" "a failed send"
rm -f "${T}/fail-receive"
"${TAKE}" >/dev/null 2>&1 || fail "the next run"
[[ -e "${T}/drive/snaps/${NAME}/.ro" && "$(names "${SENDING}")" == "${NAME}" && "$(cat "${T}/state")" == ok ]] ||
    fail "not sent again: $(names "${SENDING}"), $(cat "${T}/state")"
received_right "after a run cut short"
# A .receiving that is not root's own folder is not received in: kept here, and said
chmod 0755 "${T}/drive/snaps/.receiving"
age "${PREV}"
: >"${T}/received-in.before" && cp "${T}/received-in" "${T}/received-in.before"
take
[[ ! -e "${T}/drive/snaps/${NAME}" && "$(names "${SENDING}")" == "${PREV} ${NAME}" ]] || fail "sent through a .receiving others can open: $(names "${T}/drive/snaps")"
cmp -s "${T}/received-in" "${T}/received-in.before" || fail "something was received in a .receiving others can open"
read -r state _ why _ <"${T}/state"
[[ "${state} ${why}" == "missing send" ]] || fail "the state after a refused .receiving: $(cat "${T}/state")"
chmod 0700 "${T}/drive/snaps/.receiving"
"${TAKE}" >/dev/null 2>&1 || fail "the run after .receiving was put right"
[[ -e "${T}/drive/snaps/${NAME}/.ro" && "$(names "${SENDING}")" == "${NAME}" ]] || fail "not sent once .receiving was root's own again: $(names "${SENDING}")"
received_right "after .receiving was put right"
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

# --- A link on the drive by a snapshot's name ----------------------------------------------------------------------------------

# The drive is known by its UUID, which another can carry (audit 2026-12-23, R-2): a link there by a snapshot's name is
# not handed to btrfs subvolume delete, neither by the thinning nor before a send, and nothing is sent through it
settings location "${T}/drive/planted" >/dev/null || fail "a second folder on the drive"
take
mkdir -p "${T}/victim"
OLD="$(date -d "30 days ago" +%Y-%m-%d_%H%M)"
ln -s "${T}/victim" "${T}/drive/planted/${OLD}"
rm -rf -- "${SENDING:?}/${NAME}" "${T}/drive/planted/${NAME}"
"${TAKE}" >/dev/null 2>"${T}/said" || fail "taking with a link among the old ones: $(cat "${T}/said")"
[[ -L "${T}/drive/planted/${OLD}" ]] || fail "the thinning handed a link to btrfs subvolume delete"
rm -f "${T}/drive/planted/${OLD}"
rm -rf -- "${SENDING:?}/${NAME}" "${T}/drive/planted/${NAME}"
ln -s "${T}/victim" "${T}/drive/planted/${NAME}"
"${TAKE}" >/dev/null 2>"${T}/said" || fail "taking with a link by this snapshot's name: $(cat "${T}/said")"
[[ -L "${T}/drive/planted/${NAME}" && -z "$(ls -A "${T}/victim")" ]] || fail "a link by a snapshot's name was deleted, or written through"
read -r state _ why _ <"${T}/state"
[[ "${state} ${why}" == "missing send" && -e "${SENDING}/${NAME}/.ro" ]] || fail "after a link by a snapshot's name: $(cat "${T}/state"), here $(names "${SENDING}")"

# --- A folder that is not root's any more, and two runs at once ------------------------------------------------------------

# Its UUID is all the drive is known by, so the folder is looked at as it was when it was named: root's and written by
# root alone all the way (audit 2026-12-23, R-2). Else .receiving could be swapped for another's during the send
rm -f "${T}/drive/planted/${NAME}"
settings location "${T}/drive/own" >/dev/null || fail "a third folder on the drive"
# What the security report says of the folder: its own lines, run against the state as it is now
reported() {
    local lines
    lines="$(sed -n '/read -r WHERE_STATE/,/report watching snapshot-location/p' "${REPORT}" |
        sed "s#/var/lib/amethystora/snapshot-location-state#${T}/state#; s#/etc/amethystora/snapshot-location#${T}/etc/snapshot-location#")"
    grep -q 'report watching snapshot-location' <<<"${lines}" || fail "the report's lines are not where this test looks"
    LC_ALL=C bash -c "set -uo pipefail; export TEXTDOMAIN=amethystora; source gettext.sh
        report() { printf '%s\n' \"\$5\" \"\$6\"; }
        ${lines}
    fi"
}
# not_sent WHAT: a run sends nothing there, keeps its snapshot here and says the folder is there but not root's alone
not_sent() {
    local before
    before="$(cat "${T}/received-in")"
    take
    [[ ! -e "${T}/drive/own/${NAME}" && "$(cat "${T}/received-in")" == "${before}" ]] || fail "$1: a snapshot was sent there"
    read -r state _ why _ <"${T}/state"
    [[ "${state} ${why}" == "missing unsafe" && -e "${SENDING}/${NAME}/.ro" ]] || fail "$1: $(cat "${T}/state"), here $(names "${SENDING}")"
    [[ "$(cat "${T}/view")" == "${SENDING}" ]] || fail "$1: the folder is still the one in view"
    settings show --json | jq -e '.location.reachable == false and .location.why == "unsafe"' >/dev/null ||
        fail "$1, as shown: $(settings show --json | jq -c .location)"
    grep -q '^Not used: .*has not been root.s alone since ' <<<"$(settings show)" || fail "$1, as said: $(settings show)"
    [[ "$(reported)" == *"is no longer root's alone since "*"every folder above it, is root's"* ]] || fail "$1, in the report: $(reported)"
}
chown 65534 "${T}/drive/own"
not_sent "a folder of another account's"
chown 0 "${T}/drive/own"
chmod 0775 "${T}/drive/own"
not_sent "a folder its group can write"
chmod 0755 "${T}/drive/own"
chown 65534 "${T}/drive"
not_sent "a folder under another account's, which can rename it"
chown 0 "${T}/drive"
# With skip, none is taken, and the run says it is the folder, not that it is gone
settings missing skip >/dev/null || fail "skip for a folder not root's alone"
chmod 0775 "${T}/drive/own"
take
grep -q "is not used, since its folder, or one on the way to it, can be changed by others than root" "${T}/said" ||
    fail "what a run says of an unsafe folder with skip: $(cat "${T}/said")"
grep -q "is not there" "${T}/said" && fail "an unsafe folder said to be gone: $(cat "${T}/said")"
chmod 0755 "${T}/drive/own"
settings missing fallback >/dev/null
take
[[ -e "${T}/drive/own/${NAME}/.ro" && "$(cat "${T}/state")" == ok ]] || fail "not sent once the folder was root's again: $(cat "${T}/state")"

# The lock is made for root alone, since whoever can open it can hold it
rm -f "${T}/lock"
take
[[ "$(stat -c %u:%a "${T}/lock")" == 0:600 ]] || fail "the lock can be opened by others than root: $(stat -c %u:%a "${T}/lock" 2>&1)"
# A run while another holds it waits, then takes its own; --place does not wait
rm -rf -- "${SENDING:?}/${NAME}" "${T}/drive/own/${NAME}"
: >"${T}/held"
( flock 9; while [[ -e "${T}/held" ]]; do sleep 0.2; done ) 9>>"${T}/lock" &
holder=$!
sleep 0.5
timeout 20 "${TAKE}" --place >/dev/null 2>"${T}/said" || fail "--place did not end while another run held the lock: $(cat "${T}/said")"
timeout 60 "${TAKE}" >/dev/null 2>"${T}/said" &
waiting=$!
sleep 2
[[ ! -e "${SENDING}/${NAME}" && ! -e "${T}/drive/own/${NAME}" ]] || fail "a second run went on while another held the lock"
rm -f "${T}/held"
wait "${waiting}" || fail "the run that waited failed: $(cat "${T}/said")"
wait "${holder}"
[[ -e "${T}/drive/own/${NAME}/.ro" ]] || fail "the run that waited took no snapshot"

# --- A drive named at its own mount point (audit 2026-12-26, R-5) ------------------------------------------------------------------

# It is asked about itself and not its parent, which is on the home folders' disk: the drive's checks, its UUID and its rule
refused "is not on btrfs" location "${T}/ext"
refused "not mounted at every start" location "${T}/loose"
settings location default >/dev/null
[[ ! -e "${T}/etc/udev.rules" ]] || fail "default left the udev rule"
mkdir "${T}/whole"
echo "${T}/whole whole-uuid btrfs rw,nofail" >>"${T}/mounts"
echo "${T}/whole rw,nofail" >>"${T}/fstab"
[[ "$(settings location "${T}/whole")" == *"each is sent there"* ]] || fail "a drive's own mount point was not taken for a drive"
grep -qx "uuid=whole-uuid" "${T}/etc/snapshot-location" || fail "the mount point's file: $(cat "${T}/etc/snapshot-location")"
grep -q 'ENV{ID_FS_UUID}=="whole-uuid"' "${T}/etc/udev.rules" || fail "the mount point's drive has no udev rule"
settings show --json | jq -e '.location.kind == "drive" and .location.reachable' >/dev/null || fail "the mount point: $(settings show --json | jq -c .location)"

echo "test-snapshot-location: ok"
