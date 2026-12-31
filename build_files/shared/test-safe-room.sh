#!/usr/bin/bash
# The safe room (ame security safe-room) as the image has it, for 20-tests.sh. What keeps a room closed to the person's own programs is
# in the files the image ships, and is held here line by line, since a build never opens one: its account, its units, the rule that
# refuses it every right, its browser's settings and its bus, which starts nothing. What runs is the VM lab's
# (tests/vm/suites/95-safe-room.sh).
#   test-safe-room.sh [CTX]
set -euo pipefail

CTX="${1:-/ctx}"
UNITS=/usr/lib/systemd/system
ROOM="${UNITS}/amethystora-safe-room@.service"
SERVICE="${UNITS}/amethystora-safe-room-service.service"
SOCKET="${UNITS}/amethystora-safe-room-service.socket"
CLEAR="${UNITS}/amethystora-safe-room-clear.service"
DATA=/usr/share/amethystora/safe-room
RULE=/usr/share/polkit-1/rules.d/00-amethystora-safe-room.rules
SESSION=/usr/libexec/amethystora-safe-room-session

fail() {
    echo "The safe room: $*"
    exit 1
}
has() { grep -qxF -- "$2" "$1" || fail "$1 lacks the line \"$2\""; }

# --- The account ---------------------------------------------------------------------------------------------------------------
# No shell and no home on a disk, and the number the room's memory filesystems name
grep -q '^u amethystora-safe-room 848 .* /run/amethystora-safe-room-home -$' /usr/lib/sysusers.d/amethystora-safe-room.conf ||
    fail "its account is not 848, without a shell and with its home in memory"
NUMBERS="$(grep -oE '[ug]id=[0-9]+' "${ROOM}" | sort -u | tr '\n' ' ')"
[[ "${NUMBERS}" == "gid=848 uid=848 " ]] || fail "the unit's memory filesystems are ${NUMBERS}'s, not the account's"
# Nobody else has the number (docker's group is 849 and suricata 850)
for file in /etc/passwd /usr/lib/passwd /etc/group /usr/lib/group; do
    [[ -e "${file}" ]] || continue
    OWNER="$(awk -F: '$3 == 848 {print $1}' "${file}")"
    [[ -z "${OWNER}" || "${OWNER}" == amethystora-safe-room ]] || fail "848 is ${OWNER}'s in ${file}"
done

# --- The room's unit -----------------------------------------------------------------------------------------------------------
for line in User=amethystora-safe-room PAMName=amethystora-safe-room BindsTo=amethystora-safe-room-service.service \
    "Conflicts=sleep.target shutdown.target" "Before=sleep.target shutdown.target" StandardOutput=null StandardError=null \
    ProtectSystem=strict ProtectHome=yes "InaccessiblePaths=-/run/media -/run/user -/mnt" NoNewPrivileges=yes CapabilityBoundingSet= \
    AmbientCapabilities= RestrictSUIDSGID=yes ProtectKernelTunables=yes ProtectControlGroups=yes LimitCORE=1 MemorySwapMax=0 UMask=0077 \
    PrivateIPC=yes KillSignal=SIGKILL TimeoutStopSec=30 \
    "ExecStopPost=+/usr/libexec/amethystora-safe-room-service release"; do
    has "${ROOM}" "${line}"
done
# Every filesystem it writes to is in memory, never in swap, and nothing in one can be run
for folder in /run/amethystora-safe-room-home /tmp /var/tmp /dev/shm; do
    MOUNT="$(grep "^TemporaryFileSystem=${folder}:" "${ROOM}")" || fail "${folder} is not the room's own"
    for option in nosuid nodev noexec noswap size=; do
        [[ ",${MOUNT#*:}," == *",${option}"* ]] || fail "${folder} is mounted without ${option}"
    done
done
[[ "$(grep -c '^ExecStopPost=' "${ROOM}")" == 1 ]] || fail "there is more than one way out"
if grep -qE '^(ReadWritePaths|BindPaths|LoadCredential|PassEnvironment|WantedBy)=' "${ROOM}"; then
    fail "the unit reaches out of the room, or starts by itself"
