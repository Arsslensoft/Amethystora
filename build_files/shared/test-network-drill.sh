#!/usr/bin/bash
# `ame security network drill` (amethystora-network-drill), in a container that may make network namespaces: the
# attacker's side holds the virtual cable and the loopback and nothing else, what it sends is seen on amdrill0 and on no
# other interface, it reaches no other network although the machine forwards, the report says which alarm spoke, and
# nothing of the drill is left. NetworkManager, systemd, the switches and the guard are stand-ins.
#
#   test-network-drill.sh [DRILL]
#
# Where no namespace can be made (an image build) it says so and passes, unless REQUIRE_NETNS=1.

set -uo pipefail

DRILL="${1:-/usr/libexec/amethystora-network-drill}"
NS=amethystora-drill
# The published image has no /var/run until systemd has run; CI's throwaway container is given one
[[ "${REQUIRE_NETNS:-}" != 1 || -e /var/run ]] || ln -s ../run /var/run
if ! ip netns add test-network-drill 2>/dev/null; then
    [[ "${REQUIRE_NETNS:-}" != 1 ]] || { echo "test-network-drill: no network namespace can be made" >&2; exit 1; }
    echo "test-network-drill: skipped, no network namespace can be made here"
    exit 0
fi
ip netns delete test-network-drill

T="$(mktemp -d)"
SNIFFER=""
cleanup() {
    [[ -z "${SNIFFER}" ]] || kill "${SNIFFER}" 2>/dev/null
    ip link delete tdwire0 2>/dev/null
    ip netns delete test-network-drill-far 2>/dev/null
    rm -rf "${T:?}"
}
trap cleanup EXIT
fail() { echo "test-network-drill: $*" >&2; [[ -f "${T}/out" ]] && cat "${T}/out" >&2; exit 1; }

# A network this machine really reaches, and forwarding on: the worst case the seal has to hold in
ip netns add test-network-drill-far
ip link add tdwire0 type veth peer name tdwire1 netns test-network-drill-far
ip addr add 10.213.0.1/24 dev tdwire0
ip link set tdwire0 up
nsenter --net=/run/netns/test-network-drill-far -- ip addr add 10.213.0.2/24 dev tdwire1
nsenter --net=/run/netns/test-network-drill-far -- ip link set tdwire1 up
sysctl -qw net.ipv4.ip_forward=1 2>/dev/null

mkdir -p "${T}/bin" "${T}/root/run/amethystora-net-guard" "${T}/root/var/lib/amethystora/security" "${T}/root/var/log"
printf '#!/usr/bin/bash\nprintf "NET_ROUTER=on\\nNET_ROUTES=%%s\\n" "${DRILL_TEST_ROUTES:-on}"\n' >"${T}/config"
printf '#!/usr/bin/bash\nexit 0\n' >"${T}/bin/systemctl"
cat >"${T}/bin/nmcli" <<STUB
#!/usr/bin/bash
echo "\$*" >>"${T}/nmcli.log"
case "\$*" in
    *"general") echo running ;;
    "connection add"*) echo "Connection 'Practice network' (0f0e0d0c-0b0a-4908-8706-050403020100) successfully added." ;;
    *"connection up"*)
        ip addr replace 198.18.0.50/24 dev amdrill0
        # While the practice network is up: what the attacker's side holds and can reach
        nsenter --net=/run/netns/${NS} -- ip -o link show up >"${T}/ns-links"
        nsenter --net=/run/netns/${NS} -- ip -4 route show >"${T}/ns-routes"
        if nsenter --net=/run/netns/${NS} -- ping -c 1 -W 1 10.213.0.2 >/dev/null 2>&1; then echo reached >"${T}/escaped"; fi
        ;;
esac
exit 0
STUB
chmod +x "${T}/bin/"* "${T}/config"

# Every frame on every interface, and a guard stand-in: it hands over what it would say of the two attacks
cat >"${T}/sniffer.py" <<'PY'
import json, socket, sys, time

log, handoff = open(sys.argv[1], "a", buffering=1), sys.argv[2]
wire = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(3))
false = bytes.fromhex("02005e000066")


