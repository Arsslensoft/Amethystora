#!/usr/bin/bash
# Move in from another computer (R9-02): /usr/libexec/amethystora-move-in-share and the firewall's `hold-port`, against stand-ins, run from
# 20-tests.sh and by hand (`bash build_files/shared/test-move-in-share.sh [SHARE [HARDENING]]`, as root: hold-port refuses anyone else).
# smbd, pdbedit, pkexec and avahi-publish are stubs that log what they were asked, `ip`, `ss` and `firewall-cmd` too: nothing here starts a
# real share or touches the real firewall. It checks what the helper promises:
#  - the firewall rules are runtime-only (never --permanent), carry a timeout, name one port and the connected network's own subnets (nothing
#    wider than a /16), are taken away when standard input closes, when the helper is told to stop, and when the firewall refuses a later one;
#    port 445 is sent to the share only when asked for and only when nothing listens there; a name or an argument it does not know is refused
#  - the share's configuration asks for SMB 3 with encryption, no guest, no links, the one interface, the one network, the one folder
#  - nothing runs before it is asked for; with it running: smbd, avahi and the firewall helper hold pipes of ours, the code is on standard
#    input of pdbedit only (not an argument, not in the environment of anything, not in a file of the share's folder) and is shown once
#  - Enter, a hangup and the time limit close it, and a killed helper is cleaned up by the guard (smbd's daemons that leave their parent
#    too); nothing runs and nothing is left in the runtime folder after any of them, and the firewall helper's pipe is closed
#  - what was dropped lands in the right folders and never replaces: a name that is there stays, a copy of the same file is dropped, fonts go
#    to the account's font folder, links stay where they are, the Mac's droppings are cleared
set -uo pipefail

SHARE="${1:-$(dirname "$0")/../../system_files/shared/usr/libexec/amethystora-move-in-share}"
HARDENING="${2:-$(dirname "$0")/../../system_files/shared/usr/libexec/amethystora-hardening}"
HERE="$(dirname "$(realpath "$0")")"
fail() {
    echo "test-move-in-share: $*" >&2
    exit 1
}
[[ -f "${SHARE}" && -f "${HARDENING}" ]] || fail "no helper at ${SHARE} or ${HARDENING}"
python3 -I -c "import ast,sys; ast.parse(open(sys.argv[1], encoding='utf-8').read())" "${SHARE}" || fail "the helper does not parse"
bash -n "${HARDENING}" || fail "the firewall helper does not parse"
[[ "${EUID}" -eq 0 ]] || fail "this runs as root (hold-port does)"

T="$(realpath "$(mktemp -d)")"
# The runtime folder must be in memory (the helper refuses one that is not), and /dev/shm may not let the stubs run
R="$(realpath "$(mktemp -d -p /dev/shm 2>/dev/null || mktemp -d)")"
trap 'kill $(cat "${T}"/pids/* 2>/dev/null) 2>/dev/null; chmod -R u+rwX "${T}" "${R}" 2>/dev/null; rm -rf "${T}" "${R}"' EXIT
mkdir -p "${T}/stubs" "${T}/log" "${T}/pids"

# --- The firewall: hold-port -----------------------------------------------------------------------------------------------------------
cat >"${T}/stubs/ip" <<'EOF'
#!/usr/bin/bash
# The connected network of eno1: a /24, a global /64, a link-local /64 and a /8 that is too wide to open to
case "$*" in
    "-o route show default") echo "default via 192.168.1.1 dev ${STUB_IF:-eno1} proto dhcp metric 100" ;;
    "-o -4 route show dev "*" proto kernel scope link") echo "192.168.1.0/24 proto kernel scope link src 192.168.1.5 metric 100"; echo "10.0.0.0/8 proto kernel scope link src 10.1.1.1" ;;
    "-o -6 route show dev "*" proto kernel") echo "2001:db8::/64 proto kernel metric 100 pref medium"; echo "fe80::/64 proto kernel metric 1024 pref medium"; echo "default via fe80::1 proto ra" ;;
    *) for real in /usr/bin/ip /usr/sbin/ip /sbin/ip; do [[ -x "${real}" ]] && exec "${real}" "$@"; done ;;
