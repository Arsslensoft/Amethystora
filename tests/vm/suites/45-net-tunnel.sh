#!/usr/bin/bash
# The pinned router, VPN routes first, the tunnel and held lookalikes on networks made here: a network namespace with
# a router that runs dnsmasq (DHCP, DNS) and the far end of a WireGuard tunnel.
# - Pinned router: the router's address stays its own while another hardware address claims it, and off removes every
#   filter.
# - VPN routes first: a route the network pushes to an address no longer leads around the VPN.
# - The tunnel: away from home nothing but address setup and the tunnel leaves, from the first packet; a tunnel that
#   cannot come up leaks nothing; home lifts the block; off needs no network and leaves no table.
# - Held lookalikes: systemd-resolved asks the hold before it sends, a name a stand-in Vault calls strong is refused,
#   others pass, and with no vault open nothing is asked.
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
# Packets the router's side of the link sees, other than address setup, ARP and the tunnel's own
leaked() {
    timeout "${1:-6}" ip netns exec "${NS}" tcpdump -nn -i lan0 -c 1 \
        'not arp and not icmp6 and not (udp port 67 or udp port 68 or udp port 546 or udp port 547) and not udp port 51820' 2>/dev/null
}

cleanup() {
    "${HARDENING}" set tunnel off >/dev/null 2>&1
    "${HARDENING}" set pin-router off >/dev/null 2>&1
    "${HARDENING}" set lookalike off >/dev/null 2>&1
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
systemd-run --quiet --unit=vmlab-tun-dnsmasq --collect -p NetworkNamespacePath="/run/netns/${NS}" -- \
    "${DIR}/dnsmasq" --keep-in-foreground --user=root --group=root --conf-file=/dev/null --no-resolv --no-hosts \
    --dhcp-authoritative --bind-interfaces --interface=lan0 --interface=wg0 --except-interface=lo \
    --dhcp-leasefile="${DIR}/leases" --dhcp-range=10.97.0.50,10.97.0.150,255.255.255.0,1h \
    --dhcp-option=option:router,"${ROUTER}" --dhcp-option=option:dns-server,"${ROUTER}" --address=/#/10.97.9.9

# The tunnel's two ends
client_key="$(wg genkey)"
router_key="$(wg genkey)"
ip -n "${NS}" link add wg0 type wireguard
ip -n "${NS}" addr add 10.96.0.1/24 dev wg0
ip netns exec "${NS}" wg set wg0 listen-port 51820 private-key <(echo "${router_key}") \
    peer "$(wg pubkey <<<"${client_key}")" allowed-ips 10.96.0.2/32
ip -n "${NS}" link set wg0 up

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
same "the service that keeps it runs" "$(systemctl is-active amethystora-net-hold.service)" active
ip -n "${NS}" link set lan0 address 02:66:66:66:66:66
ip netns exec "${NS}" arping -U -c 2 -I lan0 "${ROUTER}" >/dev/null 2>&1
ip netns exec "${NS}" arping -A -c 2 -I lan0 "${ROUTER}" >/dev/null 2>&1
sleep 2
grep -qi "${real}" <<<"$(ip neigh show "${ROUTER}" dev "${LINK}")" && ok "a forged claim to the router's address is not believed" ||
    not_ok "the router's address moved" "$(ip neigh show dev "${LINK}")"
ip -n "${NS}" link set lan0 address "${real}"
"${HARDENING}" set pin-router off >/dev/null 2>&1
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
if "${HARDENING}" set tunnel on nm:vmlab-wg no >"${DIR}/tunnel.log" 2>&1; then
    ok "tunnel on"
else
    not_ok "tunnel on failed" "$(cat "${DIR}/tunnel.log")"
fi
nft list table ${TABLE} >/dev/null 2>&1 && ok "the block is loaded" || not_ok "no block"
wait_for 60 sh -c "nmcli -g GENERAL.STATE connection show vmlab-wg | grep -qx activated" &&
    ok "away from home the tunnel is brought up" || not_ok "the tunnel was not brought up" "$(journalctl -u amethystora-net-hold -n 30 --no-pager)"
wait_for 30 resolves lab.example && ok "names resolve through the tunnel" || not_ok "no names through the tunnel" "$(query lab.example)"
# A program that binds the physical link is refused, and nothing shows on the router's side
ping -c 2 -W 1 -I "${LINK}" "${ROUTER}" >/dev/null 2>&1 && not_ok "a packet left beside the tunnel" || ok "the physical link lets nothing out"
ip -n "${NS}" link set wg0 down
( sleep 1; for i in 1 2 3; do curl -m 2 -s http://10.97.9.9/ ; query "leak${i}.example"; ping -c 1 -W 1 10.97.9.9; done ) >/dev/null 2>&1 &
out="$(leaked 12)"
wait
[[ -z "${out}" ]] && ok "with the tunnel dead nothing leaves beside it" || not_ok "something left while the tunnel was dead" "${out}"
ip -n "${NS}" link set wg0 up

# The early unit: the block is there before NetworkManager
same "the block loads at start" "$(systemctl is-enabled amethystora-tunnel-early.service)" enabled
"${HARDENING}" home "${home}" >/dev/null
/usr/libexec/amethystora-net-hold apply
# Every wired and wireless connection must be home: the VM's own network is not, so it goes down for this
others="$(nmcli -t -f UUID,TYPE connection show --active | awk -F: -v home="${home}" '$2 == "802-3-ethernet" && $1 != home { print $1 }')"
if [[ -z "${others}" ]]; then
    wait_for 20 ping -c 1 -W 1 -I "${LINK}" "${ROUTER}" && ok "home lifts the block" || not_ok "home stays blocked" "$(nft list table ${TABLE})"
else
    ping -c 1 -W 1 -I "${LINK}" "${ROUTER}" >/dev/null 2>&1 && not_ok "home lifted beside a network not named home" ||
        ok "beside a network not named home, home does not lift the block"
fi
"${HARDENING}" home >/dev/null

if "${HARDENING}" set tunnel off >/dev/null 2>&1 && ! nft list table ${TABLE} >/dev/null 2>&1; then
    ok "tunnel off leaves no block"
else
    not_ok "the block stays after tunnel off" "$(nft list ruleset | head -40)"
fi
ping -c 1 -W 2 -I "${LINK}" "${ROUTER}" >/dev/null 2>&1 && ok "the network is back" || not_ok "no network after tunnel off"
[[ "$(systemctl is-enabled amethystora-tunnel-early.service 2>/dev/null)" != enabled ]] && ok "nothing loads it at the next start" ||
    not_ok "the early unit stays enabled"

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
journalctl -b -u amethystora-lookalike-hold -u systemd-resolved -u amethystora-lookalike-notice@* --no-pager -o cat | grep -q 'paypa1' &&
    not_ok "the looked-up name is in the journal" || ok "the name is in no journal"
systemctl stop amethystora-lookalike-hold.service
resolvectl flush-caches
resolves paypa1.example && ok "with the hold gone lookups pass" || not_ok "a dead hold stopped a lookup" "$(query paypa1.example)"

finish
