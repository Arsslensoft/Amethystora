#!/usr/bin/bash
# What the snapshots and the backup leave out, for 20-tests.sh, against stand-ins.
#
# amethystora-snapshot-exclude (root's): a folder left out stays the same folder at the same path with the same files, even
# while a program holds it, and only the list gains it; a folder that is a link, a file, the home itself, the snapshots, or
# one inside or around a folder already left out is refused; only root changes anything, and anyone else lists their own
# home's folders only. amethystora-home-snapshot empties the folders listed in each snapshot and nothing outside it, never
# through a link, and leaves no writable snapshot behind. A subvolume an earlier version made is made a plain folder with
# the same files when it is snapshotted again, keeping the subvolume beside when it changed meanwhile, and a run stopped
# half way is finished by the next. `recover` puts back what an earlier version left in its folder of root's, where the
# journal says it came from or beside that, never over anything. amethystora-snapshot-settings writes how often as a
# drop-in for the timer and says the space the snapshots hold only once btrfs has counted it. The stand-in btrfs copies
# where it would share, and makes a "subvolume" a folder with a mark in it (AMETHYSTORA_SNAPSHOT_TEST), which VM suite 70
# tries for real.
#
# amethystora-backup-exclude (the account's): the image's list until the first change, which copies it; a path inside the
# home or a pattern added once, removed as written, and the image's list again after reset; nothing outside the home.
#   bash test-snapshot-exclude.sh [SNAPSHOT-HELPER [BACKUP-HELPER [SETTINGS-HELPER [SNAPSHOT-TAKER]]]]

set -euo pipefail

SNAP="${1:-/usr/libexec/amethystora-snapshot-exclude}"
BACK="${2:-/usr/libexec/amethystora-backup-exclude}"
SETTINGS="${3:-/usr/libexec/amethystora-snapshot-settings}"
TAKE="${4:-/usr/libexec/amethystora-home-snapshot}"
T="$(realpath "$(mktemp -d)")"
trap 'rm -rf "${T}"' EXIT
chmod 0755 "${T}"
fail() { echo "test-snapshot-exclude: $*" >&2; exit 1; }

# --- The snapshots --------------------------------------------------------------------------------------------------------------

H="${T}/home"
mkdir -p "${T}/bin" "${T}/etc" "${T}/sys" "${H}/alice/Games/Library" "${H}/alice/Docs" "${H}/.snapshots/2026-10-10_1200"
echo "save" >"${H}/alice/Games/Library/save.dat"
echo "readme" >"${H}/alice/Games/readme"
echo "report" >"${H}/alice/Docs/report.txt"
ln -s Games "${H}/alice/Link"
echo "a file" >"${H}/alice/file"
# A btrfs that copies where a snapshot would share: a snapshot is a copy of the homes without the snapshots, a subvolume
# deleted is removed, a subvolume's id is its folder's inode, and quota groups are folders in the stand-in /sys
cat >"${T}/bin/btrfs" <<'EOF'
#!/usr/bin/bash
set -euo pipefail
sys="${AMETHYSTORA_SNAPSHOT_SYSFS}"
case "$1 $2" in
    "subvolume snapshot")
        shift 2
        while [[ "$1" == -* ]]; do [[ "$1" == -i ]] && { echo "$2" >>"${sys}/joined"; shift; }; shift; done
        mkdir -- "$2"
        for entry in "$1"/* "$1"/.[!.]*; do
            [[ -e "${entry}" || -L "${entry}" ]] || continue
            [[ "${entry##*/}" == .snapshots || "${entry##*/}" == .amethystora-snapshot-exclude ]] && continue
            cp -a -- "${entry}" "$2/"
        done ;;
    "subvolume delete") [[ "$3" == -- ]] && shift; rm -rf -- "$3" ;;
    "inspect-internal rootid") [[ "$3" == -- ]] && shift; stat -c %i -- "$3" ;;
    "quota enable") echo "$*" >>"${sys}/log"; mkdir -p "${sys}/qgroups" && echo 1 >"${sys}/qgroups/inconsistent" ;;
    "quota disable") rm -rf -- "${sys}/qgroups" ;;
    "quota rescan" | "qgroup assign" | "qgroup remove" | "qgroup clear-stale") echo "$*" >>"${sys}/log" ;;
    "qgroup create") echo "$*" >>"${sys}/log"; mkdir -p "${sys}/qgroups/${3/\//_}" ;;
    "qgroup destroy") echo "$*" >>"${sys}/log"; [[ ! -e "${sys}/busy" ]] || exit 1; rm -rf -- "${sys}/qgroups/${3/\//_}" ;;
    *) exit 2 ;;
esac
EOF
cat >"${T}/bin/what-uses" <<EOF
#!/usr/bin/bash
# Holds what ${T}/held names
if [[ -f "${T}/held" && "\$4" == "\$(cat "${T}/held")" ]]; then
    echo '{"targets": [], "holders": [{"pid": 7, "name": "steam", "essential": false}], "truncated": false}'
else
    echo '{"targets": [], "holders": [], "truncated": false}'
