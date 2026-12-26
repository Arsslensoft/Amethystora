# shellcheck shell=bash
# Shared by the network guard's verbs of pinning, protecting, VPN routes and the tunnel (verbs/pin, unpin,
# protect, vpn-routes, tunnel) and by amethystora-net-hold. Sourced, never run.
#
# Everything a network or a saved profile holds (a name, an access point's words) is somebody else's: it is
# matched against a strict shape before it is used, passed as an argument of its own, and cleaned by
# amethystora-security-text before anybody reads it.

# AMETHYSTORA_NET_ROOT is for the tests in build_files/shared, which read stand-ins of /etc, /var, /run and /sys
NET_ROOT="${AMETHYSTORA_NET_ROOT:-}"
# The guard's folder for what it knows of networks: root's alone, in no backup and no setup file
NET_STATE="${NET_ROOT}/var/lib/amethystora/net-guard"
NET_RUN="${NET_ROOT}/run/amethystora/net-hold"
NET_SYS="${NET_ROOT}/sys/class/net"
TUNNEL_CONF="${NET_ROOT}/etc/amethystora/tunnel.conf"
HOME_NETWORKS="${NET_ROOT}/etc/amethystora/firewall-home"
TEXT_FILTER="${AMETHYSTORA_NET_TEXT:-/usr/libexec/amethystora-security-text}"
SECURITY_CONFIG="${AMETHYSTORA_NET_CONFIG:-/usr/libexec/amethystora-security-config}"
# The longest a program of an account's is waited for: it is that account's to stop
SESSION_WAIT=20
[[ -z "${NET_ROOT}" ]] || SESSION_WAIT="${AMETHYSTORA_NET_SESSION_WAIT:-${SESSION_WAIT}}"

UUID_SHAPE='^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
# Never one that starts with a dash, so that no interface name is read as an option
IF_SHAPE='^[A-Za-z0-9_][A-Za-z0-9_.-]{0,14}$'
MAC_SHAPE='^[0-9a-f]{2}(:[0-9a-f]{2}){5}$'
IP4_SHAPE='^((25[0-5]|2[0-4][0-9]|1?[0-9]?[0-9])\.){3}(25[0-5]|2[0-4][0-9]|1?[0-9]?[0-9])$'
IP6LL_SHAPE='^fe[89ab][0-9a-f]:[0-9a-f:]{1,37}$'

need_root() {
    [[ "${EUID}" -eq 0 || -n "${NET_ROOT}" ]] || { echo "Changing the network's protection needs root." >&2; exit 77; }
}

# Text somebody else wrote, made safe to read on a terminal
clean() { "${TEXT_FILTER}" --max 80 -- "$1" 2>/dev/null || printf '%s' "${1//[^A-Za-z0-9 ._-]/?}"; }

# nmcli in English and without its ':' escaping, for a single field
nm() { LC_ALL=C nmcli "$@"; }
# connection_get UUID FIELD
connection_get() { nm --escape no -g "$2" connection show uuid "$1" 2>/dev/null; }
connection_name() { clean "$(connection_get "$1" connection.id)"; }

# The active connections, "UUID:DEVICE" a line. One look reads them once, into NET_ACTIVE, and every question of it is
# answered from that.
active_connections() {
    if [[ -n "${NET_ACTIVE+read}" ]]; then
        printf '%s\n' "${NET_ACTIVE}"
    else
        nm -t -f UUID,DEVICE connection show --active 2>/dev/null
    fi
}

# The device an active saved connection is on, or nothing
device_of() {
    local line
    while IFS= read -r line; do
        [[ "${line%%:*}" == "$1" ]] || continue
        line="${line#*:}"
        [[ "${line}" =~ ${IF_SHAPE} ]] && echo "${line}"
        return 0
    done < <(active_connections)
}

# The saved connection active on a device, or nothing
connection_on() {
    local line
    while IFS= read -r line; do
        [[ "${line#*:}" == "$1" && "${line%%:*}" =~ ${UUID_SHAPE} ]] && { echo "${line%%:*}"; return 0; }
    done < <(active_connections)
}

