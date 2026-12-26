#!/usr/bin/bash
# The pinned router, protected Wi-Fi, VPN routes first and the tunnel (plans/dev-security, N6, N3, N10, N11): the
# verbs, amethystora-net-hold and their filters, against stand-ins for NetworkManager, systemd and the rest, and,
# where an unprivileged network namespace can be made, real nft rules and real packets inside one. Nothing outside
# the test's folder and that namespace changes.
#
#   test-net-tunnel.sh [SYSTEM_FILES_ROOT]    the tree the helpers are read from: / in the image (20-tests.sh), a
#                                             checkout's system_files/shared elsewhere

set -uo pipefail

SRC="${1:-}"
HOLD="${SRC}/usr/libexec/amethystora-net-hold"
VERBS="${SRC}/usr/lib/amethystora/net-guard/verbs"
LIB="${SRC}/usr/lib/amethystora/net-guard/lib.sh"
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
mkdir -p "${T}/bin" "${T}/state/nm" "${T}/root/etc/amethystora" "${T}/root/sys/class/net" "${T}/root/sys/fs/cgroup"
ROOT="${T}/root" STATE="${T}/state"
export PATH="${T}/bin:${PATH}" STATE AMETHYSTORA_NET_ROOT="${ROOT}" AMETHYSTORA_NET_LIB="${LIB}" \
    AMETHYSTORA_NET_VERBS="${VERBS}" AMETHYSTORA_NET_HOLD="${HOLD}" AMETHYSTORA_NET_CONFIG="${T}/bin/security-config" \
    AMETHYSTORA_NET_NOTIFY="${T}/bin/notify" AMETHYSTORA_NET_TEXT="${SRC}/usr/libexec/amethystora-security-text"

fail() { echo "test-net-tunnel: $*" >&2; exit 1; }
for file in "${HOLD}" "${SRC}/usr/libexec/amethystora-lookalike-hold" "${VERBS}"/{pin,unpin,protect,vpn-routes,tunnel}; do
    [[ -x "${file}" ]] || fail "${file} is not there to run"
done

# --- Stand-ins ---------------------------------------------------------------------------------------------------

# NetworkManager: one folder a connection, one file a property; active holds "UUID:DEVICE" lines, with the join's path after it when a test tells joins apart
cat >"${T}/bin/nmcli" <<'EOF'
#!/usr/bin/bash
get="" fields=""
while true; do
    case "$1" in
        --escape | --wait) shift 2 ;;
        -t) shift ;;
        -f) fields="$2"; shift 2 ;;
        -g) get="$2"; shift 2 ;;
        *) break ;;
    esac
done
dir="${STATE}/nm"
[[ "$1" != monitor ]] || exec sleep 60
case "$1 $2" in
    "connection show")
        if [[ "${3:-}" == uuid ]]; then
            [[ -d "${dir}/$4" ]] || exit 10
            if [[ "${get}" == connection.uuid ]]; then echo "$4"; else cat "${dir}/$4/${get}" 2>/dev/null; fi
            exit 0
        elif [[ "${3:-}" == id ]]; then
            for c in "${dir}"/*; do [[ "$(cat "${c}/connection.id")" == "$4" ]] && echo "${c##*/}"; done
            exit 0
        elif [[ "${3:-}" == --active ]]; then
            echo read >>"${STATE}/reads"
            [[ "${fields}" == *ACTIVE-PATH* ]] && cat "${STATE}/active" 2>/dev/null || cut -d: -f1,2 "${STATE}/active" 2>/dev/null
            exit 0
        fi
        for c in "${dir}"/*; do
            line="${c##*/}"
            [[ "${fields}" == *TYPE* ]] && line+=":$(cat "${c}/connection.type")"
            [[ "${fields}" == *NAME* ]] && line+=":$(cat "${c}/connection.id")"
            echo "${line}"
        done ;;
    "connection modify")
        uuid="$4"; shift 4
        echo "modify ${uuid} $*" >>"${STATE}/calls"
        [[ -e "${STATE}/modify-fails" ]] && exit 1
        while (($# > 1)); do
            value="$2"
            # As nmcli does: read as hexadecimal whatever it looks like, and shown so
            [[ "$1" != wireguard.fwmark ]] || printf -v value '0x%x' "$((16#${value#0x}))"
            printf '%s' "${value}" >"${dir}/${uuid}/$1"
            shift 2
        done ;;
    "connection up")
        echo "up $4" >>"${STATE}/calls"
        [[ ! -e "${STATE}/up-fails" ]] ;;
    "connection down") echo "down $4" >>"${STATE}/calls" ;;
    "device show") cat "${STATE}/dhcp" 2>/dev/null ;;
    "device disconnect") echo "disconnect $3" >>"${STATE}/calls" ;;
    *) exit 1 ;;
esac
EOF
cat >"${T}/bin/security-config" <<'EOF'
#!/usr/bin/bash
# Asked for a key, it says what the test set
[[ "$*" != NET_LOOKALIKE ]] || { cat "${STATE}/net-lookalike" 2>/dev/null; exit 0; }
echo "note $*" >>"${STATE}/notes"
EOF
# What would change the machine only says that it was asked to
for command in systemctl systemd-run runuser gdbus tailscale wg ping arping; do
    printf '#!/usr/bin/bash\necho "%s $*" >>"${STATE}/calls"\n[[ ! -e "${STATE}/%s-fails" ]] || exit 1\ncat "${STATE}/%s-says" 2>/dev/null\nexit 0\n' \
        "${command}" "${command}" "${command}" >"${T}/bin/${command}"
done
# Waiting for a login is a read from a fifo the test writes to
cat >"${T}/bin/gdbus" <<'EOF'
#!/usr/bin/bash
[[ "$1" != monitor ]] || { [[ -p "${STATE}/login" ]] && exec cat "${STATE}/login"; exec sleep 60; }
echo "gdbus $*" >>"${STATE}/calls"
EOF
cat >"${T}/bin/notify" <<'EOF'
#!/usr/bin/bash
echo "notify $*" >>"${STATE}/calls"
cat "${STATE}/answer" 2>/dev/null
exit "$(cat "${STATE}/notify-rc" 2>/dev/null || echo 0)"
EOF
cat >"${T}/bin/iw" <<'EOF'
#!/usr/bin/bash
case "$3 ${4:-}" in
    "link ") cat "${STATE}/iw-link" ;;
    "scan dump") cat "${STATE}/iw-scan" ;;
esac
EOF
# What it is given to wait for runs, with nothing of the caller's: no terminal, no pipe
cat >"${T}/bin/systemd-run" <<'EOF'
#!/usr/bin/bash
echo "systemd-run $*" >>"${STATE}/calls"
[[ ! -e "${STATE}/systemd-run-fails" ]] || exit 1
[[ " $* " == *" --wait "* ]] || exit 0
[[ " $* " != *" --pipe "* ]] || pipe=1
while [[ "$1" != -- ]]; do shift; done
shift
[[ -z "${pipe:-}" ]] || exec env -u PKEXEC_UID -u SUDO_UID setsid -w "$@" </dev/null
exec setsid -w "$@" </dev/null >>"${STATE}/journal" 2>&1
EOF
chmod +x "${T}/bin/"*

connection() { # UUID NAME TYPE [property=value...]
    local dir="${STATE}/nm/$1" pair
    mkdir -p "${dir}"
    printf '%s' "$2" >"${dir}/connection.id"
    printf '%s' "$3" >"${dir}/connection.type"
    shift 3
    for pair in "$@"; do printf '%s' "${pair#*=}" >"${dir}/${pair%%=*}"; done
}
property() { cat "${STATE}/nm/$1/$2" 2>/dev/null; }
calls() { cat "${STATE}/calls" 2>/dev/null; }
forget() { : >"${STATE}/calls"; }

WG=11111111-1111-1111-1111-111111111111
HOMEWIFI=22222222-2222-2222-2222-222222222222
PLAIN=33333333-3333-3333-3333-333333333333
connection "${WG}" "Work" wireguard connection.interface-name=wg0 ipv4.dns=10.9.0.1 ipv4.method=manual ipv6.method=disabled
connection "${HOMEWIFI}" "Home" 802-11-wireless 802-11-wireless-security.key-mgmt=wpa-psk 802-11-wireless-security.pmf=0
connection "${PLAIN}" "Cable" 802-3-ethernet

# --- VPN routes first -----------------------------------------------------------------------------------------------

"${VERBS}/vpn-routes" nonsense on 2>/dev/null && fail "vpn-routes took a name for a UUID"
"${VERBS}/vpn-routes" "${WG}" maybe 2>/dev/null && fail "vpn-routes took maybe"
"${VERBS}/vpn-routes" "${PLAIN}" on 2>/dev/null && fail "vpn-routes changed a wired connection"
forget
"${VERBS}/vpn-routes" "${WG}" on >/dev/null || fail "vpn-routes on"
[[ "$(property "${WG}" ipv4.route-table)" == 75 && "$(property "${WG}" ipv4.routing-rules)" == "priority 32000 from all table 75" &&
    "$(property "${WG}" ipv6.route-table)" == 75 ]] || fail "vpn-routes on wrote: $(calls)"
[[ -f "${ROOT}/var/lib/amethystora/net-guard/vpn-routes/${WG}" ]] || fail "vpn-routes kept nothing to undo"
"${VERBS}/vpn-routes" "${WG}" off >/dev/null || fail "vpn-routes off"
[[ "$(property "${WG}" ipv4.route-table)" == 0 && -z "$(property "${WG}" ipv4.routing-rules)" ]] || fail "vpn-routes off left it"
[[ ! -e "${ROOT}/var/lib/amethystora/net-guard/vpn-routes/${WG}" ]] || fail "vpn-routes off left its state"
printf 'priority 5 from all table 5' >"${STATE}/nm/${WG}/ipv4.routing-rules"
"${VERBS}/vpn-routes" "${WG}" on 2>/dev/null && fail "vpn-routes replaced rules somebody else made"
: >"${STATE}/nm/${WG}/ipv4.routing-rules"

# --- Protected Wi-Fi ----------------------------------------------------------------------------------------------

