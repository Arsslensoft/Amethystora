#!/usr/bin/bash
# What the machine sends by itself (plans/done/PLAN-what-leaves.md): the list `ame security sends` gives and the
# report's group of the same words, each new switch once each way as it works (Fedora's count masked and unmasked,
# NetworkManager's check really off and on again whoever last set it, the firmware catalogue's timer, the account's
# location), and then the machine left idle with resolved's monitor listening: every name it looks up is one the
# list names. That last check is the one that finds the next thing nobody listed.
# Then rounds 8 and 9 used (plans/PLAN-ui-ideas-r8-r9-build.md, Tests of the constraints: Nothing leaves): the dictionary (R9-04), the share sheet
# (R9-05), a recording (R9-06) and Set up with your phone's page (R9-14), each as a person uses it, with resolved's monitor listening and the
# connections of the machine polled: every name asked is one the list names, and every address a new connection goes to that is not this network's
# or the machine's own has a name asked for it that the list names (the connections by a poll and by a log of the new ones in a table of nftables's own,
# and the check itself tried on a made-up connection first). An idea the image does not have yet is skipped with a line.
# vmlab-paths: @ui/modules/tools/share* @ui/modules/search/* @ui/modules/screenshot* @sf/usr/bin/amethystora-share @sf/usr/libexec/amethystora-record @sf/usr/libexec/amethystora-sends @sf/usr/libexec/amethystora-hardening @ui/modules/tools/reach* @ui/*quick/tv.js @sf/usr/libexec/amethystora-send-anyone @sf/usr/libexec/amethystora-camera @sf/usr/libexec/amethystora-photos @sf/usr/libexec/amethystora-translate @sf/usr/libexec/amethystora-move-in-share @sf/usr/share/amethystora/allow.d/listeners @sf/usr/share/polkit-1/actions/org.amethystora.hardening.policy apps/phone-setup/* apps/qr/*
source "$(dirname "$0")/lib.sh"

H=/usr/libexec/amethystora-hardening
SENDS=/usr/libexec/amethystora-sends
NM=(org.freedesktop.NetworkManager /org/freedesktop/NetworkManager org.freedesktop.NetworkManager ConnectivityCheckEnabled)
IDLE_SECONDS="${WHAT_LEAVES_IDLE:-600}"
NAMES=/run/vmlab-what-leaves-names
same() { if [[ "$2" == "$3" ]]; then ok "$1"; else not_ok "$1" "expected: $3" "found: $2"; fi; }

if ! wait_for 300 has_session; then
    skip "no session for ${TEST_USER} (10-account.sh)"
    finish
fi
wait_for 120 pgrep -u "${TEST_USER}" -x gnome-shell

# --- The list ----------------------------------------------------------------------------------------------------

# As the account, which is how the report and ame run it
LIST="$(user_bus "${SENDS}" --json)"
jq -e 'length >= 6 and all(.[]; (.id | startswith("sends-")) and (.state | IN("on", "off")) and (.title | length > 0)
    and (.text | length > 0) and (.details | type == "array"))' <<<"${LIST}" >/dev/null &&
    ok "the list: a record for each, with its title, sentence and state" || not_ok "the list" "${LIST}"
for id in countme connectivity-check location auto-updates update-check firmware-metadata clock homebrew-analytics; do
    jq -e --arg id "sends-${id}" 'any(.[]; .id == $id)' <<<"${LIST}" >/dev/null && ok "the list names ${id}" || not_ok "the list names ${id}"
done
same "Homebrew's analytics are off" "$(jq -r '.[] | select(.id == "sends-homebrew-analytics") | .state' <<<"${LIST}")" off
same "Fedora's count is on as the image ships it" "$(jq -r '.[] | select(.id == "sends-countme") | .state' <<<"${LIST}")" on
SENDS_TEXT="$(user_bus ame security sends)"
grep -q "What this machine sends by itself" <<<"${SENDS_TEXT}" && ok "ame security sends prints the list" || not_ok "ame security sends prints the list" "${SENDS_TEXT}"
REPORT="$(user_bus /usr/libexec/amethystora-security-status --json)"
jq -e 'any(.checks[]; .group == "sends" and .id == "sends-countme") and all(.checks[] | select(.group == "sends"); .accepted == null)' \
    <<<"${REPORT}" >/dev/null && ok "the report has the group" || not_ok "the report has the group"