# The saved connection of that name, when exactly one has it
uuid_named() {
    local name="$1" found
    if [[ "${name}" =~ ${UUID_SHAPE} ]] && [[ -n "$(connection_get "${name}" connection.uuid)" ]]; then
        echo "${name}"
        return 0
    fi
    found="$(nm --escape no -g connection.uuid connection show id "${name}" 2>/dev/null | grep -E "${UUID_SHAPE}" | sort -u)"
    if [[ -z "${found}" ]]; then
        echo "There is no saved connection named $(clean "${name}")." >&2
        return 1
    elif [[ "${found}" == *$'\n'* ]]; then
        echo "More than one saved connection is named $(clean "${name}"): give its UUID (nmcli connection show)." >&2
        return 1
    fi
    echo "${found}"
}

is_home() { grep -qxF -- "$1" "${HOME_NETWORKS}" 2>/dev/null; }

# Whether a device carries traffic out of the machine: hardware of its own, or something built on hardware (a bridge,
# bond or VLAN over it). A virtual bridge, a tunnel or a container's cable has neither.
physical() {
    local dev="$1" lower depth="${2:-0}"
    [[ -e "${NET_SYS}/${dev}/device" || -d "${NET_SYS}/${dev}/wireless" ]] && return 0
    ((depth < 4)) || return 0
    for lower in "${NET_SYS}/${dev}"/lower_*; do
        [[ -e "${lower}" ]] || continue
        physical "${lower##*/lower_}" $((depth + 1)) && return 0
    done
    return 1
}

# Every device but the loopback and those that are part of another (a container's cable in a bridge), which no packet is
# ever sent to by name
own_devices() {
    local path dev
    for path in "${NET_SYS}"/*; do
        [[ ! -e "${path}/master" ]] || continue
        dev="${path##*/}"
        [[ "${dev}" != lo && "${dev}" =~ ${IF_SHAPE} ]] && echo "${dev}"
    done
}

# A file of root's own, written whole or not at all: store FILE, content on standard input
store() {
    local file="$1"
    mkdir -p -m 0700 "${file%/*}" || return 1
    (umask 077 && cat >"${file}.new") || { rm -f "${file}.new"; return 1; }
    sync "${file}.new" 2>/dev/null || true
    mv -f "${file}.new" "${file}"
}

# The security watcher records what the person changed rather than announcing it
note() { "${SECURITY_CONFIG}" note "$1" "$2" >/dev/null 2>&1 || true; }

# --- The pinned router (N6): three small filters, built from one file a pinned interface under /run --------------

PINS="${NET_STATE}/pins"
PINNED="${NET_RUN}/pinned"
# The same, kept over a restart: the filters are in place before the first offer of the next start
PINNED_ON="${NET_STATE}/pinned-on"

# The lines of a pin file that have a shape this program knows: v4 ADDRESS MAC, v6 ADDRESS MAC, dhcp MAC
pin_lines() {
    local kind a b rest
    [[ -f "$1" && ! -L "$1" ]] || return 0
    while read -r kind a b rest; do
        case "${kind}" in
            v4) [[ "${a}" =~ ${IP4_SHAPE} && "${b}" =~ ${MAC_SHAPE} && -z "${rest}" ]] && echo "v4 ${a} ${b}" ;;
            v6) [[ "${a}" =~ ${IP6LL_SHAPE} && "${b}" =~ ${MAC_SHAPE} && -z "${rest}" ]] && echo "v6 ${a} ${b}" ;;
            dhcp) [[ "${a}" =~ ${MAC_SHAPE} && -z "${b}" ]] && echo "dhcp ${a}" ;;
        esac
    done < <(head -n 64 "$1")
}

# The hardware addresses of the lines of one kind (and one address), as an nft set's elements
pin_set() {
    awk -v k="$2" -v a="${3:-}" '$1 == k && (a == "" || $2 == a) { print (k == "dhcp" ? $2 : $3) }' <<<"$1" | sort -u | paste -sd,
}