echo "${HOMEWIFI}:wlan0" >"${STATE}/active"
printf 'Connected to 02:aa:00:00:00:01 (on wlan0)\n\tSSID: Home\n' >"${STATE}/iw-link"
ap() { # BSSID SSID AKM CAPABILITIES
    printf 'BSS %s(on wlan0)\n\tfreq: 5180\n\tSSID: %s\n\tRSN:\t * Version: 1\n\t\t * Group cipher: CCMP\n\t\t * Authentication suites: %s\n\t\t * Capabilities: 16-PTKSA-RC %s (0x00cc)\n' "$1" "$2" "$3" "$4"
}
protect() { "${VERBS}/protect" "$@"; }
reset_wifi() {
    printf 'wpa-psk' >"${STATE}/nm/${HOMEWIFI}/802-11-wireless-security.key-mgmt"
    printf '0' >"${STATE}/nm/${HOMEWIFI}/802-11-wireless-security.pmf"
    rm -rf "${ROOT}/var/lib/amethystora/net-guard/protect"
    forget
}
wifi() { echo "$(property "${HOMEWIFI}" 802-11-wireless-security.key-mgmt) $(property "${HOMEWIFI}" 802-11-wireless-security.pmf)"; }

reset_wifi
ap 02:aa:00:00:00:01 Home "PSK SAE" "MFP-capable" >"${STATE}/iw-scan"
protect "${HOMEWIFI}" >/dev/null || fail "protect with SAE"
[[ "$(wifi)" == "sae 0" ]] || fail "SAE offered gives: $(wifi)"
protect "${HOMEWIFI}" off >/dev/null || fail "protect off"
[[ "$(wifi)" == "wpa-psk 0" ]] || fail "protect off gives: $(wifi)"

reset_wifi
ap 02:aa:00:00:00:01 Home "PSK PSK/SHA-256" "MFP-capable" >"${STATE}/iw-scan"
protect "${HOMEWIFI}" >/dev/null || fail "protect with SHA-256"
[[ "$(wifi)" == "wpa-psk 3" ]] || fail "SHA-256 offered gives: $(wifi)"

reset_wifi
ap 02:aa:00:00:00:01 Home "PSK" "MFP-capable" >"${STATE}/iw-scan"
out="$(protect "${HOMEWIFI}")" || fail "protect when only capable"
[[ "${out}" == *"already uses protected frames"* && "$(wifi)" == "wpa-psk 0" ]] || fail "only capable: ${out} $(wifi)"

reset_wifi
ap 02:aa:00:00:00:01 Home "PSK" "" >"${STATE}/iw-scan"
protect "${HOMEWIFI}" >/dev/null 2>&1
[[ $? -eq 3 && "$(wifi)" == "wpa-psk 0" ]] || fail "no protection offered is not said"

# Another access point of the same name without it is warned of; one of another name is not counted
reset_wifi
{ ap 02:aa:00:00:00:01 Home "PSK SAE" "MFP-capable"; ap 02:aa:00:00:00:02 Home "PSK" ""; ap 02:aa:00:00:00:03 Cafe "PSK" ""; } >"${STATE}/iw-scan"
out="$(protect "${HOMEWIFI}")"
[[ "${out}" == *"1 other access point"* ]] || fail "other access points: ${out}"

# An access point that writes a second block for the real one (iw prints a WPS device name as it is) makes nothing happen
reset_wifi
{ ap 02:aa:00:00:00:01 Home "PSK" ""; printf 'BSS 02:bb:00:00:00:09(on wlan0)\n\tSSID: x\n\tWPS:\t * Device name: y\nBSS 02:aa:00:00:00:01(on wlan0)\n\tSSID: Home\n\tRSN:\t * Version: 1\n\t\t * Authentication suites: SAE\n'; } >"${STATE}/iw-scan"
protect "${HOMEWIFI}" >/dev/null 2>&1 && fail "a forged scan block was believed"
[[ "$(wifi)" == "wpa-psk 0" ]] || fail "a forged scan block changed the profile"

reset_wifi
ap 02:aa:00:00:00:01 Home "PSK SAE" "MFP-capable" >"${STATE}/iw-scan"
touch "${STATE}/up-fails"
protect "${HOMEWIFI}" >/dev/null 2>&1 && fail "protect that cannot connect succeeded"
rm "${STATE}/up-fails"
[[ "$(wifi)" == "wpa-psk 0" ]] || fail "a failed protect was not put back: $(wifi)"
[[ "$(calls | grep -c '^up ')" -ge 3 ]] || fail "protect did not try twice and reconnect: $(calls)"
protect "${PLAIN}" 2>/dev/null && fail "protect on a cable"
protect "${HOMEWIFI}" on 2>/dev/null && fail "protect took on"

# --- The pin file and its filters ---------------------------------------------------------------------------------

printf 'v4 192.168.1.1 02:00:00:00:00:01\nv4 192.168.1.1 zz:00:00:00:00:01\nv4 192.168.1.999 02:00:00:00:00:01\nv4 1.2.3.4;nft 02:00:00:00:00:01\nv6 fe80::1 02:00:00:00:00:01\nv6 2001:db8::1 02:00:00:00:00:01\ndhcp 02:00:00:00:00:02 extra\ndhcp 02:00:00:00:00:02\nflush ruleset\n\x1b[31m\nuuid %s\n' "${HOMEWIFI}" >"${T}/dirty"
[[ "$(bash -c 'source "${AMETHYSTORA_NET_LIB}"; pin_lines "$1"' _ "${T}/dirty")" == $'v4 192.168.1.1 02:00:00:00:00:01\nv6 fe80::1 02:00:00:00:00:01\ndhcp 02:00:00:00:00:02' ]] ||
    fail "pin lines: $(bash -c 'source "${AMETHYSTORA_NET_LIB}"; pin_lines "$1"' _ "${T}/dirty")"
ln -s "${T}/dirty" "${T}/link"
[[ -z "$(bash -c 'source "${AMETHYSTORA_NET_LIB}"; pin_lines "$1"' _ "${T}/link")" ]] || fail "a pin file that is a link was read"
"${VERBS}/pin" '-x' 2>/dev/null && fail "pin took an option for an interface"
"${VERBS}/pin" 'a"b' 2>/dev/null && fail "pin took a quote in an interface"

# --- The tunnel's block ------------------------------------------------------------------------------------------

net_device() { # NAME physical|bridge|virtual
    local dir="${ROOT}/sys/class/net/$1"
    mkdir -p "${dir}"
    echo "${3:-3}" >"${dir}/ifindex"
    echo "${3:-3}" >"${dir}/iflink"
    case "$2" in
        physical) mkdir -p "${dir}/device" ;;
        bridge) mkdir -p "${dir}/bridge" ;;
    esac
}
# A stand-in ip for the rules' text; the namespace below has the real one
cat >"${T}/bin/ip" <<'EOF'
#!/usr/bin/bash
args="$*"
dev="" prev=""
for a in "$@"; do [[ "${prev}" == dev ]] && dev="$a"; prev="$a"; done
case "${args}" in
    *monitor*) exec sleep 60 ;;
    "-o addr show scope global") cat "${STATE}"/addr-* 2>/dev/null ;;
    "-4 route show default dev "*) cat "${STATE}/route-default-${dev}" 2>/dev/null ;;
    *"addr show dev ${dev} scope global"*) cat "${STATE}/addr-${dev}" 2>/dev/null ;;
    "-o -4 route show dev"*) cat "${STATE}/route4-${dev}" 2>/dev/null ;;
    "-o -6 route show dev"*) cat "${STATE}/route6-${dev}" 2>/dev/null ;;
esac
EOF
chmod +x "${T}/bin/ip"
rules() { bash -c 'source "${AMETHYSTORA_NET_LIB}"; tunnel_ruleset "$@"' _ "$@"; }
printf 'tunnel=nm:%s\nlocal=no\n' "${WG}" >"${ROOT}/etc/amethystora/tunnel.conf"
net_device eth0 physical 2
net_device wg0 virtual 4
net_device virbr0 bridge 5
net_device br0 bridge 6
net_device eth9 physical 8
: >"${ROOT}/sys/class/net/br0/lower_eth9"
# The tunnel's own port, as WireGuard says it
printf '#!/usr/bin/bash\necho "wg $*" >>"${STATE}/calls"\n[[ "$*" != "show wg0 listen-port" ]] || echo 40404\n' >"${T}/bin/wg"
echo "${WG}:wg0" >"${STATE}/active"

away="$(rules)"
grep -q 'hook output priority filter; policy drop;' <<<"${away}" || fail "no drop policy: ${away}"
grep -q 'hook forward priority filter; policy drop;' <<<"${away}" || fail "forwarding is not blocked"
grep -q ' oif 4 oifname "wg0" accept' <<<"${away}" || fail "the tunnel is not let through"
grep -q 'meta mark 51873 udp sport 40404 accept' <<<"${away}" || fail "the tunnel's own packets are not let through"
grep -qE 'mark 51873 accept|^ *[io]ifname "wg0"' <<<"${away}" && fail "a mark or a name alone is let through: ${away}"
# An account's own connection on an interface of the tunnel's name is not the tunnel, nor is one that is not up
for on in "${PLAIN}:wg0" ""; do
    echo "${on}" >"${STATE}/active"
    grep -q '"wg0"\|mark' <<<"$(rules)" && fail "taken for the tunnel, with \"${on}\" active: $(rules)"
