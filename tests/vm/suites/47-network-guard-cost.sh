#!/usr/bin/bash
# What the network guard costs (plans/dev-security): off, no process, socket or timer of it; on and quiet for ten
# minutes, under 12 MB resident and almost no wakeups; 50 packets a second on a network for three minutes, under 0.3 s of
# processor; joining no slower; one finding under 0.3 s of the watcher's processor time. And one smoke check that it sees:
# a router on a veth pair, replaced, said as critical. The machine's own security.conf is put back at the end.
# vmlab-paths: apps/net-guard/* @sf/usr/libexec/amethystora-net* @sf/usr/lib/systemd/system/amethystora-net* @sf/usr/lib/amethystora/net-guard/* @sf/usr/lib/amethystora/security-watch/net.sh @sf/usr/libexec/amethystora-security-watch
source "$(dirname "$0")/lib.sh"

CONFIG=/usr/libexec/amethystora-security-config
CONF=/etc/amethystora/security.conf
STATE=/var/lib/vmlab-tests/net-cost
HISTORY=/var/log/amethystora-security-events.jsonl
ASKED=/var/lib/amethystora/net-guard/asked
UNIT=amethystora-net-guard.service
NS=ngpeer

install -d -m 0700 "${STATE}" "${ASKED%/*}"
[[ -e "${STATE}/security.conf" ]] || cp -a "${CONF}" "${STATE}/security.conf"
restore() {
    ip netns del "${NS}" 2>/dev/null
    nmcli connection delete ng-test >/dev/null 2>&1
    ip link del ng0 2>/dev/null
    cp -a "${STATE}/security.conf" "${CONF}"
    systemctl restart "${UNIT}" >/dev/null 2>&1
}
trap restore EXIT

pid() { systemctl show -p MainPID --value "${UNIT}"; }
rss() { awk '/^VmRSS:/ { print $2 }' "/proc/$(pid)/status"; }
wakeups() { awk '/^voluntary_ctxt_switches:/ { print $2 }' "/proc/$(pid)/status"; }
# Processor time of the unit, in milliseconds
cpu_ms() { echo $(($(systemctl show -p CPUUsageNSec --value "${UNIT}") / 1000000)); }

# --- Off ------------------------------------------------------------------------------------------------------------

# Answered already: what waited to ask stops by itself
printf 'x\n' >"${ASKED}"
/usr/libexec/amethystora-net-guard-ask 1000
"${CONFIG}" profile off >/dev/null
systemctl restart "${UNIT}" >/dev/null 2>&1
sleep 5
# The guard by its path: its cut process name is shared with other programs of the image (amethystora-net-hold)
running="$(pgrep -af '/amethystora-net-guard($| )')"
if [[ -z "${running}" ]] && ! systemctl is-active --quiet "${UNIT}"; then
    ok "off: no guard runs"
else
    not_ok "off: the guard runs" "${running}" "$(systemctl status "${UNIT}" 2>&1)"
fi
# A timer that was stopped stays listed by --all while the account is logged in: one that would still fire is active
timers="$(systemctl list-units --type=timer --state=active --no-legend --plain 'amethystora-net-guard-ask@*')"
[[ -z "${timers}" ]] && ok "off: no timer of the first question once answered" || not_ok "off: the first question's timer still runs" "${timers}"

# --- On and quiet -------------------------------------------------------------------------------------------------

/usr/libexec/amethystora-network guard on >/dev/null 2>&1
if wait_for 60 systemctl is-active --quiet "${UNIT}"; then ok "on: the guard runs"; else
    not_ok "on: the guard does not run" "$(journalctl -u "${UNIT}" -n 30 --no-pager 2>&1)"
    finish
fi
check "it may not write outside its own folders" sh -c "systemctl show -p ProtectSystem --value ${UNIT} | grep -qx strict"
sleep 90
before_cpu="$(cpu_ms)"
before_wake="$(wakeups)"
sleep 600
woke=$(($(wakeups) - before_wake))
used=$(($(cpu_ms) - before_cpu))
memory="$(rss)"
echo "# quiet ten minutes: ${memory} kB resident, ${woke} wakeups, ${used} ms of processor"
[[ "${memory}" -le 12288 ]] && ok "quiet: ${memory} kB resident" || not_ok "quiet: ${memory} kB resident, over 12 MB"
# What wakes it on a quiet network is what the kernel and NetworkManager say: neighbour entries and leases
[[ "${woke}" -le 200 ]] && ok "quiet: ${woke} wakeups in ten minutes" || not_ok "quiet: ${woke} wakeups in ten minutes"
[[ "${used}" -le 500 ]] && ok "quiet: ${used} ms of processor in ten minutes" || not_ok "quiet: ${used} ms of processor"

# --- A network of its own: a router on a veth pair ------------------------------------------------------------------

