#!/usr/bin/bash
# The pinned router, VPN routes first, the tunnel and held lookalikes on networks made here: a network namespace with
# a router that runs dnsmasq (DHCP, DNS) and the far end of a WireGuard tunnel.
# - Pinned router: the router's address stays its own while another hardware address claims it, and off removes every
#   filter. A replaced router gets no address out of this computer's filters, and that is said.
# - VPN routes first: a route the network pushes to an address no longer leads around the VPN.
# - The tunnel: away from home nothing but address setup and the tunnel leaves, from the first packet; a tunnel that
#   cannot come up leaks nothing; home lifts the block; off needs no network and leaves no table. A tunnel that was up
#   already is given its mark and checked.
# - Held lookalikes: systemd-resolved asks the hold before it sends, a name a stand-in Vault calls strong is refused,
#   others pass, and with no vault open nothing is asked. A hold that hangs is ended and lookups go on.
# vmlab-paths: @sf/usr/libexec/amethystora-net-hold @sf/usr/libexec/amethystora-lookalike-hold @sf/usr/lib/amethystora/net-guard/* @sf/usr/lib/systemd/system/amethystora-net-hold.service @sf/usr/lib/systemd/system/amethystora-tunnel-early.service @sf/usr/lib/systemd/system/amethystora-lookalike-* apps/vault-service/* apps/vault-core/*
source "$(dirname "$0")/lib.sh"

NS=vmlab-tun
DIR=/run/vmlab-tun
LINK=vmlab-tlan
NAME=vmlab-tun
ROUTER=10.97.0.1
TABLE="inet amethystora-tunnel"
HARDENING=/usr/libexec/amethystora-hardening

for tool in wg dnsmasq tcpdump python3; do
    command -v "${tool}" >/dev/null || { skip "no ${tool} in the VM"; finish; }
done

same() { if [[ "$2" == "$3" ]]; then ok "$1"; else not_ok "$1" "expected: $3" "found: $2"; fi; }
up() { nmcli --wait 60 connection up "$1" >/dev/null 2>&1; }
uuid_of() { nmcli -g connection.uuid connection show id "$1" 2>/dev/null; }
query() { timeout 20 resolvectl query --cache=no "$1" 2>&1; }
resolves() { query "$1" | grep -q '10\.97\.'; }
# What the service said since a moment (date +%s)
said() { journalctl -u amethystora-net-hold --since "@$1" --no-pager -o cat 2>/dev/null | grep -qF "$2"; }
# The VM's own network card and its router: the one link here with hardware under it, which the block must keep shut.
# The lab's veth is a container's cable to the rules, and is let through as one.
nic=""
for path in /sys/class/net/*; do [[ -e "${path}/device" ]] && { nic="${path##*/}"; break; }; done
gateway="$(ip -4 route show default dev "${nic:-none}" 2>/dev/null | awk '$2 == "via" { print $3; exit }')"
nic_uuid="$(nmcli -g GENERAL.CON-UUID device show "${nic:-none}" 2>/dev/null)"
outward() { ping -c 1 -W 2 -I "${nic}" "${gateway}" >/dev/null 2>&1; }
# What was sent to the address beyond the tunnel (10.97.9.9) and reached the router's side of the link beside it. The link
# is a cable to the block, so this says that the route holds; that nothing at all gets out is seen on the real card.
leaked() { timeout "${1:-6}" ip netns exec "${NS}" tcpdump -nn -l -i lan0 -Q in 'host 10.97.9.9' 2>/dev/null | head -n 12; }
# A lookup of systemd-resolved's and one of a program's own, both sent to a name server by the real card
asks_on_card() {
    resolvectl dns "${nic}" "${gateway}"
    # These names are this card's, whatever other link takes every name
    resolvectl domain "${nic}" "~blocked.example" "~lifted.example"
    timeout 4 resolvectl query --cache=no --interface="${nic}" "$1" >/dev/null 2>&1
    python3 -c 'import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_BINDTODEVICE, sys.argv[1].encode())
s.sendto(b"\x12\x34\x01\x00\x00\x01\x00\x00\x00\x00\x00\x00\x03own\x07example\x00\x00\x01\x00\x01", (sys.argv[2], 53))' "${nic}" "${gateway}" 2>/dev/null
}
# The lookups seen going out of the real card while they are made
card_lookups() {
    local file="${DIR}/card.$1"
    timeout 9 tcpdump -nn -l -i "${nic}" -Q out 'port 53' >"${file}" 2>/dev/null &
    sleep 2
    asks_on_card "www.$1.example"
    wait $!
    resolvectl domain "${nic}" ""
    cat "${file}"
}

