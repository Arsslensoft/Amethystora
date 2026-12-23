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
fetch() { client "app-gnome-${APP}-$RANDOM.scope" curl -s -o /dev/null -m "${1:-60}" "http://${SERVER}:8000/"; }
turn() {
    "${CONFIG}" set CONNECT_ASK "$1" >/dev/null
    systemctl restart "${UNIT}"
    wait_for 30 test -S /run/amethystora-outbound/socket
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