fi

# --- The service and its socket -----------------------------------------------------------------------------------------------
for line in ListenStream=/run/amethystora-safe-room/service.sock SocketMode=0666 SocketUser=root; do has "${SOCKET}" "${line}"; done
for line in NoNewPrivileges=yes PrivateNetwork=yes RestrictAddressFamilies=AF_UNIX MemoryDenyWriteExecute=yes RestrictNamespaces=yes \
    SystemCallFilter=@system-service StateDirectoryMode=0700 RuntimeDirectoryPreserve=yes OOMPolicy=continue LimitCORE=0; do has "${SERVICE}" "${line}"; done
grep -q '^\[Install\]' "${SERVICE}" "${ROOM}" "${CLEAR}" && fail "something of it starts with the computer"
for line in MemorySwapMax=0 CPUSchedulingPolicy=idle DynamicUser=yes OOMScoreAdjust=1000 Before=sleep.target; do has "${CLEAR}" "${line}"; done
# What the lines above say is what systemd reads
if [[ -x /usr/libexec/amethystora-safe-room-service ]]; then
    SAID="$(SYSTEMD_LOG_LEVEL=warning systemd-analyze verify --recursive-errors=no "${SERVICE}" "${CLEAR}" "${UNITS}/amethystora-safe-room@8.service" 2>&1 | grep -i 'safe-room' || true)"
    [[ -z "${SAID}" ]] || fail "systemd says: ${SAID}"
fi

# --- Its rights --------------------------------------------------------------------------------------------------------------
# First of all the rules, for every action, and for no other account
[[ "$(find /usr/share/polkit-1/rules.d /etc/polkit-1/rules.d -name '*.rules' -printf '%f\n' 2>/dev/null | LC_ALL=C sort | head -n 1)" == 00-amethystora-safe-room.rules ]] ||
    fail "a polkit rule is asked before the one that refuses the room"
python3 - "${RULE}" <<'PY' || fail "the polkit rule does not refuse the room everything"
import re, sys
text = re.sub(r"^//.*$", "", open(sys.argv[1]).read(), flags=re.M)
body = " ".join(text.split())
want = ('polkit.addRule(function (action, subject) { return subject.user == "amethystora-safe-room" '
        '? polkit.Result.NO : polkit.Result.NOT_HANDLED; });')
sys.exit(body != want)
PY
# BlueZ asks polkit nothing
python3 - /usr/share/dbus-1/system.d/org.amethystora.SafeRoom.conf <<'PY' || fail "the bus lets the room talk to BlueZ"
import sys, xml.etree.ElementTree as tree
rules = [(policy.attrib, [(rule.tag, rule.attrib) for rule in policy]) for policy in tree.parse(sys.argv[1]).getroot()]
sys.exit(rules != [({"user": "amethystora-safe-room"}, [("deny", {"send_destination": "org.bluez"})])])
PY
PAM=/usr/lib/pam.d/amethystora-safe-room
grep -qE '^auth +required +pam_deny.so$' "${PAM}" || fail "somebody could log in to the account"
grep -qE '^password +required +pam_deny.so$' "${PAM}" || fail "its password could be set"

# --- What runs in it ---------------------------------------------------------------------------------------------------------
test -x "${SESSION}" || fail "${SESSION} is not a program"
bash -n "${SESSION}"
# A bus with no folder of services starts nothing
if grep -qE '<(standard_session_servicedirs|servicedir|standard_system_servicedirs|include|includedir)' "${DATA}/bus.conf"; then
    fail "its bus starts services"
fi
grep -q -- '--no-x11' "${SESSION}" || fail "its compositor starts Xwayland"
# No program of the person's is told an address or a name by a command line, which every account reads
if grep -vE '^ *#' "${SESSION}" | grep -qE 'https?://|firefox'; then
    fail "the session's script names an address, or starts the browser itself"