ip netns add "${NS}"
ip link add ng0 type veth peer name ng1
ip link set ng1 netns "${NS}"
ip -n "${NS}" addr add 10.99.0.254/24 dev ng1
ip -n "${NS}" link set ng1 up
nmcli device set ng0 managed yes
nmcli connection add type ethernet ifname ng0 con-name ng-test ipv4.method manual ipv4.addresses 10.99.0.1/24 \
    ipv4.gateway 10.99.0.254 ipv4.route-metric 900 ipv6.method disabled connection.autoconnect no >/dev/null
start=$(date +%s%N)
nmcli connection up ng-test >/dev/null
joined=$((($(date +%s%N) - start) / 1000000))
echo "# joined in ${joined} ms with the guard on"
[[ "${joined}" -le 3000 ]] && ok "joining takes ${joined} ms with the guard on" || not_ok "joining takes ${joined} ms"
ping -c 2 -W 2 10.99.0.254 >/dev/null 2>&1
sleep 10

# 50 packets a second of the network's own chatter, three minutes
before_cpu="$(cpu_ms)"
ip netns exec "${NS}" timeout 180 python3 -I - <<'PY'
import socket, struct, time
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW)
s.bind(("ng1", 0))
mac = s.getsockname()[4]
arp = struct.pack("!HHBBH6s4s6s4s", 1, 0x800, 6, 4, 1, mac, socket.inet_aton("10.99.0.254"), bytes(6),
                  socket.inet_aton("10.99.0.77"))
frame = b"\xff" * 6 + mac + b"\x08\x06" + arp
end = time.monotonic() + 179
while time.monotonic() < end:
    s.send(frame)
    time.sleep(0.02)
PY
used=$(($(cpu_ms) - before_cpu))
echo "# 50 packets a second for three minutes: ${used} ms of processor, $(rss) kB"
[[ "${used}" -le 300 ]] && ok "busy: ${used} ms of processor in three minutes" || not_ok "busy: ${used} ms of processor"

# --- A router replaced is said --------------------------------------------------------------------------------------

lines="$(wc -l <"${HISTORY}" 2>/dev/null || echo 0)"
# The router, then another machine claiming its address, then the router again: both answer, which is critical and so
# starts the watcher's network part at once
ip netns exec "${NS}" python3 -I - <<'PY'
import socket, struct, time
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW)
s.bind(("ng1", 0))
own = s.getsockname()[4]
ip = socket.inet_aton("10.99.0.254")
for mac in (own, bytes.fromhex("020000006666"), own):
    arp = struct.pack("!HHBBH6s4s6s4s", 1, 0x800, 6, 4, 2, mac, ip, b"\xff" * 6, ip)
    s.send(b"\xff" * 6 + mac + b"\x08\x06" + arp)
    time.sleep(0.5)
PY
said() { tail -n +"$((lines + 1))" "${HISTORY}" | jq -e 'select(.key == "net-router" and .level == "critical")' >/dev/null 2>&1; }
if wait_for 120 said; then
    ok "a replaced router is said as critical"
    tail -n +"$((lines + 1))" "${HISTORY}" | jq -r 'select(.key == "net-router") | "# \(.level): \(.text)"'
else
    not_ok "a replaced router is not said" "$(journalctl -u "${UNIT}" -u amethystora-security-watch-net.service -n 30 --no-pager 2>&1)" \
        "$(cat /var/lib/amethystora/security/net-guard.jsonl 2>/dev/null)"
fi

# --- The watcher's network part -----------------------------------------------------------------------------------

printf '{"time":1,"key":"net-twin","level":"normal","tactic":"Initial Access","text":"A cost check of the lab"}\n' \
    >>/var/lib/amethystora/security/net-guard.jsonl
READERS_ASKED=/var/lib/amethystora/security/net-guard.readers
part_ms() {
    local times
    times="$({ TIMEFORMAT='%3U %3S'; time /usr/libexec/amethystora-security-watch --part net >/dev/null 2>&1; } 2>&1)"
    awk '{ printf "%d", ($1 + $2) * 1000 }' <<<"${times}"
}
# What a finding costs, without the settings a joined network has read once: those are measured by themselves
systemctl stop amethystora-security-watch-net.service 2>/dev/null
rm -f "${READERS_ASKED}"
ms="$(part_ms)"
[[ "${ms}" -le 300 ]] && ok "one finding takes the watcher's network part ${ms} ms" || not_ok "one finding takes the watcher's network part ${ms} ms"
touch "${READERS_ASKED}"
ms="$(part_ms)"
[[ "${ms}" -le 3000 && ! -e "${READERS_ASKED}" ]] && ok "reading what a joined network may have set up takes ${ms} ms, once" ||
    not_ok "reading what a joined network may have set up takes ${ms} ms"

finish