# The whole ruleset for every interface pinned now, on standard output: each table is replaced in one step
pin_ruleset() {
    local file iface lines address macs routers arp="" input="" netdev="" index=0
    for file in "${PINNED}"/*; do
        [[ -f "${file}" ]] || continue
        iface="${file##*/}"
        [[ "${iface}" =~ ${IF_SHAPE} && -e "${NET_SYS}/${iface}" ]] || continue
        lines="$(pin_lines "${file}")"
        [[ -n "${lines}" ]] || continue
        for address in $(awk '$1 == "v4" { print $2 }' <<<"${lines}" | sort -u); do
            arp+="        iifname \"${iface}\" arp saddr ip ${address} arp saddr ether != { $(pin_set "${lines}" v4 "${address}") } counter drop"$'\n'
        done
        # Router advertisements from the pinned router's hardware only, under either address
        routers="$(awk '$1 == "v4" || $1 == "v6" { print $3 }' <<<"${lines}" | sort -u | paste -sd,)"
        input+="        iifname \"${iface}\" icmpv6 type nd-router-advert ether saddr != { ${routers} } counter drop"$'\n'
        for address in $(awk '$1 == "v6" { print $2 }' <<<"${lines}" | sort -u); do
            input+="        iifname \"${iface}\" icmpv6 type nd-neighbor-advert icmpv6 taddr ${address} ether saddr != { $(pin_set "${lines}" v6 "${address}") } counter drop"$'\n'
        done
        macs="$(pin_set "${lines}" dhcp)"
        if [[ -n "${macs}" ]]; then
            index=$((index + 1))
            netdev+="    chain dhcp_${index} {
        type filter hook ingress device \"${iface}\" priority filter; policy accept;
        udp sport 67 udp dport 68 ether saddr != { ${macs} } counter name dhcp_dropped drop
        udp sport 547 udp dport 546 ether saddr != { ${macs} } counter name dhcp_dropped drop
    }"$'\n'
        fi
    done
    local family
    for family in arp inet netdev; do
        printf 'table %s amethystora-guard\ndelete table %s amethystora-guard\n' "${family}" "${family}"
    done
    [[ -z "${arp}" ]] || printf 'table arp amethystora-guard {\n    chain input {\n        type filter hook input priority filter; policy accept;\n%s    }\n}\n' "${arp}"
    [[ -z "${input}" ]] || printf 'table inet amethystora-guard {\n    chain input {\n        type filter hook input priority filter - 10; policy accept;\n%s    }\n}\n' "${input}"
    [[ -z "${netdev}" ]] || printf 'table netdev amethystora-guard {\n    counter dhcp_dropped {}\n%s}\n' "${netdev}"
}

# Loads the filters, and only when they differ from those in place: a reload would set the count of dropped offers back to
# nothing. An interface made again has another number, and its ingress chain went with the old one.
pin_load() {
    local rules stamp file iface index family here=1
    rules="$(pin_ruleset)" || return 1
    stamp="${rules}"
    for file in "${PINNED}"/*; do
        iface="${file##*/}" index=""
        [[ -f "${file}" ]] && { read -r index <"${NET_SYS}/${iface}/ifindex"; } 2>/dev/null
        stamp+=$'\n'"${iface} ${index}"
    done
    if [[ -f "${NET_RUN}/pin-loaded" && "$(<"${NET_RUN}/pin-loaded")" == "${stamp}" ]]; then
        for family in $(sed -n 's/^table \([a-z]*\) amethystora-guard {$/\1/p' <<<"${rules}"); do
            nft list table "${family}" amethystora-guard >/dev/null 2>&1 || here=0
        done
        ((here == 0)) || return 0
    fi
    rm -f "${NET_RUN}/pin-loaded"
    nft -f - <<<"${rules}" || return 1
    mkdir -p -m 0700 "${NET_RUN}" && printf '%s\n' "${stamp}" >"${NET_RUN}/pin-loaded"
}

# --- The tunnel's block (N11): one table of its own, rebuilt whole from tunnel.conf and what is connected -----------