fi
for setting in '"dom.security.https_only_mode", true' '"keyword.enabled", false' '"browser.search.suggest.enabled", false' \
    '"browser.safebrowsing.downloads.remote.enabled", false' '"full-screen-api.enabled", false' '"signon.rememberSignons", false' \
    '"xpinstall.enabled", false' '"security.certerror.hideAddException", true' '"browser.safebrowsing.allowOverride", false' \
    '"datareporting.policy.dataSubmissionEnabled", false' '"browser.download.useDownloadDir", true'; do
    has "${DATA}/user.js" "user_pref(${setting});"
done
# Nothing loosens Firefox's own sandbox
if grep -q 'security.sandbox' "${DATA}/user.js"; then fail "the browser's own sandbox is changed"; fi
[[ "$(grep -vcE '^(//.*|user_pref\("[A-Za-z0-9._-]+", ("[^"]*"|true|false|[0-9]+)\);|)$' "${DATA}/user.js")" == 0 ]] || fail "user.js has a line that is not a setting"

# --- The person's side ---------------------------------------------------------------------------------------------------------
grep -q '^safe-room MANAGER="":$' /usr/share/amethystora/just/security.just || fail "there is no ame security safe-room"
[[ "$(/usr/bin/amethystora-safe-room --help)" == *"wiped when you close it"* ]] || fail "its help says nothing"
if /usr/bin/amethystora-safe-room --inside 2>/dev/null; then fail "its panel starts outside a room"; fi
test -s /usr/share/amethystora/manual/safe-room.md || fail "it has no page in the manual"

# --- The programs, once the pinned apps layer has them (13-apps.sh) --------------------------------------------------------------
# 20-tests.sh holds that they are installed when the layer has them: CI runs this over the last published image too
if [[ ! -d "${CTX}/apps/safe-room" || ! -x /usr/libexec/amethystora-safe-room-service ]]; then
    echo "The safe room: its files are right, and its programs are not in this image yet"
    exit 0
fi
test -x /usr/libexec/amethystora-safe-room-clear || fail "amethystora-safe-room-clear is not installed"
test -s /usr/lib64/amethystora/libamethystora_safe_room.so || fail "the compositor's layout is not installed"
# Mutter's own are in a folder of its own, and are there already when it opens the layout
PRIVATE="$(find /usr/lib64 -maxdepth 1 -type d -name 'mutter-*')"
if LD_LIBRARY_PATH="${PRIVATE//$'\n'/:}" ldd /usr/lib64/amethystora/libamethystora_safe_room.so | grep 'not found'; then fail "the layout's libraries are not in the image"; fi
[[ "$(/usr/lib/amethystora-safe-room/amethystora-safe-room --version)" == "amethystora-safe-room "* ]] || fail "its window does not start"
# The packages layer has it from its own pin. Without it the panel offers no Save encrypted
test -x /usr/bin/7z || echo "::warning::7-Zip is not in the image: a safe room cannot save a file encrypted"
test -s /usr/lib/amethystora-safe-room/resources/app/locale/en.json || fail "the window's messages are not listed"
# The number in the unit, the account in the service and the paths of both are the same
grep -qF 'pub const ACCOUNT: &str = "amethystora-safe-room";' "${CTX}/apps/safe-room-service/src/wire.rs" || fail "the service looks for another account"
grep -qF 'pub const SOCKET: &str = "/run/amethystora-safe-room/service.sock";' "${CTX}/apps/safe-room-service/src/wire.rs" || fail "the programs look for another socket"
# The room reaches nothing that listens on this computer, and no device is let type for the keys it says it has
grep -qF '"IPAddressDeny=127.0.0.0/8 ::1/128"' "${CTX}/apps/safe-room-service/src/room.rs" || echo "::warning::The pinned apps let a safe room reach this computer's own services"
# An agent opens none, brings nothing in and takes nothing it read
grep -qF '"amethystora-safe-room"' "${CTX}/apps/agent-tools/src/never.rs" || fail "never.rs does not refuse it to an agent"
# The browser's folder of managers: addresses of our own list, encrypted
if grep -oE 'address: "[^"]*"' "${CTX}/apps/safe-room/src/managers.rs" | grep -qv 'address: "https://'; then fail "a manager's address is not https"; fi
echo "The safe room: ok"
