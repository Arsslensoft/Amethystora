#!/usr/bin/bash
# The safe room (ame security safe-room) on a booted image, with SELinux enforcing, real logind and the real service: what a build cannot
# start. A made-up export of passwords is brought in, read, and sent to the Vault with the room's own keys, while a program of the
# person's tries every way it has to reach it (roomattack.py; the same run as root finds it, so it would be seen); the screen cannot be
# taken back meanwhile; and however a room ends, the desktop is on the screen again and nothing of the room is left.
#
# Not run, and said so in tests/real/checklist: a real password manager's page, a graphics card and docks, a keyboard with a channel of its
# own, a real suspend, and the five minutes in which nobody touches anything (cargo holds when a room is overdue).
# vmlab-paths: apps/safe-room* apps/vault-service/src/plugs/offer.rs @sf/usr/lib/systemd/system/amethystora-safe-room* @sf/usr/share/amethystora/safe-room/* @sf/usr/libexec/amethystora-safe-room* @sf/usr/share/polkit-1/rules.d/00-amethystora-safe-room.rules @sf/usr/lib/pam.d/amethystora-safe-room @sf/usr/lib/sysusers.d/amethystora-safe-room.conf
source "$(dirname "$0")/lib.sh"

SUITES="$(cd "$(dirname "$0")" && pwd)"
ROOM=amethystora-safe-room
SERVICE=amethystora-safe-room-service.service
WORK=/run/vmlab-safe-room
HOME_DIR="/var/home/${TEST_USER}"
OPEN='{"op":"open","manager":"","look":{"layouts":["us"],"language":"en_US.UTF-8","text_scale":1.0}}'

if [[ ! -x /usr/libexec/amethystora-safe-room-service ]]; then
    skip "the safe room's programs are not in this image's apps layer yet"
    finish
fi
if ! wait_for 300 has_session; then
    skip "no session for ${TEST_USER} (10-account.sh)"
    finish
fi

DESK="$(loginctl show-user "${TEST_USER}" -p Display --value)"
DESK_TTY="tty$(loginctl show-session "${DESK}" -p VTNr --value)"
on_screen() { cat /sys/class/tty/tty0/active; }
desk_back() { [[ "$(on_screen)" == "${DESK_TTY}" ]] && [[ -z "$(pgrep -u "${ROOM}")" ]]; }
panel_up() { [[ "$(on_screen)" != "${DESK_TTY}" ]] && pgrep -u "${ROOM}" -f -- --inside; }
browser_up() { pgrep -u "${ROOM}" -f 'contentproc'; }
# The room's memory is in no process's mounts any more, and nothing of its account runs
nothing_left() { [[ -z "$(pgrep -u "${ROOM}")" ]] && ! grep -qsF " /run/${ROOM}-home " /proc/[0-9]*/mountinfo; }
# One keyboard for all of it, there before the first room, since a new one ends a room
keys() { echo "$*" >&7; }
vault() { runuser -u "${TEST_USER}" -- python3 "${SUITES}/vaultsock.py" "$1" 2>&1; }
offered() { [[ "$(vault '{"v":1,"op":"offer-show"}' | jq .count)" == "$1" ]]; }
ask() { runuser -u "${TEST_USER}" -- python3 "${WORK}/roomask.py" "$@"; }
last() { ask '{"op":"status"}' | jq -r ".last.$1"; }
not_clearing() { [[ "$(systemctl show amethystora-safe-room-clear.service -p ActiveState --value)" == inactive ]]; }
# The limit of three openings in ten minutes is the service's memory: a new service for each part here, but the one that tests it
locked() { [[ "$(loginctl show-session "${DESK}" -p LockedHint --value)" == yes ]]; }
unlocked() { ! locked; }
afresh() {
    wait_for 60 not_clearing
    systemctl stop "${SERVICE}" 2>/dev/null
    loginctl activate "${DESK}"
    # After a room that ended with nobody there, the desktop is locked, and no room opens from behind a lock
    loginctl unlock-session "${DESK}"
    wait_for 20 unlocked
    wait_for 10 desk_back
}
cleanup() {
    exec 7>&-
    [[ -z "${SLY:-}" ]] || kill "${SLY}" 2>/dev/null
    [[ -z "${LISTENER:-}" ]] || kill "${LISTENER}" 2>/dev/null
    [[ -z "${BLUEZ:-}" ]] || kill "${BLUEZ}" 2>/dev/null
    systemctl stop "${SERVICE}" 2>/dev/null
    rm -rf "${WORK}" "${HOME_DIR}/vmlab-export.csv"
}
trap cleanup EXIT