done
# Tailscale's: a tun device that is its program's, and the mark on that program's packets
printf 'tunnel=tailscale:auto\nlocal=no\n' >"${ROOT}/etc/amethystora/tunnel.conf"
net_device tailscale0 virtual 40
mkdir -p "${ROOT}/sys/fs/cgroup/system.slice/tailscaled.service"
grep -q '"tailscale0"' <<<"$(rules)" && fail "any interface named tailscale0 is taken for Tailscale's"
echo 0x5801 >"${ROOT}/sys/class/net/tailscale0/tun_flags"
grep -q '"tailscale0"' <<<"$(rules)" && fail "a tun device that stays without a program is taken for Tailscale's"
echo 0x5101 >"${ROOT}/sys/class/net/tailscale0/tun_flags"
echo -1 >"${ROOT}/sys/class/net/tailscale0/group"
echo 1000 >"${ROOT}/sys/class/net/tailscale0/owner"
grep -q '"tailscale0"' <<<"$(rules)" && fail "a tun device an account owns is taken for Tailscale's"
echo -1 >"${ROOT}/sys/class/net/tailscale0/owner"
echo 1000 >"${ROOT}/sys/class/net/tailscale0/group"
grep -q '"tailscale0"' <<<"$(rules)" && fail "a tun device a group owns is taken for Tailscale's"
echo -1 >"${ROOT}/sys/class/net/tailscale0/group"
echo 0x3081 >"${ROOT}/sys/class/net/tailscale0/tun_flags"
grep -q '"tailscale0"' <<<"$(rules)" && fail "a tun device of OpenVPN's is taken for Tailscale's"
echo 0x5101 >"${ROOT}/sys/class/net/tailscale0/tun_flags"
grep -q ' oif 40 oifname "tailscale0" accept' <<<"$(rules)" || fail "Tailscale's interface is not let through: $(rules)"
grep -qF 'meta mark & 0x00ff0000 == 0x00080000 socket cgroupv2 level 2 "system.slice/tailscaled.service" accept' <<<"$(rules)" ||
    fail "Tailscale's own packets are not let through, or not by their program: $(rules)"
rm -r "${ROOT}/sys/class/net/tailscale0" "${ROOT}/sys/fs/cgroup/system.slice"
printf 'tunnel=nm:%s\nlocal=no\n' "${WG}" >"${ROOT}/etc/amethystora/tunnel.conf"
: >"${STATE}/active"
grep -q 'elements = { .*"virbr0"' <<<"${away}" && grep -q 'oifname @virtual accept' <<<"${away}" || fail "a virtual bridge is not let through"
grep -qE 'oifname "(eth0|br0)"' <<<"${away}" && fail "a physical link is open away: ${away}"
grep -q 'udp sport 68 udp dport 67 accept' <<<"${away}" || fail "DHCP is blocked"

# No network at all is away; a home connection lifts, but only for its own addresses; a second, unnamed one closes
echo "${HOMEWIFI}" >"${ROOT}/etc/amethystora/firewall-home"
echo "${HOMEWIFI}:eth0" >"${STATE}/active"
echo "2: eth0    inet 192.168.1.20/24 brd 192.168.1.255 scope global eth0" >"${STATE}/addr-eth0"
home="$(rules)"
grep -q 'oifname "eth0" ip saddr { 192.168.1.20/24 } accept' <<<"${home}" || fail "home does not lift: ${home}"
net_device usb0 physical 7
echo "3: usb0    inet 172.20.10.2/28 scope global usb0" >"${STATE}/addr-usb0"
[[ "$(bash -c 'source "${AMETHYSTORA_NET_LIB}"; tunnel_state')" == away ]] || fail "a second, unnamed network is taken for home"
grep -q 'ip saddr { 192.168.1.20/24 }' <<<"$(rules)" && fail "home lifted beside an unnamed network"
# `lift` on a network that is not home leaves it closed
grep -q 'ip saddr' <<<"$(rules away)" && fail "away rules lift"
rm -rf "${ROOT}/sys/class/net/usb0" "${STATE}/addr-usb0"
echo "${PLAIN}:eth0" >"${STATE}/active"
[[ "$(bash -c 'source "${AMETHYSTORA_NET_LIB}"; tunnel_state')" == away ]] || fail "an unnamed connection is taken for home"

# The local network, when chosen: private subnets of the link only, never a public or a very wide one
sed -i 's/^local=.*/local=yes/' "${ROOT}/etc/amethystora/tunnel.conf"
printf '192.168.1.0/24 proto kernel src 192.168.1.20\n8.0.0.0/8 proto kernel src 8.8.8.9\n10.0.0.0/8 proto kernel src 10.1.1.1\n' >"${STATE}/route4-eth0"
local_rules="$(rules)"
grep -q 'oifname "eth0" ip daddr { 224.0.0.0/24,192.168.1.0/24 } accept' <<<"${local_rules}" || fail "local network: ${local_rules}"
grep -q '8\.0\.0\.0/8\|10\.0\.0\.0/8' <<<"${local_rules}" && fail "a public or wide subnet is let through"
sed -i 's/^local=.*/local=no/' "${ROOT}/etc/amethystora/tunnel.conf"

# resolved's lookups only while the tunnel is down, and only when its cgroup is there to name
grep -q 'socket cgroupv2' <<<"$(rules)" && fail "a cgroup that is not there is named"
mkdir -p "${ROOT}/sys/fs/cgroup/system.slice/systemd-resolved.service"
grep -q 'socket cgroupv2 level 2 "system.slice/systemd-resolved.service" meta l4proto { tcp, udp } th dport { 53, 853 } accept' <<<"$(rules)" ||
    fail "resolved's lookups are blocked before the tunnel is up"
printf 'activated' >"${STATE}/nm/${WG}/GENERAL.STATE"
grep -q 'dport { 53, 853 }' <<<"$(rules)" && fail "resolved's lookups leave beside a tunnel that is up"
rm "${STATE}/nm/${WG}/GENERAL.STATE"

# The pause: the login page's cgroup and resolved, for what is left of ten minutes, and nothing else
portal='user.slice/user-1000.slice/user@1000.service/app.slice/dbus\x2d:1.2\x2dorg.gnome.Shell.PortalHelper@0.service'
mkdir -p "${ROOT}/sys/fs/cgroup/${portal}" "${ROOT}/run/amethystora/net-hold"
echo "$(($(date +%s) + 300))" >"${ROOT}/run/amethystora/net-hold/pause-until"
printf '%s %s\nuser.slice/evil" accept 7\n' "${portal}" "$(stat -c %i "${ROOT}/sys/fs/cgroup/${portal}")" >"${ROOT}/run/amethystora/net-hold/login-cgroups"
paused="$(rules)"
grep -qF 'socket cgroupv2 level 5 @login tcp dport { 80, 443 } accept' <<<"${paused}" || fail "no pause rule: ${paused}"
grep -qF '@login accept' <<<"${paused}" && fail "the pause opens every port: ${paused}"
grep -qF "\"${portal}\" timeout " <<<"${paused}" || fail "the login helper is not in the pause: ${paused}"
grep -q 'evil' <<<"${paused}" && fail "a made-up cgroup reached the rules"
grep -q 'elements = { 53 timeout [0-9]*s, 853 timeout [0-9]*s }' <<<"${paused}" || fail "the pause's lookups have no end"
# Another cgroup made later under that name is not the one that was looked at
echo "${portal} 1" >"${ROOT}/run/amethystora/net-hold/login-cgroups"
grep -q '@login' <<<"$(rules)" && fail "a cgroup is let out by its name alone"
echo "$(($(date +%s) + 100000))" >"${ROOT}/run/amethystora/net-hold/pause-until"
grep -q '@login' <<<"$(rules)" && fail "a pause longer than ten minutes was taken"
rm -rf "${ROOT}/run/amethystora/net-hold" "${ROOT}/sys/fs/cgroup/user.slice"

# The closed table reads nothing and lets nothing but address setup and the loopback out
closed="$(rules closed)"
grep -q 'policy drop' <<<"${closed}" && ! grep -q 'wg0\|eth0\|mark' <<<"${closed}" || fail "closed: ${closed}"

# --- The switches -------------------------------------------------------------------------------------------------

cat >"${T}/bin/nft" <<'EOF'
#!/usr/bin/bash
case "$1" in
    list)
        [[ "$2" != counter ]] || cat "${STATE}/nft-counter" 2>/dev/null
        [[ "$2" != table || ! -e "${STATE}/nft-lacks" ]]
        exit ;;
    reset) echo "nft $*" >>"${STATE}/calls"; exit 0 ;;
esac
[[ -e "${STATE}/nft-fails" && ! -e "${STATE}/nft-failed" ]] && { touch "${STATE}/nft-failed"; cat >/dev/null; exit 1; }
{ echo "nft $*"; cat; } >"${STATE}/nft-last"
mkdir -p "${STATE}/loads"
sed 1d "${STATE}/nft-last" >"${STATE}/loads/$(find "${STATE}/loads" -type f | wc -l)"
EOF
chmod +x "${T}/bin/nft"
rm "${ROOT}/etc/amethystora/tunnel.conf"
"${HOLD}" switch tunnel on "nm:${PLAIN}" no 2>/dev/null && fail "a wired connection became the tunnel"
"${HOLD}" switch tunnel on "nm:Work" perhaps 2>/dev/null && fail "tunnel took perhaps"
"${HOLD}" switch tunnel on 'tailscale:a b; rm' no 2>/dev/null && fail "tunnel took a shell command for an exit node"
: >"${STATE}/nm/${WG}/ipv4.dns"
"${HOLD}" switch tunnel on "nm:${WG}" no 2>/dev/null && fail "a tunnel with no name server"
printf '10.9.0.1' >"${STATE}/nm/${WG}/ipv4.dns"
[[ ! -e "${ROOT}/etc/amethystora/tunnel.conf" ]] || fail "a refused tunnel was written"
forget
"${HOLD}" switch tunnel on "nm:Work" no >/dev/null || fail "tunnel on"
grep -qx "tunnel=nm:${WG}" "${ROOT}/etc/amethystora/tunnel.conf" || fail "tunnel.conf: $(cat "${ROOT}/etc/amethystora/tunnel.conf")"
[[ "$(property "${WG}" wireguard.fwmark)" == 0xcaa1 ]] || fail "the tunnel's mark was not set"
grep -q '^systemctl enable amethystora-tunnel-early.service' <<<"$(calls)" || fail "the block is not loaded at start: $(calls)"
grep -q '^systemctl --no-block restart amethystora-net-hold.service' <<<"$(calls)" || fail "the holder is not started: $(calls)"
grep -q 'policy drop' "${STATE}/nft-last" || fail "tunnel on loaded no block"
"${HOLD}" in-use tunnel || fail "tunnel on is not in use"

