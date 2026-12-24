#!/usr/bin/bash
# Backups (amethystora-backups, /usr/libexec/amethystora-restore) on a machine laid out as the installer lays it
# out, the home folders a btrfs subvolume of their own, with the hourly snapshots on and the daily backup going
# to an append-only rest-server: what the helper lists, finds and puts back from both, as the account; that
# putting back shares a snapshot's blocks, takes the SELinux label of where it lands, refuses what leads out of
# the home, and deletes nothing; and the window, used through its accessibility tree as a person would
# (atspi.py): back up now with the journal followed, the daily run, keep both, versions, look, the whole folder,
# a stale and a failed backup, the agent, setting up, Security, and opening it on a folder as Files does.
# `bootc install to-disk` makes no home subvolume, so phase 1 makes one, as the installer would have, and
# restarts.
# vmlab-paths: @ui/modules/pill/moving.js apps/backups/* @sf/usr/libexec/amethystora-restore @sf/usr/libexec/amethystora-backup* @sf/usr/libexec/amethystora-home-snapshot @sf/usr/libexec/amethystora-snapshot-exclude @sf/usr/libexec/amethystora-snapshot-settings @sf/usr/lib/systemd/system/amethystora-snapshot-exclude-recover.service @sf/*just/backup.just @sf/*just/security.just @sf/usr/share/user-tmpfiles.d/amethystora-restore.conf @sf/usr/libexec/amethystora-changes @sf/usr/libexec/amethystora-start-from-backup @sf/usr/lib/amethystora/backup-secrets.sh @sf/usr/lib/systemd/user/amethystora-backup-* @sf/usr/lib/firewalld/services/amethystora-backup-store.xml
source "$(dirname "$0")/lib.sh"
cd /

HERE="$(cd "$(dirname "$0")" && pwd)"
HOME_DIR="/var/home/${TEST_USER}"
SNAPSHOTS=/var/home/.snapshots
KEEP=/var/lib/vmlab-tests/backups
# restic's rest-server 0.14.0, run with --append-only as the plan asks of a backup server
REST_IMAGE=docker.io/restic/rest-server@sha256:d2aff06f47eb38637dff580c3e6bce4af98f386c396a25d32eb6727ec96214a5
REST_PASSWORD=vmlab-rest-account
REPO_PASSWORD=vmlab-repository-key
REPO="rest:http://${TEST_USER}:${REST_PASSWORD}@127.0.0.1:8000/${TEST_USER}/"
SHOWN="rest:http://127.0.0.1:8000/${TEST_USER}/"
# The window, as the accessibility tree names it, and its program
APP=amethystora-backups
BINARY=/usr/lib/amethystora-backups/amethystora-backups
# atspi.py where the account can run it: the suites' own folder is root's
ATSPI=/run/vmlab-backups/atspi.py
OPENED=/tmp/vmlab-opened

# After a restart, the session comes back by itself (GDM signs the account in). Without one after this suite's
# own restart, the home subvolume is what kept it away.
if ! wait_for 300 has_session; then
    if [[ "${SUITE_PHASE}" == 1 ]]; then
        skip "no session for ${TEST_USER} (10-account.sh)"
    else
        not_ok "no session for ${TEST_USER} after the restart onto the home subvolume" \
            "system: $(systemctl is-system-running 2>&1)" "$(systemctl list-jobs --no-pager 2>&1 | head -n 8)" \
            "$(findmnt /var/home 2>&1)" "$(grep -v '^#' /etc/fstab 2>&1)" \
            "$(journalctl -b -p warning -u gdm -u var-home.mount --no-pager -o cat 2>&1 | tail -n 10)"
    fi
    finish
fi

if [[ "${SUITE_PHASE}" == 1 ]] && ! home_subvolume; then
    make_home_subvolume
    reboot_and_continue
fi

if home_subvolume; then
    ok "the home folders are a btrfs subvolume of their own"
else
    not_ok "/var/home is not a btrfs subvolume after the restart" "$(findmnt /var/home)" "$(grep home /etc/fstab)"
    finish
fi

uid="$(id -u "${TEST_USER}")"
# The account, with its session's bus, as a terminal in its session has it
as_tester() { user_bus env HOME="${HOME_DIR}" USER="${TEST_USER}" LOGNAME="${TEST_USER}" "$@"; }
TTY_TESTER=(runuser -u "${TEST_USER}" -- env HOME="${HOME_DIR}" USER="${TEST_USER}" LOGNAME="${TEST_USER}"
    XDG_RUNTIME_DIR="/run/user/${uid}" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${uid}/bus")
# The helper as the window runs it: its JSON on standard output, whether it succeeded or not
restore() { as_tester /usr/libexec/amethystora-restore "$@" --json; }
# json_check WHAT JSON FILTER: ok when FILTER is true of JSON
json_check() {
    if jq -e "$3" <<<"$2" >/dev/null 2>&1; then ok "$1"; else not_ok "$1" "$(head -c 3000 <<<"$2")"; fi
}
newest_snapshot() { find "${SNAPSHOTS}" -mindepth 1 -maxdepth 1 -regextype egrep -regex '.*/[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{4}' -printf '%f\n' | sort | tail -n 1; }
# A snapshot named for a minute none has yet: snapshots are named to the minute
snapshot() {
    sleep $((61 - $(date +%-S)))
    systemctl start amethystora-home-snapshot.service && newest_snapshot
}
backup_ids() { restore points | jq -r '.points[] | select(.source == "backup") | .id'; }
in_home() { as_tester bash -c "cd ~ && $1"; }

# --- The window, through its accessibility tree ---------------------------------------------------------

# atspi.py on the window, as the account, on its session's accessibility bus
atspi() { user_bus python3 "${ATSPI}" "${APP}" "$@"; }
# Whether the window shows TEXT (a name, a label's text)
has() { atspi has "$1"; }
# What the window says, one line each
says() { atspi text 2>/dev/null; }
# atspi_state TEXT STATE: the first widget named TEXT is checked, selected...
atspi_state() {
    user_bus python3 - "${ATSPI%/*}" "${APP}" "$1" "$2" <<'EOF'
import sys
sys.path.insert(0, sys.argv[1])
import atspi
from gi.repository import Atspi
app = atspi.application(sys.argv[2])
node = atspi.find(app, sys.argv[3]) if app else None
sys.exit(0 if node and node.get_state_set().contains(getattr(Atspi.StateType, sys.argv[4].upper())) else 1)
EOF
}
# The window, started as its launcher starts it, in English; ARGS after its own
WINDOW_UNIT=""
window() {
    WINDOW_UNIT="vmlab-backups-${RANDOM}"
    user_bus systemd-run --user --unit="${WINDOW_UNIT}" --collect --quiet --setenv=LC_ALL=en_US.UTF-8 \
        --setenv=LANGUAGE=en -- /usr/bin/amethystora-backups "$@"
    # What is set up and every point in time read, the folder's heading shown
    atspi wait 120 "as it was" >/dev/null 2>&1
}
# Closed as quitting closes it: its main process told to end
close_window() {
    [[ -z "${WINDOW_UNIT}" ]] || user_systemctl kill --kill-whom=main --signal=SIGTERM "${WINDOW_UNIT}.service" >/dev/null 2>&1
    wait_for 30 sh -c "! pgrep -u ${TEST_USER} -f '^${BINARY}'"
}
# What the window calls a point in time, as a screen reader hears it: its day, its time and where it is kept,
# in American English as the window is started (en_US: "Today, 02:05 PM, On this machine")
point_label() {
    local point time day
    point="$(restore points | jq -c --arg id "$1" '.points[] | select(.id == $id)')"
    time="$(jq -r .time <<<"${point}")"
    case "$(date -d "@${time}" +%F)" in
        "$(date +%F)") day=Today ;;
        "$(date -d yesterday +%F)") day=Yesterday ;;
        *) day="$(LC_ALL=en_US.UTF-8 date -d "@${time}" '+%A, %B %-d')" ;;
    esac
    printf '%s, %s, %s' "${day}" "$(LC_ALL=en_US.UTF-8 date -d "@${time}" '+%I:%M %p')" \
        "$([[ "$(jq -r .source <<<"${point}")" == local ]] && echo 'On this machine' || echo 'In the backup')"
}
# Shown at the point the timeline names LABEL (point_label), with the folder whose heading is HEADING read
showing() {
    atspi_state "$1" selected && has "$2 as it was" && ! has "Reading the folder…"
}
# Shown at the point ID, so
shown_at() {
    local label
    label="$(point_label "$1")" && wait_for "$3" showing "${label}" "$2"
}
# The timeline's point ID picked, and its listing of the folder shown read
go_to() {
    local label
    label="$(point_label "$1")"
    atspi click "${label}" button >/dev/null && wait_for 180 showing "${label}" "$2"
}
# The folder NAME in the listing opened, the window then at POINT
open_folder() {
    atspi click "$1" button >/dev/null && shown_at "$2" "$1" 180
}
# A row of the folder ticked, once the list shows it, and seen ticked
select_file() { atspi wait 60 "Select $1" >/dev/null && atspi check "Select $1" on && wait_for 30 atspi_state "Select $1" checked; }
# The last thing done in the window came to TEXT, once it has
banner_says() {
    if wait_for 300 has "$1"; then
        ok "$2"
    else
        not_ok "$2" "$(says | tail -n 30)"
    fi
}
# What Ctrl+R does: what is set up and every point read again, as the application's own action, whose
# outcome the checks after it wait for
reload() {
    user_bus gdbus call --session --dest org.amethystora.Backups --object-path /org/amethystora/Backups \
        --method org.gtk.Actions.Activate reload '[]' '{}' >/dev/null
}
# Each row of a folder is named for its entry and how it is now
rows_marked() { has 'report.txt, Changed since' && has 'big.bin, Same as now'; }
versions_read() { has 'Versions of report.txt' && ! has 'Looking for every version'; }
stale_said() { has "No backup has succeeded for 8 days" && has "Last good backup 8 days ago"; }
show_status() { atspi click Status button >/dev/null && atspi wait 30 "Daily backup" >/dev/null; }
show_browse() { atspi click Browse button >/dev/null && atspi wait 60 "as it was" >/dev/null; }