esac
EOF
cat >"${T}/stubs/firewall-cmd" <<'EOF'
#!/usr/bin/bash
echo "$*" >>"${STUB_LOG}/firewall.log"
case "$1" in
    --state) echo running ;;
    --get-zone-of-interface=*) echo amethystora-home ;;
    --get-default-zone) echo amethystora ;;
    --zone=*) [[ -n "${STUB_FIREWALL_REFUSE_AFTER:-}" && "$(grep -c -- '--add-rich-rule' "${STUB_LOG}/firewall.log")" -gt "${STUB_FIREWALL_REFUSE_AFTER}" ]] && exit 1 ;;
esac
exit 0
EOF
cat >"${T}/stubs/ss" <<'EOF'
#!/usr/bin/bash
[[ -n "${STUB_LISTEN_445:-}" ]] && echo "LISTEN 0 128 0.0.0.0:445 0.0.0.0:*"
exit 0
EOF
chmod +x "${T}/stubs/"*
export STUB_LOG="${T}/log"
PATH="${T}/stubs:${PATH}"

# The links of the stand-in's /sys: an Ethernet card, and what is not one: a tunnel, a bridge, a virtual link, a WireGuard interface
SYS="${T}/root/sys/class/net"
mkdir -p "${SYS}/eno1" "${SYS}/tun0" "${SYS}/br0/bridge" "${SYS}/veth0" "${SYS}/wg0" "${SYS}/wlp2s0/wireless"
echo 1 >"${SYS}/eno1/type"; : >"${SYS}/eno1/device"
echo 1 >"${SYS}/tun0/type"; : >"${SYS}/tun0/tun_flags"
echo 1 >"${SYS}/br0/type"
echo 1 >"${SYS}/veth0/type"
echo 65534 >"${SYS}/wg0/type"
echo 1 >"${SYS}/wlp2s0/type"
export AMETHYSTORA_HARDENING_ROOT="${T}/root"

hold() { # hold NAME [standard]: runs with a pipe that stays open until $T/pids/hold-writer ends
    : >"${STUB_LOG}/firewall.log"
    rm -f "${T}/fifo"
    mkfifo "${T}/fifo"
    sleep 600 >"${T}/fifo" &
    echo $! >"${T}/pids/hold-writer"
    bash "${HARDENING}" hold-port "$@" <"${T}/fifo" >"${T}/hold.out" 2>"${T}/hold.err" &
    echo $! >"${T}/pids/hold"
    for _i in $(seq 1 50); do [[ -s "${T}/hold.out" || ! -d /proc/$(cat "${T}/pids/hold") ]] && break; sleep 0.1; done
}
gone() { # gone PIDFILE: waits for it to be over
    local pid
    pid="$(cat "$1")"
    for _i in $(seq 1 50); do [[ -d "/proc/${pid}" ]] || return 0; sleep 0.1; done
    return 1
}