fi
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
chmod 0755 "${T}/bin/btrfs" "${T}/bin/what-uses" "${T}/bin/date"
export AMETHYSTORA_SNAPSHOT_LOCK="${T}/lock" AMETHYSTORA_SNAPSHOT_HOMES="${H}" AMETHYSTORA_SNAPSHOT_EXCLUDES="${T}/etc/snapshot-excludes" \
    AMETHYSTORA_WHAT_USES="${T}/bin/what-uses" AMETHYSTORA_SNAPSHOT_TEST=1 AMETHYSTORA_SNAPSHOT_JOURNAL="${T}/journal" \
    AMETHYSTORA_SNAPSHOT_SYSFS="${T}/sys" AMETHYSTORA_SNAPSHOT_TIMER_DIR="${T}/etc/timer.d" \
    AMETHYSTORA_SNAPSHOT_SIZES="${T}/etc/snapshot-sizes" AMETHYSTORA_SNAPSHOT_SETTINGS="${SETTINGS}" \
    AMETHYSTORA_SNAPSHOT_PRUNED="${T}/pruned" AMETHYSTORA_SNAPSHOT_HOME_LINK="${T}/homelink" PATH="${T}/bin:${PATH}" \
    AMETHYSTORA_SNAPSHOT_LOCATION="${T}/etc/snapshot-location" AMETHYSTORA_SNAPSHOT_LOCATION_STATE="${T}/location-state"
unset SUDO_UID PKEXEC_UID
: >"${T}/journal"

snap() { env -u SUDO_UID -u PKEXEC_UID "${SNAP}" "$@"; }
settings() { env -u SUDO_UID -u PKEXEC_UID "${SETTINGS}" "$@"; }
# A snapshot as the timer takes it, named for this minute; the one before is put aside first, so that each run takes one
take() {
    local name
    name="$(date +%Y-%m-%d_%H%M)"
    [[ ! -e "${H}/.snapshots/${name}" ]] || mv -- "${H}/.snapshots/${name}" "${T}/older-${RANDOM}"
    "${TAKE}" >/dev/null || fail "taking a snapshot"
    S="${H}/.snapshots/${name}"
    [[ -d "${S}" ]] || fail "no snapshot ${name}: $(ls -A "${H}/.snapshots")"
}
refused() {
    local want="$1"
    shift
    local said
    if said="$(snap "$@" 2>&1)"; then fail "not refused: $* (${said})"; fi
    grep -qF -- "${want}" <<<"${said}" || fail "refused for another reason: $*: ${said}"
}

[[ "$(snap list)" == "Nothing is left out of the snapshots." ]] || fail "an empty list"
snap list --json | jq -e '.version == 1 and .possible and .excluded == []' >/dev/null || fail "an empty list as JSON"
refused "The snapshots themselves" add "${H}/.snapshots/2026-10-10_1200"

# Left out in place: the same folder at the same path, with the same files, written to as before, even while a program
# holds it, since nothing is moved
inode_before="$(stat -c %i "${H}/alice/Games")"
echo "${H}/alice/Games" >"${T}/held"
snap add "${H}/alice/Games" >/dev/null || fail "leaving Games out"
rm -f "${T}/held"
[[ "$(stat -c %i "${H}/alice/Games")" == "${inode_before}" ]] || fail "Games is not the same folder any more"
[[ ! -e "${H}/alice/Games/.amethystora-test-subvolume" ]] || fail "Games was made a subvolume"
[[ "$(cat "${H}/alice/Games/Library/save.dat")" == save && "$(cat "${H}/alice/Games/readme")" == readme ]] || fail "Games lost its files"
echo "save 2" >"${H}/alice/Games/Library/save.dat" || fail "Games cannot be written to"
[[ -z "$(find "${H}" -maxdepth 2 -name '*.amethystora-*')" && ! -e "${H}/.amethystora-snapshot-exclude" ]] || fail "leaving out left something behind"
grep -qxF "${H}/alice/Games" "${T}/etc/snapshot-excludes" || fail "the list lacks Games"
[[ "$(stat -c %a "${T}/etc/snapshot-excludes")" == 644 ]] || fail "the list is not readable by the accounts"
snap list --json | jq -e --arg p "${H}/alice/Games" '.excluded == [{path: $p, rel: "alice/Games", left_out: true, kind: "folder"}]' >/dev/null ||
    fail "the list as JSON: $(snap list --json)"
[[ "$(snap add "${H}/alice/Games")" == *"already left out"* ]] || fail "leaving Games out twice"
[[ "$(grep -c "^${H}/" "${T}/etc/snapshot-excludes")" == 1 ]] || fail "Games listed twice"

refused "is inside ${H}/alice/Games" add "${H}/alice/Games/Library"
refused "goes through a link" add "${H}/alice/Link"
refused "is not a folder" add "${H}/alice/file"
refused "is not inside a home folder" add "${H}/alice"
refused "is not inside a home folder" add "${T}/etc"
refused "There is no folder" add "${H}/alice/Nothing"
refused "Name a folder" add "-r"
# A newline in a name would be a second line of the list, any folder of anyone's: refused, whichever way it comes
mkdir -p "${H}/alice/bad"$'\n'"${H}/bob/Documents"
refused "control character" add "${H}/alice/bad"$'\n'"${H}/bob/Documents"
refused "Name a folder the list has" remove "${H}/alice/Games"$'\n'"x"
! grep -q "bob" "${T}/etc/snapshot-excludes" || fail "a newline in a name made a line of the list"
rm -rf "${H}/alice/bad"$'\n'*
# Lines written by hand: a slash at the end, or /home where that is a link to the homes, are the same folder, once
ln -s "${H}" "${T}/homelink"
mkdir -p "${H}/alice/Trail" "${H}/alice/Linked"
echo "linked" >"${H}/alice/Linked/f"
printf '%s\n' "${H}/alice/Trail/" "${T}/homelink/alice/Linked" "${H}/alice/Trail" >>"${T}/etc/snapshot-excludes"
snap list --json | jq -e '[.excluded[].rel] | (map(select(. == "alice/Trail")) | length == 1) and index("alice/Linked")' >/dev/null ||
    fail "hand-written lines: $(snap list --json)"