cleanup() {
    close_window
    pkill -TERM -o -u "${TEST_USER}" -f '^/usr/lib/amethystora-security/amethystora-security' 2>/dev/null
    pkill -u "${TEST_USER}" -f 'amethystora-agent diagnose|amethystora-in-terminal ame backup' 2>/dev/null
    as_tester systemctl --user disable --now amethystora-backup.timer >/dev/null 2>&1
    rm -f "${HOME_DIR}/.config/amethystora/backup.env" "${HOME_DIR}/.config/amethystora/backup-password" \
        "${HOME_DIR}/.local/state/amethystora/backup-last-success" "${HOME_DIR}/.local/share/applications/vmlab-opener.desktop" \
        "${HOME_DIR}/escape" "${OPENED}"
    sed -i '/vmlab-opener/d' "${HOME_DIR}/.config/mimeapps.list" 2>/dev/null
    chmod -R u+w "${HOME_DIR}/.cache/amethystora-restore" 2>/dev/null
    rm -rf "${HOME_DIR}/.cache/amethystora-restore"
    podman rm -f vmlab-rest >/dev/null 2>&1
    rm -rf "${KEEP}" /run/vmlab-backups
}
trap cleanup EXIT
since="$(date '+%F %T')"

# --- What it starts from -------------------------------------------------------------------------------

# Nothing of a backup that a suite before this one set up
as_tester systemctl --user disable --now amethystora-backup.timer >/dev/null 2>&1
rm -f "${HOME_DIR}/.config/amethystora/backup.env" "${HOME_DIR}/.config/amethystora/backup-password" \
    "${HOME_DIR}/.local/state/amethystora/backup-last-success"

# The hourly snapshots, through Security's own switch
out="$(in_terminal 120 'Turn ransomware protection on' 'y' -- ame security ransomware on 2>&1)"
if systemctl is-enabled --quiet amethystora-home-snapshot.timer && [[ -n "$(newest_snapshot)" ]]; then
    ok "ame security ransomware on turns the hourly snapshots on and takes the first"
else
    not_ok "the hourly snapshots did not come on" "$(tail -n 15 <<<"${out}")"
    finish
fi

# The backup server: rest-server in append-only mode, an account for the test account, and its repository
# private to it, as the plan asks of a server
mkdir -p "${KEEP}/rest"
podman rm -f vmlab-rest >/dev/null 2>&1
if ! out="$(podman pull -q "${REST_IMAGE}" 2>&1)"; then
    not_ok "rest-server could not be pulled" "${out}"
    finish
fi
install -m 0640 /dev/null "${KEEP}/rest/.htpasswd"
podman run --rm -v "${KEEP}/rest:/data:Z" --entrypoint create_user "${REST_IMAGE}" "${TEST_USER}" "${REST_PASSWORD}" >/dev/null 2>&1
podman run -d --name vmlab-rest -p 127.0.0.1:8000:8000 -v "${KEEP}/rest:/data:Z" \
    -e OPTIONS="--append-only --private-repos" "${REST_IMAGE}" >/dev/null
check "an append-only rest-server answers" wait_for 60 curl -s -o /dev/null http://127.0.0.1:8000/

# What there is to go back to: files as they were at the first snapshot (S1), the first backup (B1, with
# report.txt changed once more) and the second snapshot (S2)
in_home 'mkdir -p Documents/notes .ssh && printf "version 1\n" >Documents/report.txt && printf "a 1\n" >Documents/notes/a.txt &&
    printf "b 1\n" >Documents/notes/b.txt && printf "gone\n" >Documents/gone.txt && printf "known 1\n" >.ssh/vmlab-known &&
    head -c 33554432 /dev/urandom >Documents/big.bin'
S1="$(snapshot)"
check "a snapshot holds the test files" test -f "${SNAPSHOTS}/${S1}/${TEST_USER}/Documents/report.txt"

# A folder left out of the snapshots (amethystora-snapshot-exclude, as `ame security ransomware exclude add` runs it under
# sudo): left where it is, the same folder with the same files, owner and label, even while a program of the account is in
# it; empty in the next snapshot, which no writable snapshot outlives; listed for the account, changed only by root, and in
# the next snapshot again after remove, with what was written meanwhile
EXCLUDE=/usr/libexec/amethystora-snapshot-exclude
TESTER_UID="$(id -u "${TEST_USER}")"
in_home 'mkdir -p Games/Library && printf "save 1\n" >Games/Library/save.dat'
label_before="$(stat -c %C "${HOME_DIR}/Games")"
inode_before="$(stat -c %i "${HOME_DIR}/Games")"
# The security watcher reads each hour's changes from the snapshots (SNAPSHOT_WATCH): a folder taken out of them, or put back,
# moves its files out of or into them, which must never read as a wiper deleting the account's files. Real btrfs send, not a dump
EVENTS=/var/log/amethystora-security-events.jsonl
watch_before="$(/usr/libexec/amethystora-security-config SNAPSHOT_WATCH)"
/usr/libexec/amethystora-security-config set SNAPSHOT_WATCH on >/dev/null
in_home 'for i in $(seq 1 400); do printf "level %s\n" "$i" >"Games/Library/level $i.txt"; done'
snapshot >/dev/null
timeout 600 /usr/libexec/amethystora-security-watch >/dev/null 2>&1
events_at=0
[[ -f "${EVENTS}" ]] && events_at="$(wc -l <"${EVENTS}")"
no_wiper() {
    local found
    found="$(tail -n +"$((events_at + 1))" "${EVENTS}" 2>/dev/null | jq -c 'select(.key == "snapshot-watch" and .level == "critical")')"
    [[ -z "${found}" ]] || { echo "${found}"; return 1; }
}
as_tester bash -c 'cd ~/Games && exec sleep 120' &
holder=$!
wait_for 10 pgrep -u "${TEST_USER}" -x sleep >/dev/null
check "a folder of the home is left out of the snapshots, while a program is in it" env SUDO_UID="${TESTER_UID}" "${EXCLUDE}" add "${HOME_DIR}/Games"
kill "${holder}" 2>/dev/null; pkill -u "${TEST_USER}" -x sleep 2>/dev/null; wait "${holder}" 2>/dev/null
check "it is the same folder where it was" test "$(stat -c %i "${HOME_DIR}/Games")" = "${inode_before}"
check "not a subvolume" test "$(stat -c %i "${HOME_DIR}/Games")" != 256
check "with its files" grep -qx "save 1" "${HOME_DIR}/Games/Library/save.dat"
check "the account's, with the label it had" test "$(stat -c '%U %C' "${HOME_DIR}/Games")" = "${TEST_USER} ${label_before}"
check "and the account can write to it" in_home 'printf "save 2\n" >Games/Library/save.dat'
check "nothing was moved into a folder of root's" test ! -e /var/home/.amethystora-snapshot-exclude
check "the list names it" grep -qxF "${HOME_DIR}/Games" /etc/amethystora/snapshot-excludes
S_OUT="$(snapshot)"
check "the next snapshot has it empty" test -z "$(ls -A "${SNAPSHOTS}/${S_OUT}/${TEST_USER}/Games" 2>&1)"
check "and still has everything else" test -f "${SNAPSHOTS}/${S_OUT}/${TEST_USER}/Documents/report.txt"
check "read-only" test "$(btrfs property get -ts "${SNAPSHOTS}/${S_OUT}" ro)" = "ro=true"
check "and the writable one it was made from is gone" test -z "$(ls -A "${SNAPSHOTS}/.taking" 2>/dev/null)"
check "which no account can open" test "$(stat -c %U:%a "${SNAPSHOTS}/.taking")" = root:700
check "the live folder kept what the snapshot left out" grep -qx "save 2" "${HOME_DIR}/Games/Library/save.dat"
check "the watcher reads 401 files leaving the snapshots" timeout 600 /usr/libexec/amethystora-security-watch
check "as no wiper's" no_wiper
check "the account lists its own" sh -c "runuser -u '${TEST_USER}' -- '${EXCLUDE}' list --json | jq -e '.excluded == [{path: \"${HOME_DIR}/Games\", rel: \"Games\", left_out: true, kind: \"folder\"}]'"
check "the account cannot change it" sh -c "! runuser -u '${TEST_USER}' -- '${EXCLUDE}' add '${HOME_DIR}/Documents' 2>/dev/null"
check "the report says a folder is left out" sh -c "runuser -u '${TEST_USER}' -- /usr/libexec/amethystora-security-status --json |
    jq -e '.checks[] | select(.id == \"home-snapshots\") | .details | any(test(\"left out\"))'"