# A rule set that will not load still closes
rm -f "${ROOT}/run/amethystora/net-hold/tunnel-loaded"
touch "${STATE}/nft-fails"
"${HOLD}" apply >/dev/null 2>&1
grep -q 'policy drop' "${STATE}/nft-last" && ! grep -q 'wg0' "${STATE}/nft-last" || fail "a failed load did not fall back to the closed table: $(cat "${STATE}/nft-last")"
rm -f "${STATE}/nft-fails" "${STATE}/nft-failed"

# Off needs nothing of the network: the settings, the table and the mark go
forget
"${HOLD}" switch tunnel off >/dev/null || fail "tunnel off"
[[ ! -e "${ROOT}/etc/amethystora/tunnel.conf" ]] || fail "tunnel off left its settings"
grep -q '^delete table inet amethystora-tunnel' "${STATE}/nft-last" && ! grep -q 'chain' "${STATE}/nft-last" || fail "tunnel off left the block"
[[ "$(property "${WG}" wireguard.fwmark)" == 0x0 ]] || fail "tunnel off left the mark"
# A mark of the person's own comes back as it was
printf 0x1234 >"${STATE}/nm/${WG}/wireguard.fwmark"
"${HOLD}" switch tunnel on "nm:Work" no >/dev/null || fail "tunnel on over a mark"
[[ "$(property "${WG}" wireguard.fwmark)" == 0xcaa1 ]] || fail "the tunnel's mark was not set over another"
"${HOLD}" switch tunnel off >/dev/null || fail "tunnel off over a mark"
[[ "$(property "${WG}" wireguard.fwmark)" == 0x1234 ]] || fail "the person's own mark came back as $(property "${WG}" wireguard.fwmark)"
forget
printf 0x0 >"${STATE}/nm/${WG}/wireguard.fwmark"
"${HOLD}" switch tunnel off >/dev/null || fail "tunnel off twice"
grep -q '^systemctl disable --now amethystora-net-hold.service' <<<"$(calls)" || fail "the holder stays on: $(calls)"
"${HOLD}" in-use tunnel && fail "tunnel off is in use"

# Off runs nothing
forget
"${HOLD}" apply
[[ -z "$(calls)" ]] || fail "off, apply did: $(calls)"

# An answer to a notice is one any program of the account can forge: turning the tunnel off asks for the password
printf 'tunnel=nm:%s\nlocal=no\n' "${WG}" >"${ROOT}/etc/amethystora/tunnel.conf"
: >"${STATE}/active"
forget
echo "$(id -un) tunnel-off" >"${STATE}/answer"
bash -c '
    set -- apply
    source <(sed -n "/^# --- Notices/,/^# --- The pinned router/p" "${AMETHYSTORA_NET_HOLD}")
    source "${AMETHYSTORA_NET_LIB}"
    NOTIFY="${AMETHYSTORA_NET_NOTIFY}" SELF=/usr/libexec/amethystora-net-hold
    N_() { printf "%s" "$1"; }
    mkdir -p "${NET_RUN}"; offer_tunnel; wait'
grep -q ' -- /usr/bin/pkexec /usr/libexec/amethystora-net-hold off$' <<<"$(calls)" || fail "turning off from a notice did not ask for a password: $(calls)"
[[ -e "${ROOT}/etc/amethystora/tunnel.conf" ]] || fail "a notice's answer turned the tunnel off by itself"

# "Leave this network" goes through the network guard's one helper, for each uplink that is not home
forget
echo "$(id -un) leave" >"${STATE}/answer"
printf '#!/usr/bin/bash\necho "apply $*" >>"${STATE}/calls"\n' >"${T}/bin/apply"
chmod +x "${T}/bin/apply"
AMETHYSTORA_NET_APPLY="${T}/bin/apply" bash -c '
    set -- apply
    source <(sed -n "/^# --- Notices/,/^# --- The pinned router/p" "${AMETHYSTORA_NET_HOLD}")
    source "${AMETHYSTORA_NET_LIB}"
    NOTIFY="${AMETHYSTORA_NET_NOTIFY}" SELF=/usr/libexec/amethystora-net-hold APPLY="${AMETHYSTORA_NET_APPLY}"
    N_() { printf "%s" "$1"; }
    mkdir -p "${NET_RUN}"; offer_tunnel; wait'
grep -q '^apply disconnect ' <<<"$(calls)" || fail "leaving from a notice did not go through the guard's helper: $(calls)"

# --- What the reviews found: each of these fails without its fix -----------------------------------------------------

export AMETHYSTORA_NET_WAIT=0
RUN="${ROOT}/run/amethystora/net-hold"
NG="${ROOT}/var/lib/amethystora/net-guard"
TCONF="${ROOT}/etc/amethystora/tunnel.conf"
WG2=44444444-4444-4444-4444-444444444444
connection "${WG2}" "Other" wireguard connection.interface-name=wg1 ipv4.dns=10.8.0.1
# How much the other end has sent: more each time it is asked, when it answers
cat >"${T}/bin/wg" <<'EOF'
#!/usr/bin/bash
echo "wg $*" >>"${STATE}/calls"
[[ "$*" != "show wg0 listen-port" ]] || echo 40404
[[ "${3:-}" == transfer ]] || exit 0
n="$(cat "${STATE}/wg-rx" 2>/dev/null || echo 1000)"
[[ ! -e "${STATE}/wg-answers" ]] || echo $((n + 100)) >"${STATE}/wg-rx"
printf 'peer\t%s\t5\n' "${n}"
EOF
printf '#!/usr/bin/bash\n[[ "$*" != "-nu 1000" ]] || { echo tester; exit 0; }\nexec /usr/bin/id "$@"\n' >"${T}/bin/id"
chmod +x "${T}/bin/wg" "${T}/bin/id"

said() { grep -qF -- "$1" <<<"$(calls)"; }
await() { local i; for ((i = 0; i < 100; i++)); do said "$1" && return 0; sleep 0.1; done; return 1; }
# A machine just started, as far as /run goes
fresh() {
    sleep 0.3
    rm -rf "${RUN}" "${STATE}/loads" "${STATE}/nft-failed" "${STATE}/nft-fails" "${STATE}/answer" "${STATE}/reads" "${STATE}/wg-answers"
    forget
}
downs_and_ups() { calls | grep -E '^(down|up) ' | tr '\n' ' '; }
# No load that only takes the tunnel's table away
never_lifted() {
    local load
    for load in "${STATE}"/loads/*; do
        [[ -f "${load}" ]] || continue
        ! grep -q '^delete table inet amethystora-tunnel' "${load}" || grep -q 'chain output' "${load}" || fail "$1: the block was lifted"
    done
}

# One check at each new network, whoever brought the profile up: here it was up before the network was looked at
fresh
printf 'tunnel=nm:%s\nlocal=no\n' "${WG}" >"${TCONF}"
printf 'activated' >"${STATE}/nm/${WG}/GENERAL.STATE"
printf '%s\n' "${PLAIN}:eth0" "${WG}:wg0" >"${STATE}/active"
"${HOLD}" apply
await 'Your tunnel is not connected' || fail "a tunnel that was up already, whose other end says nothing, is not checked: $(calls)"
said "up ${WG}" && fail "a tunnel that is up was brought up again"
forget
"${HOLD}" apply
sleep 0.5
said 'wg show wg0 transfer' && fail "checked twice on one network: $(calls)"
fresh
touch "${STATE}/wg-answers"
"${HOLD}" apply
await 'wg show wg0 transfer' || fail "an answering tunnel is not checked"
sleep 0.5
said 'not connected' && fail "an answering tunnel is said to be down: $(calls)"

# A "Reconnect" from before the tunnel was turned off changes nothing
fresh
rm "${TCONF}"
"${HOLD}" reconnect || fail "reconnect with the tunnel off"
[[ ! -e "${STATE}/loads" && -z "$(downs_and_ups)" ]] || fail "reconnect with the tunnel off loaded a block: $(calls)"
printf 'tunnel=nm:%s\nlocal=no\n' "${WG}" >"${TCONF}"

# Reconnect takes a profile that is up down and up again
fresh
"${HOLD}" reconnect || fail "reconnect"
[[ "$(downs_and_ups)" == "down ${WG} up ${WG} " ]] || fail "reconnect did: $(downs_and_ups)"

# The login page's pause takes it down whoever brought it up
fresh
slice="${ROOT}/sys/fs/cgroup/user.slice/user-1000.slice/user@1000.service/app.slice"
portal="${slice}/app-org.gnome.Shell.PortalHelper@0.service"
other="${slice}/evil-org.gnome.Shell.PortalHelper.service"
mkdir -p "${portal}" "${other}" "${ROOT}/usr/libexec" "${ROOT}/proc/100" "${ROOT}/proc/200"
: >"${ROOT}/usr/libexec/gnome-shell-portal-helper"
ln -s "${ROOT}/usr/libexec/gnome-shell-portal-helper" "${ROOT}/proc/100/exe"
ln -s /usr/bin/bash "${ROOT}/proc/200/exe"
echo 200 >"${portal}/cgroup.procs"
echo 200 >"${other}/cgroup.procs"
pause() { env -u PKEXEC_UID -u SUDO_UID "${HOLD}" "${1:-pause}" 1000 2>&1; }
# Units the account named after the window, without its program in them
out="$(pause)" && fail "a pause for a unit that only has the window's name"
[[ ! -e "${RUN}/pause-until" && ! -e "${RUN}/pauses" ]] || fail "a refused pause began"
echo 100 >"${portal}/cgroup.procs"
forget
out="$(pause)" || fail "pause: ${out}"
said "down ${WG}" || fail "the pause left a tunnel up that the person brought up: $(calls)"
grep -q 'nothing else gets out\.$' <<<"${out}" && fail "the pause says nothing else gets out, though name lookups do"
[[ "$(cat "${RUN}/login-cgroups")" == "${portal#"${ROOT}/sys/fs/cgroup/"} $(stat -c %i "${portal}")" ]] ||
    fail "let out: $(cat "${RUN}/login-cgroups")"
# Once for each time a network is joined, and three times in six hours; past that, an administrator's password
pause >/dev/null
[[ $? -eq 75 ]] || fail "a second pause on one join asks for no password"
pause pause-again >/dev/null || fail "an administrator cannot open it again"
for n in 2 3; do
    echo "${PLAIN}:eth0:/org/freedesktop/NetworkManager/ActiveConnection/${n}" >"${STATE}/active"
    pause >/dev/null || fail "no pause on another join (${n})"
done
echo "${PLAIN}:eth0:/org/freedesktop/NetworkManager/ActiveConnection/4" >"${STATE}/active"
pause >/dev/null
[[ $? -eq 75 ]] || fail "a fourth pause in six hours asks for no password"
sed -i 's/^[0-9]* /1 /' "${RUN}/pauses"
pause >/dev/null || fail "pauses of long ago still count"
grep -A9 'nethold.pause-again"' "${SRC}/usr/share/polkit-1/actions/org.amethystora.nethold.policy" | grep -q '<allow_active>auth_admin<' ||
    fail "pause-again asks for no password"
# The command asks for it where the first is refused, by the full path
grep -c '/usr/bin/pkexec "${SELF}" pause' "${HOLD}" | grep -qx 2 || fail "the command does not go on to pause-again"
grep -nE '(^|[^/])\bpkexec "' "${HOLD}" | grep -v '/usr/bin/pkexec' && fail "pkexec by its bare name"

# A program of the account that never ends holds nobody up: it has no lock, and is waited for so long at most
fresh
echo "${PLAIN}:eth0" >"${STATE}/active"
cp "${T}/bin/runuser" "${T}/runuser-kept"
cat >"${T}/bin/runuser" <<'STUB'
#!/usr/bin/bash
for fd in /proc/$$/fd/*; do [[ "$(readlink "${fd}")" != */net-hold/lock ]] || echo "runuser has the lock" >>"${STATE}/calls"; done
echo "runuser waits" >>"${STATE}/calls"
trap '' TERM
for ((i = 0; i < 200; i++)); do sleep 0.1; done
STUB
AMETHYSTORA_NET_SESSION_WAIT=2 pause >/dev/null &
stuck=$!
await 'runuser waits' || fail "the pause asked nothing of the session"
timeout 2 "${HOLD}" apply || fail "a program of the account keeps the lock"
begin="${EPOCHSECONDS}"
wait "${stuck}" && fail "a window that never came is a pause"
((EPOCHSECONDS - begin < 8)) || fail "the account's program was waited for without end"
said 'runuser has the lock' && fail "the account's program was handed the lock"
mv "${T}/runuser-kept" "${T}/bin/runuser"