TUNNEL_TABLE="inet amethystora-tunnel"
CGROUPS="${NET_ROOT}/sys/fs/cgroup"
# systemd-resolved's cgroup: its lookups are the only ones let out before the tunnel is up
RESOLVED_CGROUP=system.slice/systemd-resolved.service
TAILSCALED_CGROUP=system.slice/tailscaled.service
# The mark our WireGuard profiles carry their own packets with, and Tailscale's own mark
WIREGUARD_MARK=51873

# tunnel.conf's value of a key: tunnel=nm:UUID, tunnel=tailscale:NAME or tailscale:auto; local=yes|no
tunnel_setting() {
    [[ -f "${TUNNEL_CONF}" ]] || return 1
    sed -n "s/^$1=//p" "${TUNNEL_CONF}" | head -n 1
}

# The interface the tunnel sends through, while it is there. Never from its name alone: an account may add a connection
# of its own, and bring up an interface of any name with it. WireGuard's is the one the chosen connection is active on.
# Tailscale's is a tun device that goes when its program does and that no account owns: an account can be given one of its own.
# It takes packets with their offload header too, which OpenVPN, whose profile may name any interface, does not.
tunnel_interface() {
    local tunnel iface flags="" owner="" group=""
    tunnel="$(tunnel_setting tunnel)"
    case "${tunnel}" in
        tailscale:*)
            { read -r flags <"${NET_SYS}/tailscale0/tun_flags"; } 2>/dev/null
            { read -r owner <"${NET_SYS}/tailscale0/owner"; read -r group <"${NET_SYS}/tailscale0/group"; } 2>/dev/null
            # 0x800 is IFF_PERSIST, 0x4000 IFF_VNET_HDR, -1 nobody
            [[ "${flags}" =~ ^0x[0-9a-fA-F]+$ && "${owner}${group}" == -1-1 ]] && (((flags & 0x4800) == 0x4000)) && echo tailscale0
            ;;
        nm:*)
            iface="$(device_of "${tunnel#nm:}")"
            [[ "${iface}" =~ ${IF_SHAPE} ]] && ! physical "${iface}" && echo "${iface}"
            ;;
    esac
}

# The nft match for the tunnel's own packets: they carry a mark, and come from where only the tunnel's can. Any
# connection may be given a mark, but while the tunnel is up no other WireGuard interface can send from its port, and
# Tailscale's packets are its program's. Nothing when that cannot be told, which keeps them in.
tunnel_packets() { # INTERFACE
    local tunnel port
    tunnel="$(tunnel_setting tunnel)"
    case "${tunnel}" in
        tailscale:*)
            [[ -d "${CGROUPS}/${TAILSCALED_CGROUP}" ]] &&
                echo "meta mark & 0x00ff0000 == 0x00080000 socket cgroupv2 level $(cgroup_level "${TAILSCALED_CGROUP}") \"${TAILSCALED_CGROUP}\""
            ;;
        nm:*)
            [[ -n "$1" ]] || return 0
            port="$(timeout 10 wg show "$1" listen-port 2>/dev/null)"
            [[ "${port}" =~ ^[1-9][0-9]{0,4}$ ]] && echo "meta mark ${WIREGUARD_MARK} udp sport ${port}"
            ;;
    esac
}