snap remove "${H}/alice/Trail" >/dev/null || fail "taking a hand-written line off"
! grep -q "Trail" "${T}/etc/snapshot-excludes" || fail "a hand-written line stayed: $(cat "${T}/etc/snapshot-excludes")"

# Only root changes it; anyone else reads their own home's folders
if command -v setpriv >/dev/null; then
    chmod -R a+rX "${T}"
    as_nobody() { setpriv --reuid=65534 --regid=65534 --clear-groups -- env HOME="$1" "${@:2}"; }
    if said="$(as_nobody "${H}/alice" "${SNAP}" add "${H}/alice/Docs" 2>&1)"; then fail "an account changed the list: ${said}"; fi
    grep -qF "This needs root" <<<"${said}" || fail "refused an account for another reason: ${said}"
    as_nobody "${H}/alice" "${SNAP}" list --json | jq -e '.excluded | map(.rel) == ["Games", "Linked"]' >/dev/null || fail "the account's own list"
    mkdir -p "${H}/bob"
    as_nobody "${H}/bob" "${SNAP}" list --json | jq -e '.excluded == []' >/dev/null || fail "another account's folders were listed"
    if said="$(as_nobody "${H}/alice" "${SETTINGS}" frequency daily 2>&1)"; then fail "an account changed how often: ${said}"; fi
    grep -qF "This needs root" <<<"${said}" || fail "refused how often for another reason: ${said}"
    if as_nobody "${H}/alice" "${SNAP}" recover >/dev/null 2>&1; then fail "an account recovered"; fi
fi

# The snapshot: Games there and empty, everything else as it is, the live folder untouched, and the writable snapshot it
# was made from gone. A folder on the list whose way in the snapshot goes through a link is not followed: the account
# swaps Stuff for a link to a stand-in for /etc, and root empties nothing there
mkdir -p "${H}/alice/Stuff/VMs" "${T}/outside/VMs"
echo "disk" >"${H}/alice/Stuff/VMs/disk.img"
: >"${T}/outside/VMs/keep"
snap add "${H}/alice/Stuff/VMs" >/dev/null || fail "leaving Stuff/VMs out"
mv -T "${H}/alice/Stuff" "${H}/alice/Stuff.real" && ln -s "${T}/outside" "${H}/alice/Stuff"
take
[[ -d "${S}/alice/Games" && -z "$(ls -A "${S}/alice/Games")" ]] || fail "the snapshot has Games: $(ls -lAR "${S}/alice/Games")"
[[ "$(cat "${S}/alice/Docs/report.txt")" == report ]] || fail "the snapshot lacks what is not left out"
[[ "$(cat "${H}/alice/Games/Library/save.dat")" == "save 2" ]] || fail "taking the snapshot touched the live Games"
[[ "$(ls -A "${T}/outside/VMs")" == keep ]] || fail "the snapshot followed a link out of itself"
[[ -L "${S}/alice/Stuff" ]] || fail "the snapshot does not have the link as it was"
[[ -z "$(ls -A "${H}/.snapshots/.taking" 2>/dev/null)" ]] || fail "the writable snapshot was left: $(ls -A "${H}/.snapshots/.taking")"
[[ "$(stat -c %a "${H}/.snapshots/.taking")" == 700 ]] || fail "the writable snapshots' folder is open to the accounts"
[[ ! -e "${H}/.snapshots/2026-10-10_1200" ]] || fail "a snapshot older than two weeks was kept"
# What leaving them out cost, for the settings and Backups to say: the files deleted from the snapshot's copy, and how long
read -r took files name <"${T}/pruned" || fail "how long leaving out took was not kept"
[[ "${took}" =~ ^[0-9]+$ && "${files}" -ge 3 && "${name}" == "${S##*/}" ]] || fail "what leaving out cost: $(cat "${T}/pruned")"
settings show --json | jq -e --argjson files "${files}" '.pruned.files == $files' >/dev/null || fail "the settings do not say what leaving out cost"
[[ -d "${S}/alice/Linked" && -z "$(ls -A "${S}/alice/Linked")" && "$(cat "${H}/alice/Linked/f")" == linked ]] ||
    fail "a folder listed under the link to the homes was not left out"
snap remove "${H}/alice/Linked" >/dev/null || fail "taking the line under the link off"
rm -f "${H}/alice/Stuff" && mv -T "${H}/alice/Stuff.real" "${H}/alice/Stuff"
snap remove "${H}/alice/Stuff/VMs" >/dev/null || fail "snapshotting Stuff/VMs again"
# A run stopped half way left a writable snapshot: the next deletes it, and takes its own
mkdir -p "${H}/.snapshots/.taking/2026-10-10_1300/alice"
take
[[ ! -e "${H}/.snapshots/.taking/2026-10-10_1300" ]] || fail "what a stopped run left was kept"

# Snapshotted again: off the list, the same folder still, and in the next snapshot
snap remove "${H}/alice/Games" >/dev/null || fail "snapshotting Games again"
[[ "$(stat -c %i "${H}/alice/Games")" == "${inode_before}" && "$(cat "${H}/alice/Games/Library/save.dat")" == "save 2" ]] ||
    fail "Games changed on the way back"
