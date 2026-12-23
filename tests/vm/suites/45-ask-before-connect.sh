#!/usr/bin/bash
# Ask before apps connect (ame security ask-before-connect, amethystora-outbound.service) against a web server in a
# network namespace at the end of a veth pair, nothing on the internet:
# - Off: no process, no table, no socket listening.
# - Watch (spike 20, phase 0: tying a first packet to an app): 200 TCP and 200 UDP first packets from an app's scope,
#   every one of which must be recorded under that app; datagrams sent and closed at once are counted and said.
# - Ask, with the session's shell: a held connection, the card's Allow and Block, a hundred at once, no answer (30 s),
#   a locked screen, a program in a terminal's scope, and the service killed while one waits.
# vmlab-paths: apps/outbound/* @sf/usr/share/amethystora/outbound/* @sf/usr/lib/systemd/system/amethystora-outbound.service @ui/modules/outbound* @ui/modules/pill* @sf/usr/libexec/amethystora-security-config @sf/*just/security.just
source "$(dirname "$0")/lib.sh"

CONFIG=/usr/libexec/amethystora-security-config
PROGRAM=/usr/libexec/amethystora-outbound
UNIT=amethystora-outbound.service
NS=vmlab-ask
SERVER=10.88.0.2
UID_TEST="$(id -u "${TEST_USER}")"
HOME_DIR="$(realpath "$(getent passwd "${TEST_USER}" | cut -d: -f6)")"
UUID=amethystora-ui@arsslensoft.github.io
APP=org.vmlab.Client
DESKTOP=/usr/local/share/applications/${APP}.desktop
WORK=/var/tmp/vmlab-ask

if ! wait_for 300 has_session; then
    skip "no session for ${TEST_USER} (10-account.sh)"
    finish
fi