cleanup() {
    "${HARDENING}" set tunnel off >/dev/null 2>&1
    "${HARDENING}" set pin-router off >/dev/null 2>&1
    "${HARDENING}" set lookalike off >/dev/null 2>&1
    [[ -z "${nic_uuid}" ]] || nmcli connection up "${nic_uuid}" >/dev/null 2>&1
    nmcli connection delete "${NAME}" vmlab-wg >/dev/null 2>&1
    systemctl stop vmlab-tun-dnsmasq.service vmlab-tun-vault.service 2>/dev/null
    ip netns del "${NS}" 2>/dev/null
    ip link del "${LINK}" 2>/dev/null
    rm -rf "${DIR}" /run/amethystora-vault/open
    systemctl start amethystora-vault.socket 2>/dev/null
}
trap cleanup EXIT

mkdir -p "${DIR}"
ip netns add "${NS}"
ip link add "${LINK}" type veth peer name lan0 netns "${NS}"
ip -n "${NS}" link set lo up
ip -n "${NS}" addr add "${ROUTER}/24" dev lan0
ip -n "${NS}" addr add 10.97.9.9/32 dev lo
ip -n "${NS}" link set lan0 up
install -m 0755 /usr/sbin/dnsmasq "${DIR}/dnsmasq" && chcon -t bin_t "${DIR}/dnsmasq"
serve() {
    systemd-run --quiet --unit=vmlab-tun-dnsmasq --collect -p NetworkNamespacePath="/run/netns/${NS}" -- \
        "${DIR}/dnsmasq" --keep-in-foreground --user=root --group=root --conf-file=/dev/null --no-resolv --no-hosts \
        --dhcp-authoritative --bind-interfaces --interface=lan0 --interface=wg0 --except-interface=lo \
        --dhcp-leasefile="${DIR}/leases" --dhcp-range=10.97.0.50,10.97.0.150,255.255.255.0,1h \
        --dhcp-option=option:router,"${ROUTER}" --dhcp-option=option:dns-server,"${ROUTER}" --address=/#/10.97.9.9
}

# The tunnel's two ends
client_key="$(wg genkey)"
router_key="$(wg genkey)"
ip -n "${NS}" link add wg0 type wireguard
ip -n "${NS}" addr add 10.96.0.1/24 dev wg0
ip netns exec "${NS}" wg set wg0 listen-port 51820 private-key <(echo "${router_key}") \
    peer "$(wg pubkey <<<"${client_key}")" allowed-ips 10.96.0.2/32
ip -n "${NS}" link set wg0 up
# Once both links it answers on are there: dnsmasq ends at an interface it does not know
serve

nmcli connection add type ethernet ifname "${LINK}" con-name "${NAME}" autoconnect no ipv4.dns-priority -100 ipv6.method disabled >/dev/null
nmcli connection add type wireguard ifname vmlab-wg con-name vmlab-wg autoconnect no \
    ipv4.method manual ipv4.addresses 10.96.0.2/24 ipv4.dns 10.96.0.1 ipv4.dns-search '~.' ipv6.method disabled >/dev/null