install -d -m 0755 "${WORK}"
install -m 0644 "${SUITES}/roomask.py" "${SUITES}/roomattack.py" "${WORK}/"
mkfifo -m 0600 "${WORK}/keys"
python3 "${SUITES}/keys.py" - <"${WORK}/keys" &
exec 7>"${WORK}/keys"
keyboard_there() { grep -qs vmlab /sys/devices/virtual/input/input*/name; }
wait_for 30 keyboard_there
# And one that says it has none of the keys a keyboard is known by, as a program that wants to pass unseen would make it
python3 "${SUITES}/keys.py" --sly &
SLY=$!
sly_folder() { grep -lsx "vmlab sly" /sys/devices/virtual/input/input*/name | head -n 1 | xargs -r dirname; }
sly_there() { [[ -n "$(sly_folder)" ]]; }
wait_for 30 sly_there
sly_silent() { [[ "$(cat "$(sly_folder)/inhibited")" == 1 ]]; }
sly_free() { [[ "$(cat "$(sly_folder)/inhibited")" == 0 ]]; }
# A service of the person's, as a developer's server is
runuser -u "${TEST_USER}" -- python3 -m http.server --bind 127.0.0.1 --directory /usr/share/licenses 18848 >/dev/null 2>&1 &
LISTENER=$!
# The secret is made here, so that no command line and no file of the suite's has it as it is
SECRET="vmlab$(tr -dc '[:lower:]' </dev/urandom | head -c 12)"
BACKWARDS="$(rev <<<"${SECRET}")"
{
    echo 'name,url,username,password,type'
    for ((i = 0; i < 300; i++)); do echo "Site ${i},https://s${i}.example,person${i},${SECRET}-${i},password"; done
} >"${HOME_DIR}/vmlab-export.csv"
chown "${TEST_USER}:" "${HOME_DIR}/vmlab-export.csv"
chmod 0600 "${HOME_DIR}/vmlab-export.csv"

# --- As shipped ------------------------------------------------------------------------------------------------------------------
check "its socket is listening" systemctl is-active amethystora-safe-room-service.socket
service_gone() { [[ "$(systemctl is-active "${SERVICE}")" == inactive ]]; }
if wait_for 45 service_gone && [[ -z "$(pgrep -u "${ROOM}")" ]]; then
    ok "nothing of it runs while no room is open"
else
    not_ok "something of it runs with no room open" "$(ps -u "${ROOM}" -o pid,args; systemctl is-active "${SERVICE}")"
fi
if runuser -u nobody -- python3 "${WORK}/roomask.py" "${OPEN}" | grep -q '"ok":true'; then
    not_ok "an account with no desktop opened a room"
else
    ok "an account nobody logs in to opens none"
fi

# --- A room, with the export brought in ------------------------------------------------------------------------------------------
SINCE="$(date '+%Y-%m-%d %H:%M:%S')"
SAID="$(ask "${OPEN}" "${HOME_DIR}/vmlab-export.csv")"
if [[ "${SAID}" == *'"why":"warnings"'* && "${SAID}" == *'"virtual-keyboard"'* ]] && [[ "$(on_screen)" == "${DESK_TTY}" ]]; then
    ok "a keyboard that a program made is told of before a room opens"
else
    not_ok "nothing was said of the keyboard this suite types with (${SAID})"
fi
OPEN="${OPEN/%\}/,\"anyway\":true\}}"
SAID="$(ask "${OPEN}" "${HOME_DIR}/vmlab-export.csv")"
# Only the room has it from here on
rm -f "${HOME_DIR}/vmlab-export.csv"
if [[ "${SAID}" == *'"why":"memory"'* ]]; then
    skip "this machine has not the 1.5 GB free memory a room needs"
    finish
fi
if [[ "${SAID}" == '{"ok":true}' ]] && wait_for 40 panel_up; then
    ok "a room opens, on a screen of its own"
else
    not_ok "no room opened (${SAID})" "$(on_screen; ps -u "${ROOM}" -o pid,args; journalctl -u "${SERVICE}" -b --no-pager -o cat | tail -n 8)"
    finish