# Nor can the caller's terminal stop it while it has the lock: Ctrl+Z comes as the tunnel is taken down
fresh
rm -f "${RUN}/pauses" "${RUN}/pause-until"
echo "${PLAIN}:eth0:/org/freedesktop/NetworkManager/ActiveConnection/9" >"${STATE}/active"
cp "${T}/bin/nmcli" "${T}/nmcli-kept"
sed -i '2i [[ "$*" != *"connection down"* ]] || { echo "going down" >>"${STATE}/calls"; sleep 2; }' "${T}/bin/nmcli"
# As a job of a shell's, as in a terminal: the leader of a session of its own is never stopped so
python3 -I - "${HOLD}" "${STATE}/calls" <<'PY' || fail "a terminal's Ctrl+Z keeps the lock from everybody"
import os, pty, signal, subprocess, sys, time
for name in ("PKEXEC_UID", "SUDO_UID"):
    os.environ.pop(name, None)
pid, tty = pty.fork()
if pid == 0:
    os.execvp("bash", ["bash", "--norc", "-c", 'set -m; "$0" pause 1000 & fg; sleep 30', sys.argv[1]])
end = time.monotonic() + 15
while "going down" not in open(sys.argv[2]).read():
    if time.monotonic() > end:
        sys.exit("the pause did not begin")
    time.sleep(0.05)
os.write(tty, b"\x1a")
try:
    done = subprocess.run([sys.argv[1], "apply"], timeout=20, stdout=subprocess.DEVNULL).returncode
except subprocess.TimeoutExpired:
    done = 1
os.killpg(pid, signal.SIGKILL)
sys.exit(done)
PY
mv "${T}/nmcli-kept" "${T}/bin/nmcli"
said "systemd-run --quiet --wait --collect --unit=amethystora-net-pause -- ${HOLD} pause-begin 1000 once" ||
    fail "the pause takes the lock itself, or more than one can wait for it: $(calls)"

# A pause whose window never came asks the system for nothing: no number of them keeps the lock from anybody
fresh
rm -f "${RUN}/pauses" "${RUN}/pause-until"
echo "${PLAIN}:eth0" >"${STATE}/active"
mv "${ROOT}/usr/libexec/gnome-shell-portal-helper" "${T}/helper-kept"
pause >/dev/null 2>&1 && fail "a pause without its window"
said systemd-run && fail "a pause without its window waits for the lock: $(calls)"
mv "${T}/helper-kept" "${ROOT}/usr/libexec/gnome-shell-portal-helper"

# What an administrator changes from their account runs outside it too, and what it says still comes back
for asked in "switch tunnel off" reconnect pin-again; do
    fresh
    # shellcheck disable=SC2086 # the words of a command
    PKEXEC_UID=1000 "${HOLD}" ${asked} >/dev/null 2>&1
    said "systemd-run --quiet --wait --pipe --collect -- ${HOLD} ${asked}" || fail "${asked} takes the lock in the account's cgroup: $(calls)"
done
fresh
out="$(SUDO_UID=1000 "${HOLD}" switch tunnel on nm:nothing-of-that-name 2>&1)" && fail "a tunnel of no connection is on"
[[ -n "${out}" ]] || fail "why it was refused is not said"
printf 'tunnel=nm:%s\nlocal=no\n' "${WG}" >"${TCONF}"

# The port the tunnel sends from is in its rule, so the watcher's look depends on it
seen_with() { # PORT
    cp "${T}/bin/wg" "${T}/wg-kept"
    printf '#!/usr/bin/bash\necho "wg0 %s"\n' "$1" >"${T}/bin/wg"
    bash -c 'source "${AMETHYSTORA_NET_LIB}"; eval "$(sed -n "/^fingerprint() {/,/^}/p" "$1")"; fingerprint' _ "${HOLD}" 2>/dev/null
    mv "${T}/wg-kept" "${T}/bin/wg"
}
[[ -n "$(seen_with 1)" && "$(seen_with 1)" == "$(seen_with 1)" && "$(seen_with 1)" != "$(seen_with 2)" ]] || fail "another port of the tunnel's is no change"