tunnel_up() {
    local tunnel
    tunnel="$(tunnel_setting tunnel)"
    case "${tunnel}" in
        tailscale:*)
            timeout 10 tailscale status --json 2>/dev/null |
                jq -e '.BackendState == "Running" and (.ExitNodeStatus.Online // false)' >/dev/null ;;
        nm:*) [[ "$(connection_get "${tunnel#nm:}" GENERAL.STATE)" == activated ]] ;;
        *) return 1 ;;
    esac
}

# Every physical interface that has an address beyond its link: "home DEVICE UUID" or "away DEVICE UUID"
uplinks() {
    local dev uuid
    # Asked of those that have an address, and not of every device there is
    while read -r dev; do
        dev="${dev%%@*}"
        [[ "${dev}" =~ ${IF_SHAPE} ]] && physical "${dev}" || continue
        uuid="$(connection_on "${dev}")"
        if [[ -n "${uuid}" ]] && is_home "${uuid}"; then
            echo "home ${dev} ${uuid}"
        else
            echo "away ${dev} ${uuid:--}"
        fi
    done < <(ip -o addr show scope global 2>/dev/null | awk '!seen[$2]++ { print $2 }')
}

# home only when something is connected and every physical connection is one named home; else away, no network
# included: the default is closed
tunnel_state() {
    local links
    links="$(uplinks)"
    if [[ -n "${links}" ]] && ! grep -qv '^home ' <<<"${links}"; then echo home; else echo away; fi
}

# The private subnets of a device's own link, which the local network exception lets through, and nothing wider
local_subnets() {
    local dev="$1" family="$2" cidr prefix
    while read -r cidr _; do
        [[ "${cidr}" == */* ]] || continue
        prefix="${cidr##*/}"
        [[ "${prefix}" =~ ^[0-9]+$ ]] || continue
        if [[ "${family}" == 4 ]]; then
            [[ "${cidr}" =~ ^(10\.|192\.168\.|169\.254\.|172\.(1[6-9]|2[0-9]|3[01])\.|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.)[0-9./]+$ ]] &&
                ((prefix >= 16 && prefix <= 32)) && echo "${cidr}"
        else
            [[ "${cidr}" =~ ^f[cd][0-9a-f]{2}:[0-9a-f:]*/[0-9]+$ ]] && ((prefix >= 48)) && echo "${cidr}"
        fi
    done < <(ip -o "-${family}" route show dev "${dev}" proto kernel scope link 2>/dev/null
        [[ "${family}" == 6 ]] && ip -o -6 route show dev "${dev}" proto kernel 2>/dev/null)
}

# The addresses (with their prefix) a device has beyond its link: what a home connection sends from
own_addresses() {
    ip -o "-$2" addr show dev "$1" scope global 2>/dev/null | awk -v f="inet$([[ "$2" == 6 ]] && echo 6)" \
        '{ for (i = 1; i < NF; i++) if ($i == f) print $(i + 1) }' | grep -E '^[0-9a-fA-F:.]+/[0-9]{1,3}$' | sort -u | paste -sd,
}

# Seconds left of the timed pause for the login page, 0 when none
pause_left() {
    local until now
    until="$(cat "${NET_RUN}/pause-until" 2>/dev/null)"
    now="$(date +%s)"
    if [[ "${until}" =~ ^[0-9]+$ ]] && ((until > now && until - now <= 600)); then echo $((until - now)); else echo 0; fi
}

# Whether the tunnel needs a name looked up to come up: Tailscale does, and a WireGuard server written as a name. Read
# from the profile's own file; one that is not found keeps the lookups, so that the tunnel still comes up.
tunnel_needs_lookups() {
    local tunnel file
    tunnel="$(tunnel_setting tunnel)"
    [[ "${tunnel}" == nm:* ]] || return 0
    for file in "${NET_ROOT}"/{etc,run,usr/lib}/NetworkManager/system-connections/*.nmconnection; do
        [[ -f "${file}" ]] && grep -qx "uuid=${tunnel#nm:}" "${file}" || continue
        # A peer's endpoint that is not an address with a port is a name
        awk -F= '/^\[/ { peer = /^\[wireguard-peer\./ }
            peer && $1 ~ /^[ \t]*endpoint[ \t]*$/ {
                sub(/^[^=]*=[ \t]*/, "")
                if ($0 !~ /^(([0-9]+\.)+[0-9]+|\[[0-9a-fA-F:.]+(%[^]]*)?\]):[0-9]+[ \t]*$/) named = 1
            }
            END { exit !named }' "${file}"
        return
    done
    return 0
}

