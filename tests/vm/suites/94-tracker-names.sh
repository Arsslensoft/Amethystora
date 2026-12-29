#!/usr/bin/bash
# The tracker blocker of ame security anti-fingerprint (amethystora-dns-block.service and its link), on real systemd-resolved: off, it
# starts no process; on, the blocked names do not exist and every other name goes where it went, with encrypted DNS and DNSSEC on too;
# a name allowed, blocked or reset counts from the next lookup; a pause ends by itself; and without the responder, stopped or
# killed, names go their usual way. The network's own server is a stand-in, so nothing here asks a tracker's.
# vmlab-paths: @sf/usr/libexec/amethystora-dns-block-link @sf/usr/libexec/amethystora-anti-fingerprint @sf/usr/lib/systemd/system/amethystora-dns-block* @sf/usr/share/amethystora/anti-fingerprint/*
source "$(dirname "$0")/lib.sh"

H=/usr/libexec/amethystora-anti-fingerprint
UNIT=amethystora-dns-block.service
LINK=amethyst-af0
SUITES="$(dirname "$0")"
ON=/etc/amethystora/hardening-on
DROP=/run/systemd/system/${UNIT}.d
BLOCKED="$(grep -m 1 -v -e '^#' -e '^$' /usr/share/amethystora/anti-fingerprint/blocklist.txt)"
TRACKER="o1.${BLOCKED}"
OTHER=www.vmlab.example

cleanup() {
    /usr/libexec/amethystora-hardening set anti-fingerprint off >/dev/null 2>&1
    rm -f /etc/amethystora/anti-fingerprint-{allow,block}.txt /run/systemd/resolved.conf.d/90-vmlab.conf
    systemctl stop vmlab-upstream.service 2>/dev/null
    ip link delete vmlab-up 2>/dev/null
    rm -rf "${DROP}" /run/vmlab-dns
    systemctl daemon-reload
    systemctl restart systemd-resolved.service
}
trap cleanup EXIT

# The way every name goes, through a link of the suite's own that has the network's server
upstream() {
    ip link show vmlab-up >/dev/null 2>&1 || {
        ip link add vmlab-up type dummy
        nmcli device set vmlab-up managed no 2>/dev/null
        ip address add 10.99.53.1/24 dev vmlab-up
        ip link set vmlab-up up
        systemd-run --quiet --collect --unit vmlab-upstream --property=Type=notify python3 "${SUITES}/dnsstandin.py" upstream 10.99.53.1
    }
    resolvectl dns vmlab-up 10.99.53.1
    resolvectl dnsovertls vmlab-up no
    resolvectl dnssec vmlab-up no
    resolvectl domain vmlab-up '~.'
}
# yes, no (the name does not exist) or what went wrong
resolves() {
    local said
    said="$(resolvectl query --cache=no -4 "$1" 2>&1)" && { grep -qF 192.0.2.80 <<<"${said}" && echo yes || echo "${said}"; return; }
    grep -q 'not found' <<<"${said}" && echo no || echo "${said}"
}
# names WHAT TRACKER OTHER
names() {
    local tracker other
    tracker="$(resolves "${TRACKER}")" other="$(resolves "${OTHER}")"
    if [[ "${tracker} ${other}" == "$2 $3" ]]; then ok "$1"; else not_ok "$1" "${TRACKER}: ${tracker}, not $2" "${OTHER}: ${other}, not $3" "$(resolvectl status 2>&1 | head -n 30)"; fi
}
active() { systemctl is-active --quiet "${UNIT}"; }
no_link() { [[ -z "$(ip -o link show dev "${LINK}" 2>/dev/null)" ]]; }

# --- Off, as the image ships it ---------------------------------------------------------------------------------------
check "the switch is off as the image ships" test "$("${H}" status --json | jq -r .level)" == off
check "its unit is enabled" systemctl is-enabled --quiet "${UNIT}"
if [[ ! -e "${ON}" ]]; then
    check "...and was skipped at this start before any process" bash -c \
        '[[ "$(systemctl show -p ConditionResult --value '"${UNIT}"')" == no && "$(systemctl show -p ExecMainStartTimestampMonotonic --value '"${UNIT}"')" == 0 ]]'
fi
check "there is no link" no_link

if [[ -x /usr/libexec/amethystora-dns-block ]]; then
    echo "# the responder is the image's"
else
    echo "# this image's apps have no responder yet: a stand-in answers in its place, under the same unit"
    check "the switch would say so" bash -c "[[ \"\$(${H} status --json | jq -r .blocker)\" == off ]]"
    mkdir -p "${DROP}" /run/vmlab-dns
    install -m 0644 "${SUITES}/dnsstandin.py" /run/vmlab-dns/
    cat >"${DROP}/vmlab.conf" <<EOF
[Unit]
ConditionPathExists=
ConditionPathExists=${ON}
ConditionPathExists=!/run/amethystora-dns-block/paused
[Service]
MemoryMax=64M
ExecStart=
ExecStart=/usr/bin/python3 /run/vmlab-dns/dnsstandin.py blocker 169.254.254.55 /run/amethystora-dns-block/domains
EOF
    systemctl daemon-reload