hold move-in-share
[[ "$(cat "${T}/hold.out")" == "open eno1 192.168.1.0/24 2001:db8::/64" ]] || fail "hold-port said: $(cat "${T}/hold.out" "${T}/hold.err")"
FW="${STUB_LOG}/firewall.log"
[[ "$(grep -c -- '--add-rich-rule' "${FW}")" == 2 ]] || fail "not one rule a subnet: $(cat "${FW}")"
grep -q -- '--zone=amethystora-home --timeout=14700 --add-rich-rule=rule family="ipv4" source address="192.168.1.0/24" port port="44599" protocol="tcp" accept' "${FW}" || fail "the IPv4 rule: $(cat "${FW}")"
grep -q 'family="ipv6" source address="2001:db8::/64" port port="44599"' "${FW}" || fail "the IPv6 rule"
grep -q 'fe80' "${FW}" && fail "the link-local network, which the share is not bound to, was opened"
grep -q '10.0.0.0/8' "${FW}" && fail "a network wider than a /16 was opened"
grep -q -- '--permanent\|--reload\|--add-port\|--add-service\|--set-default-zone' "${FW}" && fail "hold-port changed more than the runtime rules"
grep -q 'forward-port' "${FW}" && fail "port 445 was sent without being asked"
kill "$(cat "${T}/pids/hold-writer")"
gone "${T}/pids/hold" || fail "hold-port did not end when standard input closed"
[[ "$(grep -c -- '--remove-rich-rule' "${FW}")" == 2 ]] || fail "the rules were not all taken away: $(cat "${FW}")"

# Told to stop (what pkexec's parent dying or Ctrl+C comes to)
hold move-in-share
kill -TERM "$(cat "${T}/pids/hold")"
gone "${T}/pids/hold" || fail "hold-port did not end when told to stop"
[[ "$(grep -c -- '--remove-rich-rule' "${FW}")" == 2 ]] || fail "TERM left rules behind"
kill "$(cat "${T}/pids/hold-writer")"

# The other session that uses it (Set up with your phone, R9-14) has its own port, and no 445
hold phone-setup
grep -q -- '--timeout=900 ' "${FW}" || fail "the phone page's rules are not held for fifteen minutes at most: $(cat "${FW}")"
grep -q 'source address="192.168.1.0/24" port port="44598" protocol="tcp" accept' "${FW}" || fail "no rule for the phone page's port: $(cat "${FW}")"
grep -q '44599' "${FW}" && fail "the phone page's rules name the share's port"
kill "$(cat "${T}/pids/hold-writer")"
gone "${T}/pids/hold" || fail "hold-port phone-setup did not end"

# A default route through a tunnel, a bridge, a virtual link or WireGuard opens nothing, and says why; Wi-Fi and Ethernet do
for link in tun0 br0 veth0 wg0; do
    STUB_IF="${link}" hold move-in-share
    gone "${T}/pids/hold" || fail "hold-port opened for ${link}"
    grep -q -- '--add-rich-rule' "${FW}" && fail "a rule was added for ${link}"
    grep -q "not an Ethernet or Wi-Fi link" "${T}/hold.err" || fail "no reason said for ${link}: $(cat "${T}/hold.err")"
    kill "$(cat "${T}/pids/hold-writer")"
done
STUB_IF=wlp2s0 hold move-in-share
[[ "$(cut -d' ' -f1,2 "${T}/hold.out")" == "open wlp2s0" ]] || fail "Wi-Fi was refused: $(cat "${T}/hold.out" "${T}/hold.err")"
kill "$(cat "${T}/pids/hold-writer")"
gone "${T}/pids/hold" || fail "hold-port on Wi-Fi did not end"