check "it is snapshotted again" env SUDO_UID="${TESTER_UID}" "${EXCLUDE}" remove "${HOME_DIR}/Games"
check "still the same folder" test "$(stat -c %i "${HOME_DIR}/Games")" = "${inode_before}"
check "with what was written while it was left out" grep -qx "save 2" "${HOME_DIR}/Games/Library/save.dat"
check "off the list" sh -c "! grep -qxF '${HOME_DIR}/Games' /etc/amethystora/snapshot-excludes"
S_IN="$(snapshot)"
check "and in the next snapshot" grep -qx "save 2" "${SNAPSHOTS}/${S_IN}/${TEST_USER}/Games/Library/save.dat"
check "the watcher reads them coming back" timeout 600 /usr/libexec/amethystora-security-watch
check "as no wiper's either" no_wiper
/usr/libexec/amethystora-security-config set SNAPSHOT_WATCH "${watch_before:-off}" >/dev/null
in_home 'rm -rf Games'

# A folder an earlier version made a subvolume, on a real disk: listed as one, and snapshotted again as a plain folder with
# its files and label, made by the account itself, with no subvolume left beside it
in_home 'btrfs subvolume create Old >/dev/null && mkdir -p Old/sub && printf "old\n" >Old/sub/a.txt'
label_before="$(stat -c %C "${HOME_DIR}/Old")"
echo "${HOME_DIR}/Old" >>/etc/amethystora/snapshot-excludes
check "an earlier version's subvolume is listed as one" sh -c "runuser -u '${TEST_USER}' -- '${EXCLUDE}' list --json | jq -e '.excluded[] | select(.rel == \"Old\") | .kind == \"subvolume\"'"
check "it is snapshotted again" env SUDO_UID="${TESTER_UID}" "${EXCLUDE}" remove "${HOME_DIR}/Old"
check "a plain folder now" test "$(stat -c %i "${HOME_DIR}/Old")" != 256
check "with its files, the account's, and its label" sh -c "grep -qx old '${HOME_DIR}/Old/sub/a.txt' && test \"\$(stat -c '%U %C' '${HOME_DIR}/Old')\" = '${TEST_USER} ${label_before}'"
check "and nothing left beside it" test ! -e "${HOME_DIR}/.Old.amethystora-plain"
in_home 'rm -rf Old'

# What an earlier version left in its folder of root's, on a real disk: the folder goes back to where the journal's record of
# the command says it came from, its half-made copy beside it (a plain folder, never a subvolume the snapshots skip), both the
# account's, and the folder of root's goes; the unit that does it at every start then has nothing to do
STAGE=/var/home/.amethystora-snapshot-exclude
# sudo's own record of the command, as the earlier version's run left it: the folder is not there yet, so the helper refuses
# and lists nothing, and sudo has logged the command all the same. Then one the account forges, later, which must not count:
# only sudo's and pkexec's own lines name where a folder came from
check "a folder that is not there is refused" sh -c "! sudo /usr/libexec/amethystora-snapshot-exclude add '${HOME_DIR}/Moved' >/dev/null 2>&1"
check "and not listed" sh -c "! grep -qF '${HOME_DIR}/Moved' /etc/amethystora/snapshot-excludes"
sleep 1
runuser -u "${TEST_USER}" -- logger -t sudo "  ${TEST_USER} : TTY=pts/0 ; PWD=/ ; USER=root ; COMMAND=/usr/libexec/amethystora-snapshot-exclude add ${HOME_DIR}/Forged"
sleep 2
in_home 'mkdir -p Moved/inner && printf "moved\n" >Moved/inner/f.txt'
install -d -m 0700 -o root -g root "${STAGE}" "${STAGE}/vmlab1"
mv -T "${HOME_DIR}/Moved" "${STAGE}/vmlab1/old"
btrfs subvolume create "${STAGE}/vmlab1/new" >/dev/null && cp -a --reflink=always "${STAGE}/vmlab1/old/inner" "${STAGE}/vmlab1/new/"
chown "${TEST_USER}:" "${STAGE}/vmlab1/new"
check "the unit that puts it back at every start runs while there is something to" systemctl start amethystora-snapshot-exclude-recover.service
check "the folder is where it was" grep -qx moved "${HOME_DIR}/Moved/inner/f.txt"
check "the account's" test "$(stat -c %U "${HOME_DIR}/Moved")" = "${TEST_USER}"
check "its copy beside it" sh -c "ls -d '${HOME_DIR}/Moved (copy, recovered '*')' && grep -qx moved '${HOME_DIR}/Moved (copy, recovered '*')/inner/f.txt'"
check "a plain folder, not a subvolume the snapshots would skip" sh -c "test \"\$(stat -c %i '${HOME_DIR}/Moved (copy, recovered '*')')\" != 256"
check "and the folder of root's is gone" test ! -e "${STAGE}"
check "the forged record decided nothing" test ! -e "${HOME_DIR}/Forged"
check "the unit has nothing to do from then on, and succeeds" sh -c "systemctl start amethystora-snapshot-exclude-recover.service && systemctl show -p Result --value amethystora-snapshot-exclude-recover.service | grep -qx success"
# What cannot be put back (nobody's home holds it) stays where it is: the unit still succeeds, says so in the journal, and the
# account's list says something is out of reach, which Backups shows
install -d -m 0700 -o root -g root "${STAGE}" "${STAGE}/vmlab2"
install -d -m 0700 -o 4242 -g 4242 "${STAGE}/vmlab2/old"
check "the unit succeeds over what it cannot put back" systemctl restart amethystora-snapshot-exclude-recover.service
check "which stays where it is" test -d "${STAGE}/vmlab2/old"
check "and the journal says so" sh -c "journalctl -u amethystora-snapshot-exclude-recover.service -n 20 --no-pager | grep -q 'stays in ${STAGE}'"
check "and the account's list" sh -c "runuser -u '${TEST_USER}' -- '${EXCLUDE}' list --json | jq -e '.stranded'"
rm -rf "${STAGE}"
in_home 'rm -rf Moved "Moved (copy, recovered "*")"'

# How often, from `ame security ransomware frequency`: a drop-in the timer takes at once, which the Backups window reads,
# and the timer's own again for every hour
SETTINGS=/usr/libexec/amethystora-snapshot-settings
check "every 6 hours" "${SETTINGS}" frequency 6h
check "the timer takes it" sh -c "systemctl show -p TimersCalendar --value amethystora-home-snapshot.timer | grep -q '0/6:00'"
check "still on" systemctl is-active --quiet amethystora-home-snapshot.timer
check "the account reads it" sh -c "runuser -u '${TEST_USER}' -- '${SETTINGS}' show --json | jq -e '.frequency == \"6h\" and .every == 21600'"
check "every hour again" "${SETTINGS}" frequency hourly
check "with no drop-in left" sh -c "test ! -e /etc/systemd/system/amethystora-home-snapshot.timer.d/50-amethystora-frequency.conf && systemctl show -p TimersCalendar --value amethystora-home-snapshot.timer | grep -qv '0/6:00'"