umask 077
cat >"${DIR}/peer.py" <<'EOF'
import sys
import gi
gi.require_version("NM", "1.0")
from gi.repository import NM, GLib
client = NM.Client.new(None)
connection = client.get_connection_by_id("vmlab-wg")
setting = connection.get_setting(NM.SettingWireGuard)
setting.set_property(NM.SETTING_WIREGUARD_PRIVATE_KEY, sys.stdin.readline().strip())
peer = NM.WireGuardPeer.new()
peer.set_public_key(sys.argv[1], False)
peer.set_endpoint("10.97.0.1:51820", False)
peer.append_allowed_ip("0.0.0.0/0", False)
setting.clear_peers()
setting.append_peer(peer)
loop = GLib.MainLoop()
connection.commit_changes_async(True, None, lambda c, r: (c.commit_changes_finish(r), loop.quit()))
loop.run()
EOF
if python3 "${DIR}/peer.py" "$(wg pubkey <<<"${router_key}")" <<<"${client_key}" 2>"${DIR}/peer.err"; then
    ok "a WireGuard connection is set up for the lab"
else
    not_ok "the lab's WireGuard connection could not be written" "$(cat "${DIR}/peer.err")"
    finish
fi
wait_for 30 up "${NAME}" || { not_ok "the lab's network did not connect"; finish; }
home="$(uuid_of "${NAME}")"

# --- The pinned router ----------------------------------------------------------------------------------------------
"${HARDENING}" home "${home}" >/dev/null
if "${HARDENING}" set pin-router on "${NAME}" >"${DIR}/pin.log" 2>&1; then
    ok "pin-router on for the home network"
else
    not_ok "pin-router on failed" "$(cat "${DIR}/pin.log")"
fi
real="$(ip -n "${NS}" -br link show lan0 | awk '{ print $3 }')"
nft list table arp amethystora-guard >/dev/null 2>&1 && ok "the pin's filters are loaded" || not_ok "no arp table"
# It is started again for the pin, which takes a moment
wait_for 20 systemctl is-active --quiet amethystora-net-hold.service
same "the service that keeps it runs" "$(systemctl is-active amethystora-net-hold.service)" active
ip -n "${NS}" link set lan0 address 02:66:66:66:66:66
ip netns exec "${NS}" arping -U -c 2 -I lan0 "${ROUTER}" >/dev/null 2>&1
ip netns exec "${NS}" arping -A -c 2 -I lan0 "${ROUTER}" >/dev/null 2>&1
sleep 2
grep -qi "${real}" <<<"$(ip neigh show "${ROUTER}" dev "${LINK}")" && ok "a forged claim to the router's address is not believed" ||
    not_ok "the router's address moved" "$(ip neigh show dev "${LINK}")"
ip -n "${NS}" link set lan0 address "${real}"
# A replaced router: the filters drop its offers from the first one, no address comes, and that is said. The first
# offers race the filters, so more than once.
for round in 1 2; do
    nmcli connection down "${NAME}" >/dev/null 2>&1
    # A notice still waiting for an answer would not be raised twice
    systemctl restart amethystora-net-hold.service
    ip -n "${NS}" link set lan0 address "02:66:66:66:66:0${round}"
    systemctl stop vmlab-tun-dnsmasq.service
    rm -f "${DIR}/leases"
    ip -n "${NS}" link set wg0 up
    serve
    since="$(date +%s)"
    nmcli --wait 45 connection up "${NAME}" >/dev/null 2>&1 &
    wait_for 40 said "${since}" "hardware address changed" && ok "a replaced router is said (${round})" ||
        not_ok "a replaced router leaves no word (${round})" "$(nft list counters table netdev amethystora-guard; ip -4 addr show dev "${LINK}")"
    [[ -z "$(ip -4 addr show dev "${LINK}" scope global)" ]] && ok "its offers get no address in (${round})" ||
        not_ok "an offer from other hardware was taken (${round})" "$(ip -4 addr show dev "${LINK}")"
    wait