! grep -qxF "${H}/alice/Games" "${T}/etc/snapshot-excludes" || fail "the list still has Games"
refused "is not left out" remove "${H}/alice/Games"
take
[[ "$(cat "${S}/alice/Games/Library/save.dat")" == "save 2" ]] || fail "the next snapshot lacks Games"

# A folder an earlier version made a subvolume: listed as one, refused while held, and a plain folder with the same
# files after remove, made beside it and swapped in, with nothing left beside it
mkdir -p "${H}/alice/Old/sub"
echo "old" >"${H}/alice/Old/sub/a.txt"
: >"${H}/alice/Old/.amethystora-test-subvolume"
echo "${H}/alice/Old" >>"${T}/etc/snapshot-excludes"
snap list --json | jq -e '.excluded[] | select(.rel == "alice/Old") | .kind == "subvolume" and .left_out' >/dev/null || fail "an earlier version's subvolume"
echo "${H}/alice/Old" >"${T}/held"
refused "Close what is using ${H}/alice/Old first: steam" remove "${H}/alice/Old"
rm -f "${T}/held"
snap remove "${H}/alice/Old" >/dev/null || fail "snapshotting an earlier version's subvolume again"
[[ ! -e "${H}/alice/Old/.amethystora-test-subvolume" && "$(cat "${H}/alice/Old/sub/a.txt")" == old ]] || fail "Old is not a plain folder with its files"
[[ ! -e "${H}/alice/.Old.amethystora-plain" ]] || fail "the subvolume was left beside Old though it held the same"
! grep -qxF "${H}/alice/Old" "${T}/etc/snapshot-excludes" || fail "the list still has Old"
# ...and one a program writes to while it is copied keeps the subvolume beside, with what was written, and says so
mkdir -p "${H}/alice/Busy"
echo "one" >"${H}/alice/Busy/a.txt"
: >"${H}/alice/Busy/.amethystora-test-subvolume"
echo "${H}/alice/Busy" >>"${T}/etc/snapshot-excludes"
real_cp="$(command -v cp)"
cat >"${T}/bin/cp" <<EOF
#!/usr/bin/bash
"${real_cp}" "\$@" || exit
[[ "\$*" == *"Busy/."* ]] && sleep 0.05 && echo "written meanwhile" >"${H}/alice/Busy/late.txt"
exit 0
EOF
chmod 0755 "${T}/bin/cp"
said="$(snap remove "${H}/alice/Busy" 2>&1)" || fail "snapshotting Busy again: ${said}"
rm -f "${T}/bin/cp"
[[ "${said}" == *"kept in ${H}/alice/.Busy.amethystora-plain"* ]] || fail "what changed while Busy was copied was not said: ${said}"
[[ "$(cat "${H}/alice/.Busy.amethystora-plain/late.txt")" == "written meanwhile" ]] || fail "what was written meanwhile was lost"
# ...and a run stopped before the swap left a copy, which the next makes again
mkdir -p "${H}/alice/Half" "${H}/alice/.Half.amethystora-plain"
echo "whole" >"${H}/alice/Half/a.txt"
: >"${H}/alice/Half/.amethystora-test-subvolume"
echo "${H}/alice/Half" >>"${T}/etc/snapshot-excludes"
snap remove "${H}/alice/Half" >/dev/null || fail "finishing a stopped run"
[[ "$(cat "${H}/alice/Half/a.txt")" == whole && ! -e "${H}/alice/Half/.amethystora-test-subvolume" && ! -e "${H}/alice/.Half.amethystora-plain" ]] ||
    fail "a stopped run was not finished: $(ls -lA "${H}/alice")"
# ...and a run stopped after the swap, before the two were compared: the plain folder has the name, the subvolume waits beside
# it under the hidden one. remove finishes it, and so does recover (at every start) for one still listed
for name in Swapped Swapped2; do
    mkdir -p "${H}/alice/${name}/sub"
    echo "same" >"${H}/alice/${name}/sub/a.txt"
    cp -a "${H}/alice/${name}" "${H}/alice/.${name}.amethystora-plain"
    : >"${H}/alice/.${name}.amethystora-plain/.amethystora-test-subvolume"
    touch -r "${H}/alice/${name}" "${H}/alice/.${name}.amethystora-plain"
    echo "${H}/alice/${name}" >>"${T}/etc/snapshot-excludes"
done
snap remove "${H}/alice/Swapped" >/dev/null || fail "finishing a run stopped after the swap"
[[ ! -e "${H}/alice/.Swapped.amethystora-plain" && "$(cat "${H}/alice/Swapped/sub/a.txt")" == same ]] || fail "the subvolume was left beside: $(ls -lA "${H}/alice")"
! grep -qxF "${H}/alice/Swapped" "${T}/etc/snapshot-excludes" || fail "the list still has Swapped"
snap recover >/dev/null || fail "recover finishing a run stopped after the swap"
[[ ! -e "${H}/alice/.Swapped2.amethystora-plain" && "$(cat "${H}/alice/Swapped2/sub/a.txt")" == same ]] || fail "recover left the subvolume beside"
grep -qxF "${H}/alice/Swapped2" "${T}/etc/snapshot-excludes" || fail "recover took Swapped2 off the list, which nobody asked"
snap remove "${H}/alice/Swapped2" >/dev/null || fail "snapshotting Swapped2 again"