# Off is information, never a thing to look at: nothing in the group is a check that needs attention
"${H}" is-on countme && "${H}" is-on connectivity-check && "${H}" is-on firmware-metadata && ok "the three switches are on as shipped" ||
    not_ok "the three switches are on as shipped"

state_of() { jq -r --arg id "sends-$1" '.[] | select(.id == $id) | .state' < <(user_bus "${SENDS}" --json); }

# --- Fedora's count ----------------------------------------------------------------------------------------------

same "the count's timer is enabled" "$(systemctl is-enabled rpm-ostree-countme.timer)" enabled
"${H}" set countme off
same "countme off masks the timer" "$(systemctl is-enabled rpm-ostree-countme.timer 2>/dev/null)" masked
same "countme off masks the service" "$(systemctl is-enabled rpm-ostree-countme.service 2>/dev/null)" masked
systemctl start rpm-ostree-countme.service 2>/dev/null && not_ok "a masked count was started" || ok "a masked count cannot be started"
same "the list says it is off" "$(state_of countme)" off
grep -qxP 'systemd/system/rpm-ostree-countme.timer\tmask' <<<"$(AMETHYSTORA_HARDENING_ROOT="" "${H}" managed)" &&
    ok "managed names the mask" || not_ok "managed names the mask"
"${H}" set countme on
same "countme on unmasks the timer" "$(systemctl is-enabled rpm-ostree-countme.timer 2>/dev/null)" enabled
same "the list says it is on" "$(state_of countme)" on
[[ -L /etc/systemd/system/rpm-ostree-countme.timer ]] && not_ok "a mask is left in /etc" || ok "no mask is left in /etc"

# --- The connectivity check --------------------------------------------------------------------------------------

nm_check() { busctl get-property "${NM[@]}" | awk '{ print $2 }'; }
same "NetworkManager checks the connection as the image ships it" "$(nm_check)" true
"${H}" set connectivity-check off
same "off: the file is there" "$(grep -c '^enabled=false$' /etc/NetworkManager/conf.d/60-amethystora-connectivity.conf)" 1
same "off: NetworkManager does not check" "$(nm_check)" false
same "off: the list reads what NetworkManager does" "$(state_of connectivity-check)" off
"${H}" set connectivity-check on
same "on: the file is gone" "$([[ -e /etc/NetworkManager/conf.d/60-amethystora-connectivity.conf ]] && echo there || echo gone)" gone
same "on: NetworkManager checks again" "$(nm_check)" true
# GNOME Settings' switch sets the property over D-Bus, and NetworkManager keeps it apart from /etc and reads it
# last: the list reads what it does, and the command sets what it was asked even after GNOME's switch
busctl set-property "${NM[@]}" b false
same "GNOME's switch turns the check off" "$(nm_check)" false
same "the list reads GNOME's switch" "$(state_of connectivity-check)" off
"${H}" set connectivity-check on
same "on after GNOME's switch turned it off: NetworkManager checks" "$(nm_check)" true
"${H}" set connectivity-check off
busctl set-property "${NM[@]}" b true
same "GNOME's switch turns it on over the file" "$(nm_check)" true
"${H}" set connectivity-check off
same "off after GNOME's switch turned it on: NetworkManager does not check" "$(nm_check)" false
"${H}" set connectivity-check on
same "back to the image's" "$(nm_check)" true

# --- The firmware catalogue ----------------------------------------------------------------------------------------

if systemctl cat fwupd-refresh.timer >/dev/null 2>&1; then
    "${H}" set firmware-metadata off
    same "firmware-metadata off masks the timer" "$(systemctl is-enabled fwupd-refresh.timer 2>/dev/null)" masked
    same "the timer does not run" "$(systemctl is-active fwupd-refresh.timer 2>/dev/null)" inactive
    same "the list says it is off" "$(state_of firmware-metadata)" off
    "${H}" set firmware-metadata on
    same "firmware-metadata on enables the timer" "$(systemctl is-enabled fwupd-refresh.timer 2>/dev/null)" enabled
    same "the timer runs again" "$(systemctl is-active fwupd-refresh.timer 2>/dev/null)" active