cleanup() {
    "${CONFIG}" set CONNECT_ASK off >/dev/null 2>&1
    systemctl stop "${UNIT}" 2>/dev/null
    rm -rf /var/lib/amethystora/outbound/* "${DESKTOP}" "${WORK}"
    [[ -z "${SERVER_PID:-}" ]] || kill "${SERVER_PID}" 2>/dev/null
    ip netns del "${NS}" 2>/dev/null
    ip link del vmlab-ask0 2>/dev/null
}
trap cleanup EXIT

mkdir -p "${WORK}" "$(dirname "${DESKTOP}")"
chmod 755 "${WORK}"
printf '[Desktop Entry]\nType=Application\nName=VM lab client\nExec=curl\n' >"${DESKTOP}"
ip netns add "${NS}"
ip link add vmlab-ask0 type veth peer name vmlab-ask1 netns "${NS}"
ip addr add 10.88.0.1/24 dev vmlab-ask0
ip link set vmlab-ask0 up
ip -n "${NS}" addr add "${SERVER}/24" dev vmlab-ask1
ip -n "${NS}" link set vmlab-ask1 up
ip -n "${NS}" link set lo up
ip netns exec "${NS}" python3 -m http.server 8000 --bind "${SERVER}" --directory "${WORK}" >/dev/null 2>&1 &
SERVER_PID=$!
wait_for 30 curl -s -m 2 -o /dev/null "http://${SERVER}:8000/"

# --- Off ----------------------------------------------------------------------------------------------------------
"${CONFIG}" set CONNECT_ASK off >/dev/null
systemctl restart "${UNIT}" 2>/dev/null
if ! systemctl is-active --quiet "${UNIT}" && ! nft list table inet amethystora-outbound >/dev/null 2>&1 &&
    ! pgrep -f "${PROGRAM}" >/dev/null && [[ ! -S /run/amethystora-outbound/socket ]]; then
    ok "off: no process, table or socket"
else
    not_ok "off leaves something running"
fi

# client UNIT ARGS...: a command as the account in a unit of that name, without a terminal
client() {
    local unit="$1"
    shift
    user_bus setsid -w systemd-run --user --scope --quiet --collect --unit="${unit}" -- "$@"
}
# reach SECONDS: one connection from the app, each in a scope of its own as GNOME starts them
reach() { client "app-gnome-${APP}-${RANDOM}${RANDOM}.scope" curl -s -o /dev/null -m "${1:-60}" "http://${SERVER}:8000/"; }
# What ame security settings does once it has written the switch: the shell watches nothing while it is off
look() {
    user_bus gdbus call --session --dest org.gnome.Shell --object-path /org/amethystora/UI/Connect \
        --method org.amethystora.UI.Connect.Look >/dev/null 2>&1
}
turn() {
    "${CONFIG}" set CONNECT_ASK "$1" >/dev/null
    systemctl restart "${UNIT}"
    wait_for 30 test -S /run/amethystora-outbound/socket
    look
}
records() { "${PROGRAM}" list 2>/dev/null; }
# The test account's records, read as it
mine() { user_bus "${PROGRAM}" list; }

# --- Watch, and phase 0 -------------------------------------------------------------------------------------------
turn watch
if systemctl is-active --quiet "${UNIT}" && nft list table inet amethystora-outbound | grep -q 'queue flags bypass to 40'; then
    ok "watch: the service runs and its table queues first packets"
else
    not_ok "watch did not start" "$(journalctl -u "${UNIT}" -n 20 --no-pager)"
    finish
fi
cat >"${WORK}/many.py" <<'EOF'
import socket, sys, time
server = sys.argv[1]
times, kept = [], []
for port in range(9000, 9200):
    s = socket.socket()
    s.settimeout(5)
    start = time.monotonic()
    s.connect_ex((server, port))
    times.append(time.monotonic() - start)
    s.close()
for port in range(9200, 9400):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.connect((server, port))
    s.send(b'x')
    kept.append(s)
for port in range(9400, 9450):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.sendto(b'x', (server, port))
    s.close()
times.sort()
print(f'median connect {times[len(times) // 2] * 1000:.2f} ms, worst {times[-1] * 1000:.2f} ms')
time.sleep(5)
EOF
client "app-gnome-${APP}-1.scope" python3 "${WORK}/many.py" "${SERVER}" >"${WORK}/times" 2>&1
sleep 12
mine >"${WORK}/list.json"
count() { jq "[.records[] | select(.port >= $1 and .port < $2 and (.key | startswith(\"app:${APP}:\")))] | length" "${WORK}/list.json"; }
tcp="$(count 9000 9200)" udp="$(count 9200 9400)" fired="$(count 9400 9450)"
if [[ "${tcp}" == 200 && "${udp}" == 200 ]]; then
    ok "spike 20: every TCP (200) and open UDP (200) first packet tied to its app; sent-and-closed datagrams tied: ${fired}/50; $(cat "${WORK}/times")"
else
    not_ok "spike 20: ${tcp}/200 TCP and ${udp}/200 UDP first packets tied to the app (the feature stops at watch)" \
        "$(jq -c '[.records[] | {name, port, key}] | .[0:10]' "${WORK}/list.json")" "$(cat "${WORK}/times")"
fi
client "kitty-vmlab-1.scope" curl -s -o /dev/null -m 10 "http://${SERVER}:8000/"
sleep 12
if mine | jq -e 'any(.records[]; .port == 8000 and (.key | startswith("program:")))' >/dev/null; then
    ok "a program in a terminal's scope is recorded as a program"
else
    not_ok "the terminal's program was not recorded as one" "$(mine | jq -c '.records[] | select(.port == 8000)')"
fi
if runuser -u nobody -- "${PROGRAM}" list | jq -e '.records == []' >/dev/null; then
    ok "another account reads none of it"
else
    not_ok "another account read the records"
fi
if ! journalctl -u "${UNIT}" --no-pager | grep -q "${SERVER}"; then ok "no address in the journal"; else not_ok "an address is in the journal"; fi

# --- A service that hangs -----------------------------------------------------------------------------------------
restarts="$(systemctl show -P NRestarts "${UNIT}")"
# The reliability review's check: stopped as it sleeps, the account's `curl -m 20` must still get through
systemctl kill -s STOP "${UNIT}"
start=${SECONDS}
if reach 20; then
    ok "the service stopped in its tracks: the connection goes through ($((SECONDS - start)) s)"
else
    not_ok "a stopped service held the connection: curl timed out after $((SECONDS - start)) s"
fi
systemctl kill -s CONT "${UNIT}" 2>/dev/null
restarted() { [[ "$(systemctl show -P NRestarts "${UNIT}")" -gt "${restarts}" ]] && systemctl is-active --quiet "${UNIT}"; }
if wait_for 60 restarted; then ok "the watchdog ended it and it started again"; else not_ok "the watchdog did not end a hung service"; fi
if ! coredumpctl list --no-legend --no-pager "${PROGRAM}" >/dev/null 2>&1; then ok "with no core dump"; else not_ok "it left a core dump"; fi

# --- Many at once -------------------------------------------------------------------------------------------------
# The performance review's case: 300 containers' control groups, and 500 connections at once. Nothing listens on port
# 9, so each is refused as soon as it has its verdict: the time for all of them is the worst wait
groups="/sys/fs/cgroup/user.slice/user-${UID_TEST}.slice/user@${UID_TEST}.service"
for i in $(seq 300); do mkdir "${groups}/vmlab-burst-${i}"; done
start="$(date +%s%3N)"
client "app-gnome-${APP}-${RANDOM}${RANDOM}.scope" bash -c 'for i in $(seq 500); do (exec 3<>"/dev/tcp/$1/9") 2>/dev/null & done; wait' _ "${SERVER}"
took=$(($(date +%s%3N) - start))
for i in $(seq 300); do rmdir "${groups}/vmlab-burst-${i}"; done
if ((took < 10000)); then ok "500 connections at once among 300 control groups: the last after ${took} ms"; else not_ok "500 connections at once took ${took} ms"; fi

# --- Ask ----------------------------------------------------------------------------------------------------------
forget_all() { SUDO_UID="${UID_TEST}" "${PROGRAM}" forget --all; }
ev() {
    user_bus gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell --method org.gnome.Shell.Eval "$1" |
        sed -E -e "s/^\(true, '(.*)'\)\$/\1/" -e 's/^"(.*)"$/\1/'
}
module="Main.extensionManager.lookup('${UUID}').stateObj.modules.get('outbound')"
forget_all
install -d -o "${TEST_USER}" -g "${TEST_USER}" "${HOME_DIR}/.local/share/gnome-shell/extensions/vmlab-eval@lab"
cat >"${HOME_DIR}/.local/share/gnome-shell/extensions/vmlab-eval@lab/metadata.json" <<'EOF'
{"uuid": "vmlab-eval@lab", "name": "VM lab", "description": "The lab's Eval", "shell-version": ["49", "50", "51"]}
EOF
cat >"${HOME_DIR}/.local/share/gnome-shell/extensions/vmlab-eval@lab/extension.js" <<'EOF'
export default class { enable() { global.context.unsafe_mode = true; } disable() {} }
EOF
chown -R "${TEST_USER}:" "${HOME_DIR}/.local/share/gnome-shell"
enabled="$(user_bus gsettings get org.gnome.shell enabled-extensions)"
[[ ${enabled} == *vmlab-eval@lab* ]] || user_bus gsettings set org.gnome.shell enabled-extensions "${enabled%]*}, 'vmlab-eval@lab']"
loginctl unlock-sessions
systemctl restart gdm
module_ready() { [[ "$(ev "typeof ${module}")" == object ]]; }
if ! wait_for 240 has_session || ! wait_for 120 module_ready; then
    not_ok "Amethystora UI's part of ask before connect did not start in the session" "$(ev "typeof ${module}")" \
        "$(user_bus gnome-extensions info "${UUID}" 2>&1 | tail -n 4)" "$("${PROGRAM%/*}/amethystora-security-config" CONNECT_ASK 2>&1)" \
        "$(journalctl -b _UID="${UID_TEST}" --no-pager -o cat | grep -iE 'JS ERROR|outbound|amethystora-ui@' | tail -n 8)"
    finish
fi
sleep 10
turn ask
connected() { [[ "$(ev "${module}.state().connected")" == true ]]; }
asked() { [[ "$(ev "${module}.state().questions.length")" -ge 1 ]]; }
# The card takes no Allow in its first 0.7 s
answer() {
    sleep 1
    ev "${module}._answer(${module}._questions[0], '$1')" >/dev/null
}
# A fresh start with nothing remembered and the shell listening
again() {
    forget_all
    turn ask
    wait_for 30 connected
}
if wait_for 30 connected; then ok "the shell listens"; else not_ok "the shell did not connect"; finish; fi
"${CONFIG}" set CONNECT_ASK off >/dev/null
systemctl restart "${UNIT}"
look
held_off() { [[ "$(ev "[${module}.state().watching, ${module}.state().signals, ${module}.state().connected].join()")" == false,false,false ]]; }
if wait_for 15 held_off; then ok "off: the shell holds no watch, no signal and no connection"; else not_ok "off left the shell $(ev "JSON.stringify(${module}.state())")"; fi
turn ask
if wait_for 30 connected; then ok "turned on again, it listens at once"; else not_ok "the shell did not come back"; fi

start=${SECONDS}
reach 60 &
held=$!
if wait_for 10 asked && kill -0 "${held}" 2>/dev/null; then
    ok "an app's first connection waits and is asked about: $(ev "${module}.text")"
else
    not_ok "nothing was asked"
fi
answer once
if wait "${held}" && ((SECONDS - start < 25)); then ok "Allow once lets it through"; else not_ok "allowing did not let it through"; fi

again
start=${SECONDS}
reach 60 &
held=$!
wait_for 10 asked
answer block
if ! wait "${held}" && ((SECONDS - start < 25)); then ok "Block refuses it"; else not_ok "a blocked connection went through, or hung"; fi
if ! reach 5; then ok "and refuses the next one without asking"; else not_ok "the next connection of a blocked app went through"; fi
rule="$(mine | jq -r '.rules[0].key')"
if printf '%s\n' "${rule}" | SUDO_UID="${UID_TEST}" "${PROGRAM}" forget - && mine | jq -e '.rules == []' >/dev/null; then
    ok "an answer is taken back with its key on the input"
else
    not_ok "forget - did not take the answer back" "$(mine | jq -c .rules)"
fi

# A hundred while the card shows: every one passes or is answered, none is lost
again
pids=()
for _ in $(seq 100); do
    reach 90 &
    pids+=($!)
done
wait_for 15 asked
sleep 3
answer once
failed=0
for pid in "${pids[@]}"; do wait "${pid}" || failed=$((failed + 1)); done
if ((failed == 0)); then ok "a hundred connections while the card shows all go through"; else not_ok "${failed} of 100 connections failed"; fi

again
start=${SECONDS}
if reach 90; then
    took=$((SECONDS - start))
    if ((took >= 28 && took <= 45)); then ok "unanswered, it connects after 30 s (${took} s)"; else not_ok "unanswered it took ${took} s"; fi
else
    not_ok "an unanswered connection failed"
fi

again
loginctl lock-sessions
sleep 5
start=${SECONDS}
if reach 20 && ((SECONDS - start < 10)); then ok "locked: it connects at once and nothing is asked"; else not_ok "a locked screen held a connection"; fi
loginctl unlock-sessions
if wait_for 30 asked; then ok "the question waits for the unlock"; else not_ok "nothing was asked after the unlock"; fi

again
reach 60 &
held=$!
wait_for 10 asked
start=${SECONDS}
systemctl kill --signal=KILL "${UNIT}"
# The kernel drops what was held; TCP sends it again. One sent again after the restart is asked about anew and passes
# at its 30 s, so the connection is kept either way
if wait "${held}" && ((SECONDS - start < 45)); then
    ok "the service killed while a connection waits: it connects ($((SECONDS - start)) s)"
else
    not_ok "killing the service cost the connection"
fi

"${CONFIG}" set CONNECT_ASK off >/dev/null
systemctl restart "${UNIT}" 2>/dev/null
if ! nft list table inet amethystora-outbound >/dev/null 2>&1 && ! pgrep -f "${PROGRAM}" >/dev/null; then
    ok "off again: nothing left"
else
    not_ok "off left the table or the process"
fi
left() { find /var/lib/amethystora/outbound -type f 2>/dev/null; }
if [[ -z "$(left)" ]]; then ok "off deletes every record and answer"; else not_ok "off left what was kept" "$(left)"; fi
# Switched off while the service was not running: the skipped start at the next boot deletes it too
install -D -m 0600 /dev/null /var/lib/amethystora/outbound/records/"${UID_TEST}".json
systemctl restart "${UNIT}" 2>/dev/null
if wait_for 20 sh -c '[ -z "$(find /var/lib/amethystora/outbound -type f)" ]'; then
    ok "a skipped start deletes it as well"
else
    not_ok "a skipped start left the records" "$(left)"
fi
finish