# The space they hold, from `ame security ransomware sizes on`: being measured until btrfs has counted, then a number for each
# snapshot and for all of them, which the account reads; a snapshot taken then joins the group; and quota groups go again
check "the snapshots are measured" "${SETTINGS}" sizes on
wait_for 300 sh -c "runuser -u '${TEST_USER}' -- '${SETTINGS}' show --json | jq -e '.sizes.state == \"ready\"'" >/dev/null
check "each snapshot's size, and all of them" sh -c "runuser -u '${TEST_USER}' -- '${SETTINGS}' show --json | jq -e '(.sizes.total | type) == \"number\" and (.snapshots | length > 0) and all(.snapshots[]; (.exclusive | type) == \"number\")'"
S_SIZED="$(snapshot)"
# btrfs counts again once it has joined the group
wait_for 300 sh -c "runuser -u '${TEST_USER}' -- '${SETTINGS}' show --json | jq -e '.sizes.state == \"ready\"'" >/dev/null
check "a snapshot taken then is measured too" sh -c "runuser -u '${TEST_USER}' -- '${SETTINGS}' show --json | jq -e '.snapshots[] | select(.id == \"${S_SIZED}\") | (.exclusive | type) == \"number\"'"
check "not measured any more" "${SETTINGS}" sizes off
check "and quota groups are off again" sh -c "! btrfs qgroup show /var/home >/dev/null 2>&1"

# What leaving a folder out costs each snapshot, measured: 200 000 files deleted from the snapshot's copy each time, which
# the journal and the settings say, and taking them every 15 minutes then says so
# Nothing earlier in this suite is left on the list: the snapshot below leaves out exactly the one folder
check "nothing is left out before it" sh -c "runuser -u '${TEST_USER}' -- '${EXCLUDE}' list --json | jq -e '.excluded == []'"
in_home 'mkdir -p Many && cd Many && for d in $(seq 1 200); do mkdir "$d" && (cd "$d" && seq -f "f%g" 1 1000 | xargs touch); done'
env SUDO_UID="${TESTER_UID}" "${EXCLUDE}" add "${HOME_DIR}/Many" >/dev/null
S_MANY="$(snapshot)"
check "the snapshot leaves 200 000 files out" test -z "$(ls -A "${SNAPSHOTS}/${S_MANY}/${TEST_USER}/Many" 2>&1)"
ok "leaving them out took $(cut -d' ' -f1 /var/lib/amethystora/snapshot-pruned 2>/dev/null) s of that snapshot"
check "the journal says how long" sh -c "journalctl -u amethystora-home-snapshot.service -n 20 --no-pager | grep -qE 'Left 1 folder\\(s\\) out of ${S_MANY}: 2002[0-9]{2} files, in [0-9]+ s'"
check "and the account reads it" sh -c "runuser -u '${TEST_USER}' -- '${SETTINGS}' show --json | jq -e '.pruned.files >= 200000'"
if [[ "$(cut -d' ' -f1 /var/lib/amethystora/snapshot-pruned)" -ge 60 ]]; then
    check "every 15 minutes says what it costs" sh -c "'${SETTINGS}' frequency 15min | grep -q 'seconds (2002'"
    "${SETTINGS}" frequency hourly >/dev/null
fi
env SUDO_UID="${TESTER_UID}" "${EXCLUDE}" remove "${HOME_DIR}/Many" >/dev/null
in_home 'rm -rf Many'


# What the backup leaves out is the account's own: ame backup exclude, which the Status page runs too
check "ame backup exclude add leaves a folder of the home out" as_tester ame backup exclude add "${HOME_DIR}/Videos"
check "starting from the image's list" grep -qxF '**/node_modules' "${HOME_DIR}/.config/amethystora/backup-excludes"
check "and lists it" sh -c "runuser -u '${TEST_USER}' -- /usr/libexec/amethystora-backup-exclude list --json | jq -e '.own and any(.entries[]; .pattern == \"${HOME_DIR}/Videos\")'"
check "ame backup exclude reset goes back to the image's list" as_tester ame backup exclude reset
check "which leaves no list of the account's" test ! -e "${HOME_DIR}/.config/amethystora/backup-excludes"

# Setting the backup up, as Backups' "Set up a backup…" does: ame backup setup in a terminal
out="$(in_terminal 180 'Repository' "${REPO}"$'\r' 'Repository password' "${REPO_PASSWORD}"$'\r' \
    'What to back up' $'\r' -- "${TTY_TESTER[@]}" ame backup setup 2>&1)"
if as_tester systemctl --user is-enabled --quiet amethystora-backup.timer; then
    ok "ame backup setup sets up a backup to an append-only rest-server, the daily run on"
else
    not_ok "ame backup setup did not finish" "$(tail -n 20 <<<"${out}")"
    finish
fi
grep -q "Nothing there yet, creating the repository" <<<"${out}" &&
    echo "# ame backup setup: rest-server --append-only let restic init create the repository"

in_home 'printf "version 1b\n" >Documents/report.txt'
began=${SECONDS}
if as_tester systemctl --user start --wait amethystora-backup.service; then
    ok "the daily backup's run succeeds"
    echo "# the first backup of the test account's home: $((SECONDS - began)) s"
else
    not_ok "the backup failed" "$(journalctl _SYSTEMD_USER_UNIT=amethystora-backup.service -n 20 --no-pager -o cat)"
    finish
fi
B1="$(backup_ids | head -n 1)"
check "the run wrote when it last succeeded" test -s "${HOME_DIR}/.local/state/amethystora/backup-last-success"
if journalctl _UID="${uid}" --no-pager -o cat | grep -qF "${REST_PASSWORD}"; then
    not_ok "the rest-server's password is in the journal"
else
    ok "the journal holds no password of the repository's address"
fi

in_home 'printf "version 2\n" >Documents/report.txt && rm Documents/gone.txt && printf "a 2\n" >Documents/notes/a.txt &&
    printf "c 2\n" >Documents/notes/c.txt && printf "known 2\n" >.ssh/vmlab-known'
S2="$(snapshot)"

# --- The helper ------------------------------------------------------------------------------------------

st="$(restore status)"
json_check "status: the snapshots are possible, on and cover the account" "${st}" \
    '.snapshots.possible and .snapshots.on and .snapshots.covers and .snapshots.count >= 3'
json_check "status: the backup is set up, its address shown without the password, last good just now" "${st}" \
    ".backup.set_up and .backup.repository == \"${SHOWN}\" and .backup.daily and (.backup.stale | not)
        and .backup.last_success > (now - 900)"
grep -qF "${REST_PASSWORD}" <<<"${st}" && not_ok "status shows the rest-server's password"