done
if /usr/libexec/amethystora-net-hold pin-again >"${DIR}/again.log" 2>&1 && wait_for 30 sh -c "ip -4 addr show dev ${LINK} scope global | grep -q inet"; then
    ok "pin again takes the new router, with no address before"
else
    not_ok "pin again did not work" "$(cat "${DIR}/again.log")"
fi
"${HARDENING}" set pin-router off >/dev/null 2>&1
ip -n "${NS}" link set lan0 address "${real}"
nmcli connection down "${NAME}" >/dev/null 2>&1
wait_for 30 up "${NAME}" || not_ok "the lab's network did not connect again"
nft list table arp amethystora-guard >/dev/null 2>&1 && not_ok "the filters stay with pinning off" || ok "pinning off removes every filter"
same "nothing runs for it when off" "$(systemctl is-active amethystora-net-hold.service)" inactive

# --- VPN routes first -----------------------------------------------------------------------------------------------
up vmlab-wg
"${HARDENING}" set vpn-routes on vmlab-wg >"${DIR}/routes.log" 2>&1 || not_ok "vpn-routes on failed" "$(cat "${DIR}/routes.log")"
# A route more specific than the VPN's default, as a network pushes with DHCP option 121
ip route add 10.97.9.9/32 via "${ROUTER}" dev "${LINK}"
grep -q 'dev vmlab-wg' <<<"$(ip route get 10.97.9.9)" && ok "a route the network pushes does not lead around the VPN" ||
    not_ok "traffic leaves the VPN" "$(ip rule; ip route show table 75; ip route get 10.97.9.9)"
"${HARDENING}" set vpn-routes off vmlab-wg >/dev/null 2>&1
nmcli connection down vmlab-wg >/dev/null 2>&1
ip route del 10.97.9.9/32 2>/dev/null

# --- The tunnel -----------------------------------------------------------------------------------------------------
"${HARDENING}" home >/dev/null
# The lab's network is put before every other for the parts beside this one. Here it has the priority any network has, so
# that the tunnel's name server comes first as it does on a person's computer.
priority() { nmcli connection modify "${NAME}" ipv4.dns-priority "$1" && nmcli device reapply "${LINK}" >/dev/null; }
priority 0 || not_ok "the lab's network keeps its priority"
[[ -n "${nic}" && -n "${gateway}" ]] && outward && real_link=yes || real_link=""
[[ -n "${real_link}" ]] || skip "the VM's own network card does not answer: the leak checks on it are left out"
if "${HARDENING}" set tunnel on nm:vmlab-wg no >"${DIR}/tunnel.log" 2>&1; then
    ok "tunnel on"
else
    not_ok "tunnel on failed" "$(cat "${DIR}/tunnel.log")"
fi
nft list table ${TABLE} >/dev/null 2>&1 && ok "the block is loaded" || not_ok "no block"
wait_for 60 sh -c "nmcli -g GENERAL.STATE connection show vmlab-wg | grep -qx activated" &&
    ok "away from home the tunnel is brought up" || not_ok "the tunnel was not brought up" "$(journalctl -u amethystora-net-hold -n 30 --no-pager)"
# Both ends of the lab answer alike, so the lookup itself is looked for inside the tunnel
timeout 30 ip netns exec "${NS}" tcpdump -nn -l -i wg0 -c 1 'udp port 53' >"${DIR}/inside" 2>/dev/null &
inside=$!
wait_for 30 resolves lab.example && wait "${inside}" && [[ -s "${DIR}/inside" ]] && ok "names resolve through the tunnel" ||
    not_ok "no names through the tunnel" "$(query lab.example)"