# Port 445 for an old computer that cannot name a port: only when asked, and with the same source limits and timeout
hold move-in-share standard
grep -q 'source address="192.168.1.0/24" forward-port port="445" protocol="tcp" to-port="44599"' "${FW}" || fail "no forward of 445: $(cat "${FW}")"
[[ "$(grep -c 'forward-port' "${FW}")" == 2 ]] || fail "445 is not sent for each subnet"
kill "$(cat "${T}/pids/hold-writer")"
gone "${T}/pids/hold" || fail "hold-port standard did not end"
[[ "$(grep -c -- '--remove-rich-rule' "${FW}")" == 4 ]] || fail "standard left rules behind"
STUB_LISTEN_445=1 hold move-in-share standard
gone "${T}/pids/hold" || fail "port 445 was sent while something listens on it"
grep -q -- '--add-rich-rule' "${FW}" && fail "a rule was added although 445 is taken"
[[ -s "${T}/hold.err" ]] || fail "no reason said"
kill "$(cat "${T}/pids/hold-writer")"
# The firewall refusing the second rule takes the first away
STUB_FIREWALL_REFUSE_AFTER=1 hold move-in-share
gone "${T}/pids/hold" || fail "hold-port went on after a refused rule"
[[ "$(grep -c -- '--add-rich-rule' "${FW}")" == 2 && "$(grep -c -- '--remove-rich-rule' "${FW}")" == 1 ]] || fail "a refused rule left one behind: $(cat "${FW}")"
kill "$(cat "${T}/pids/hold-writer")"
# `ame dev share` (D11): its own port, narrowed to the one address asked for, and to nothing outside the network
hold dev-share
grep -q 'source address="192.168.1.0/24" port port="44597" protocol="tcp" accept' "${FW}" || fail "no rule for the dev share: $(cat "${FW}")"
kill "$(cat "${T}/pids/hold-writer")"
gone "${T}/pids/hold" || fail "hold-port dev-share did not end"
hold dev-share --only 192.168.1.33
[[ "$(cat "${T}/hold.out")" == "open eno1 192.168.1.33/32" ]] || fail "--only said: $(cat "${T}/hold.out" "${T}/hold.err")"
[[ "$(grep -c -- '--add-rich-rule' "${FW}")" == 1 ]] || fail "--only added more than one rule: $(cat "${FW}")"
grep -q 'family="ipv4" source address="192.168.1.33/32" port port="44597"' "${FW}" || fail "--only did not narrow the rule: $(cat "${FW}")"
kill "$(cat "${T}/pids/hold-writer")"
gone "${T}/pids/hold" || fail "hold-port --only did not end"
[[ "$(grep -c -- '--remove-rich-rule' "${FW}")" == 1 ]] || fail "--only left its rule behind"
for address in 192.168.2.33 8.8.8.8 10.1.2.3 192.168.1.0/24 'x" source address="0.0.0.0/0' fe80::1; do
    hold dev-share --only "${address}"
    gone "${T}/pids/hold" || fail "hold-port opened for ${address}"
    grep -q -- '--add-rich-rule' "${FW}" && fail "a rule was added for ${address}"
    kill "$(cat "${T}/pids/hold-writer")"
done
# A name or an argument it does not know
for args in "nothing" "move-in-share extra" "phone-setup standard" "dev-share --only" "dev-share --only 1.2.3.4 x" "" ; do
    # shellcheck disable=SC2086
    bash "${HARDENING}" hold-port ${args} </dev/null >/dev/null 2>&1
    [[ $? == 64 ]] || fail "hold-port ${args} was not refused as a usage error"
done
# A caller that is not root, and an argument the polkit action's file does not name
grep -q 'hold-port' /dev/null
grep -q 'exec.path">/usr/libexec/amethystora-hardening<' "$(dirname "${HERE}")/../system_files/shared/usr/share/polkit-1/actions/org.amethystora.hardening.policy" 2>/dev/null ||
    grep -q 'exec.path">/usr/libexec/amethystora-hardening<' /usr/share/polkit-1/actions/org.amethystora.hardening.policy || fail "the polkit action does not name the helper"

# --- The share: the helper against stand-ins ---------------------------------------------------------------------------------------------
# smbd stays while its standard input is open and starts a daemon of its own that leaves its parent, as Samba's does
cat >"${T}/stubs/smbd" <<'EOF'
#!/usr/bin/env python3
import os, select, socket, subprocess, sys
log = os.environ["STUB_LOG"]
conf = sys.argv[sys.argv.index("-s") + 1]
if "--helper" in sys.argv:
    select.select([], [], [], 3600)
    sys.exit(0)
