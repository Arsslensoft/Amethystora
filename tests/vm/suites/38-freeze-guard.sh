#!/usr/bin/bash
# The freeze guard (ame system freeze-guard), in the test account's session: it runs as shipped, and not at the login screen; an
# app that takes all of the memory is paused by itself and a large one that sits still is not; while the memory stays short, a
# second `now` (the rescue key's own path) force quits the paused app that keeps the most; with the processor taken, `now` pauses
# that app and nothing else, a second press ends nothing, and resume lets it go on; the health check names what is paused, which
# goes on when the guard is killed; off masks it for the account and on brings it back; and the kernel takes the rescue
# keys the image names. The account is left as it was found.
# vmlab-paths: apps/freeze-guard/* @sf/usr/lib/systemd/user/amethystora-freeze-guard.service @sf/usr/lib/sysctl.d/60-amethystora-rescue.conf @sf/usr/share/amethystora/just/system.just
source "$(dirname "$0")/lib.sh"

UNIT=amethystora-freeze-guard.service
UID_N="$(id -u "${TEST_USER}")"
APPS="/sys/fs/cgroup/user.slice/user-${UID_N}.slice/user@${UID_N}.service/app.slice"
if ! wait_for 300 has_session; then
    skip "no session for ${TEST_USER} (10-account.sh)"
    finish
fi
same() { if [[ "$2" == "$3" ]]; then ok "$1"; else not_ok "$1" "expected: $3" "found: $2" "$(user_bus journalctl --user -u "${UNIT}" -n 5 -o cat --no-pager 2>&1)"; fi; }
frozen() { cat "${APPS}/app-vmlab-$1.scope/cgroup.freeze" 2>/dev/null || echo gone; }
guard() { user_bus ame system freeze-guard "$@"; }
# app NAME SLICE COMMAND [OPTION...]: COMMAND as an app of the account
app() { user_bus systemd-run --user --scope --quiet --slice="$2" --unit="app-vmlab-$1" "${@:4}" bash -c "$3" >/dev/null 2>&1 & }
# draws COUNT WORK: COUNT programs that work and sleep in turn
draws() { echo "for ((i = 0; i < $1; i++)); do python3 -c 'while True: sum(range($2)); __import__(\"time\").sleep(0.02)' & done; wait"; }
cleanup() {
    user_systemctl stop app-vmlab-{hog,small,desktop,eater,large,screen,holder,squeezed}.scope 2>/dev/null
    user_systemctl unmask --quiet "${UNIT}"
    user_systemctl start "${UNIT}"
}
trap cleanup EXIT

same "the freeze guard runs as shipped" "$(user_systemctl is-active "${UNIT}")" active
same "the kernel takes the rescue keys S, U and B, and none that weakens a locked screen" "$(sysctl -n kernel.sysrq)" 176
# The unit's own condition, asked for the login screen's accounts and for this one
runs_for() {
    local condition
    condition="$(sed -n "s/^ExecCondition=.* -c '\\(.*\\)'\$/\\1/p" "/usr/lib/systemd/user/${UNIT}")"
    [[ -n "${condition}" ]] && sh -c "${condition//%u/$1}" && echo yes || echo no
}
same "it does not run at the login screen, and runs for a person" "$(runs_for gdm) $(runs_for gdm-greeter-2) $(runs_for "${TEST_USER}")" "no no yes"