# What an earlier version left in its folder of root's goes back to its owner (a stand-in account, 65534): the folder to
# the path the journal says it came from, the copy beside it, never over what is there, and a folder from no known
# command into the home folder; nothing is deleted, and a second run has nothing to do
STAGE="${H}/.amethystora-snapshot-exclude"
mkdir -p "${H}/carol/Code" "${STAGE}/aaaaaa/old/src" "${STAGE}/aaaaaa/new/src" "${STAGE}/bbbbbb/new" "${STAGE}/cccccc/old"
echo "mine" >"${STAGE}/aaaaaa/old/src/main.rs"
echo "min" >"${STAGE}/aaaaaa/new/src/main.rs"
echo "copy" >"${STAGE}/bbbbbb/new/copy.txt"
echo "?" >"${STAGE}/cccccc/old/what.txt"
echo "restored by hand" >"${H}/carol/Code/README"
chown -R 65534:65534 "${H}/carol" "${STAGE}"/*/*
chown root:root "${STAGE}"
chmod 0700 "${STAGE}"
now="$(date +%s)"
printf '%s.000001 host sudo[11]:  carol : TTY=pts/0 ; PWD=/ ; USER=root ; COMMAND=/usr/libexec/amethystora-snapshot-exclude add %s\n' \
    "$((now - 90000))" "${H}/carol/Too-old" "$((now - 30))" "${H}/carol/Projects" >"${T}/journal"
printf '%s.000001 host pkexec[12]: carol: Executing command [USER=root] [TTY=unknown] [CWD=/] [COMMAND=/usr/libexec/amethystora-snapshot-exclude add %s]\n' \
    "$((now - 20))" "${H}/carol/Code" >>"${T}/journal"
# Records no command was run from: sudo refusing one, and anything else that says it (a program of an account's can write the
# journal); the latest before bbbbbb, they must not count
printf '%s.000001 host sudo[13]:  carol : command not allowed ; TTY=pts/0 ; PWD=/ ; USER=root ; COMMAND=/usr/libexec/amethystora-snapshot-exclude add %s\n' \
    "$((now - 15))" "${H}/carol/Forged" >>"${T}/journal"
printf '%s.000001 host sudo[16]:  carol : 3 incorrect password attempts ; PWD=/ ; USER=root ; COMMAND=/usr/libexec/amethystora-snapshot-exclude add %s\n' \
    "$((now - 13))" "${H}/carol/Forged3" >>"${T}/journal"
printf '%s.000001 host carol[14]: COMMAND=/usr/libexec/amethystora-snapshot-exclude add %s\n' "$((now - 12))" "${H}/carol/Forged2" >>"${T}/journal"
# A copy root made as a subvolume and had not handed over yet: its owner is the one the record names, and it comes back a plain
# folder of theirs, never an unlisted subvolume the snapshots would skip without a word
mkdir -p "${STAGE}/dddddd/new"
echo "data" >"${STAGE}/dddddd/new/f.txt"
chown 65534:65534 "${STAGE}/dddddd/new/f.txt"
# A file of root's in the account's folder (a container's, what sudo wrote there) is root's in the copy too, and stays so;
# in what was moved aside nothing changes hands at all
install -m 0600 -o root -g root /dev/null "${STAGE}/dddddd/new/root-only"
install -m 0600 -o root -g root /dev/null "${STAGE}/aaaaaa/old/src/root-only"
: >"${STAGE}/dddddd/new/.amethystora-test-subvolume"
# Run without a terminal, which sudo then says nothing of
printf '%s.000001 host sudo[15]:  carol : PWD=/ ; USER=root ; COMMAND=/usr/libexec/amethystora-snapshot-exclude add %s\n' \
    "$((now - 6))" "${H}/carol/Data" >>"${T}/journal"
touch -d "@$((now - 25))" "${STAGE}/aaaaaa"
touch -d "@$((now - 10))" "${STAGE}/bbbbbb"
touch -d "@$((now - 200000))" "${STAGE}/cccccc"
touch -d "@$((now - 3))" "${STAGE}/dddddd"
said="$(snap recover 2>&1)" || fail "recovering: ${said}"
[[ "$(cat "${H}/carol/Projects/src/main.rs")" == mine ]] || fail "the folder did not go back where it came from: ${said}"
[[ "$(cat "${H}/carol/Projects ("*"copy, recovered "*")/src/main.rs")" == min ]] || fail "the copy was not put beside it: ${said}"
[[ "$(cat "${H}/carol/Code/README")" == "restored by hand" && "$(cat "${H}/carol/Code ("*"copy, recovered "*")/copy.txt")" == copy ]] ||
    fail "a copy of a folder put back by hand went over it, or nowhere: $(ls -lA "${H}/carol")"
[[ "$(cat "${H}/carol/Recovered folder (recovered "*")/what.txt")" == "?" ]] || fail "a folder from no known command was not put in the home folder: ${said}"
[[ ! -e "${STAGE}" ]] || fail "the folder of root's was left: $(ls -lAR "${STAGE}")"
[[ "$(stat -c %u "${H}/carol/Projects")" == 65534 ]] || fail "the folder put back changed hands"
[[ ! -e "${H}/carol/Forged" && ! -e "${H}/carol/Forged2" && ! -e "${H}/carol/Forged3" ]] || fail "a record of no command run decided where a folder went"
[[ "$(cat "${H}/carol/Data/f.txt")" == data && ! -e "${H}/carol/Data/.amethystora-test-subvolume" && ! -e "${H}/carol/.Data.amethystora-plain" ]] ||
    fail "the copy root had made did not come back a plain folder: ${said}"
[[ "$(stat -c %u "${H}/carol/Data/f.txt")" == 65534 ]] || fail "the copy root had made is not its owner's"
[[ "$(stat -c %u:%a "${H}/carol/Data/root-only")" == 0:600 && "$(stat -c %u:%a "${H}/carol/Projects/src/root-only")" == 0:600 ]] ||
    fail "a file of root's changed hands: $(stat -c '%n %u:%a' "${H}/carol/Data/root-only" "${H}/carol/Projects/src/root-only")"
snap recover >/dev/null || fail "recovering twice"
snap list --json | jq -e '.stranded == false' >/dev/null || fail "nothing is out of reach any more, but the list says so"
# The folder gone into is the one the kernel says, not the one bash's pwd -P does, which a folder swapped for a link and
# back while bash goes into it can fool: stand-ins for both, so that going into FOOL_AT lands in FOOL_TO
cat >"${T}/fool" <<'EOF'
cd() {
    if [[ -n "${FOOL_AT:-}" && "${!#}" == "${FOOL_AT}" ]]; then builtin cd -- "${FOOL_TO}" && FOOLED=1; else builtin cd "$@"; fi
}
pwd() { if [[ -n "${FOOLED:-}" ]]; then printf '%s\n' "${FOOL_AT}"; else builtin pwd "$@"; fi; }
EOF
mkdir -p "${H}/carol/Fooled" "${T}/fooled/Fooled"
: >"${T}/fooled/Fooled/.amethystora-test-subvolume"
if said="$(BASH_ENV="${T}/fool" FOOL_AT="${H}/carol" FOOL_TO="${T}/fooled" snap plain "${H}/carol/Fooled" 2>&1)"; then
    fail "a folder was made plain where bash said the shell was: ${said}"
fi
[[ "${said}" == *"changed while it was checked"* && -e "${T}/fooled/Fooled/.amethystora-test-subvolume" ]] ||
    fail "a fooled pwd, making a folder plain: ${said}"
rm -rf "${H}/carol/Fooled" "${T}/fooled"
mkdir -p "${STAGE}/ffffff/old" "${T}/fooled"
echo "moved" >"${STAGE}/ffffff/old/f.txt"
chown -R 65534:65534 "${STAGE}/ffffff/old" "${T}/fooled"
chmod 0700 "${STAGE}"
BASH_ENV="${T}/fool" FOOL_AT="${H}/carol" FOOL_TO="${T}/fooled" snap recover >/dev/null 2>&1 || true
[[ -z "$(ls -A "${T}/fooled")" ]] || fail "what was put back went where bash did not say the shell was: $(ls -A "${T}/fooled")"
[[ "$(cat "${STAGE}/ffffff/old/f.txt")" == moved ]] || fail "what could not be put back is gone"
rm -rf "${STAGE}" "${T}/fooled"
mkdir -p "${STAGE}"
chmod 0700 "${STAGE}"

# Something that cannot be put back (no account has a home for it) stays where it is: recover says so and fails, at boot it
# succeeds with a word in the journal, and the list says something is still out of reach, which Backups shows
mkdir -p "${STAGE}/eeeeee/old"
chown 65533:65533 "${STAGE}/eeeeee/old"
chmod 0700 "${STAGE}"
if snap recover >/dev/null 2>&1; then fail "recover said it put back what it could not"; fi
said="$(snap recover --at-boot 2>&1)" || fail "recover at boot failed over what is safe where it is: ${said}"
[[ "${said}" == *"stays in ${STAGE}"* ]] || fail "recover at boot did not say what stayed: ${said}"
[[ -d "${STAGE}/eeeeee/old" ]] || fail "what could not be put back went somewhere"
snap list --json | jq -e '.stranded' >/dev/null || fail "the list does not say something is out of reach"
[[ "$(snap list)" == *"still in ${STAGE}"* ]] || fail "the list as text does not say something is out of reach"
rm -rf "${STAGE}"

# How often, a drop-in for the timer that says its value, the timer's own again for every hour, and nothing else taken
settings show --json | jq -e '.frequency == "hourly" and .every == 3600 and (.frequencies | index("daily")) and .sizes.state == "off"' >/dev/null ||
    fail "how often, before: $(settings show --json)"
settings frequency 6h >/dev/null || fail "every 6 hours"
grep -qx 'OnCalendar=0/6:00' "${T}/etc/timer.d/50-amethystora-frequency.conf" || fail "the drop-in: $(cat "${T}/etc/timer.d/50-amethystora-frequency.conf")"
grep -qx 'OnCalendar=' "${T}/etc/timer.d/50-amethystora-frequency.conf" || fail "the drop-in does not clear the timer's own"
settings show --json | jq -e '.frequency == "6h" and .every == 21600' >/dev/null || fail "how often, after: $(settings show --json)"
settings frequency hourly >/dev/null || fail "every hour again"
[[ ! -e "${T}/etc/timer.d/50-amethystora-frequency.conf" ]] || fail "every hour kept a drop-in"
for bad in 5min "" hourly; do
    if settings frequency "${bad}" 6h >/dev/null 2>&1; then fail "how often took ${bad} 6h"; fi
done
if settings frequency 5min >/dev/null 2>&1; then fail "how often took 5min"; fi
[[ "$(settings every)" == 3600 ]] || fail "every, alone: $(settings every)"
# What systemd has is what is said: a drop-in of someone else's that makes it every 10 minutes is custom, and 600 seconds
cat >"${T}/bin/systemctl" <<'EOF'
#!/usr/bin/bash
[[ "$*" == "show -p TimersCalendar --value amethystora-home-snapshot.timer" ]] || exit 1
cat "${CALENDAR_SAYS}"
EOF
cat >"${T}/bin/systemd-analyze" <<'EOF'
#!/usr/bin/bash
# calendar --iterations=2 -- EXPRESSION: two times, as many seconds apart as the test's table says, as systemd prints them
# in UTC; asked in any other zone, nothing
[[ "${TZ:-}" == UTC ]] || exit 1
apart="$(grep -F -- "$4=" "${CALENDAR_APART}" | cut -d= -f2)"
[[ -n "${apart}" ]] || exit 1
echo "    Next elapse: $(date -u -d @1800000000 '+%a %Y-%m-%d %H:%M:%S UTC')"
echo "       From now: a while left"
echo "   Iteration #2: $(date -u -d @$((1800000000 + apart)) '+%a %Y-%m-%d %H:%M:%S UTC')"
EOF
chmod 0755 "${T}/bin/systemctl" "${T}/bin/systemd-analyze"
export CALENDAR_SAYS="${T}/calendar" CALENDAR_APART="${T}/apart"
printf '%s\n' '*-*-* *:00/10:00=600' '*-*-* 00/6:00:00=21600' >"${T}/apart"
echo '{ OnCalendar=*-*-* *:00/10:00 ; next_elapse=(null) }' >"${T}/calendar"
settings show --json | jq -e '.frequency == "custom" and .every == 600' >/dev/null || fail "someone else's drop-in: $(settings show --json)"
[[ "$(settings every)" == 600 ]] || fail "every, with someone else's drop-in"
settings frequency 6h >/dev/null
echo '{ OnCalendar=*-*-* 00/6:00:00 ; next_elapse=(null) }' >"${T}/calendar"
settings show --json | jq -e '.frequency == "6h" and .every == 21600' >/dev/null || fail "the timer as systemd has it: $(settings show --json)"
rm -f "${T}/bin/systemd-analyze"
# ...and with systemd's own systemd-analyze, where there is one: a day is a day and 6 hours 6 hours, whatever the zone, in a
# week summer time starts or not
if command -v systemd-analyze >/dev/null; then
    for zone in UTC America/New_York Europe/Berlin; do
        for pair in '*-*-* 00:00:00=86400' '*-*-* 00/6:00:00=21600' '*-*-* *:00/15:00=900'; do
            echo "{ OnCalendar=${pair%=*} ; next_elapse=(null) }" >"${T}/calendar"
            [[ "$(TZ="${zone}" settings every)" == "${pair#*=}" ]] || fail "every ${pair%=*} in ${zone}: $(TZ="${zone}" settings every)"
        done
    done
    echo '{ OnCalendar=*-*-* 00:00:00 ; next_elapse=(null) }' >"${T}/calendar"
    settings frequency daily >/dev/null
    TZ=America/New_York settings show --json | jq -e '.frequency == "daily"' >/dev/null || fail "once a day read as another schedule"
fi
rm -f "${T}/bin/systemctl"
settings frequency hourly >/dev/null
# Taking them more often than every hour when leaving the folders out took long says so; less often does not
echo "75 200000 2026-10-10_1200" >"${T}/pruned"
[[ "$(settings frequency 15min)" == *"took 75 seconds (200000 files)"* ]] || fail "every 15 minutes did not say what leaving out costs"
[[ "$(settings frequency 2h)" != *"took 75 seconds"* ]] || fail "every 2 hours warned of a cost it does not have"
settings frequency hourly >/dev/null

# The space they hold: off, being measured, then each snapshot's and all of them, from the stand-in /sys; never a number
# while btrfs is still counting, and never with simple quotas
settings show --json | jq -e '.snapshots | length > 0 and all(.exclusive == null)' >/dev/null || fail "sizes while off: $(settings show --json)"
settings sizes on >/dev/null || fail "measuring"
[[ "$(cat "${T}/etc/snapshot-sizes")" == $'enabled\ngroup' && -d "${T}/sys/qgroups/1_100" ]] || fail "measuring did not turn quota groups on with a group"
# The count turning quota groups on starts is waited for before any snapshot joins the group, and a new one is asked for after
awk '/^quota rescan -W/ { waited = NR } /^qgroup assign/ && !assigned { assigned = NR } /^quota rescan [^-]/ { again = NR }
    END { exit !(waited && assigned > waited && again > assigned) }' "${T}/sys/log" || fail "the order of the counts: $(cat "${T}/sys/log")"
settings show --json | jq -e '.sizes.state == "measuring" and .sizes.total == null and all(.snapshots[]; .exclusive == null)' >/dev/null ||
    fail "sizes while measuring: $(settings show --json)"
echo 0 >"${T}/sys/qgroups/inconsistent"
echo 8192 >"${T}/sys/qgroups/1_100/exclusive"
mkdir -p "${T}/sys/qgroups/0_$(stat -c %i "${S}")"
echo 4096 >"${T}/sys/qgroups/0_$(stat -c %i "${S}")/exclusive"
settings show --json | jq -e --arg id "${S##*/}" '.sizes == {state: "ready", on: true, total: 8192, enabled_here: true, group_here: true} and
    (.snapshots[] | select(.id == $id) | .exclusive == 4096)' >/dev/null || fail "sizes when measured: $(settings show --json)"