else
    skip "no fwupd-refresh.timer on this image"
fi

# --- Location, the account's --------------------------------------------------------------------------------------

user_bus ame security location off >/dev/null
same "location off" "$(user_bus gsettings get org.gnome.system.location enabled)" false
same "the list says location is off" "$(state_of location)" off
user_bus ame security location on >/dev/null
same "location on" "$(user_bus gsettings get org.gnome.system.location enabled)" true
same "the list says location is on" "$(state_of location)" on

# --- Idle ----------------------------------------------------------------------------------------------------------

# Every name resolved while the machine is left alone, from resolved's own monitor, is one of the list's hosts or
# the machine's own network. Fedora's count is asked for as well, to see its request in the monitor.
rm -f "${NAMES}"
(resolvectl monitor --json=short --no-pager 2>/dev/null |
    jq --unbuffered -r 'select(type == "object") | .question[]?.name? // empty | strings' >>"${NAMES}") &
MONITOR=$!
sleep 3
systemctl start --no-block rpm-ostree-countme.service
sleep "${IDLE_SECONDS}"
kill "${MONITOR}" 2>/dev/null
pkill -f 'resolvectl monitor' 2>/dev/null
sort -u "${NAMES}" | sed 's/\.$//' >"${NAMES}.sorted"
# dualstack.p2.shared.global.fastly.net is what a listed host's own address answers with (Flathub is served from Fastly): resolved asks for the
# name a CNAME leads to as well, which is not a destination of its own
ALLOWED='(^|\.)(dualstack\.p2\.shared\.global\.fastly\.net|fedoraproject\.org|ghcr\.io|githubusercontent\.com|github\.com|flathub\.org|fwupd\.org|beacondb\.net|ntp\.org|cloudflare\.com|clamav\.net|brew\.sh|local|lan|home\.arpa|localhost|invalid|arpa)$|^_|^$'
UNLISTED="$(grep -vE "${ALLOWED}" "${NAMES}.sorted" || true)"
if [[ -z "${UNLISTED}" ]]; then
    ok "every name looked up while idle is one the list names ($(wc -l <"${NAMES}.sorted") names)"
else
    not_ok "names looked up while idle that the list does not name" "${UNLISTED}"
fi
if grep -q 'fedoraproject.org' "${NAMES}.sorted"; then
    ok "Fedora's count, started by hand, asked Fedora's mirror list"
else
    skip "the count asked nothing: the machine was counted this week already, or has no network"
fi
# Masked, it is silent
"${H}" set countme off
: >"${NAMES}"
(resolvectl monitor --json=short --no-pager 2>/dev/null |
    jq --unbuffered -r 'select(type == "object") | .question[]?.name? // empty | strings' >>"${NAMES}") &
MONITOR=$!
sleep 3
systemctl start rpm-ostree-countme.service 2>/dev/null
sleep 20
kill "${MONITOR}" 2>/dev/null
pkill -f 'resolvectl monitor' 2>/dev/null
grep -q 'mirrors.fedoraproject.org' "${NAMES}" && not_ok "Fedora's mirror list was asked with the count off" || ok "with the count off, Fedora's mirror list is not asked"
"${H}" set countme on

# --- Rounds 8 and 9, used ------------------------------------------------------------------------------------------------