# --- The memory: 16 MB more at a time, all of it used all the time, of data that does not compress. The kernel ends the eater
# first if nothing pauses it. A stand-in for the desktop uses its own memory all the time, so that it waits when there is none:
# more than what the image protects of the desktop's (memory.min), which is never taken from it
total="$(awk '/^MemTotal/ { print $2 * 1024 }' /proc/meminfo)"
kept="$(cat "${APPS%/*}/session.slice/memory.min")"
app screen session.slice "python3 -c '
import os, time
held = bytearray(os.urandom($((kept + (150 << 20)))))
while True:
    held[::4096] = held[::4096]
    time.sleep(0.02)'"
app large app.slice "python3 -c '
import os, time
held = os.urandom($((total / 10)))
time.sleep(600)'"
app eater app.slice "exec choom -n 1000 -- python3 -c '
import os, time
held = []
while True:
    held.append(bytearray(os.urandom(16 << 20)))
    time.sleep(0.05)
    for part in held:
        part[::4096] = part[::4096]'"
# From its log: the kernel may still end the eater once it is paused
was_paused() { user_bus journalctl --user -b -u "${UNIT}" -o cat --no-pager | grep -q "^paused .*/app-vmlab-$1.scope "; }
wait_for 90 was_paused eater
same "an app that takes all of the memory is paused by itself" "$(was_paused eater && echo yes)" yes
# Longer than the 10 s in which nothing is paused by itself after a pause
sleep 15
same "and a large one that sits still is not" "$(frozen large)" 0
user_systemctl kill --signal=KILL app-vmlab-{eater,large,screen}.scope 2>/dev/null
user_systemctl restart "${UNIT}"
sleep 2

# --- The force quit: a stand-in for the desktop that goes round more memory than it may keep waits for as long as it runs,
# whatever is paused, so that the second press finds the memory still short
holds="$((total / 3))"
app holder app.slice "python3 -c '
import os, time
held = os.urandom(${holds})
time.sleep(600)'"
# The limit from the start: one set later may take nothing back from a program that uses all it has
app squeezed session.slice "for i in 1 2 3 4; do python3 -c '
import os
held = bytearray(os.urandom($(((kept + (200 << 20)) / 4))))
while True:
    held[::4096] = held[::4096]' & done; wait" -p MemoryHigh="$((kept + (50 << 20)))"
holder_is_full() { (($(cat "${APPS}/app-vmlab-holder.scope/memory.current" 2>/dev/null || echo 0) >= holds)); }
wait_for 60 holder_is_full
guard now >/dev/null
same "the app that keeps the most memory is paused, and not ended" "$(frozen holder)" 1
guard now >/dev/null
same "a second press force quits it" "$(frozen holder)" gone
user_systemctl kill --signal=KILL app-vmlab-squeezed.scope 2>/dev/null
user_systemctl restart "${UNIT}"
sleep 2

# --- The processor

# The desktop has to want the processor to be held up: programs that draw a while and sleep a little stand in for it (in a
# virtual machine of two processors and one of four it waits 70% of the time, 20% being what counts)
app desktop session.slice "$(draws "$(($(nproc) * 3))" 400000)"
app small app.slice "$(draws 1 1000)"
app hog app.slice "for ((i = 0; i < $(($(nproc) * 16)); i++)); do while :; do :; done & done; wait"
sleep 4
guard now >/dev/null
same "the app that takes the processor is paused" "$(frozen hog)" 1
same "and the other is not" "$(frozen small)" 0
if [[ "$(guard status)" == *app-vmlab-hog.scope* ]]; then ok "status names it"; else not_ok "status names it" "$(guard status)"; fi
if [[ "$(user_bus /usr/libexec/amethystora-doctor --only paused)" == *app-vmlab-hog.scope* ]]; then ok "the health check names it"; else not_ok "the health check names it"; fi

user_systemctl kill --signal=KILL "${UNIT}"
sleep 1
wait_for 20 user_systemctl is-active --quiet "${UNIT}"
sleep 2
same "a guard that was killed starts again and lets it go on" "$(frozen hog)" 0

guard now >/dev/null
same "paused again" "$(frozen hog)" 1
main="$(user_systemctl show -P MainPID "${UNIT}")"
guard resume >/dev/null
sleep 1
same "resume lets it go on, and the guard with it" "$(frozen hog) $(user_systemctl show -P MainPID "${UNIT}")" "0 ${main}"

user_systemctl restart "${UNIT}"
sleep 1
guard now >/dev/null
guard now >/dev/null
sleep 1
same "a second press does not end an app paused for the processor" "$(frozen hog)" 1
same "nor anything else" "$(frozen small)" 0
guard resume >/dev/null

guard off >/dev/null
same "off stops it and masks it" "$(user_systemctl is-active "${UNIT}") $(user_systemctl is-enabled "${UNIT}")" "inactive masked"
if guard now >/dev/null; then not_ok "now says that it is off"; else ok "now says that it is off"; fi
guard on >/dev/null
same "on brings it back" "$(user_systemctl is-active "${UNIT}")" active
finish