take
grep -qx 1/100 "${T}/sys/joined" || fail "a new snapshot did not join the group"
# btrfs marks its numbers wrong when one joins, and counts again only when asked to
[[ "$(tail -n 1 "${T}/sys/log")" == "quota rescan "* ]] || fail "btrfs was not asked to count again: $(cat "${T}/sys/log")"
echo squota >"${T}/sys/qgroups/mode"
settings show --json | jq -e '.sizes.state == "simple" and .sizes.total == null' >/dev/null || fail "sizes with simple quotas: $(settings show --json)"
rm -f "${T}/sys/qgroups/mode"
settings sizes off >/dev/null || fail "not measuring"
[[ ! -e "${T}/sys/qgroups" && ! -e "${T}/etc/snapshot-sizes" ]] || fail "not measuring left quota groups on"
# Quota groups someone else turned on stay on: measuring adds only the group of all snapshots, and stopping takes only that,
# its members out of it first, and says so when btrfs keeps it
mkdir -p "${T}/sys/qgroups"
echo 0 >"${T}/sys/qgroups/inconsistent"
settings sizes on >/dev/null || fail "measuring with quota groups on already"
settings show --json | jq -e '.sizes.enabled_here == false and .sizes.group_here and .sizes.on' >/dev/null || fail "someone else's quota groups: $(settings show --json)"
: >"${T}/sys/log"
: >"${T}/sys/busy"
if settings sizes off >/dev/null 2>&1; then fail "stopping said it was done when btrfs kept the group"; fi
[[ -e "${T}/etc/snapshot-sizes" && -d "${T}/sys/qgroups/1_100" ]] || fail "a group btrfs kept was forgotten"
rm -f "${T}/sys/busy"
settings sizes off >/dev/null || fail "not measuring, with someone else's quota groups"
[[ -d "${T}/sys/qgroups" && ! -d "${T}/sys/qgroups/1_100" && ! -e "${T}/etc/snapshot-sizes" ]] || fail "stopping took someone else's quota groups, or left its own group"
awk '/^qgroup remove/ && !removed { removed = NR } /^qgroup destroy/ { destroyed = NR } END { exit !(removed && destroyed > removed) }' "${T}/sys/log" ||
    fail "the group was destroyed before its members left it: $(cat "${T}/sys/log")"