began=${SECONDS}
points="$(restore points)"
echo "# points: 3 or more snapshots and one backup on the append-only rest-server in $((SECONDS - began)) s"
json_check "points: both sources, newest first, the setup's snapshot left out" "${points}" "
    .backup == \"ok\" and (.points | map(.time) | . == (sort | reverse))
    and ([.points[] | select(.source == \"backup\")] | length) == 1
    and ([.points[].id] | index(\"${S1}\") and index(\"${S2}\") and index(\"${B1}\"))"
out="$(as_tester ame backup snapshots 2>&1)"
if grep -qF "${S2}" <<<"${out}" && grep -qF "${B1}" <<<"${out}" && ! grep -qF "${REST_PASSWORD}" <<<"${out}"; then
    ok "ame backup snapshots lists the same points"
else
    not_ok "ame backup snapshots does not list the points" "${out}"
fi
out="$(in_terminal 60 'From which snapshot' $'\x1b' -- "${TTY_TESTER[@]}" ame security ransomware restore 2>&1)"
grep -qF "${S2}" <<<"${out}" && ok "ame security ransomware restore offers the snapshots" ||
    not_ok "ame security ransomware restore does not offer ${S2}" "$(tail -n 15 <<<"${out}")"

# One folder, its own entries only, each with how it is now
STATES='[.entries[] | {(.name): .now}] | add'
for point in "${S1}" "${B1}"; do
    listing="$(restore ls "${point}" Documents)"
    json_check "ls ${point} Documents: one level, and what is gone, changed and the same now" "${listing}" "
        (${STATES}) as \$now | \$now[\"report.txt\"] == \"changed\" and \$now[\"gone.txt\"] == \"missing\"
        and \$now.notes == \"present\" and \$now[\"big.bin\"] == \"same\"
        and all(.entries[]; .name | contains(\"/\") | not) and (any(.entries[]; .name == \"a.txt\") | not)"
done
json_check "ls of the whole home folder in the backup" "$(restore ls "${B1}")" 'any(.entries[]; .name == "Documents" and .type == "dir")'

began=${SECONDS}
versions="$(restore versions Documents/report.txt)"
echo "# versions of one file, from the snapshots and the append-only rest-server: $((SECONDS - began)) s"
# Three from this run; a second run of the suite on the same machine finds the first one's in the oldest snapshot too
json_check "versions: the three that differ, from both sources, newest first" "${versions}" '
    .backup == "ok" and (.versions | length) >= 3 and ([.versions[].source] | index("backup") and index("local"))
    and (.versions | map(.time) | . == (sort | reverse)) and .now.type == "file"'

# --- The window: backing up ------------------------------------------------------------------------------

install -d -m 0755 /run/vmlab-backups
install -m 0644 "${HERE}/atspi.py" "${ATSPI}"
window
newest="$(restore points | jq -r '.points[0].id')"
check "the window opens on the home folder at the newest point" shown_at "${newest}" "Your home folder" 60
said="$(says)"
local_points="$(grep -c ', On this machine$' <<<"${said}")"
backup_points="$(grep -c ', In the backup$' <<<"${said}")"
if ((local_points >= 3 && backup_points == 1)) && ! grep -qF "The backup could not be read" <<<"${said}"; then
    ok "its timeline has both, marked by where each is kept"
else
    not_ok "its timeline does not have both" "${local_points} on this machine, ${backup_points} in the backup" "$(tail -n 30 <<<"${said}")"
fi

show_status
# The run followed as it goes: what the window shows of it read until it says how it went
: >"${KEEP}/window-lines"
rm -f "${KEEP}/first-line"
followed=false
# The window shows the run's last lines only: its first is looked for all along, beside the reading below
(atspi wait 600 "Backing up /" >/dev/null 2>&1 && touch "${KEEP}/first-line") &
first_line=$!
if atspi click "Back up now" button >/dev/null; then
    deadline=$((SECONDS + 600))
    while ((SECONDS < deadline)); do
        said="$(says)"
        printf '%s\n' "${said}" >>"${KEEP}/window-lines"
        pgrep -u "${TEST_USER}" -f "journalctl --user --user-unit=amethystora-backup.service --follow" >/dev/null && followed=true
        grep -qx -e "Your home folder is in the backup as it is now." -e "The backup did not succeed" <<<"${said}" && break
    done
    if grep -qx "Your home folder is in the backup as it is now." <<<"${said}"; then
        ok "Back up now starts the backup, and it says the backup succeeded"
    else
        not_ok "the backup started from the window did not end well within 10 minutes" "$(tail -n 30 <<<"${said}")"
    fi
    [[ "${followed}" == true ]] && ok "it follows the run in the journal as it goes" ||
        not_ok "it did not follow the run in the journal" "$(sort -u "${KEEP}/window-lines" | tail -n 20)"
    if [[ -e "${KEEP}/first-line" ]] || grep -q '^Backing up /' "${KEEP}/window-lines"; then
        ok "from its first line"
    else
        not_ok "the run's first line was not shown" "$(sort -u "${KEEP}/window-lines" | tail -n 20)"
    fi
    grep -qF "${REST_PASSWORD}" "${KEEP}/window-lines" && not_ok "what it followed has a password" ||
        ok "what it followed has no password"
else
    not_ok "there is no Back up now on the status page" "$(says | tail -n 30)"
fi
pkill -u "${TEST_USER}" -f "${ATSPI} ${APP} wait 600 Backing up" 2>/dev/null
wait "${first_line}" 2>/dev/null
backups_shown() { [[ "$(says | grep -c ', In the backup$')" == 2 ]]; }
show_browse
check "the new backup is on the timeline" wait_for 120 backups_shown
B2="$(backup_ids | head -n 1)"

show_status
check "Turn off the daily run" atspi click "Turn off the daily run" button
if wait_for 60 has "Turn on the daily run" && ! as_tester systemctl --user is-enabled --quiet amethystora-backup.timer; then
    ok "the daily run is off, its timer disabled"
else
    not_ok "the daily run did not go off" "$(as_tester systemctl --user is-enabled amethystora-backup.timer 2>&1)"
fi
check "Turn on the daily run" atspi click "Turn on the daily run" button
if wait_for 60 has "Turn off the daily run" && as_tester systemctl --user is-enabled --quiet amethystora-backup.timer; then
    ok "the daily run is on again, its timer enabled"
else
    not_ok "the daily run did not come back on"
fi

# --- The helper: putting back ----------------------------------------------------------------------------

# A file Look hands to the desktop is recorded by an app made the default for text, which the account can
# run: not under /var/lib/vmlab-tests, which 50-raid.sh keeps to root
cat >/run/vmlab-backups/opener <<EOF
#!/bin/sh
printf '%s\n' "\$1" >>${OPENED}
EOF
chmod 0755 /run/vmlab-backups/opener
in_home "mkdir -p .local/share/applications && printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=vmlab opener' \
    'Exec=/run/vmlab-backups/opener %f' 'MimeType=text/plain;' 'NoDisplay=true' >.local/share/applications/vmlab-opener.desktop &&
    xdg-mime default vmlab-opener.desktop text/plain"

when() { date -d "@$(jq -r --arg id "$1" '.points[] | select(.id == $id) | .time' <<<"${points}")" '+%Y-%m-%d %H.%M'; }
B1_WHEN="$(when "${B1}")"

out="$(restore put-back "${B1}" Documents/report.txt --keep-both)"
json_check "put-back --keep-both from the backup: kept beside" "${out}" '.kept == 1'
check "the backup's version is beside the newer one, its time in its name" \
    grep -qx "version 1b" "${HOME_DIR}/Documents/report (${B1_WHEN}).txt"
check "and the newer one is untouched" grep -qx "version 2" "${HOME_DIR}/Documents/report.txt"

out="$(restore put-back "${B1}" Documents/gone.txt --keep-both)"
json_check "put-back of a file deleted since, from the backup" "${out}" '.added == 1'
check "it is back as it was" grep -qx gone "${HOME_DIR}/Documents/gone.txt"
check "it has the label SELinux gives its folder (user_home_t), not the cache's" \
    sh -c "stat -c %C '${HOME_DIR}/Documents/gone.txt' | grep -q ':user_home_t:' && [ -z \"\$(restorecon -nv '${HOME_DIR}/Documents/gone.txt')\" ]"
rm -f "${HOME_DIR}/.ssh/vmlab-known"
out="$(restore put-back "${B1}" .ssh/vmlab-known --keep-both)"
json_check "put-back into ~/.ssh from the backup" "${out}" '.added == 1'
check "it has the label of ~/.ssh (ssh_home_t)" \
    sh -c "stat -c %C '${HOME_DIR}/.ssh/vmlab-known' | grep -q ':ssh_home_t:' && [ -z \"\$(restorecon -nv '${HOME_DIR}/.ssh/vmlab-known')\" ]"
check "what the backup was brought down into is gone again" \
    sh -c "[ -z \"\$(find '${HOME_DIR}/.cache/amethystora-restore' -maxdepth 1 -name 'run.*' 2>/dev/null)\" ]"

out="$(restore put-back "${S1}" Documents/report.txt --replace)"
json_check "put-back --replace from a snapshot" "${out}" '.replaced == 1'
check "the snapshot's version took the newer one's place" grep -qx "version 1" "${HOME_DIR}/Documents/report.txt"

rm -f "${HOME_DIR}/Documents/notes/b.txt"
out="$(restore put-back "${S1}" Documents/notes --skip)"
json_check "put-back --skip of a folder (cp --update=none)" "${out}" '.skipped == 1'
check "--skip brings back what is missing" grep -qx "b 1" "${HOME_DIR}/Documents/notes/b.txt"
check "--skip leaves what differs as it is" grep -qx "a 2" "${HOME_DIR}/Documents/notes/a.txt"
check "--skip deletes nothing the snapshot lacks" grep -qx "c 2" "${HOME_DIR}/Documents/notes/c.txt"

rm -f "${HOME_DIR}/Documents/big.bin"
out="$(restore put-back "${S1}" Documents/big.bin --keep-both)"
json_check "put-back of a large file from a snapshot" "${out}" '.added == 1'
exclusive="$(btrfs filesystem du -s --raw "${HOME_DIR}/Documents/big.bin" 2>&1 | awk 'NR == 2 { print $2 }')"
if [[ "${exclusive}" == 0 ]] && cmp -s "${HOME_DIR}/Documents/big.bin" "${SNAPSHOTS}/${S1}/${TEST_USER}/Documents/big.bin"; then
    ok "it shares the snapshot's blocks (a reflink: no time, no space)"
else
    not_ok "the file put back does not share the snapshot's blocks" "$(btrfs filesystem du -s --raw "${HOME_DIR}/Documents/big.bin" 2>&1)"
fi

ln -sfn /etc "${HOME_DIR}/escape"
before="$(sha256sum /etc/passwd)"
for path in ../../etc/passwd /etc/passwd -x escape/passwd; do
    json_check "put-back refuses ${path}" "$(restore put-back "${S1}" "${path}" --replace)" '.error == "outside"'
done
check "nothing outside the home was written" sh -c "[ \"\$(sha256sum /etc/passwd)\" = '${before}' ]"

rm -f "${OPENED}"
out="$(as_tester env XDG_CURRENT_DESKTOP=GNOME /usr/libexec/amethystora-restore open "${B1}" Documents/report.txt --json)"
opened="$(jq -r '.opened // empty' <<<"${out}")"
if [[ "${opened}" == "${HOME_DIR}/.cache/amethystora-restore/look/${B1}."*/report.txt ]] && grep -qx "version 1b" "${opened}"; then
    ok "open from the backup: a copy under the cache"
else
    not_ok "open from the backup did not bring the copy down" "${out}"
fi
check "the copy is read-only to the account" sh -c "! runuser -u ${TEST_USER} -- test -w '${opened}'"
check "it is handed to the app that opens text" wait_for 30 grep -qxF "${opened}" "${OPENED}"
out="$(as_tester env XDG_CURRENT_DESKTOP=GNOME /usr/libexec/amethystora-restore open "${S1}" Documents/report.txt --json)"
json_check "open from a snapshot: the snapshot's own file" "${out}" ".opened == \"${SNAPSHOTS}/${S1}/${TEST_USER}/Documents/report.txt\""

# --- The window: putting back ----------------------------------------------------------------------------

in_home 'printf "version 3\n" >Documents/report.txt && printf "a 3\n" >Documents/notes/a.txt'
S2_WHEN="$(when "${S2}")"
show_browse
if go_to "${S2}" "Your home folder" && open_folder Documents "${S2}"; then
    ok "the window shows Documents as it was at a snapshot"
    check "it marks what is gone and what changed since" rows_marked
    select_file report.txt
    if atspi click "Put back" button >/dev/null && atspi wait 30 "Keep both" >/dev/null; then
        if atspi_state "Keep both" checked; then
            ok "Put back asks what to do with what is there now, Keep both first"
        else
            not_ok "the question does not have Keep both first" "$(says | tail -n 20)"
        fi
        # The page behind the question is hidden from the accessibility tree while it is asked: this is its own
        atspi click "Put back" button >/dev/null
    else
        not_ok "Put back asks nothing" "$(says | tail -n 20)"
    fi
    banner_says "is beside the newer one" "keep both puts it back beside"
    check "the snapshot's version is beside, the newer one untouched" sh -c \
        "grep -qx 'version 2' '${HOME_DIR}/Documents/report (${S2_WHEN}).txt' && grep -qx 'version 3' '${HOME_DIR}/Documents/report.txt'"

    select_file report.txt
    check "Versions lists every version that differs" atspi click Versions button
    if wait_for 300 versions_read; then
        said="$(says)"
        # One line of each row says where it is kept and when it was changed
        rows="$(grep -c -e '^On this machine · ' -e '^In the backup · ' <<<"${said}")"
        if ((rows >= 3)) && grep -q '^On this machine · ' <<<"${said}" && grep -q '^In the backup · ' <<<"${said}" &&
            ! grep -qF "The backup could not be read" <<<"${said}"; then
            ok "with a row each, from both sources"
        else
            not_ok "the versions are not from both sources" "${rows} rows" "$(tail -n 30 <<<"${said}")"
        fi
        atspi click "Back to the folder" button >/dev/null
    else
        not_ok "the versions were not found within 5 minutes" "$(says | tail -n 20)"
    fi
else
    not_ok "the window did not show Documents at ${S2}" "$(says | tail -n 30)"
fi

if go_to "${B2}" Documents; then
    lines="$(wc -l <"${OPENED}" 2>/dev/null || echo 0)"
    select_file report.txt
    check "Look, at a point in the backup" atspi click Look button
    banner_says "Opened read-only" "says it opened a read-only copy"
    check "and handed the backup's copy to the app" wait_for 30 sh -c \
        "tail -n +$((lines + 1)) '${OPENED}' | grep -q '/.cache/amethystora-restore/look/${B2}\.'"
else
    not_ok "the window did not go to the backup ${B2}" "$(says | tail -n 30)"
fi

if go_to "${S1}" Documents && open_folder notes "${S1}"; then
    if atspi click "Put the whole folder back" button >/dev/null && atspi wait 30 "nothing is deleted" >/dev/null; then
        ok "Put the whole folder back asks first"
        atspi click "Put the folder back" button >/dev/null
    else
        not_ok "Put the whole folder back gives no warning" "$(says | tail -n 20)"
    fi
    banner_says "What had the same name was replaced." "puts it back"
    check "what had the same name is the snapshot's again" grep -qx "a 1" "${HOME_DIR}/Documents/notes/a.txt"
    check "what the snapshot lacked is still there" grep -qx "c 2" "${HOME_DIR}/Documents/notes/c.txt"
else
    not_ok "the window did not show Documents/notes at ${S1}" "$(says | tail -n 30)"
fi

# --- The window: opened on a folder ----------------------------------------------------------------------

folders="$(as_tester env XDG_CURRENT_DESKTOP=GNOME gio mime inode/directory 2>&1)"
grep -q '^Default application.*org.gnome.Nautilus.desktop' <<<"${folders}" && ok "Files stays the default for folders" ||
    not_ok "Files is not the default for folders" "${folders}"
grep -q 'amethystora-backups.desktop' <<<"${folders}" && ok "Backups is offered to open a folder (Open With)" ||
    not_ok "Backups is not among the apps that open a folder" "${folders}"
# As Files' Open With does it: the launcher with the folder, which the open window takes over. The window is
# on the home folder first, so that only the launch can take it to the folder.
atspi click Home button >/dev/null
atspi wait 60 "Your home folder as it was" >/dev/null
user_bus systemd-run --user --collect --quiet -p KillMode=process -- \
    gio launch /usr/share/applications/amethystora-backups.desktop "${HOME_DIR}/Documents/notes"
check "Open With on a folder shows that folder in the open window" atspi wait 60 "notes as it was"
check "and the second start ends, leaving that window" wait_for 30 sh -c \
    "! pgrep -u ${TEST_USER} -f '^${BINARY} ${HOME_DIR}/Documents/notes'"
close_window
window "--at=${S1}" "${HOME_DIR}/Documents"
check "amethystora-backups --at=POINT FOLDER opens there" shown_at "${S1}" Documents 120

# --- The window: when the backup goes wrong --------------------------------------------------------------

# The window offers the agent only while the account has the agentic features on, which are off as shipped
as_tester ame agent toggle on >/dev/null 2>&1
check "the account turns the agentic features on" as_tester amethystora-agent status
as_tester sh -c 'date -d "8 days ago" +%s >"$HOME/.local/state/amethystora/backup-last-success"'
json_check "a week without a good backup is stale" "$(restore status)" '.backup.stale'
report="$(as_tester /usr/libexec/amethystora-security-status --json 2>/dev/null)"
json_check "the security report warns about it (backup-runs)" "${report}" '.checks[] | select(.id == "backup-runs") | .state == "check"'
reload
show_status
if wait_for 120 stale_said; then
    ok "the window says so, at the top of every page too"
    asked="$(date '+%F %T')"
    check "with the agent offered" atspi click "Ask the agent" button
else
    not_ok "the window does not say the backup is stale" "$(says | tail -n 30)"
fi
# The terminal the agent reopens itself in is kitty's, which logs nothing of its command (Ptyxis made a scope the
# account's manager logged it with): the command is looked for in the account's processes, polled fast because the agent
# itself may end within a second (35-detection-coverage.sh leaves a claude that exits at once), and in the journal in
# case something logs it
agent_asked() {
    local end=$((SECONDS + 60))
    while ((SECONDS < end)); do
        pgrep -u "${TEST_USER}" -f 'amethystora-agent diagnose amethystora-backup.service' >/dev/null && return 0
        journalctl --since "${asked:-now}" --no-pager -o cat _UID="$(id -u "${TEST_USER}")" |
            grep -qF 'amethystora-agent diagnose amethystora-backup.service' && return 0
        sleep 0.2
    done
    return 1
}
check "Ask the agent hands it the backup's unit" agent_asked
pkill -u "${TEST_USER}" -f 'amethystora-agent diagnose' 2>/dev/null
as_tester sh -c 'date +%s >"$HOME/.local/state/amethystora/backup-last-success"'
report="$(as_tester /usr/libexec/amethystora-security-status --json 2>/dev/null)"
json_check "the report's check is good again after a good backup" "${report}" '.checks[] | select(.id == "backup-runs") | .state == "ok"'

# A backup that cannot be read: the wrong key for the repository
as_tester sh -c "printf wrong >\"\$HOME/.config/amethystora/backup-password\""
reload
show_browse
wait_for 180 has "The backup could not be read"
said="$(says)"
if grep -qF "The backup could not be read" <<<"${said}" && grep -q ', On this machine$' <<<"${said}"; then
    ok "with the backup unreadable, the snapshots are still shown and it says why"
else
    not_ok "it does not say the backup could not be read" "$(tail -n 30 <<<"${said}")"
fi
show_status
atspi click "Back up now" button >/dev/null
if wait_for 300 has "The backup did not succeed"; then
    said="$(says)"
    if grep -qF "wrong password" <<<"${said}" && grep -qx "Ask the agent" <<<"${said}"; then
        ok "a backup that fails says so, with what it logged and the agent"
    else
        not_ok "the failed backup's log or the agent is not shown" "$(tail -n 30 <<<"${said}")"
    fi
else
    not_ok "the failing backup did not end within 5 minutes" "$(says | tail -n 30)"
fi
as_tester sh -c "printf '%s' '${REPO_PASSWORD}' >\"\$HOME/.config/amethystora/backup-password\""
as_tester ame agent toggle off >/dev/null 2>&1

check "Change… opens ame backup setup in a terminal" atspi click "Change…" button
check "where the recipe runs" wait_for 60 pgrep -u "${TEST_USER}" -f '00-entry.just backup setup'
pkill -u "${TEST_USER}" -f 'amethystora-in-terminal ame backup|ame backup setup' 2>/dev/null
check "Security settings opens Security" atspi click "Security settings" button
check "which starts" wait_for 90 pgrep -u "${TEST_USER}" -f '^/usr/lib/amethystora-security/amethystora-security'
pkill -TERM -o -u "${TEST_USER}" -f '^/usr/lib/amethystora-security/amethystora-security' 2>/dev/null

# --- What each leaves out, in the windows ---------------------------------------------------------------------------------------

# Backups' Status page: what the backup leaves out here, a folder put back into the backup, the image's list again, the folder
# dialog that leaves one out (the desktop portal's, or GTK's own in the window), and the folders the snapshots leave out
in_home 'mkdir -p Games VMs'
env SUDO_UID="${TESTER_UID}" "${EXCLUDE}" add "${HOME_DIR}/Games" >/dev/null
as_tester ame backup exclude add "${HOME_DIR}/VMs" >/dev/null
# The folder dialog TITLE, in APP's window or the portal's, closed again
dialog_shows() {
    local app="$1" title="$2" end=$((SECONDS + 30)) where
    while ((SECONDS < end)); do
        # Whichever process draws it: the window's own GTK, or the desktop portal's file chooser (Files, on GNOME), by its
        # title or by its accept button's words, which the window asked for
        if { where="$(user_bus python3 "${ATSPI}" '*' which "${title}" 2>/dev/null)" ||
            where="$(user_bus python3 "${ATSPI}" '*' which "Leave out" 2>/dev/null)"; } && [[ -n "${where}" ]]; then
            user_bus python3 "${ATSPI}" "${where}" click Cancel button >/dev/null 2>&1 ||
                user_bus python3 "${ATSPI}" "${where}" click Cancel >/dev/null 2>&1
            return 0
        fi
        sleep 1
    done
    echo "no window shows ${title} (the dialog of ${app}); the windows there are:"
    user_bus python3 "${ATSPI}" '*' windows 2>&1 | head -n 40
    return 1
}
show_status
check "the Status page says what the backup leaves out" atspi wait 30 "Left out of the backup"
check "with the folder left out here" atspi wait 30 "~/VMs"
check "and the folder the snapshots leave out" atspi wait 30 "~/Games"
check "Back it up puts a folder back into the backup" atspi click "Back up ~/VMs again" button
check "which the account's list no longer has" wait_for 30 sh -c "! grep -qxF '${HOME_DIR}/VMs' '${HOME_DIR}/.config/amethystora/backup-excludes'"
check "Back to the image's list takes the account's own away" atspi click "Back to the image's list" button
check "which is gone" wait_for 30 test ! -e "${HOME_DIR}/.config/amethystora/backup-excludes"
check "Leave a folder out… opens a folder dialog" atspi click "Leave a folder out…" button
check "named for the backup" dialog_shows amethystora-backups "Leave a folder out of the backup"
# ...and the snapshots' own: how often and the space they hold, said and changed there, and the folder left out where it is,
# each change in a terminal where the recipe says what it costs and sudo asks
check "the Status page says how often the snapshots are taken" atspi wait 30 "How often"
check "and the space they hold" atspi wait 30 "Space they hold"
check "Measure their size… opens the recipe in a terminal" atspi click "Measure their size…" button
check "which asks to measure them" wait_for 60 pgrep -u "${TEST_USER}" -f 'ransomware sizes on'
pkill -u "${TEST_USER}" -f 'ransomware sizes on' 2>/dev/null
check "Include again opens the recipe in a terminal" atspi click "Include ~/Games in the snapshots again" button
check "which asks to snapshot it again" wait_for 60 pgrep -u "${TEST_USER}" -f 'ransomware exclude remove'
pkill -u "${TEST_USER}" -f 'ransomware exclude remove' 2>/dev/null
check "Leave a folder out of the snapshots… opens a folder dialog" atspi click "Leave a folder out of the snapshots…" button
check "named for the snapshots" dialog_shows amethystora-backups "Leave a folder out of the snapshots"

# Security's Ransomware protection page: the folders the snapshots leave out, each offered back in a terminal (where the recipe
# says what it costs and sudo asks), the folder dialog, and the Settings tile's count
sec() { user_bus python3 "${ATSPI}" amethystora-security "$@"; }
user_bus systemd-run --user --no-block --collect --quiet -- /usr/bin/amethystora-security settings/snapshots >/dev/null 2>&1
# A section's title is in capitals, written so (section() in apps/security/src/page.rs)
check "Security opens on Ransomware protection" sec wait 120 "LEFT OUT OF THE SNAPSHOTS"
check "listing the folder left out" sec wait 30 "~/Games"
check "Snapshot it again opens the recipe in a terminal" sec click "Snapshot ~/Games again" button
check "which asks to snapshot it again" wait_for 60 pgrep -u "${TEST_USER}" -f 'ransomware exclude remove'
pkill -u "${TEST_USER}" -f 'ransomware exclude remove' 2>/dev/null
check "Leave a folder out… opens a folder dialog there too" sec click "Leave a folder out…" button
check "named for the snapshots" dialog_shows amethystora-security "Leave a folder out of the hourly snapshots"
check "the Settings page" sec click Settings
check "counts the folder on its tile" sec wait 60 "On, 1 folder left out"
pkill -TERM -o -u "${TEST_USER}" -f '^/usr/lib/amethystora-security/amethystora-security' 2>/dev/null
env SUDO_UID="${TESTER_UID}" "${EXCLUDE}" remove "${HOME_DIR}/Games" >/dev/null
in_home 'rm -rf Games VMs'

# The snapshots kept on another drive (ame security ransomware location): a btrfs file system of its own, mounted at every
# start by an fstab line, here a file behind a loop device. Each snapshot is sent to it: received in the folder's
# .receiving, which only root can open, and kept as a read-only snapshot of that (audit 2026-12-23, R-1), since btrfs
# receive writes a subvolume that accounts could change until its stream ends, and the folder is the one in view at
# /var/home/.snapshots. A watcher of root's looks, as fast as it can, for anything in the folder that can be written, and
# the account goes on listing the snapshots meanwhile. Last in the suite: the snapshots taken before stay on the drive.
DRIVE_IMG=/var/lib/vmlab-tests/snapshot-drive.img
DRIVE=/var/mnt/vmlab-snapshots
WATCH=/run/vmlab-snapshot-drive
install -d -m 0700 "${WATCH}"
mkdir -p "${DRIVE_IMG%/*}" "${DRIVE}"
truncate -s 16G "${DRIVE_IMG}"
if mkfs.btrfs -q -f "${DRIVE_IMG}" && echo "${DRIVE_IMG} ${DRIVE} btrfs loop,nofail 0 0" >>/etc/fstab && systemctl daemon-reload && mount "${DRIVE}"; then
    check "a folder on another drive is taken for the snapshots" "${SETTINGS}" location "${DRIVE}/snaps"
    # Enough new in the home for the send to take a moment
    in_home 'mkdir -p Sent && head -c 300M /dev/urandom >Sent/blob'
    sent_since="$(date '+%Y-%m-%d %H:%M:%S')"
    (
        while [[ ! -e "${WATCH}/done" ]]; do
            for dir in "${DRIVE}/snaps"/*; do
                [[ -d "${dir}" ]] || continue
                [[ "$(btrfs property get -ts "${dir}" ro 2>/dev/null)" != ro=false ]] || echo "${dir}" >>"${WATCH}/open"
            done
            [[ ! -d "${DRIVE}/snaps/.receiving" ]] || [[ -z "$(ls -A "${DRIVE}/snaps/.receiving")" ]] || {
                : >"${WATCH}/receiving"
                [[ "$(stat -c %u:%a "${DRIVE}/snaps/.receiving")" == 0:700 ]] || : >"${WATCH}/receiving-open"
                runuser -u "${TEST_USER}" -- ls "${SNAPSHOTS}" >/dev/null 2>&1 || : >"${WATCH}/unlisted"
                ! runuser -u "${TEST_USER}" -- ls "${DRIVE}/snaps/.receiving" >/dev/null 2>&1 || : >"${WATCH}/receiving-open"
            }
        done
    ) &
    watcher=$!
    S_SENT="$(snapshot)"
    : >"${WATCH}/done"
    wait "${watcher}"
    check "the snapshot is on the drive, read-only" sh -c "test \"\$(btrfs property get -ts '${DRIVE}/snaps/${S_SENT}' ro)\" = ro=true"
    check "it was received in .receiving" test -e "${WATCH}/receiving"
    check "which only root could open" test ! -e "${WATCH}/receiving-open"
    if [[ -s "${WATCH}/open" ]]; then
        not_ok "nothing in the folder could be written while it was received" "$(sort -u "${WATCH}/open" | head -n 5)"
    else
        ok "nothing in the folder could be written while it was received"
    fi
    check "the account went on listing the snapshots meanwhile" test ! -e "${WATCH}/unlisted"
    check "and nothing stays in .receiving" sh -c "test \"\$(stat -c %u:%a '${DRIVE}/snaps/.receiving')\" = 0:700 && test -z \"\$(ls -A '${DRIVE}/snaps/.receiving')\""
    check "the account reads the snapshot where it always did" runuser -u "${TEST_USER}" -- test -r "${SNAPSHOTS}/${S_SENT}/${TEST_USER}/Sent/blob"
    check "and cannot write in it" sh -c "! runuser -u '${TEST_USER}' -- touch '${SNAPSHOTS}/${S_SENT}/${TEST_USER}/Sent/new' 2>/dev/null"
    # The next is sent as what changed since the one before (the read-only snapshot kept is still known for what was
    # received), and what a run cut short left in .receiving is deleted first
    in_home 'echo more >Sent/more'
    btrfs subvolume create "${DRIVE}/snaps/.receiving/2020-01-01_0000" >/dev/null
    next_since="$(date '+%Y-%m-%d %H:%M:%S')"
    S_NEXT="$(snapshot)"
    check "the next is on the drive too" sh -c "test \"\$(btrfs property get -ts '${DRIVE}/snaps/${S_NEXT}' ro)\" = ro=true"
    check "with what changed" runuser -u "${TEST_USER}" -- test -r "${SNAPSHOTS}/${S_NEXT}/${TEST_USER}/Sent/more"
    check "sent against the one before, not whole" sh -c "! journalctl -u amethystora-home-snapshot.service --since '${next_since}' --no-pager | grep -q 'sending it whole'"
    check "what a run cut short left in .receiving is gone" sh -c "test -z \"\$(ls -A '${DRIVE}/snaps/.receiving')\""
    check "the earlier ones were sent against each other too" sh -c "test \"\$(journalctl -u amethystora-home-snapshot.service --since '${sent_since}' --no-pager | grep -c 'sending it whole')\" = 0"
    # A .receiving that others can open is not received in: the snapshot waits here
    chmod 0755 "${DRIVE}/snaps/.receiving"
    S_HELD="$(snapshot)"
    check "a .receiving that others can open refuses the send" sh -c "test ! -e '${DRIVE}/snaps/${S_HELD}' && test -d '/var/home/.snapshots-sending/${S_HELD}'"
    chmod 0700 "${DRIVE}/snaps/.receiving"
    # A link by a snapshot's name, as a drive made to look like this one could hold, is not taken for a snapshot, however
    # old its name (audit 2026-12-23, R-2). btrfs subvolume delete acts on what a link leads to, so what would show it is a
    # subvolume of the test's own behind it
    btrfs subvolume create "${DRIVE}/vmlab-behind" >/dev/null
    ln -s "${DRIVE}/vmlab-behind" "${DRIVE}/snaps/2020-01-01_0000"
    check "a snapshot is taken with a link named like an old one there" snapshot
    check "what the link leads to is not deleted" btrfs subvolume show "${DRIVE}/vmlab-behind"
    check "and the service ended well" test "$(systemctl show -p Result --value amethystora-home-snapshot.service)" = success
    rm -f "${DRIVE}/snaps/2020-01-01_0000"
    btrfs subvolume delete "${DRIVE}/vmlab-behind" >/dev/null 2>&1
    # A folder that is not root's any more is not sent into (the same finding): the snapshot waits here
    chown "${TEST_USER}" "${DRIVE}/snaps"
    S_NOTROOT="$(snapshot)"
    check "a folder of an account's on the drive is not sent into" sh -c "test ! -e '${DRIVE}/snaps/${S_NOTROOT}' && test -d '/var/home/.snapshots-sending/${S_NOTROOT}'"
    check "and the report is told the folder is not root's alone" grep -q '^missing [0-9]* unsafe ' /var/lib/amethystora/snapshot-location-state
    # What the agent is told when it asks its own tools about the backups, which its skill sends it to
    as_tester ame agent toggle on >/dev/null 2>&1
    install -m 0755 "${HERE}/mcp.py" /run/vmlab-backups/mcp.py
    said="$(as_tester /usr/bin/python3 /run/vmlab-backups/mcp.py 'state {"topic": "backups"}' </dev/null 2>/dev/null | jq -rs '[.[] | select(.call? == "state")][0].text // ""')"
    as_tester ame agent toggle off >/dev/null 2>&1
    if grep -qF "Snapshots kept in: ${DRIVE}/snaps, NOT USED" <<<"${said}" && grep -q 'someone other than root' <<<"${said}"; then
        ok "and so is the agent, by its tools"
    else
        not_ok "the agent's tools do not say that the snapshots' folder is not root's" "${said}"
    fi
    chown root "${DRIVE}/snaps"
    check "back on the home folders' disk" "${SETTINGS}" location default
    S_HOME="$(snapshot)"
    check "where the next is taken" sh -c "test -d '${SNAPSHOTS}/${S_HOME}' && ! mountpoint -q '${SNAPSHOTS}'"
else
    not_ok "a btrfs file system in a file could not be mounted for the snapshots" "$(tail -n 2 /etc/fstab; findmnt "${DRIVE}" 2>&1 | tail -n 2)"
fi
in_home 'rm -rf Sent'
umount "${DRIVE}" 2>/dev/null || umount -l "${DRIVE}" 2>/dev/null
sed -i "\\#^${DRIVE_IMG} #d" /etc/fstab
systemctl daemon-reload
rm -rf "${WATCH}" "${DRIVE_IMG}"
rmdir "${DRIVE}" 2>/dev/null

close_window
dumps="$(crashes_since "${since}" COREDUMP_UID="${uid}")"
if [[ -z "${dumps}" ]]; then ok "nothing crashed"; else not_ok "something crashed" "${dumps}"; fi
finish