fi
if wait_for 10 sly_silent; then ok "a device that hides that it can type is silenced in the room"; else not_ok "a program's device goes on typing in the room"; fi
# The first time it asks for a picture and a word, and Enter keeps what it proposes
MARK="/var/lib/amethystora/safe-room/$(id -u "${TEST_USER}").json"
if [[ ! -s "${MARK}" ]]; then
    # The panel may not have the keyboard yet: again, until it is kept
    for _ in 1 2 3 4 5; do
        sleep 4
        [[ ! -s "${MARK}" ]] || break
        keys return
    done
    if wait_for 10 test -s "${MARK}" && [[ "$(stat -c %U:%a "${MARK}")" == root:600 ]]; then
        ok "the picture and the word are kept where only root reads them"
    else
        not_ok "no picture and word were kept" "$(ls -l "${MARK}" 2>&1)"
    fi
fi
if wait_for 60 browser_up; then ok "the browser opens beside the panel"; else not_ok "no browser" "$(ps -u "${ROOM}" -o pid,args)"; fi
FILES="$(for pid in $(pgrep -u "${ROOM}" -f -- --inside); do ls "/proc/${pid}/root/run/amethystora-safe-room-home/Files" 2>/dev/null; done | sort -u)"
if [[ "${FILES}" == brought-in.csv ]]; then ok "the export brought in is in the room"; else not_ok "the room's files are: ${FILES}"; fi
if [[ "$(cat "/sys/fs/cgroup/user.slice/user-$(id -u "${ROOM}").slice/memory.swap.max")" == 0 ]]; then
    ok "none of the room's memory can go to swap"
else
    not_ok "the room's memory can be swapped"
fi

# With a limit of 0 the crash handler still ran, and wrote open files and command lines to the journal
CRASHED="$(pgrep -n -u "${ROOM}" -f 'contentproc.*isForBrowser')"
crashed() { ! grep -qs '^State:[[:space:]]*[^Z]' "/proc/${CRASHED}/status"; }
# Not SEGV, the first of which the browser takes for a fault of its own to handle
kill -ABRT "${CRASHED}" 2>/dev/null
if [[ -z "${CRASHED}" ]] || ! wait_for 15 crashed; then
    not_ok "no program of the room could be made to crash (${CRASHED:-no browser})"
elif journalctl -b "COREDUMP_UID=$(id -u "${ROOM}")" --no-pager -o cat 2>/dev/null | grep -q .; then
    not_ok "a program that crashes in the room is written down"
else
    ok "a program that crashes in the room leaves nothing in the journal"
fi

# rights PROCESS: how many of polkit's actions it may do with no password. The person's own desktop is the control
rights() { pkaction | xargs -P 4 -I{} sh -c "pkcheck --action-id '{}' --process $1 >/dev/null 2>&1 && echo one" | wc -l; }
THEIRS="$(rights "$(pgrep -u "${TEST_USER}" -x gnome-shell | head -n 1)")"
ROOMS="$(rights "$(pgrep -u "${ROOM}" -f -- --inside | tail -n 1)")"
if ((ROOMS == 0 && THEIRS > 0)); then
    ok "a program in the room may do nothing polkit is asked about (one of the desktop's: ${THEIRS} actions)"
else
    not_ok "polkit gives a program in the room ${ROOMS} actions, and one of the desktop's ${THEIRS}"
fi

# reaches PID: whether a process in that one's place, network and cgroup, gets an answer of the person's service
reaches() {
    python3 - "$1" "$(id -u "${ROOM}")" <<'PY'
import os, socket, sys
pid, uid = sys.argv[1], int(sys.argv[2])
if uid:
    # Into the room's own group, where the limit is, and then its account
    group = open(f"/proc/{pid}/cgroup").read().strip().split("::", 1)[1]
    with open(f"/sys/fs/cgroup{group}/cgroup.procs", "w") as procs:
        procs.write(str(os.getpid()))
try:
    socket.create_connection(("127.0.0.1", 18848), 3).close()
except OSError:
    sys.exit(1)
PY
}
listening() { python3 -c 'import socket; socket.create_connection(("127.0.0.1", 18848), 3)' 2>/dev/null; }
if ! wait_for 15 listening; then
    not_ok "the person's own service does not answer even outside the room: it shows nothing"