# ...and a group of all the snapshots someone else made is theirs: neither destroyed nor called this one's
mkdir -p "${T}/sys/qgroups/1_100"
: >"${T}/sys/log"
settings sizes on >/dev/null || fail "measuring with someone else's group"
settings show --json | jq -e '.sizes.group_here == false and .sizes.on' >/dev/null || fail "someone else's group: $(settings show --json)"
settings sizes off >/dev/null || fail "not measuring, with someone else's group"
[[ -d "${T}/sys/qgroups/1_100" ]] || fail "stopping destroyed someone else's group"
! grep -q "^qgroup \(destroy\|create\)" "${T}/sys/log" || fail "someone else's group was made or destroyed: $(cat "${T}/sys/log")"
rm -rf "${T}/sys/qgroups"

# --- The backup -----------------------------------------------------------------------------------------------------------------

B="${H}/bob"
mkdir -p "${B}/Videos"
printf '# The image'"'"'s\n\n**/.cache\n**/node_modules\n' >"${T}/shipped"
back() { env -u XDG_CONFIG_HOME HOME="${B}" AMETHYSTORA_BACKUP_EXCLUDES_SHIPPED="${T}/shipped" "${BACK}" "$@"; }
OWN="${B}/.config/amethystora/backup-excludes"

back list --json | jq -e '.own == false and .entries == [{pattern: "**/.cache", shipped: true}, {pattern: "**/node_modules", shipped: true}]' >/dev/null ||
    fail "the image's list: $(back list --json)"