# A program that binds the physical link is refused
[[ -z "${real_link}" ]] || { outward && not_ok "a packet left beside the tunnel" || ok "the physical link lets nothing out"; }
ip -n "${NS}" link set wg0 down
( sleep 1; for i in 1 2 3; do curl -m 2 -s http://10.97.9.9/ ; ping -c 1 -W 1 10.97.9.9; done ) >/dev/null 2>&1 &
out="$(leaked 12)"
wait
[[ -z "${out}" ]] && ok "with the tunnel dead nothing leaves beside it" || not_ok "something left while the tunnel was dead" "${out}"
if [[ -n "${real_link}" ]]; then
    ( sleep 1; for i in 1 2 3; do curl -m 2 -s --interface "${nic}" "http://${gateway}/"; curl -m 2 -s http://10.97.9.9/; query "out${i}.example"; outward; done ) >/dev/null 2>&1 &
    # Only what goes out: a packet the block drops never reaches the capture
    out="$(timeout 14 tcpdump -nn -i "${nic}" -Q out -c 1 'not arp and not icmp6 and not (udp port 67 or udp port 68 or udp port 546 or udp port 547)' 2>/dev/null)"
    wait
    [[ -z "${out}" ]] && ok "nothing leaves the real network card" || not_ok "something left the real network card" "${out}"
    out="$(card_lookups blocked)"
    [[ -z "${out}" ]] && ok "no lookup leaves the real network card" || not_ok "a lookup left the real network card" "${out}"
fi
ip -n "${NS}" link set wg0 up

# The early unit: the block is there before NetworkManager
same "the block loads at start" "$(systemctl is-enabled amethystora-tunnel-early.service)" enabled
"${HARDENING}" home "${home}" >/dev/null
/usr/libexec/amethystora-net-hold apply
# Every wired and wireless connection must be home: the VM's own network is not yet
if [[ -n "${real_link}" && -n "${nic_uuid}" ]]; then
    outward && not_ok "home lifted beside a network not named home" || ok "beside a network not named home, home does not lift the block"
    "${HARDENING}" home "${home}" "${nic_uuid}" >/dev/null
    /usr/libexec/amethystora-net-hold apply
    # The same lookups, seen now: what was not seen above was held, and not left unasked
    out="$(card_lookups lifted)"
    grep -q 'lifted\.example' <<<"${out}" && grep -q 'own\.example' <<<"${out}" && ok "at home the same lookups leave" ||
        not_ok "the lookups are not made at all, so the check above says nothing" "${out}"
    wait_for 20 outward && ok "home lifts the block" || not_ok "home stays blocked" "$(nft list table ${TABLE})"
fi
"${HARDENING}" home >/dev/null

priority -100 || not_ok "the lab's network does not get its priority back"
if "${HARDENING}" set tunnel off >/dev/null 2>&1 && ! nft list table ${TABLE} >/dev/null 2>&1; then
    ok "tunnel off leaves no block"
else
    not_ok "the block stays after tunnel off" "$(nft list ruleset | head -40)"
fi
if [[ -n "${real_link}" ]]; then
    wait_for 20 outward && ok "the network is back" || not_ok "no network after tunnel off"
fi
[[ "$(systemctl is-enabled amethystora-tunnel-early.service 2>/dev/null)" != enabled ]] && ok "nothing loads it at the next start" ||
    not_ok "the early unit stays enabled"

# A tunnel that was up before it was chosen, whose far end says nothing: it gets the mark, and that is said
nmcli connection down vmlab-wg >/dev/null 2>&1
up vmlab-wg
ip -n "${NS}" link set wg0 down
since="$(date +%s)"
"${HARDENING}" set tunnel on nm:vmlab-wg no >"${DIR}/tunnel.log" 2>&1 || not_ok "tunnel on with the profile up failed" "$(cat "${DIR}/tunnel.log")"
wait_for 30 sh -c 'wg show vmlab-wg fwmark | grep -qx 0xcaa1' && ok "a tunnel that was up is given its mark" ||
    not_ok "the tunnel's packets have no mark" "$(wg show vmlab-wg fwmark)"
wait_for 90 said "${since}" "Your tunnel is not connected" && ok "a far end that says nothing is said" ||
    not_ok "no word of a dead tunnel" "$(wg show vmlab-wg latest-handshakes; journalctl -u amethystora-net-hold -n 20 --no-pager)"
"${HARDENING}" set tunnel off >/dev/null 2>&1
nmcli connection down vmlab-wg >/dev/null 2>&1
ip -n "${NS}" link set wg0 up

# --- Held lookalikes ------------------------------------------------------------------------------------------------
# A stand-in Vault in place of the real one, so that resolved's hook is what is tried; the matching is the Vault's
# own tests'
systemctl stop amethystora-vault.socket amethystora-vault.service 2>/dev/null
cat >"${DIR}/vault.py" <<'EOF'
import json, os, socket
path = "/run/amethystora/vault.sock"
os.makedirs(os.path.dirname(path), exist_ok=True)
if os.path.exists(path):
    os.unlink(path)
server = socket.socket(socket.AF_UNIX)
server.bind(path)
os.chmod(path, 0o666)
server.listen(8)
while True:
    client, _ = server.accept()
    name = json.loads(client.makefile().readline())["name"]
    matches = [{"uid": 1000, "kind": "strong"}] if name == "paypa1.example" else []
    client.sendall(json.dumps({"ok": True, "matches": matches}).encode() + b"\n")
    client.close()
EOF
systemd-run --quiet --unit=vmlab-tun-vault --collect -- /usr/bin/python3 -I "${DIR}/vault.py"
"${HARDENING}" set lookalike on >"${DIR}/hold.log" 2>&1 || not_ok "lookalike hold on failed" "$(cat "${DIR}/hold.log")"
wait_for 20 test -S /run/systemd/resolve.hook/io.amethystora.Lookalike || not_ok "the hold has no socket" "$(journalctl -u amethystora-lookalike-hold -n 20 --no-pager)"
resolves paypa1.example && ok "with no vault open the hold asks nothing" || not_ok "a lookup failed with no vault open" "$(query paypa1.example)"
install -d -m 0711 /run/amethystora-vault
: >/run/amethystora-vault/open
resolvectl flush-caches
resolves paypa1.example && not_ok "a lookalike was looked up" "$(query paypa1.example)" || ok "a lookalike is refused before it is sent"
resolves example.org && ok "other names pass" || not_ok "the hold broke a lookup" "$(query example.org)"
# A hold that hangs (stopped, here) is ended by systemd's watchdog, and resolved passes the lookup. resolved alone would
# wait thirty seconds.
systemctl kill --signal=STOP amethystora-lookalike-hold.service
begin="$(date +%s%3N)"
resolves hung.example
took=$(($(date +%s%3N) - begin))
systemctl kill --signal=CONT amethystora-lookalike-hold.service 2>/dev/null
((took < 4000)) && ok "a hung hold lets a lookup pass (${took} ms)" || not_ok "a hung hold stalls lookups" "${took} ms"
wait_for 20 systemctl is-active --quiet amethystora-lookalike-hold.service && wait_for 20 test -S /run/systemd/resolve.hook/io.amethystora.Lookalike ||
    not_ok "the hold did not start again" "$(journalctl -u amethystora-lookalike-hold -n 20 --no-pager)"
resolvectl flush-caches
journalctl -b -u amethystora-lookalike-hold -u systemd-resolved -u amethystora-lookalike-notice@* --no-pager -o cat | grep -q 'paypa1' &&
    not_ok "the looked-up name is in the journal" || ok "the name is in no journal"
systemctl stop amethystora-lookalike-hold.service
resolvectl flush-caches
resolves paypa1.example && ok "with the hold gone lookups pass" || not_ok "a dead hold stopped a lookup" "$(query paypa1.example)"

finish