fi
upstream
names "off, the tracker's name resolves as any other" yes yes

# --- On ---------------------------------------------------------------------------------------------------------------------
check "anti-fingerprint standard" /usr/libexec/amethystora-hardening set anti-fingerprint standard
check "the blocker runs" active
names "the tracker's name does not exist, and the other one resolves" no yes
check "the names are routed to the link alone, which is no way for others" bash -c \
    'resolvectl domain '"${LINK}"' | grep -qF "~'"${BLOCKED}"'" && resolvectl default-route '"${LINK}"' | grep -q "no$"'
check "NetworkManager leaves the link alone" bash -c '[[ "$(nmcli -g GENERAL.STATE device show '"${LINK}"')" == 10* ]]'
pid="$(systemctl show -p MainPID --value "${UNIT}")"
check "the responder is not root" bash -c "[[ \"\$(awk '/^Uid:/ { print \$2 }' /proc/${pid}/status)\" != 0 ]]"
echo "# memory, at most: $(systemctl show -p MemoryPeak --value "${UNIT}") bytes; tasks: $(systemctl show -p TasksCurrent --value "${UNIT}")"

# --- With every lookup over TLS and checked, as ame security dns has it: the responder speaks neither ----------------------------
mkdir -p /run/systemd/resolved.conf.d
printf '[Resolve]\nDNS=10.255.53.9#dot.vmlab.example\nDNSOverTLS=yes\nDNSSEC=yes\nDomains=~.\n' >/run/systemd/resolved.conf.d/90-vmlab.conf
before="$(systemctl show -p InvocationID --value "${UNIT}")"
systemctl restart systemd-resolved.service
restarted() { active && [[ "$(systemctl show -p InvocationID --value "${UNIT}")" != "${before}" ]]; }
if wait_for 20 restarted; then ok "it starts again with systemd-resolved, which forgets the link"; else not_ok "it did not start again with systemd-resolved" "$(systemctl status "${UNIT}" --no-pager 2>&1)"; fi
upstream
names "with encrypted DNS and DNSSEC on, the same names" no yes
rm /run/systemd/resolved.conf.d/90-vmlab.conf
systemctl restart systemd-resolved.service
wait_for 20 active
upstream

# --- A name let through, added and forgotten ----------------------------------------------------------------------------------------
check "allow" ame security anti-fingerprint allow "${BLOCKED}"
names "an allowed name resolves from the next lookup" yes yes
check "reset" ame security anti-fingerprint reset "${BLOCKED}"
names "...and is blocked again once that is forgotten" no yes
check "block" ame security anti-fingerprint block "${OTHER#www.}"
names "a name added is blocked, with what is under it" no no
check "reset" ame security anti-fingerprint reset "${OTHER#www.}"
names "...and resolves again" no yes
check "the same responder all along" test "$(systemctl show -p MainPID --value "${UNIT}")" == "$(pgrep -f '169.254.254.55' | head -n 1)"

# --- A pause ------------------------------------------------------------------------------------------------------------------------------
check "pause" ame security anti-fingerprint pause
names "paused, the tracker's name resolves" yes yes
check "...and there is no link" no_link
check "the report says so" bash -c \
    '/usr/libexec/amethystora-security-status --json | jq -e ".checks[] | select(.id == \"anti-fingerprint\") | .state == \"on\" and (.text | test(\"pause|not have the blocker\"))"'
systemctl start "${UNIT}"
if active; then not_ok "the blocker starts in the middle of a pause"; else ok "nothing starts the blocker in the middle of a pause"; fi
check "the timer that ends the pause runs, for ten minutes" bash -c \
    'systemctl is-active --quiet amethystora-dns-block-resume.timer && systemctl cat amethystora-dns-block-resume.timer | grep -qx "OnActiveSec=10min"'
# What the timer starts, without the wait
check "the end of the pause" systemctl start amethystora-dns-block-resume.service
names "...blocks again" no yes
check "...and the timer is stopped" bash -c '! systemctl is-active --quiet amethystora-dns-block-resume.timer'

# --- Without the responder, names go their usual way --------------------------------------------------------------------------------------------
systemctl kill --signal=KILL "${UNIT}"
if wait_for 5 no_link || active; then ok "killed, it takes its link with it"; else not_ok "killed, it leaves the link, whose names nobody answers"; fi
if wait_for 20 active; then ok "...and it is started again"; else not_ok "killed, it does not start again"; fi
names "...with the same names" no yes
check "off" /usr/libexec/amethystora-hardening set anti-fingerprint off
check "off, the blocker does not run" bash -c "! systemctl is-active --quiet ${UNIT}"
check "...there is no link" no_link
names "...and the tracker's name resolves" yes yes
check "no name was written to the journal" bash -c "! journalctl -b -u ${UNIT} -o cat | grep -F '${TRACKER}'"
finish
