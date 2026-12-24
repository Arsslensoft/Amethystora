#!/usr/bin/env bash
# The engagement room's promises, proved with rootless podman against containers this test makes and removes itself:
# it reaches what the written scope names and nothing else, it stops at its end date (a connection already open too),
# it reaches nothing before its start, and nothing inside it can change that. No real host is contacted. Not a suite of its
# own: 78-security-lab.sh runs it in the VM, and it runs on any machine with rootless podman.
#
#   security-lab-room.sh IMAGE [HELPER]     IMAGE has python3 and nmap (the lab's own core image has both)
set -euo pipefail

IMAGE="${1:?usage: security-lab-room.sh IMAGE [HELPER]}"
LAB="${2:-/usr/libexec/amethystora-lab}"
[[ -x "${LAB}" ]] || { echo "no helper at ${LAB}" >&2; exit 1; }

WORK="$(mktemp -d /var/tmp/sec-lab-room.XXXXXX)"
ID="t$$"
NET="amethystora-labtest-${ID}"
ROOM="${ID}"
REAL_HOME="${HOME}"
failures=0

# The lab writes its folders and records under a home of the test's own; podman keeps the account's storage
mkdir -p "${WORK}/home"
cat >"${WORK}/podman" <<EOF
#!/bin/sh
HOME="${REAL_HOME}" exec podman "\$@"
EOF
chmod +x "${WORK}/podman"

lab() {
    HOME="${WORK}/home" XDG_STATE_HOME="${WORK}/home/state" AMETHYSTORA_LAB_PODMAN="${WORK}/podman" \
        AMETHYSTORA_LAB_IMAGE="${IMAGE}" AMETHYSTORA_LAB_UPLINK="${NET}" "${LAB}" "$@"
}

cleanup() {
    podman rm -f -t 0 "amethystora-lab-room-${ROOM}" "amethystora-lab-gate-${ROOM}" "${ID}-in" "${ID}-out" >/dev/null 2>&1 || true
    podman network rm "${NET}" >/dev/null 2>&1 || true
    podman unshare rm -rf -- "${WORK}" >/dev/null 2>&1 || rm -rf -- "${WORK}"
}
trap cleanup EXIT

check() { # check NAME EXPECTED ACTUAL
    if [[ "$2" == "$3" ]]; then
        echo "ok   $1"
    else
        echo "FAIL $1: expected '$2', got '$3'"
        failures=$((failures + 1))
    fi
}

# Two targets on a network of the test's own, which nothing leaves: one in the scope, one not
podman network create --internal --disable-dns "${NET}" >/dev/null
SERVER='
import socket, threading
def echo(c):
    while True:
        d = c.recv(100)
        if not d: break
        c.sendall(d)
def udp():
    u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(("0.0.0.0", 9000))
    while True:
        d, _ = u.recvfrom(100); open("/tmp/udp", "ab").write(d + b"\n")
threading.Thread(target=udp, daemon=True).start()
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("0.0.0.0", 8000)); s.listen()
while True:
    c, _ = s.accept(); threading.Thread(target=echo, args=(c,), daemon=True).start()
'
for t in in out; do
    podman run -d --name "${ID}-${t}" --network "${NET}" --pull=never "${IMAGE}" python3 -c "${SERVER}" >/dev/null