# nft lines for the output chain that need a cgroup: written only when it exists, since nft takes none that does
# not, and a rule left out keeps the traffic in
cgroup_level() {
    local path="$1" slashes
    slashes="${path//[^\/]/}"
    echo $((${#slashes} + 1))
}

# The whole table for the state now, on standard output. `closed` is the table with nothing read at all, for when
# reading fails.
tunnel_ruleset() {
    local state="${1:-}" iface="" packets number="" id output="" forward="" dev kind list family local_ok resolved="" left elements="" logins="" cgroup
    local virtual="" link index
    printf 'table %s\ndelete table %s\n' "${TUNNEL_TABLE}" "${TUNNEL_TABLE}"
    if [[ "${state}" != closed ]]; then
        [[ -n "${state}" ]] || state="$(tunnel_state)"
        iface="$(tunnel_interface)"
        local_ok="$(tunnel_setting local)"
        packets="$(tunnel_packets "${iface}")"
        [[ -z "${packets}" ]] || output+="        ${packets} accept"$'\n'
        # By its number, which another interface of the same name made after it does not have
        [[ -z "${iface}" ]] || { read -r number <"${NET_SYS}/${iface}/ifindex"; } 2>/dev/null
        if [[ "${number}" =~ ^[1-9][0-9]*$ ]]; then
            output+="        oif ${number} oifname \"${iface}\" accept"$'\n'
            forward+="        oif ${number} oifname \"${iface}\" accept"$'\n'"        iif ${number} iifname \"${iface}\" accept"$'\n'
        fi
        # What never leaves the machine by itself: a bridge with no hardware under it, a container's cable. At home
        # every device with no hardware under it, a VPN of the person's own among them. One that is part of another (a
        # cable in a bridge) is never what a packet is sent to, and is left out: the set stays as small as what is used.
        for dev in $(own_devices); do
            [[ "${dev}" != "${iface}" ]] || continue
            physical "${dev}" && continue
            link="" index=""
            { read -r link <"${NET_SYS}/${dev}/iflink"; read -r index <"${NET_SYS}/${dev}/ifindex"; } 2>/dev/null
            if [[ "${state}" == home || -d "${NET_SYS}/${dev}/bridge" || "${link}" != "${index}" ]]; then
                virtual+="${virtual:+, }\"${dev}\""
            fi
        done
        output+="        oifname @virtual accept"$'\n'
        forward+="        oifname @virtual accept"$'\n'
        if [[ "${state}" == home ]]; then
            while read -r kind dev _; do
                [[ "${kind}" == home ]] || continue
                list="$(own_addresses "${dev}" 4)"
                [[ -z "${list}" ]] || output+="        oifname \"${dev}\" ip saddr { ${list} } accept"$'\n'
                list="$(own_addresses "${dev}" 6)"
                output+="        oifname \"${dev}\" ip6 saddr { fe80::/10${list:+,${list}} } accept"$'\n'
                output+="        oifname \"${dev}\" ip daddr 224.0.0.0/4 accept"$'\n'
                forward+="        oifname \"${dev}\" accept"$'\n'
            done < <(uplinks)
        elif [[ "${local_ok}" == yes ]]; then
            for dev in $(own_devices); do
                physical "${dev}" || continue
                list="$(local_subnets "${dev}" 4 | paste -sd,)"
                output+="        oifname \"${dev}\" ip daddr { 224.0.0.0/24${list:+,${list}} } accept"$'\n'
                list="$(local_subnets "${dev}" 6 | paste -sd,)"
                output+="        oifname \"${dev}\" ip6 daddr { fe80::/10, ff02::/16${list:+,${list}} } accept"$'\n'
            done
        fi
        if [[ -d "${CGROUPS}/${RESOLVED_CGROUP}" ]]; then
            resolved="socket cgroupv2 level $(cgroup_level "${RESOLVED_CGROUP}") \"${RESOLVED_CGROUP}\" meta l4proto { tcp, udp } th dport"
            tunnel_up || ! tunnel_needs_lookups || output+="        ${resolved} { 53, 853 } accept"$'\n'
        fi
        left="$(pause_left)"
        if ((left > 0)); then
            [[ -z "${resolved}" ]] || { output+="        ${resolved} @pause_ports accept"$'\n'; elements="        elements = { 53 timeout ${left}s, 853 timeout ${left}s }"$'\n'; }
            while read -r cgroup id; do
                [[ "${cgroup}" =~ ^user\.slice/user-[0-9]+\.slice/user@[0-9]+\.service/app\.slice/[A-Za-z0-9_.:@\\x-]+$ &&
                    "${id}" =~ ^[0-9]+$ && "$(stat -c %i -- "${CGROUPS}/${cgroup}" 2>/dev/null)" == "${id}" ]] || continue
                logins+="${logins:+, }\"${cgroup}\" timeout ${left}s"
            done < <(cat "${NET_RUN}/login-cgroups" 2>/dev/null)
            # Programs of one account cannot be told apart for certain, so no more than a login page needs: the web's two
            # ports, and any port of the network's own machines, where a login page often is
            [[ -z "${logins}" ]] || output+="        socket cgroupv2 level 5 @login tcp dport { 80, 443 } accept
        socket cgroupv2 level 5 @login meta l4proto tcp ip daddr { 10.0.0.0/8, 100.64.0.0/10, 169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16 } accept
        socket cgroupv2 level 5 @login meta l4proto tcp ip6 daddr { fc00::/7, fe80::/10 } accept"$'\n'
        fi
    fi
    printf 'table %s {\n' "${TUNNEL_TABLE}"
    [[ -z "${virtual}" ]] || virtual="        elements = { ${virtual} }"$'\n'
    printf '    set virtual {\n        type ifname\n%s    }\n' "${virtual}"
    printf '    set pause_ports {\n        type inet_service\n        flags timeout\n%s    }\n' "${elements}"
    [[ -z "${logins}" ]] || printf '    set login {\n        type cgroupsv2\n        flags timeout\n        elements = { %s }\n    }\n' "${logins}"
    cat <<NFT
    chain output {
        type filter hook output priority filter; policy drop;
        oifname "lo" accept
        udp sport 68 udp dport 67 accept
        udp sport 546 udp dport 547 accept
        icmpv6 type { nd-router-solicit, nd-neighbor-solicit, nd-neighbor-advert, mld-listener-query, mld-listener-report, mld-listener-done, mld2-listener-report } accept
${output}    }
    chain forward {
        type filter hook forward priority filter; policy drop;
        oifname "lo" accept
${forward}    }
}
NFT
}

# The closed table: nothing but address setup and the loopback gets out
tunnel_close() {
    rm -f "${NET_RUN}/tunnel-loaded"
    tunnel_ruleset closed | nft -f -
}

# Loads the table for the state now. Where only the virtual devices differ from the one loaded, their set alone is
# changed. When loading fails, the closed table: the block never fails open. 1: closed; 2: not even that loaded.
tunnel_load() {
    local rules rest elements
    if rules="$(tunnel_ruleset "${1:-}")"; then
        rest="$(sed '/^    set virtual {$/,/^    }$/{/elements =/d}' <<<"${rules}")"
        # A rule holds the cgroup itself and not its path: a service started again has another, under the same text
        rest+=$'\n'"$(stat -c '# %i' "${CGROUPS}/${RESOLVED_CGROUP}" "${CGROUPS}/${TAILSCALED_CGROUP}" 2>/dev/null)"
        elements="$(sed -n '/^    set virtual {$/,/^    }$/s/^ *elements = { \(.*\) }$/\1/p' <<<"${rules}")"
        if [[ -f "${NET_RUN}/tunnel-loaded" && "$(<"${NET_RUN}/tunnel-loaded")" == "${rest}" ]]; then
            {
                echo "flush set ${TUNNEL_TABLE} virtual"
                [[ -z "${elements}" ]] || echo "add element ${TUNNEL_TABLE} virtual { ${elements} }"
            } | nft -f - 2>/dev/null && return 0
        fi
        if nft -f - <<<"${rules}"; then
            mkdir -p -m 0700 "${NET_RUN}" && printf '%s\n' "${rest}" >"${NET_RUN}/tunnel-loaded"
            return 0
        fi
    fi
    echo "The tunnel's rules could not be loaded: everything but the loopback and address setup is blocked." >&2
    tunnel_close || return 2
    return 1
}

tunnel_lift_all() {
    rm -f "${NET_RUN}/tunnel-loaded"
    printf 'table %s\ndelete table %s\n' "${TUNNEL_TABLE}" "${TUNNEL_TABLE}" | nft -f -
}