SCHEMA_UI=org.gnome.shell.extensions.amethystora-ui
HOME_DIR="/var/home/${TEST_USER}"
OWN=/run/vmlab-44
POLKIT=/etc/polkit-1/rules.d/00-vmlab-44-phone.rules
HERE="$(dirname "$(readlink -f "$0")")"
MONITOR="" POLLER="" NFT=false
install -d -m 0755 "${OWN}"
install -m 0644 "${HERE}/atspi.py" "${OWN}/"
cleanup_r89() {
    rm -f "${POLKIT}"
    [[ -z "${MONITOR}" ]] || kill "${MONITOR}" 2>/dev/null
    [[ -z "${POLLER}" ]] || kill "${POLLER}" 2>/dev/null
    ! ${NFT} || nft delete table inet vmlab44 2>/dev/null
    user_systemctl stop vmlab-44-primary.service vmlab-44-phone.service >/dev/null 2>&1
    rm -f "${HOME_DIR}/Documents/vmlab-44-share.txt" "${HOME_DIR}"/Videos/vmlab-44-how-to*
    rm -rf "${OWN}"
}
trap cleanup_r89 EXIT
as_tester() { user_bus env HOME="${HOME_DIR}" USER="${TEST_USER}" LOGNAME="${TEST_USER}" "$@"; }
keys() { python3 "${HERE}/keys.py" "$@" >/dev/null 2>&1; }
shell() { user_bus python3 "${OWN}/atspi.py" gnome-shell "$@"; }
# R9-04's key, wherever the keys group bound Super+Alt+U: the accelerator closed by its quote, so that the tiling's Super+Alt+Up is not it
DICT="$(user_bus gsettings list-recursively 2>/dev/null | awk -v p="${SCHEMA_UI}" 'index($1, p ".") == 1 && tolower($0) ~ /<super><alt>u'"'"'/ { print $1 " " $2; exit }')"
SHARE_SHEET=false
if [[ -x /usr/bin/amethystora-share ]] && user_bus gsettings list-keys "${SCHEMA_UI}.tools" 2>/dev/null | grep -qxF share-sheet &&
    [[ "$(user_bus gsettings get "${SCHEMA_UI}.tools" share-sheet)" == true ]]; then
    SHARE_SHEET=true