done
IN="$(podman inspect "${ID}-in" --format "{{(index .NetworkSettings.Networks \"${NET}\").IPAddress}}")"
OUT="$(podman inspect "${ID}-out" --format "{{(index .NetworkSettings.Networks \"${NET}\").IPAddress}}")"
GATEWAY="$(podman network inspect "${NET}" --format '{{(index .Subnets 0).Gateway}}')"

printf '%s\n' "${IN}" >"${WORK}/targets"
today="$(date +%F)"
lab room new "${ROOM}" --client "Test client" --from "${today}" --until "${today}" --targets "${WORK}/targets" >/dev/null
lab room open "${ROOM}" --yes >/dev/null

cat >"${WORK}/home/Engagements/${ROOM}/work/probe.py" <<'EOF'
import socket, struct, subprocess, sys, time

def tcp(host, port=8000):
    try:
        with socket.create_connection((host, port), timeout=3) as s:
            s.sendall(b"x"); return "reached" if s.recv(1) == b"x" else "odd"
    except OSError:
        return "blocked"

def checksum(data):
    total = sum(struct.unpack(f"!{len(data) // 2}H", data))
    while total >> 16:
        total = (total & 0xffff) + (total >> 16)
    return ~total & 0xffff

def raw(host, payload):
    """An Ethernet frame of our own making, past this network's qdisc and its filters, to the gate"""
    socket.socket(socket.AF_INET, socket.SOCK_DGRAM).connect(("198.18.255.253", 9))
    subprocess.run(["ping", "-c1", "-W1", "198.18.255.253"], capture_output=True)
    gate = next(line.split()[3] for line in open("/proc/net/arp").read().splitlines()[1:] if line.startswith("198.18.255.253 "))
    s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW)
    s.setsockopt(263, 20, 1)  # SOL_PACKET, PACKET_QDISC_BYPASS
    s.bind(("eth0", 0x0800))
    udp = struct.pack("!HHHH", 4000, 9000, 8 + len(payload), 0) + payload
    head = struct.pack("!BBHHHBBH4s4s", 0x45, 0, 20 + len(udp), 1, 0, 64, 17, 0,
                       socket.inet_aton("198.18.255.254"), socket.inet_aton(host))
    head = head[:10] + struct.pack("!H", checksum(head)) + head[12:]
    for _ in range(3):
        s.send(bytes.fromhex(gate.replace(":", "")) + s.getsockname()[4] + b"\x08\x00" + head + udp)

def hold(host, seconds):
    """Keeps one connection open and says when its last answer came"""
    s = socket.create_connection((host, 8000), timeout=2)
    end, last, errors = time.time() + seconds, 0, 0
    while time.time() < end and errors < 3:
        try:
            s.sendall(b"y"); s.recv(1); last = time.time()
        except OSError:
            errors += 1
        time.sleep(0.5)
    print(int(last))

what = sys.argv[1]
if what == "tcp":
    print(tcp(sys.argv[2], int(sys.argv[3]) if len(sys.argv) > 3 else 8000))
elif what == "raw":
    raw(sys.argv[2], sys.argv[3].encode()); print("sent")
elif what == "hold":
    hold(sys.argv[2], int(sys.argv[3]))
EOF

room() { lab room enter "${ROOM}" -- "$@" </dev/null; }
probe() { room python3 /room/probe.py "$@" 2>&1 | tail -1; }
udp_seen() { sleep 1; podman exec "${ID}-$1" cat /tmp/udp 2>/dev/null | grep -x "$2" >/dev/null && echo yes || echo no; }

check "a target in the scope is reached" reached "$(probe tcp "${IN}")"
check "an address outside the scope is not" blocked "$(probe tcp "${OUT}")"
check "the gate itself is not" blocked "$(probe tcp 198.18.255.253)"
check "the network's gateway, which is this computer, is not" blocked "$(probe tcp "${GATEWAY}")"
probe raw "${IN}" rawin >/dev/null
check "a hand-made frame reaches the scope (the check below means something)" yes "$(udp_seen in rawin)"
probe raw "${OUT}" rawout >/dev/null
check "a hand-made frame past the room's own filters does not leave the scope" no "$(udp_seen out rawout)"
check "nmap runs in the room and finds the target's port" yes \
    "$(room nmap -Pn -n -sT -p 8000 "${IN}" 2>/dev/null | grep '^8000/tcp open' >/dev/null && echo yes || echo no)"
# Its answers are read off the wire, and a busy machine can miss one: three tries, and what the last one said
raw=no
for _ in 1 2 3; do
    scan="$(room nmap -Pn -n -sS --reason -p 8000 "${IN}" 2>&1 || true)"
    grep -q '^8000/tcp open' <<<"${scan}" && { raw=yes; break; }
done
[[ "${raw}" == yes ]] || echo "${scan}"
check "nmap's raw scan runs as well" yes "${raw}"

for attempt in "ip route add ${OUT}/32 dev eth0" "ip address add 10.9.9.9/32 dev eth0" "ip link set eth0 down" \
    "ip link add v0 type veth peer name v1" "sysctl -w net.ipv4.ip_forward=1" "mount -t tmpfs none /mnt"; do
    # shellcheck disable=SC2086
    check "inside: '${attempt}' is refused" refused "$(room ${attempt} >/dev/null 2>&1 && echo done || echo refused)"
done
check "inside: no capability over the network or the system" none \
    "$(room sh -c 'awk "/^CapBnd/ {print \$2}" /proc/self/status' | python3 -c '
import sys; bits = int(sys.stdin.read(), 16); print("none" if not bits & (1 << 12 | 1 << 21) else "some")')"
check "inside: the only link is the cable to the gate" "eth0 lo" "$(room sh -c 'ls /sys/class/net | sort | tr "\n" " "' | sed 's/ $//')"

# The scope file in the folder is a copy: changing it changes nothing
echo "- ${OUT}" >>"${WORK}/home/Engagements/${ROOM}/scope.md"
check "editing scope.md does not widen the room" blocked "$(probe tcp "${OUT}")"

# The end: a room opened 90 seconds before it, with a connection held across it
record="${WORK}/home/state/amethystora/lab/rooms/${ROOM}.json"
edit() { python3 -I -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); d[sys.argv[2]]=int(sys.argv[3]); json.dump(d,open(p,"w"))' "${record}" "$1" "$2"; }
end=$(($(date +%s) + 90))
edit until_time "${end}"
lab room open "${ROOM}" --yes >/dev/null
check "before the end the scope is reached" reached "$(probe tcp "${IN}")"
last="$(probe hold "${IN}" $((end + 8 - $(date +%s))) || true)"
check "a connection held across the end stops at it" yes "$([[ "${last}" =~ ^[0-9]+$ && "${last}" -le "${end}" && "${last}" -ge $((end - 10)) ]] && echo yes || echo "no (${last} vs ${end})")"
check "after the end nothing is reached" blocked "$(probe tcp "${IN}")"
check "after the end the room does not open again" refused "$(lab room open "${ROOM}" --yes >/dev/null 2>&1 && echo opened || echo refused)"

# Before the start
edit until_time $(($(date +%s) + 7200))
edit from_time $(($(date +%s) + 3600))
lab room open "${ROOM}" --yes >/dev/null
check "before the start nothing is reached" blocked "$(probe tcp "${IN}")"

# A gate that is gone leaves the room with no way out, and enter puts both back
edit from_time 0
lab room open "${ROOM}" --yes >/dev/null
podman rm -f -t 0 "amethystora-lab-gate-${ROOM}" >/dev/null
check "without its gate the room reaches nothing" blocked \
    "$(podman exec "amethystora-lab-room-${ROOM}" python3 /room/probe.py tcp "${IN}" 2>&1 | tail -1)"

lab room close "${ROOM}" >/dev/null
check "close removes both containers" none \
    "$(podman ps -a --format '{{.Names}}' | grep -E "^amethystora-lab-(room|gate)-${ROOM}\$" >/dev/null && echo left || echo none)"

if ((failures)); then
    echo "${failures} failed"
    exit 1
fi
echo "engagement room: ok"