open(os.path.join(log, "smbd.argv"), "w").write("\0".join(sys.argv))
open(os.path.join(log, "smbd.environ"), "wb").write(open("/proc/self/environ", "rb").read())
helper = subprocess.Popen([sys.executable, __file__, "--helper", "-s", conf, "--configfile=" + conf], start_new_session=True, stdin=subprocess.DEVNULL)
open(os.path.join(log, "helper.pid"), "w").write(str(helper.pid))
open(os.path.join(log, "smbd.pid"), "w").write(str(os.getpid()))
server = socket.socket()
server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
server.bind(("127.0.0.1", 44599))
server.listen(4)
try:
    while sys.stdin.buffer.read(1):
        pass
finally:
    open(os.path.join(log, "smbd.stdin-closed"), "w").write("1")
EOF
cat >"${T}/stubs/pdbedit" <<'EOF'
#!/usr/bin/bash
echo "$*" >"${STUB_LOG}/pdbedit.argv"
IFS= read -r first
IFS= read -r second
[[ "${first}" == "${second}" ]] || exit 1
printf '%s' "${first}" | sha256sum | cut -d' ' -f1 >"${STUB_LOG}/pdbedit.code-sha"
# What Samba keeps is a hash, in its own file in the share's folder
conf="${2}"
printf 'hash:%s\n' "$(printf 'x%s' "${first}" | sha256sum | cut -d' ' -f1)" >"$(dirname "${conf}")/passdb.tdb"
EOF
cat >"${T}/stubs/pkexec" <<'EOF'
#!/usr/bin/bash
echo "$*" >"${STUB_LOG}/pkexec.argv"
[[ "$1" == /usr/libexec/amethystora-hardening && "$2" == hold-port && "$3" == move-in-share ]] || exit 64
# A password question nobody answers
[[ -n "${STUB_PKEXEC_HANG:-}" ]] && exec sleep 100
# Closed by the pipe's end or by the terminal's hangup, as the real helper's EXIT trap is
trap 'echo 1 >"${STUB_LOG}/hold.closed"; exit 0' HUP TERM INT
echo "open lo 127.0.0.0/8"
cat >/dev/null
echo 1 >"${STUB_LOG}/hold.closed"
EOF
cat >"${T}/stubs/gdbus" <<'EOF'
#!/usr/bin/bash
# logind's monitor: says nothing until the test says the computer sleeps
until [[ -e "${STUB_LOG}/suspend" ]]; do sleep 0.1; done
echo "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (true,)"
exec sleep 3600
EOF
cat >"${T}/stubs/avahi-publish" <<'EOF'
#!/usr/bin/bash
echo "$*" >"${STUB_LOG}/avahi.argv"
exec sleep 3600
EOF
chmod +x "${T}/stubs/"*

export XDG_RUNTIME_DIR="${R}/run" HOME="${T}/home"
mkdir -p "${XDG_RUNTIME_DIR}" "${HOME}"
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME
# The helper is for an account and refuses root, so the checks run as the account of a stand-in, on a folder of its own
id nobody >/dev/null 2>&1 || fail "there is no stand-in account (nobody)"
# The helper names pkexec by its whole path, so that nothing on PATH stands in for it: the stand-in is put there in a copy
sed "s#^PKEXEC = \"/usr/bin/pkexec\"\$#PKEXEC = \"${T}/stubs/pkexec\"#" "${SHARE}" >"${T}/share"
grep -qxF "PKEXEC = \"${T}/stubs/pkexec\"" "${T}/share" || fail "the helper does not name pkexec by its whole path"
chmod 755 "${T}/share"
chown -R nobody "${T}" "${R}"
chmod 755 "${T}" "${R}"
chmod 700 "${XDG_RUNTIME_DIR}"
setpriv --reuid="$(id -u nobody)" --regid="$(id -g nobody)" --clear-groups python3 -I "${HERE}/test-move-in-share.py" "${T}/share" "${T}" || fail "the share's checks failed"
echo "test-move-in-share: ok"