def say(text):
    line = {"time": int(time.time()), "key": "net-router", "level": "critical", "text": "Drill: " + text}
    with open(handoff, "a") as f:
        f.write(json.dumps(line) + "\n")


print("ready", file=log)
while True:
    frame, address = wire.recvfrom(4096)
    if frame[6:12] != false:
        continue
    print(address[0], frame[12:14].hex(), file=log)
    if frame[12:14] == b"\x08\x06":
        say("Two machines answer as the router of Practice network: a and b")
    elif frame[12:14] == b"\x08\x00":
        say("A second address server answers on Practice network: 198.18.0.2")
PY
: >"${T}/frames"
python3 -I "${T}/sniffer.py" "${T}/frames" "${T}/root/var/lib/amethystora/security/net-guard.jsonl" &
SNIFFER=$!
for _ in $(seq 50); do grep -q ready "${T}/frames" && break; sleep 0.1; done

run() {
    env PATH="${T}/bin:${PATH}" AMETHYSTORA_NETDRILL_ROOT="${T}/root" AMETHYSTORA_NETDRILL_CONFIG="${T}/config" \
        AMETHYSTORA_NETDRILL_WAIT=2 bash "${DRILL}" >"${T}/out" 2>&1
}

# The pushed route has no stand-in that hears it, so it is SILENT and the drill says so with its exit status
run
status=$?
[[ "${status}" == 1 ]] || fail "exit ${status}, not 1 with a silent alarm"
grep -q "A second address server .*spoke after [0-9]* s (critical)" "${T}/out" || fail "the second server was not heard"
grep -q "router's address changing .*spoke after [0-9]* s (critical)" "${T}/out" || fail "the router was not heard"
grep -q "A route pushed by the network .*SILENT" "${T}/out" || fail "a silent alarm was not said"

[[ "$(awk -F': ' '{ sub(/@.*/, "", $2); print $2 }' "${T}/ns-links" | sort | tr '\n' ' ')" == "amdrill1 lo " ]] ||
    fail "the attacker's side holds more than the cable: $(cat "${T}/ns-links")"
grep -qv "^198\.18\.0\.0/24 dev amdrill1 " "${T}/ns-routes" && fail "the attacker's side knows a way out: $(cat "${T}/ns-routes")"
[[ ! -e "${T}/escaped" ]] || fail "the attacker's side reached another network"
grep -q "^amdrill0 0806" "${T}/frames" || fail "no false router reached the practice network"
grep -q "^amdrill0 0800" "${T}/frames" || fail "no second server reached the practice network"
awk '$1 != "ready" && $1 != "amdrill0" { exit 1 }' "${T}/frames" || fail "what the attacker sent left the cable: $(cat "${T}/frames")"
grep -q "^connection add save no .*connection.autoconnect no connection.zone amethystora-away .*ipv4.ignore-auto-dns yes" \
    "${T}/nmcli.log" || fail "the practice network is not kept in memory, away and without its name servers"
grep -q "^connection delete uuid 0f0e0d0c-" "${T}/nmcli.log" || fail "the connection was left"

ip link show amdrill0 >/dev/null 2>&1 && fail "the cable was left"
ip netns list | grep -w "${NS}" >/dev/null && fail "the namespace was left"
[[ ! -e "${T}/root/run/amethystora-net-guard/drill/amdrill0" ]] || fail "the mark was left"
pgrep -f "dnsmasq.*--interface=amdrill1" >/dev/null && fail "the address server was left"

# A switch that is off is not staged, and is said with its command
DRILL_TEST_ROUTES=off run || fail "exit $? with every tested alarm heard"
grep -q "ame security settings net-routes on" "${T}/out" || fail "a switch that is off was not said"

# A machine that uses the drill's addresses is left alone
ip addr add 198.18.7.1/24 dev tdwire0
run && fail "the drill ran over addresses in use"
grep -q "already routes" "${T}/out" || fail "no word on why it did not run"
ip netns list | grep -w "${NS}" >/dev/null && fail "a namespace was made all the same"

echo "test-network-drill: ok"