# A service started again has another cgroup under the same path, which the rules must be loaded anew for
fresh
"${HOLD}" apply
resolved="${ROOT}/sys/fs/cgroup/system.slice/systemd-resolved.service"
mkdir -p "${resolved}"
"${HOLD}" apply
rm -rf "${STATE}/loads"
mv "${resolved}" "${resolved}.old" && mkdir "${resolved}"
"${HOLD}" apply
grep -q 'chain output' "${STATE}"/loads/* || fail "the rules still name the cgroup of the service that ended"
rmdir "${resolved}.old"
rm -r "${ROOT:?}/proc" "${ROOT:?}/usr"
rm -rf "${ROOT}/sys/fs/cgroup/user.slice"

# `tunnel on` takes a profile that is up down and up behind the block, so that it has the mark
fresh
rm -f "${TCONF}"
"${HOLD}" switch tunnel on "nm:Work" no >/dev/null || fail "tunnel on with the profile up"
[[ "$(downs_and_ups)" == "down ${WG} up ${WG} " ]] || fail "tunnel on with the profile up did: $(downs_and_ups)"
rm "${STATE}/nm/${WG}/GENERAL.STATE"

# `tunnel on` while it is on: the closed table first, and nothing is lifted in between
fresh
"${HOLD}" switch tunnel on "nm:Work" yes >/dev/null || fail "tunnel on again"
never_lifted "tunnel on while on"
grep -q 'policy drop' "${STATE}/loads/0" && ! grep -q 'wg0\|mark' "${STATE}/loads/0" || fail "the first load is not the closed table: $(cat "${STATE}/loads/0")"
# ...and a change that fails leaves the tunnel that was on
fresh
touch "${STATE}/modify-fails"
"${HOLD}" switch tunnel on "nm:Other" no >/dev/null 2>&1 && fail "a tunnel whose mark cannot be set"
rm "${STATE}/modify-fails"
grep -qx "tunnel=nm:${WG}" "${TCONF}" || fail "a failed change turned the tunnel off: $(cat "${TCONF}" 2>&1)"
never_lifted "a failed change"

# Rules that do not load are said
fresh
touch "${STATE}/nft-fails"
"${HOLD}" apply >/dev/null 2>&1
await 'The tunnel could not be set up' || fail "rules that did not load were not said: $(calls)"
said 'tunnel-off=' || fail "no way back beside it: $(calls)"

# Lookups leave only when the tunnel needs a name to come up
mkdir -p "${ROOT}/etc/NetworkManager/system-connections"
keyfile() {
    printf '[connection]\nid=Work\nuuid=%s\ntype=wireguard\n\n[wireguard]\nfwmark=51873\n\n[wireguard-peer.abc=]\nendpoint=%s\nallowed-ips=0.0.0.0/0;\n' \
        "${WG}" "$1" >"${ROOT}/etc/NetworkManager/system-connections/work.nmconnection"
}
for address in 192.0.2.7:51820 '[2001:db8::7]:51820'; do
    keyfile "${address}"
    grep -q 'dport { 53, 853 }' <<<"$(rules)" && fail "lookups leave though the server is written as an address: ${address}"
done
keyfile vpn.example.net:51820
grep -q 'dport { 53, 853 }' <<<"$(rules)" || fail "a server written as a name cannot be looked up"

# Virtual devices are one set, a cable that is part of a bridge is not in it, and a change of the set alone leaves the
# table in place
cable() { # NAME INDEX [master]
    net_device "$1" virtual "$2"
    echo 2 >"${ROOT}/sys/class/net/$1/iflink"
    [[ -z "${3:-}" ]] || : >"${ROOT}/sys/class/net/$1/master"
}
cable veth7 30 master
cable veth8 32
set_rules="$(rules)"
grep -q 'oifname @virtual accept' <<<"${set_rules}" && grep -q 'elements = { .*"veth8".*"virbr0"' <<<"${set_rules}" ||
    fail "no set of virtual devices: ${set_rules}"
grep -q veth7 <<<"${set_rules}" && fail "a cable in a bridge is in the rules"
fresh
bash -c 'source "${AMETHYSTORA_NET_LIB}"; tunnel_load' || fail "load"
cable veth9 34
bash -c 'source "${AMETHYSTORA_NET_LIB}"; tunnel_load' || fail "load again"
grep -q '^flush set inet amethystora-tunnel virtual' "${STATE}/loads/1" && grep -q '"veth9"' "${STATE}/loads/1" &&
    ! grep -q 'chain\|delete' "${STATE}/loads/1" || fail "a new virtual device reloaded the table: $(cat "${STATE}/loads/1")"

# What the watcher compares before it looks again: a container's cable changes nothing, another device does
print() { bash -c 'source "${AMETHYSTORA_NET_LIB}"; source <(sed -n "/^fingerprint()/,/^}/p" "${AMETHYSTORA_NET_HOLD}"); fingerprint'; }
first="$(print)"
cable veth10 36 master
[[ -n "${first}" && "$(print)" == "${first}" ]] || fail "a container's cable makes the watcher look again"
cable veth11 38
[[ "$(print)" != "${first}" ]] || fail "a new device does not make the watcher look again"

# One read of the active connections a look, however many devices there are
fresh
rm -f "${TCONF}"
mkdir -p "${NG}/pins"
printf 'v4 192.168.1.1 02:00:00:00:00:01\ndhcp 02:00:00:00:00:01\n' >"${NG}/pins/${HOMEWIFI}"
echo "${HOMEWIFI}:eth0" >"${STATE}/active"
for ((i = 0; i < 40; i++)); do cable "veth1${i}0" $((200 + i)) master; done
"${HOLD}" apply
(($(wc -l <"${STATE}/reads") <= 4)) || fail "apply read the active connections $(wc -l <"${STATE}/reads") times beside 40 cables"
rm -rf "${ROOT}"/sys/class/net/veth*

# The router's filters stay while the connection is down, and go only for another connection
[[ -f "${RUN}/pinned/eth0" && -f "${NG}/pinned-on/eth0" ]] || fail "not pinned: $(calls)"
: >"${STATE}/active"
forget
"${HOLD}" apply
[[ -f "${RUN}/pinned/eth0" ]] || fail "the filters went with the connection, before the next is known"
said 'nft reset counter netdev amethystora-guard dhcp_dropped' || fail "the count of dropped offers was not started again: $(calls)"
# ...and loading the same filters again leaves them, and their count, alone
rm -rf "${STATE}/loads"
echo "${HOMEWIFI}:eth0" >"${STATE}/active"
"${HOLD}" apply
grep -qs 'amethystora-guard' "${STATE}"/loads/* && fail "the same filters were loaded again"
touch "${STATE}/nft-lacks"
"${HOLD}" apply
grep -qs 'amethystora-guard' "${STATE}"/loads/* || fail "filters that are gone were not put back"
rm "${STATE}/nft-lacks"
echo "${PLAIN}:eth0" >"${STATE}/active"
"${HOLD}" apply
[[ ! -e "${RUN}/pinned/eth0" && ! -e "${NG}/pinned-on/eth0" ]] || fail "another connection kept the pin"

# A replaced router's offers are dropped and no address comes: said
echo "${HOMEWIFI}:eth0" >"${STATE}/active"
echo 'counter dhcp_dropped { packets 3 bytes 900 }' >"${STATE}/nft-counter"
fresh
"${HOLD}" apply
sleep 0.5
said 'hardware address changed' && fail "said with an address there: $(calls)"
mv "${STATE}/addr-eth0" "${STATE}/address-kept"
fresh
"${HOLD}" apply
await 'hardware address changed' || fail "a replaced router leaves no address and no word: $(calls)"
said 'pin-again=' || fail "no way to accept the new router"
fresh
echo 'counter dhcp_dropped { packets 0 bytes 0 }' >"${STATE}/nft-counter"
"${HOLD}" apply
sleep 0.5
said 'hardware address changed' && fail "said with nothing dropped: $(calls)"
# Gone and back between two looks, as after a forged disconnection: another join, and its replaced router is said again
echo "${HOMEWIFI}:eth0:/org/freedesktop/NetworkManager/ActiveConnection/7" >"${STATE}/active"
echo 'counter dhcp_dropped { packets 3 bytes 900 }' >"${STATE}/nft-counter"
fresh
"${HOLD}" apply
await 'hardware address changed' || fail "no word on a first numbered join: $(calls)"
forget
"${HOLD}" apply
sleep 0.5
said 'hardware address changed' && fail "said twice for one join: $(calls)"
echo "${HOMEWIFI}:eth0:/org/freedesktop/NetworkManager/ActiveConnection/8" >"${STATE}/active"
"${HOLD}" apply
await 'hardware address changed' || fail "a join between two looks leaves a replaced router unsaid: $(calls)"
echo "${HOMEWIFI}:eth0" >"${STATE}/active"

# Pinning again works with no address: the connection is joined again, and the new router learned
echo 'default via 192.168.1.1 dev eth0' >"${STATE}/route-default-eth0"
echo 'Unicast reply from 192.168.1.1 [02:00:00:00:00:09]  1.0ms' >"${STATE}/arping-says"
forget
"${HOLD}" pin-again >/dev/null || fail "pin again with no address: $(calls)"
said "up ${HOMEWIFI}" || fail "pin again did not join again: $(calls)"
grep -qx 'v4 192.168.1.1 02:00:00:00:00:09' "${NG}/pins/${HOMEWIFI}" || fail "the new router was not pinned: $(cat "${NG}/pins/${HOMEWIFI}")"
rm "${STATE}/arping-says" "${STATE}/route-default-eth0"
mv "${STATE}/address-kept" "${STATE}/addr-eth0"

# The filters are in place before the network comes up at the next start
fresh
"${HOLD}" early || fail "early"
[[ -f "${RUN}/pinned/eth0" ]] && grep -qs 'table netdev amethystora-guard {' "${STATE}"/loads/* || fail "no filter before the network comes up"
rm -rf "${NG}" "${RUN}"

# A notice nobody was logged in to see is given at the next login
fresh
printf 'tunnel=nm:%s\nlocal=no\n' "${WG}" >"${TCONF}"
printf 'activated' >"${STATE}/nm/${WG}/GENERAL.STATE"
echo "${PLAIN}:eth0" >"${STATE}/active"
mkfifo "${STATE}/login"
echo 1 >"${STATE}/notify-rc"
setsid "${HOLD}" watch >/dev/null 2>&1 &
watcher=$!
trap 'kill -- "-${watcher}" 2>/dev/null; rm -rf "${T}"' EXIT
await 'Your tunnel is not connected' || fail "the watcher checked nothing: $(calls)"
sleep 0.5
echo 0 >"${STATE}/notify-rc"
forget
timeout 5 bash -c 'echo "/org/freedesktop/login1: org.freedesktop.login1.Manager.SessionNew (xyz)" >"$1"' _ "${STATE}/login" ||
    fail "the watcher does not wait for a login"
await 'Your tunnel is not connected' || fail "a notice nobody saw was not given at the login: $(calls)"
kill -- "-${watcher}" 2>/dev/null
wait "${watcher}" 2>/dev/null
trap 'rm -rf "${T}"' EXIT
rm "${STATE}/nm/${WG}/GENERAL.STATE" "${STATE}/notify-rc" "${STATE}/login"
unset AMETHYSTORA_NET_WAIT

# The units: a start that hangs does not hold the network back, the holder and the hold are always started again, the
# router's filters come back at boot, and a hold that hangs is ended
units="${SRC}/usr/lib/systemd/system"
grep -qx 'TimeoutStartSec=15' "${units}/amethystora-tunnel-early.service" || fail "the early unit may hold NetworkManager back"
for unit in amethystora-tunnel-early amethystora-net-hold; do
    [[ "$(grep '^Condition' "${units}/${unit}.service" | sort)" == $'ConditionDirectoryNotEmpty=|/var/lib/amethystora/net-guard/pinned-on\nConditionPathExists=|/etc/amethystora/tunnel.conf' ]] ||
        fail "${unit} runs with nothing to hold, or not with a pin or the tunnel"
done
for unit in net-hold lookalike-hold; do
    grep -qx 'StartLimitIntervalSec=0' "${units}/amethystora-${unit}.service" || fail "${unit} can be given up on"
done
for line in Type=notify WatchdogSec=30 WatchdogSignal=SIGKILL LimitCORE=0; do
    grep -qx "${line}" "${units}/amethystora-lookalike-hold.service" || fail "the hold's unit lacks ${line}"
done

printf 'tunnel=nm:%s\nlocal=no\n' "${WG}" >"${TCONF}"
: >"${STATE}/active"

"${HOLD}" switch pin-router sideways 2>/dev/null && fail "switch took sideways"
# Holding turns the guard's detector on, which says what is not held; a person's own `record` is left alone
echo off >"${STATE}/net-lookalike"
: >"${STATE}/notes"
"${HOLD}" switch lookalike on && [[ -f "${ROOT}/etc/amethystora/lookalike-hold" ]] || fail "lookalike hold on"
grep -q '^note set NET_LOOKALIKE on$' "${STATE}/notes" || fail "holding did not turn the detector on: $(cat "${STATE}/notes")"
echo record >"${STATE}/net-lookalike"
: >"${STATE}/notes"
"${HOLD}" switch lookalike on || fail "lookalike hold on again"
grep -q 'set NET_LOOKALIKE' "${STATE}/notes" && fail "holding replaced the person's own setting of the detector"
# ...and off forgets every name allowed past it, with what a notice still waited for
mkdir -p "${ROOT}/var/lib/amethystora/net-guard" "${ROOT}/run/amethystora/lookalike"
: >"${ROOT}/var/lib/amethystora/net-guard/lookalike-allowed"
: >"${ROOT}/run/amethystora/lookalike/0123456789abcdef"
"${HOLD}" switch lookalike off && [[ ! -e "${ROOT}/etc/amethystora/lookalike-hold" ]] || fail "lookalike hold off"
[[ ! -e "${ROOT}/var/lib/amethystora/net-guard/lookalike-allowed" && ! -e "${ROOT}/run/amethystora/lookalike" ]] ||
    fail "lookalike off kept the allowed names"

# A name to allow or to forget goes to root on standard input: sudo writes its command line to the journal
printf '#!/usr/bin/bash\necho "sudo $*" >>"${STATE}/calls"\ncat >"${STATE}/sudo-input"\n' >"${T}/bin/sudo"
chmod +x "${T}/bin/sudo"
for action in allow forget; do
    forget
    "${HOLD}" ask lookalike "${action}" canary-name.example >/dev/null || fail "lookalike ${action}"
    grep -q "^sudo .*amethystora-net-hold lookalike-${action}-name$" <<<"$(calls)" || fail "lookalike ${action} asked: $(calls)"
    grep -q canary <<<"$(calls)" && fail "lookalike ${action} put the name on sudo's command line: $(calls)"
    [[ "$(cat "${STATE}/sudo-input")" == canary-name.example ]] || fail "lookalike ${action} did not pass the name"
done
forget
"${HOLD}" ask lookalike forget all </dev/null >/dev/null || fail "lookalike forget all"
grep -q '^sudo .*amethystora-net-hold lookalike-forget-all$' <<<"$(calls)" || fail "lookalike forget all asked: $(calls)"
rm "${T}/bin/sudo"
"${HOLD}" lookalike-allow-name canary-name.example 2>/dev/null </dev/null && fail "a name was taken from the command line"

# The manual says what the notice does, and how a name is allowed and taken back
manual="${SRC}/usr/share/amethystora/manual/network-security.md"
grep -q 'which site it resembles' "${manual}" && fail "the manual says the notice names the site"
for said in 'ame security lookalike allow NAME' 'ame security lookalike forget NAME' 'What holding still tells others'; do
    grep -qF "${said}" "${manual}" || fail "the manual does not say: ${said}"
done

# `ame security wifi protect` goes through the guard's one helper, and takes "off" or nothing
printf '#!/usr/bin/bash\necho "sudo $*" >>"${STATE}/calls"\n' >"${T}/bin/sudo"
chmod +x "${T}/bin/sudo"
forget
"${HOLD}" ask wifi-protect Home off || fail "wifi protect off"
grep -q "^sudo .*net-guard-apply protect ${HOMEWIFI} off$" <<<"$(calls)" || fail "wifi protect off asked: $(calls)"
forget
"${HOLD}" ask wifi-protect Home sideways 2>/dev/null && fail "wifi protect took sideways"
[[ -z "$(calls)" ]] || fail "a refused wifi protect did: $(calls)"
rm "${T}/bin/sudo"

# --- Lookalike names, held ------------------------------------------------------------------------------------------

# A stand-in Vault and a stand-in resolved: what is held, what passes, and how long it takes
cat >"${T}/hold.py" <<'EOF'
import atexit, json, os, socket, subprocess, sys, threading, time

root, helper, state = sys.argv[1], sys.argv[2], sys.argv[3]
os.makedirs(root + "/run/amethystora", exist_ok=True)
os.makedirs(root + "/run/amethystora-vault", exist_ok=True)
asked, stuck = [], threading.Event()
vault = socket.socket(socket.AF_UNIX)
vault.bind(root + "/run/amethystora/vault.sock")
vault.listen(8)

def vault_serve():
    while True:
        client, _ = vault.accept()
        name = json.loads(client.makefile().readline())["name"]
        asked.append(name)
        if name.startswith("slow"):
            stuck.wait(2)
        kind = {"paypa1.com": "strong", "paypall.com": "medium", "paypal.com.evil.example": "front",
                "arnazon.com": "strong"}.get(name)
        try:
            client.sendall(json.dumps({"ok": True, "matches": [{"uid": 1000, "kind": kind}] if kind else []}).encode() + b"\n")
        except OSError:
            pass
        client.close()

threading.Thread(target=vault_serve, daemon=True).start()
# A stand-in for systemd's notification socket
told = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
told.bind(root + "/notify.sock")
told.settimeout(3)
env = dict(os.environ, AMETHYSTORA_NET_ROOT=root, AMETHYSTORA_NET_SYSTEMCTL=os.path.join(os.path.dirname(state), "bin", "systemctl"),
           NOTIFY_SOCKET=root + "/notify.sock", AMETHYSTORA_NET_IDLE="0.5")
hook = root + "/run/systemd/resolve.hook/io.amethystora.Lookalike"
server = subprocess.Popen([sys.executable, "-I", helper, "serve"], env=env)
# Whatever goes wrong here, nothing is left running
atexit.register(server.kill)

def fail(text):
    server.kill()
    sys.exit("test-net-tunnel: the hold: " + text)

for _ in range(200):
    if os.path.exists(hook):
        break
    time.sleep(0.02)
else:
    fail("no socket")

def watchdog(wanted):
    try:
        got = told.recv(256).decode()
        while got == "WATCHDOG=1":
            got = told.recv(256).decode()
    except (socket.timeout, BlockingIOError):
        got = "nothing"
    if got != wanted:
        fail("told systemd %r, not %r" % (got, wanted))

watchdog("READY=1\nWATCHDOG_USEC=0")
client = socket.socket(socket.AF_UNIX)
client.connect(hook)
client.settimeout(5)

def call(method, parameters=None, more=False):
    client.sendall(json.dumps({"method": method, "parameters": parameters or {}, **({"more": True} if more else {})}).encode() + b"\0")
    data = b""
    while not data.endswith(b"\0"):
        data += client.recv(4096)
    return json.loads(data[:-1])

def rcode(name):
    question = [{"key": {"class": 1, "type": 1, "name": name}}]
    return call("io.systemd.Resolve.Hook.ResolveRecord", {"question": question})["parameters"].get("rcode")

subscribed = call("io.systemd.Resolve.Hook.QueryFilter", more=True)
if not subscribed.get("continues"):
    fail("the filter is not kept: %r" % subscribed)
# The watchdog is on while lookups come, and off after a while without one: an idle hold wakes for nothing
watchdog("WATCHDOG=1\nWATCHDOG_USEC=1000000")
watchdog("WATCHDOG_USEC=0")
told.settimeout(1)
watchdog("nothing")
told.setblocking(False)
if rcode("paypa1.com") is not None or asked:
    fail("asked with no vault open")
open(root + "/run/amethystora-vault/open", "w").close()
if rcode("PayPa1.com.") != 3:
    fail("a strong lookalike passed")
if rcode("paypall.com") is not None or rcode("example.org") is not None:
    fail("what is not strong was held")
before = len(asked)
rcode("paypa1.com")
if len(asked) != before:
    fail("the same name asked twice at once")
times = []
for n in range(200):
    start = time.monotonic()
    rcode("name%d.example" % n)
    times.append(time.monotonic() - start)
times.sort()
print("test-net-tunnel: the hold answers in %.2f ms (median), %.2f ms (99th) with a stand-in Vault" % (times[100] * 1000, times[198] * 1000))
start = time.monotonic()
if rcode("slow.example") is not None:
    fail("a Vault that hangs did not let the lookup pass")
waited = time.monotonic() - start
stuck.set()
if waited > 0.25:
    fail("it waited %.0f ms for the Vault" % (waited * 1000))
# After a Vault that did not answer, it is left alone for two seconds and everything passes
before = len(asked)
start = time.monotonic()
if rcode("fresh.example") is not None or len(asked) != before or time.monotonic() - start > 0.04:
    fail("a Vault that just timed out was asked again")
time.sleep(2.1)
rcode("later.example")
if len(asked) != before + 1:
    fail("the Vault is never asked again after a timeout")
# A site's name in front of another domain passes, whatever else: a refusal would tell its owner of the login
if rcode("paypal.com.evil.example") is not None:
    fail("a site's name in front of another domain was held")

# Nothing is held while more than one person has a session; a greeter is nobody, and one account's manager is the same one
sessions = root + "/run/systemd/sessions"
os.makedirs(sessions)

def logged_in(*listed):
    for one in os.listdir(sessions):
        os.unlink(os.path.join(sessions, one))
    for number, session in enumerate(listed):
        with open(os.path.join(sessions, str(number)), "w") as file:
            file.write(session)

logged_in("1000 user", "1000 manager", "42 greeter", "0 user", "61000 greeter")
if rcode("paypa1.com") != 3:
    fail("one person, a greeter and root were taken for two people")
for second in ("1001 user", "1001 manager", "60123 user"):
    logged_in("1000 user", second)
    if rcode("paypa1.com") is not None:
        fail("held with another person's session: " + second)
logged_in("not a session")
if rcode("paypa1.com") is not None:
    fail("held though who is logged in cannot be told")
logged_in("1000 user")
if rcode("paypa1.com") != 3:
    fail("not held again")

def names(verb, name=None, *more):
    return subprocess.run([sys.executable, "-I", helper, verb, *more], env=env, input=(name or "") + "\n", text=True,
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode

if names("allow-name", "PayPa1.com"):
    fail("allow-name")
if names("allow-name", None, "arnazon.com") != 64:
    fail("a name was taken from the command line")
if rcode("paypa1.com") is not None:
    fail("an allowed name is still held")
kept = open(root + "/var/lib/amethystora/net-guard/lookalike-allowed").read()
if "paypa" in kept or len(kept.split()) != 2:
    fail("what is allowed is kept as a name: %r" % kept)
# An allowed name passes after the same work as any other: the Vault is asked about it too
if names("allow-name", "arnazon.com"):
    fail("allow-name, a second")
before = len(asked)
if rcode("arnazon.com") is not None or len(asked) != before + 1:
    fail("an allowed name was passed without the Vault being asked, which its timing would tell")
# Taken back
if names("forget-name", "paypa1.com"):
    fail("forget-name")
if names("forget-name", "never-allowed.example") != 1:
    fail("forgetting a name that was not allowed said it did")
if rcode("paypa1.com") != 3 or rcode("arnazon.com") is not None:
    fail("forget-name did not take back that name alone")
if names("forget-all") or os.path.exists(root + "/var/lib/amethystora/net-guard/lookalike-allowed"):
    fail("forget-all")
if rcode("arnazon.com") != 3:
    fail("still allowed after forget-all")
pending = root + "/run/amethystora/lookalike"
if not os.listdir(pending) or any("paypa" in open(os.path.join(pending, f)).read() for f in os.listdir(pending)):
    fail("the notice's file")
client.sendall(b"not json\0")
if client.recv(10) != b"":
    fail("garbage was answered")
server.terminate()
if server.wait(5) != 0 or os.path.exists(hook):
    fail("it did not end cleanly")
EOF
forget
python3 "${T}/hold.py" "${T}/hold-root" "${SRC}/usr/libexec/amethystora-lookalike-hold" "${STATE}" || exit 1
grep -q '^systemctl --no-block start -- amethystora-lookalike-notice@1000-[0-9a-f]\{16\}\.service$' <<<"$(calls)" || fail "the hold said nothing: $(calls)"

# --- In a network namespace of its own: the rules load, and packets do what they say --------------------------------

# The real nft and ip from here on
rm -f "${T}/bin/nft" "${T}/bin/ip" "${ROOT}/etc/amethystora/tunnel.conf"
if ! unshare -Urn bash -c 'nft add table inet p && nft add table arp p && nft add table netdev p' 2>/dev/null ||
    ! command -v python3 >/dev/null; then
    echo "test-net-tunnel: no unprivileged network namespace here: the packet tests are left to the VM suite"
    echo "test-net-tunnel: OK"
    exit 0
fi
rm -rf "${ROOT}/sys/class/net" "${ROOT}/sys/fs/cgroup" "${ROOT}/var/lib/amethystora/net-guard"
# No cgroup match in the namespace: loading one would load a kernel module on the machine that runs this test
mkdir -p "${ROOT}/sys/class/net"
cat >"${T}/packets.py" <<'EOF'
# Sends one frame from a veth's far end and says whether the near end's socket sees it
import socket, struct, sys

def mac(text):
    return bytes.fromhex(text.replace(":", ""))

def checksum(data):
    data += b"\0" * (len(data) % 2)
    total = sum(struct.unpack("!%dH" % (len(data) // 2), data))
    total = (total >> 16) + (total & 0xffff)
    return (~(total + (total >> 16))) & 0xffff

def udp_frame(src_mac, dst_mac, src, dst, sport, dport):
    payload = b"x" * 8
    udp = struct.pack("!4H", sport, dport, 8 + len(payload), 0) + payload
    ip = struct.pack("!BBHHHBBH4s4s", 0x45, 0, 20 + len(udp), 1, 0, 64, 17, 0, socket.inet_aton(src), socket.inet_aton(dst))
    ip = ip[:10] + struct.pack("!H", checksum(ip)) + ip[12:]
    return mac(dst_mac) + mac(src_mac) + b"\x08\x00" + ip + udp

def arp_reply(sender_mac, sender_ip, target_mac, target_ip):
    arp = struct.pack("!HHBBH6s4s6s4s", 1, 0x0800, 6, 4, 2, mac(sender_mac), socket.inet_aton(sender_ip), mac(target_mac), socket.inet_aton(target_ip))
    return mac(target_mac) + mac(sender_mac) + b"\x08\x06" + arp

iface, kind = sys.argv[1], sys.argv[2]
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW)
s.bind((iface, 0))
if kind == "arp":
    s.send(arp_reply(sys.argv[3], "10.0.0.1", sys.argv[4], "10.0.0.2"))
else:
    s.send(udp_frame(sys.argv[3], sys.argv[4], "10.0.0.1", "10.0.0.2", 67, 68))
EOF
cat >"${T}/netns.sh" <<'EOF'
set -uo pipefail
fail() { echo "test-net-tunnel: $*" >&2; exit 1; }
source "${AMETHYSTORA_NET_LIB}"
ip link set lo up
ip link add eth0 type veth peer name far0
ip link set eth0 address 02:00:00:00:00:02
ip link set far0 address 02:00:00:00:00:01
ip link set eth0 up; ip link set far0 up
ip addr add 10.0.0.2/24 dev eth0
ip link add wg0 type veth peer name far1
ip link set wg0 up; ip link set far1 up
ip addr add 10.9.0.2/24 dev wg0
for dev in eth0 wg0; do
    mkdir -p "${NET_SYS}/${dev}"
    # /sys here is still the machine's own
    ip -o link show "${dev}" | cut -d: -f1 >"${NET_SYS}/${dev}/ifindex"
    cp "${NET_SYS}/${dev}/ifindex" "${NET_SYS}/${dev}/iflink"
done
mkdir -p "${NET_SYS}/eth0/device"

# The pin: the real router's ARP reaches the neighbour table, a forged one does not, and a DHCP offer from other
# hardware is counted and dropped at ingress
mkdir -p "${PINNED}"
printf 'v4 10.0.0.1 02:00:00:00:00:01\nv6 fe80::1 02:00:00:00:00:01\ndhcp 02:00:00:00:00:01\nuuid %s\n' "${HOMEWIFI}" >"${PINNED}/eth0"
pin_load || fail "the pin's filters do not load"
pin_load || fail "the pin's filters do not load twice"
python3 "${T}/packets.py" far0 arp 02:66:66:66:66:66 02:00:00:00:00:02
python3 "${T}/packets.py" far0 dhcp 02:66:66:66:66:66 02:00:00:00:00:02
python3 "${T}/packets.py" far0 dhcp 02:00:00:00:00:01 02:00:00:00:00:02
sleep 0.3
grep -q 'counter packets 1 ' <<<"$(nft list table arp amethystora-guard)" || fail "a forged ARP reply was not dropped: $(nft list table arp amethystora-guard)"
grep -q 'packets 1 ' <<<"$(nft list counters table netdev amethystora-guard)" || fail "a forged DHCP offer was not counted: $(nft list ruleset)"
pin_load || fail "the pin's filters do not load a third time"
grep -q 'packets 1 ' <<<"$(nft list counter netdev amethystora-guard dhcp_dropped)" || fail "loading the same filters set the count back"
nft reset counter netdev amethystora-guard dhcp_dropped >/dev/null || fail "the count cannot be started again"
grep -q 'packets 0 ' <<<"$(nft list counter netdev amethystora-guard dhcp_dropped)" || fail "the count did not start again"
ip neigh replace 10.0.0.1 lladdr 02:00:00:00:00:01 nud permanent dev eth0
python3 "${T}/packets.py" far0 arp 02:66:66:66:66:66 02:00:00:00:00:02
sleep 0.3
grep -q '02:00:00:00:00:01 PERMANENT' <<<"$(ip neigh show 10.0.0.1 dev eth0)" || fail "the pinned entry changed: $(ip neigh)"
rm "${PINNED}/eth0"
pin_load || fail "the filters do not go"
[[ -z "$(nft list ruleset)" ]] || fail "filters left with nothing pinned: $(nft list ruleset)"

# The tunnel: nothing but address setup leaves a link that is not home; the tunnel's interface does
mkdir -p "${TUNNEL_CONF%/*}"
printf 'tunnel=nm:%s\nlocal=no\n' "${WG}" >"${TUNNEL_CONF}"
echo "${WG}:wg0" >"${STATE}/active"
send() { python3 -c 'import socket,sys; s=socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.sendto(b"x", (sys.argv[1], int(sys.argv[2])))' "$1" "$2" 2>/dev/null; }
grep -q 'socket ' <<<"$(tunnel_ruleset away)" && fail "a socket match would load a kernel module on this machine: not loaded"
tunnel_load away || fail "the block does not load"
tunnel_load away || fail "the block does not load twice"
send 10.0.0.1 53 && fail "a packet left beside the tunnel"
# The set of virtual devices changes under the table that is in place
mkdir -p "${NET_SYS}/far1"
echo 9 >"${NET_SYS}/far1/ifindex"; echo 8 >"${NET_SYS}/far1/iflink"
tunnel_load away || fail "the set of virtual devices cannot be changed"
grep -q '"far1"' <<<"$(nft list set inet amethystora-tunnel virtual)" || fail "a new virtual device is not in the set: $(nft list ruleset)"
send 10.0.0.1 53 && fail "a packet left beside the tunnel after the set changed"
rm -rf "${NET_SYS}/far1"
tunnel_load away || fail "a device cannot be taken out of the set"
grep -q far1 <<<"$(nft list ruleset)" && fail "a device that is gone stays in the set"
send 10.9.0.1 53 || fail "the tunnel is blocked"
send 127.0.0.1 9 || fail "the loopback is blocked"
# The home connection: only its own addresses lift
echo "${HOMEWIFI}" >"${HOME_NETWORKS}"
printf '%s\n' "${HOMEWIFI}:eth0" "${WG}:wg0" >"${STATE}/active"
tunnel_load || fail "the home table does not load"
send 10.0.0.1 53 || fail "home does not lift"
ip addr del 10.0.0.2/24 dev eth0; ip addr add 10.0.7.2/24 dev eth0
send 10.0.7.1 53 && fail "an address of another network left before the block was looked at again"
tunnel_lift_all || fail "the table does not go"
[[ -z "$(nft list ruleset)" ]] || fail "off left rules: $(nft list ruleset)"

# The pause's table, without the cgroup match, whose kernel module this does not load: its sets are nft's to take
printf 'table inet t {\n set pause_ports { type inet_service; flags timeout; elements = { 53 timeout 600s } }\n chain o { type filter hook output priority filter; udp dport @pause_ports accept\n }\n}\n' | nft -c -f - || fail "the pause's set does not parse"
# What the login page may reach, and the tunnel's own packets, as they are but for that match
pause_rules="$(sed -n 's/.*@login \(.* accept\).*/\1/p' "${AMETHYSTORA_NET_LIB}")"
[[ "$(wc -l <<<"${pause_rules}")" == 3 ]] || fail "the pause's rules were not found: ${pause_rules}"
printf 'table inet t {\n chain o { type filter hook output priority filter;\n%s\n }\n}\n' "${pause_rules}" | nft -c -f - || fail "the pause's rules do not parse"
grep -q 'udp sport 40404 accept' <<<"$(nft list ruleset; tunnel_ruleset away)" || fail "the tunnel's port is not in the rules"
EOF
export HOMEWIFI WG T
unshare -Urn bash "${T}/netns.sh" || exit 1
echo "test-net-tunnel: OK"