fi
USED=()
if [[ -n "${DICT}" ]]; then USED+=(R9-04); else skip "R9-04 Look it up: no key of Amethystora UI is bound to Super+Alt+U in this image yet"; fi
if ${SHARE_SHEET}; then USED+=(R9-05); else skip "R9-05 Share: no amethystora-share, or its share-sheet switch is off, in this image yet"; fi
if [[ -x /usr/libexec/amethystora-record ]]; then USED+=(R9-06); else skip "R9-06 Record a how-to: no amethystora-record in this image yet"; fi
if [[ -x /usr/bin/amethystora-phone-setup ]]; then USED+=(R9-14); else skip "R9-14 Set up with your phone: no amethystora-phone-setup in this image yet"; fi
if ((${#USED[@]} == 0)); then
    skip "none of R9-04, R9-05, R9-06 and R9-14 is in this image yet: nothing to use"
    finish
fi
used() { [[ " ${USED[*]} " == *" $1 "* ]]; }
# Set up with your phone asks the firewall for its port through polkit: the account is let through for that action alone, and for the next hour
# only (the rule says so itself, so a suite that is killed and leaves it in /etc lets nobody through after that). Rules an earlier run left are taken away
rm -f /etc/polkit-1/rules.d/00-vmlab-44-*.rules
cat >"${POLKIT}" <<EOF
polkit.addRule(function (action, subject) {
    if (subject.user == "${TEST_USER}" && action.id == "org.amethystora.hardening.hold-port" && Date.now() < $((($(date +%s) + 3600) * 1000))) { return polkit.Result.YES; }
});
EOF
# What the monitor heard and the connections seen, against the list's own hosts (the idle check's ALLOWED). First line: how many addresses
# outside this network were seen at all; then what nothing explains: a name asked that is not allowed, an address no allowed name resolved to
cat >"${OWN}/explain.py" <<'PY'
import ipaddress
import json
import re
import sys

allowed = re.compile(sys.argv[1])
names, asked = {}, set()
for line in open(sys.argv[2], encoding="utf-8", errors="replace"):
    try:
        event = json.loads(line)
    except ValueError:
        continue
    if not isinstance(event, dict):
        continue
    for question in event.get("question") or []:
        name = (question.get("name") or "").rstrip(".")
        if name:
            asked.add(name)
    for answer in event.get("answer") or []:
        record = answer.get("rr") or {}
        address, name = record.get("address"), (record.get("key") or {}).get("name")
        if address and name:
            try:
                names.setdefault(str(ipaddress.ip_address(bytes(address))), set()).add(name.rstrip("."))
            except ValueError:
                pass
before = set(open(sys.argv[3]).read().split())
outside, problems = set(), []
for name in sorted(asked):
    if not allowed.search(name):
        problems.append(f"name {name}")
for peer in sorted(set(open(sys.argv[4]).read().split())):
    host = peer.rsplit(":", 1)[0].strip("[]").split("%")[0]
    try:
        ip = ipaddress.ip_address(host)
    except ValueError:
        continue
    # An IPv4 address a dual-stack socket shows as ::ffff:a.b.c.d is that address
    ip = ip.ipv4_mapped or ip if ip.version == 6 else ip
    if ip.is_private or ip.is_loopback or ip.is_link_local or ip.is_unspecified or ip.is_multicast or (ip.version == 6 and ip.is_site_local):
        continue
    outside.add(str(ip))
    if peer in before:
        continue
    found = names.get(str(ip), set())
    if not found:
        problems.append(f"peer {ip}: no name was asked for it")
    elif not all(allowed.search(name) for name in found):
        problems.append(f"peer {ip}: {', '.join(sorted(found))}")
print(f"outside {len(outside)}")
print("\n".join(problems))
PY
# The check itself, on a connection nothing explains: it must say so (a check that cannot fail says nothing)
printf '1.1.1.1:443\n' >"${OWN}/synthetic"
: >"${OWN}/empty"
if python3 "${OWN}/explain.py" "${ALLOWED}" "${OWN}/empty" "${OWN}/empty" "${OWN}/synthetic" | grep -qx 'peer 1\.1\.1\.1: no name was asked for it'; then
    ok "the check names a connection to an address no name was asked for (self-test)"
else
    not_ok "the check of connections cannot see a connection to an address no name was asked for"
fi
# The log is of the test account's connections only: the ideas all run as it (the shell, the share, the recorder, the window), and the machine's own
# (the clock's polls, the resolver) and the VM's own network (QEMU's fec0::/64) are not theirs
# Every connection the machine has, by its peer (the last column, with or without the State column); and every new outbound connection to a
# public address, logged by a table of its own, which catches what lasts less than the poll's second and what is not TCP
peers_now() { ss -Htn state connected 2>/dev/null | awk '{ print $NF }'; }
peers_now | sort -u >"${OWN}/peers-before"
: >"${OWN}/peers"
: >"${OWN}/monitor"
if command -v nft >/dev/null && nft -f - <<NFT 2>/dev/null; then
table inet vmlab44 {
    chain out {
        type filter hook output priority 0; policy accept;
        meta skuid ${TEST_USER} ct state new ip daddr != { 0.0.0.0/8, 10.0.0.0/8, 127.0.0.0/8, 169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16, 224.0.0.0/4, 255.255.255.255 } log prefix "vmlab44 "
        meta skuid ${TEST_USER} ct state new ip6 daddr != { ::/128, ::1/128, fe80::/10, fec0::/10, fc00::/7, ff00::/8 } log prefix "vmlab44 "
    }
}
NFT
    NFT=true
else
    skip "nftables is not usable here: what connects and closes within a second, and what is not TCP, is not seen"
fi
STARTED="$(date '+%Y-%m-%d %H:%M:%S')"
resolvectl monitor --json=short --no-pager >>"${OWN}/monitor" 2>/dev/null &
MONITOR=$!
(while :; do peers_now >>"${OWN}/peers"; sleep 1; done) &
POLLER=$!
sleep 2

# R9-04: a word selected (the primary selection, as an app's selection is), then the key; a lookup is a card that says the word
if used R9-04; then
    user_bus systemd-run --user --quiet --collect --unit=vmlab-44-primary --description=vmlab-44 wl-copy --foreground --primary dictionary >/dev/null 2>&1
    sleep 2
    # Nothing of the shell says "dictionary" before the key (else the line below would pass on that)
    if shell has dictionary >/dev/null 2>&1; then not_ok "R9-04: the shell already shows the word before the key is pressed"; fi
    keys super+alt+u
    if shell wait 10 dictionary >/dev/null 2>&1; then ok "R9-04: the key, with a word selected, opened a lookup that shows the word"; else not_ok "R9-04: the key, with a word selected, opened nothing that shows the word"; fi
    keys esc
    user_systemctl stop vmlab-44-primary.service >/dev/null 2>&1
fi
# R9-05: the sheet opened on a file, looked at and put away: each way is a click of the person's, and none is clicked
if used R9-05; then
    as_tester bash -c 'mkdir -p ~/Documents && printf "vmlab\n" >~/Documents/vmlab-44-share.txt'
    if as_tester amethystora-share "${HOME_DIR}/Documents/vmlab-44-share.txt"; then ok "R9-05: the share sheet opened on a file"; else not_ok "R9-05: amethystora-share could not open the sheet"; fi
    sleep 4
    keys esc
fi
# R9-06: the recorder for a few seconds, with a click and a zoom, as the screenshot tool's How-to button runs it
if used R9-06; then
    cat >"${OWN}/record.sh" <<'REC'
#!/usr/bin/bash
mkdir -p "${HOME}/Videos"
{ sleep 3; echo "click 100 100"; echo "zoom on 200 200"; sleep 2; echo "zoom off"; echo stop; } |
    timeout 60 /usr/libexec/amethystora-record --rect 0,0,640,480 --output "${HOME}/Videos/vmlab-44-how-to" --fps 10 --cursor 2>&1
REC
    chmod 0644 "${OWN}/record.sh"
    recorded="$(as_tester bash "${OWN}/record.sh")"
    if grep -q '^stopped ' <<<"${recorded}"; then
        ok "R9-06: a recording was made and finished"
    elif grep -qiE '^error .*(screen ?cast|no (screen|stream|monitor)|portal)' <<<"${recorded}"; then
        # Only the one thing a VM may lack: a screen to cast
        skip "R9-06: this VM has no screen cast to record (it said: $(tr '\n' ' ' <<<"${recorded}" | head -c 200))"
    else
        not_ok "R9-06: the recorder did not finish a recording" "$(tail -n 8 <<<"${recorded}")"
    fi
fi
# R9-14: the window, Skip (this computer is on a network), and the page it serves on this network, fetched once
if used R9-14; then
    user_bus systemd-run --user --quiet --collect --unit=vmlab-44-phone --description=vmlab-44 --setenv=WAYLAND_DISPLAY=wayland-0 --setenv=DISPLAY=:0 \
        /usr/bin/amethystora-phone-setup >/dev/null 2>&1
    atspi() { user_bus python3 "${OWN}/atspi.py" amethystora-phone-setup "$@"; }
    if atspi wait 40 Skip >/dev/null 2>&1 && atspi click Skip >/dev/null 2>&1; then
        page() { atspi text 2>/dev/null | grep -oE 'https?://[^ ]+:44598/[A-Za-z0-9_/-]+' | head -n 1; }
        have_page() { [[ -n "$(page)" ]]; }
        if wait_for 40 have_page; then
            if [[ "$(curl -s -m 8 -o /dev/null -w '%{http_code}' "$(page)")" == 200 ]]; then ok "R9-14: the page is served on this network and answers"; else not_ok "R9-14: the page did not answer"; fi
        else
            skip "R9-14: the window did not show the page's address in this VM"
        fi
    else
        skip "R9-14: the window could not be driven here (no Skip button was found)"
    fi
    user_systemctl stop vmlab-44-phone.service >/dev/null 2>&1
fi
sleep 5
kill "${MONITOR}" "${POLLER}" 2>/dev/null
MONITOR="" POLLER=""
if ${NFT}; then
    # The logged destinations, as peers with no port
    journalctl -k --since "${STARTED}" -o cat --no-pager -q 2>/dev/null | grep 'vmlab44 ' | grep -oE 'DST=[^ ]+' | cut -d= -f2 | sort -u |
        awk '{ print ($0 ~ /:/ ? "[" $0 "]:0" : $0 ":0") }' >>"${OWN}/peers"
fi
answer="$(python3 "${OWN}/explain.py" "${ALLOWED}" "${OWN}/monitor" "${OWN}/peers-before" "${OWN}/peers")"
unexplained="$(grep -v '^outside ' <<<"${answer}")"
if [[ -z "${unexplained}" ]]; then
    ok "rounds 8 and 9 used (${USED[*]}): no host is contacted that the list does not name"
else
    not_ok "rounds 8 and 9 used (${USED[*]}): something is contacted that the list does not name" "${unexplained}"
fi
# A check of connections that saw none outside this network proves little about them: said, never silent
[[ "$(sed -n 's/^outside //p' <<<"${answer}")" -gt 0 ]] ||
    skip "the poll and the log saw no connection to an address outside this network in the window (this VM may have no network): only the names asked were checked"

finish