[[ ! -e "${OWN}" ]] || fail "listing wrote a file"
back add "~/Videos" >/dev/null || fail "leaving ~/Videos out"
grep -qxF "# The image's" "${OWN}" || fail "the first change did not start from the image's list"
back list --json | jq -e --arg v "${B}/Videos" '.own and (.entries | map(.pattern) == ["**/.cache", "**/node_modules", $v])
    and (.entries[2].shipped | not)' >/dev/null || fail "the account's list: $(back list --json)"
[[ "$(back add "${B}/Videos/")" == "Already left out"* ]] || fail "leaving ~/Videos out twice"
back add '**/build' >/dev/null || fail "a pattern"
for bad in /etc "${B}/../alice" '#comment' '-x' '~' ''; do
    if back add "${bad}" >/dev/null 2>&1; then fail "added ${bad}"; fi
done
back remove '**/.cache' >/dev/null || fail "backing up the cache again"
! grep -qxF '**/.cache' "${OWN}" || fail "the cache is still left out"
grep -qxF '**/node_modules' "${OWN}" || fail "removing one pattern took another"
if back remove '**/.cache' >/dev/null 2>&1; then fail "removed a pattern twice"; fi
back reset >/dev/null
[[ ! -e "${OWN}" ]] || fail "reset kept the account's list"
back list --json | jq -e '.own == false' >/dev/null || fail "the image's list again"

echo "test-snapshot-exclude: ok"