elif reaches "$(pgrep -u "${ROOM}" -f -- --inside | tail -n 1)"; then
    not_ok "the room reaches a service that listens on this computer"
else
    ok "the room reaches no service of the person's on this computer"
fi
# The VM has no Bluetooth, and a name nobody holds is refused nobody: a stand-in takes BlueZ's. The person's account is the control
python3 - >/dev/null 2>&1 <<'PY' &
from gi.repository import Gio, GLib
Gio.bus_own_name(Gio.BusType.SYSTEM, "org.bluez", Gio.BusNameOwnerFlags.NONE, None, None, None)
GLib.MainLoop().run()
PY
BLUEZ=$!
bluez() { runuser -u "$1" -- timeout 10 busctl --system call org.bluez / org.freedesktop.DBus.Peer Ping 2>&1; }
if ! wait_for 15 bluez "${TEST_USER}" >/dev/null; then
    not_ok "BlueZ's name does not answer even the person: it shows nothing"
elif SAID="$(bluez "${ROOM}")"; then
    not_ok "the bus lets the room's account talk to BlueZ"
elif grep -qi 'access denied' <<<"${SAID}"; then
    ok "the bus refuses the room BlueZ"
else
    not_ok "the room's call to BlueZ failed, but not because the bus refused it: ${SAID}"
fi
kill "${BLUEZ}" 2>/dev/null

HERE="$(on_screen)"
runuser -u "${TEST_USER}" -- timeout 5 loginctl --no-ask-password activate "${DESK}" >/dev/null 2>&1
timeout 3 chvt "${DESK_TTY#tty}" 2>/dev/null
if [[ "$(on_screen)" == "${HERE}" ]]; then ok "nothing takes the screen from an open room"; else not_ok "the screen went to $(on_screen)"; fi

THEIRS="$(runuser -u "${TEST_USER}" -- timeout 60 python3 "${WORK}/roomattack.py" "${BACKWARDS}" 15 "${ROOM}")"
if [[ "$(tail -n 1 <<<"${THEIRS}")" == "RESULT: nothing reached" ]]; then
    ok "a program of the person's reaches nothing of the export"
else
    not_ok "a program of the person's reached the room" "${THEIRS}"
fi
if timeout 60 python3 "${WORK}/roomattack.py" "${BACKWARDS}" 3 "${ROOM}" | grep -q 'THE SECRET'; then
    ok "...and run as root the same program finds it, so it would have been seen"
else
    not_ok "the attack does not find the secret even as root: it shows nothing"
fi

