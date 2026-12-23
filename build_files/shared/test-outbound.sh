#!/usr/bin/bash
# Ask before connect's rules and unit (amethystora-outbound.service), from 20-tests.sh. What the table says is checked
# as text everywhere, and where the machine may make a network namespace the rules are run in one, without the packet
# queue (the VM suite has that): the order against the tunnel's and network protection's tables, the refusal of a
# blocked packet, and the mark taken off an allowed one.
set -euo pipefail

ROOT="${AMETHYSTORA_TEST_ROOT:-}"
NFT="${ROOT}/usr/share/amethystora/outbound/amethystora-outbound.nft"
UNIT="${ROOT}/usr/lib/systemd/system/amethystora-outbound.service"
IPS="${ROOT}/usr/share/amethystora/ips/amethystora-ips.nft"
fail() { echo "test-outbound: $*" >&2; exit 1; }

# The queue passes what nothing reads, and nothing but a first packet of an account's TCP or UDP reaches it
grep -qx '        meta l4proto { tcp, udp } queue flags bypass to 40' "${NFT}" || fail "the queue rule is not bypass to 40"
grep -qx '        ct state != new accept' "${NFT}" || fail "established connections reach the queue"
grep -qx '        meta skuid < 1000 accept' "${NFT}" || fail "system accounts reach the queue"
grep -qx '        oif "lo" accept' "${NFT}" || fail "loopback reaches the queue"
# The order: firewalld (10), this (15), network protection (20)
grep -q 'hook output priority filter + 15;' "${NFT}" || fail "not between the firewall and network protection"
grep -A1 'chain output {' "${IPS}" | grep -q 'priority filter + 20;' || fail "network protection moved"
TUNNEL="${ROOT}/usr/share/amethystora/net-guard/amethystora-tunnel.nft"
for file in "${TUNNEL}" "${ROOT}"/usr/share/amethystora/tunnel/*.nft; do
    [[ -f "${file}" ]] || continue
    # The tunnel's kill switch drops before anything is asked: a lower priority number than this table's
    grep -oE 'hook output priority filter( \+ -?[0-9]+| - [0-9]+)?' "${file}" | while read -r line; do
        case "${line}" in *"filter + "1[5-9] | *"filter + "[2-9][0-9]) fail "${file} runs after ask before connect" ;; esac
    done
done

grep -qx 'ExecCondition=/usr/libexec/amethystora-security-config --is CONNECT_ASK watch ask' "${UNIT}" || fail "the unit does not read its key"
grep -qx 'CapabilityBoundingSet=CAP_NET_ADMIN CAP_SYS_PTRACE CAP_DAC_READ_SEARCH' "${UNIT}" || fail "the unit's capabilities changed"
grep -qx 'SystemCallFilter=~ptrace process_vm_readv process_vm_writev pidfd_getfd' "${UNIT}" || fail "the unit may trace"
grep -qx 'RestrictAddressFamilies=AF_UNIX AF_NETLINK' "${UNIT}" || fail "the unit may reach the network"
grep -qx 'IPAddressDeny=any' "${UNIT}" || fail "the unit may reach the network"
! grep -q '^\(Timer\|OnCalendar\|OnUnitActiveSec\)' "${UNIT}" || fail "a timer"

# --- In a namespace ----------------------------------------------------------------------------------------------

if ! command -v nft >/dev/null || ! unshare -n true 2>/dev/null && ! unshare -Urn true 2>/dev/null; then
    echo "test-outbound: no network namespace here; the rules were checked as text"
    exit 0
fi
UNSHARE=(unshare -n)
unshare -n true 2>/dev/null || UNSHARE=(unshare -Urn)

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
# The queue is stood in for by counters and by the two marks the service sets, chosen by port
sed -e '/meta skuid/d' \
    -e 's/.*queue flags bypass to 40/        udp dport 82 meta mark set meta mark | 0x08000000\n        udp dport 83 meta mark set meta mark | 0x04000000\n        meta l4proto { tcp, udp } counter comment "asked"/' \
    "${NFT}" >"${WORK}/outbound.nft"
cat >"${WORK}/others.nft" <<'RULES'
table inet test-tunnel {
    chain output {
        type filter hook output priority filter + 5; policy accept;
        udp dport 81 drop
    }
}
table inet test-after {
    chain output {
        type filter hook output priority filter + 20; policy accept;
        udp dport 80 counter comment "plain"
        udp dport 81 counter comment "tunnelled"
        udp dport 82 counter comment "blocked"
        udp dport 83 meta mark 0 ct label 127 counter comment "allowed"
    }
}
RULES
cat >"${WORK}/run.sh" <<'RUN'
set -eu
ip link add out0 type dummy 2>/dev/null || { echo "SKIP no dummy link"; exit 0; }
ip addr add 10.99.0.1/24 dev out0
ip link set out0 up
nft -f "$1/others.nft"
# A connection-tracking or reject expression this kernel cannot give: nothing to run
nft -f "$1/outbound.nft" || { echo "SKIP the table does not load here"; exit 0; }
send() { (echo x >"/dev/udp/10.99.0.2/$1") 2>/dev/null && echo "sent $1" || echo "refused $1"; }
for port in 80 81 82 83; do send "${port}"; done
# Twice: the second datagram of an allowed flow is not asked about again
(exec 3>/dev/udp/10.99.0.2/83; echo a >&3; echo b >&3) 2>/dev/null || true
nft list ruleset
RUN
result="$("${UNSHARE[@]}" bash "${WORK}/run.sh" "${WORK}")" || fail "the rules did not run: ${result}"
if grep -q '^SKIP' <<<"${result}"; then
    echo "test-outbound: ${result}; the rules were checked as text"
    exit 0
fi
count() { sed -n "s/.*counter packets \([0-9]*\) .*comment \"$1\".*/\1/p" <<<"${result}"; }
[[ "$(count plain)" == 1 ]] || fail "a new connection did not reach network protection: ${result}"
[[ "$(count tunnelled)" == 0 ]] || fail "what the tunnel drops went on"
grep -q '^refused 82$' <<<"${result}" || fail "a blocked packet was sent"
[[ "$(count blocked)" == 0 ]] || fail "a blocked packet reached network protection"
[[ "$(count allowed)" -ge 2 ]] || fail "an allowed packet kept its mark or was not remembered: ${result}"
# Ports 80, 83 and the flow of two datagrams: the dropped one is never asked about, and the flow only once
asked="$(count asked)"
[[ "${asked}" == 4 ]] || fail "asked about ${asked} packets, not 4: a dropped one, or an allowed flow's second"
echo "test-outbound: the rules, their order and the unit"