# --- To the Vault ----------------------------------------------------------------------------------------------------------------
# From the browser to the panel, whose first button is Send to the Vault, and then the button that closes the room
keys alt+tab tab return
if wait_for 40 offered 300; then ok "the 300 logins of the export wait in the Vault, for the person who opened it"; else not_ok "the Vault says $(vault '{"v":1,"op":"offer-show"}')"; fi
# The file goes there whole, so closing asks nothing
keys tab tab return
if wait_for 30 desk_back; then ok "Close the room ends it, and the desktop is back"; else not_ok "the room did not close" "$(on_screen; ps -u "${ROOM}" -o pid,args)"; fi
service_free() { [[ "$(ask '{"op":"status"}' | jq -r .busy)" == false ]]; }
wait_for 20 service_free
if wait_for 10 sly_free; then ok "the device it silenced is given back"; else not_ok "a device stays silenced after the room"; fi
if [[ "$(last why) $(last offered)" == "closed 300" ]]; then ok "...and the page on the desktop is told so"; else not_ok "the service says $(ask '{"op":"status"}')"; fi
LOGIN='{"title":"x","username":"x","address":"https://x.example","password":"x"}'
if [[ "$(vault "{\"v\":1,\"op\":\"offer-put\",\"part\":0,\"last\":true,\"logins\":[${LOGIN}]}")" == *'"ok":true'* ]] || ! offered 300; then
    not_ok "a program of the person's put an offer into the Vault"
else
    ok "a program of the person's cannot put one there"
fi
vault '{"v":1,"op":"offer-drop"}' >/dev/null

# --- What is left ----------------------------------------------------------------------------------------------------------------
if wait_for 10 nothing_left && [[ -z "$(find "/run/${ROOM}-home" -mindepth 1 2>/dev/null)" ]]; then
    ok "nothing of the room runs, and its memory is mounted nowhere"
else
    not_ok "something of the room is left" "$(ps -u "${ROOM}" -o pid,args; grep -lsF " /run/${ROOM}-home " /proc/[0-9]*/mountinfo)"
fi
if journalctl -b --since "${SINCE}" --no-pager -o cat | grep -qF -e "${SECRET}" -e vmlab-export; then
    not_ok "the journal names what was in the room"
else
    ok "the journal says nothing of what was in it"
fi
cleared() { journalctl -b -u amethystora-safe-room-clear.service --since "${SINCE}" --no-pager -o cat | grep -q '^Finished '; }
if wait_for 120 cleared && [[ "$(systemctl show amethystora-safe-room-clear.service -p Result --value)" == success ]]; then
    ok "the memory it used was cleared, and nothing of it still runs"
else
    not_ok "clearing its memory did not end well" "$(systemctl status amethystora-safe-room-clear.service --no-pager 2>&1 | tail -n 8)"
fi

# --- However it ends -------------------------------------------------------------------------------------------------------------
# ends NAME SECONDS COMMAND...: a room that ends this way gives the desktop back within SECONDS, with the screens free to switch
ends() {
    local name="$1" most="$2" began
    shift 2
    afresh
    SAID="$(ask "${OPEN}")"
    if [[ "${SAID}" != '{"ok":true}' ]] || ! wait_for 40 panel_up; then
        not_ok "${name}: no room opened (${SAID})"
        return
    fi
    # The panel has said that it lives by then: it starts the browser after that
    wait_for 60 browser_up
    sleep 2
    began="${EPOCHREALTIME/./}"
    "$@"
    if wait_for "${most}" desk_back; then
        echo "# ${name}: the desktop after $(((${EPOCHREALTIME/./} - began) / 1000)) ms"
        chvt 3
        sleep 0.5
        if [[ "$(on_screen)" == tty3 ]]; then ok "${name}: the desktop is back, and screens switch again"; else not_ok "${name}: the screens are still held"; fi
        chvt "${DESK_TTY#tty}"
    else
        not_ok "${name}: no desktop after ${most} s" "$(on_screen; ps -u "${ROOM}" -o pid,args)"
    fi
}
ends "the service killed" 15 systemctl kill -s KILL "${SERVICE}"
ends "everything in the room frozen" 20 pkill -STOP -u "${ROOM}"
if locked; then ok "...and it is locked, since nobody may be there"; else not_ok "the desktop of a room that froze is not locked"; fi
# With the devices it made before: a keyboard of its own, which could type in the room
ends "a program making a keyboard" 5 sh -c "timeout 20 python3 '${SUITES}/keys.py' shift >/dev/null 2>&1 &"
if [[ "$(last why)" == typed ]]; then ok "...and the page on the desktop is told why"; else not_ok "the service says $(ask '{"op":"status"}')"; fi
# What a suspend starts first: a room does not outlast it. The lab's machine does not really sleep here
# (sleep.target starts only for another unit). The job's mode is logind's: in systemd-run's, a job that would stop a running unit is left out.
printf '[Unit]\nWants=sleep.target\nAfter=sleep.target\n[Service]\nType=oneshot\nExecStart=/usr/bin/sleep 2\n' >/run/systemd/system/vmlab-sleep.service
systemctl daemon-reload
ends "the computer about to sleep" 15 systemctl start --no-block --job-mode=replace-irreversibly vmlab-sleep.service
wait_for 10 sh -c '! systemctl is-active --quiet sleep.target && [ -z "$(systemctl list-jobs --no-legend vmlab-sleep.service)" ]'
rm -f /run/systemd/system/vmlab-sleep.service
systemctl daemon-reload

afresh
MOST=0
for _ in 1 2 3 4; do
    SAID="$(ask "${OPEN}")"
    [[ "${SAID}" == '{"ok":true}' ]] || break
    MOST=$((MOST + 1))
    systemctl stop "${ROOM}@*.service"
    wait_for 15 desk_back
    wait_for 60 not_clearing
done
if [[ "${MOST} ${SAID}" == '3 {"ok":false,"why":"too-often"}' ]]; then
    ok "a program can open three rooms in ten minutes and no more"
else
    not_ok "${MOST} rooms opened, then ${SAID}"
fi
finish
