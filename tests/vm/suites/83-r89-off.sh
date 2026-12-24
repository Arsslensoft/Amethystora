#!/usr/bin/bash
# Off is off, for every new key of rounds 8 and 9 (plans/PLAN-ui-ideas-r8-r9-build.md, Tests of the constraints), as 38-off-is-off.sh holds the
# security features to it: with the key off nothing of the idea exists. 38 reads units and the kernel's audit; these ideas live in the shell,
# so what is read here is what can be seen of a process from outside it, on the session's own side:
#   - processes of the account (by name, counted), and the units of the user's manager and the system's timers, paths and sockets (by state);
#   - the bus: the names anyone owns, and the match rules (the signals it asked to hear) of GNOME Shell's own connection (the broker's
#     org.freedesktop.DBus.Debug.Stats GetAllMatchRules);
#   - watches: the inotify watches GNOME Shell holds, counted from /proc.
# The keys are those of 81-r89-cost.sh's `R89_KEYS` (read from that file: one list, which a build agent adds a line to). First every key off
# and the session started afresh, which is what the machine looks like with the rounds' ideas off; read twice, a few seconds apart, to know what
# changes by itself (an app's helper, an index) and leave that out. Then, key by key: on, then off again, and the picture is the afresh one: nothing
# the idea made is left, which is also what a module that is turned off and does not clean up fails. A timer or a signal inside the shell
# itself (GLib's, GObject's) is not seen from outside: 81 holds the shell's wakeups to the keys' off, and a part of the pill that has a state() must
# say it is not there (R8-23 and R8-15) while it is off. Each picture also says what the key added, as a line starting with #, so that
# a key that adds nothing to what is seen is noticed. R8-15's and R9-11's file monitors are asked of the parts that hold them (GLib keeps one kernel
# watch for a folder, so the watch count of the shell may not move for them). Each key is compared with a picture taken just before it, and the unique
# names of match rules, a timer's state and the settings service's own process are left out.
# A key whose schema or key the image does not have yet is skipped with a line, as 81 does.
# vmlab-paths: @ui/extension.js @ui/modules/*.js @ui/modules/pill/* @ui/modules/lib/* @ui/schemas/* tests/vm/suites/81-r89-cost.sh
source "$(dirname "$0")/lib.sh"

UUID=amethystora-ui@arsslensoft.github.io
SCHEMA=org.gnome.shell.extensions.amethystora-ui
HOME_DIR="/var/home/${TEST_USER}"
HERE="$(dirname "$(readlink -f "$0")")"
WORK=/run/vmlab-83
UI="Main.extensionManager.lookup('${UUID}').stateObj.modules"
P="${UI}.get('pill')"
# What the lab's own commands are, which every picture shows alike and none belongs to an idea, and GNOME's image loaders
# (glycin, each in a bwrap), which come and go with every picture the desktop draws
PROBES='^(ps|sort|uniq|awk|sed|cat|grep|busctl|gdbus|gsettings|runuser|env|bash|sh|jq|systemctl|journalctl|dconf|dconf-service|sleep|timeout|xargs|find|head|tr|wc|comm|diff|python3|bwrap|glycin-[a-z-]*)$'
SETTLE="${R89_OFF_SETTLE:-3}"

ev() {
    # The answer is read as GLib writes it: a quote or an apostrophe in the shell's words (a notification's name) is escaped twice
    user_bus gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell --method org.gnome.Shell.Eval "$1" 2>/dev/null |
        python3 -c 'import json, sys
from gi.repository import GLib
done, answer = GLib.Variant.parse(None, sys.stdin.read().strip() or "(false, \"\")", None, None)
if not done:
    sys.exit(1)
try:
    answer = json.loads(answer)
except ValueError:
    pass
print(answer if isinstance(answer, str) else json.dumps(answer))' 2>/dev/null
}
pst() { ev "JSON.stringify(${P}.state())" | jq -r "$1" 2>/dev/null; }

# The keys, from 81's own block: a build agent adds a line there, once
eval "$(sed -n '/^R89_KEYS=(/,/^)/p' "${HERE}/81-r89-cost.sh")"
if ((${#R89_KEYS[@]} == 0)); then
    not_ok "81-r89-cost.sh's list of keys (R89_KEYS) could not be read"
    finish
fi
if ! wait_for 90 has_session; then
    systemctl restart gdm
    if ! wait_for 120 has_session; then
        skip "no session for ${TEST_USER} (10-account.sh)"
        finish
    fi
fi
SCHEMAS=() KEYS=() ONS=() OFFS=()
for line in "${R89_KEYS[@]}"; do
    read -r schema key on off extra <<<"${line}"
    if [[ -z "${on}" || -n "${extra}" ]]; then
        not_ok "r89-keys line '${line}' is SCHEMA KEY VALUE-ON [VALUE-OFF]"
        continue
    fi
    if [[ -z "${off}" ]]; then
        [[ "${on}" == true ]] || { not_ok "r89-keys line '${line}' needs a VALUE-OFF (VALUE-ON is not true)"; continue; }
        off=false
    fi
    if ! user_bus gsettings list-keys "${schema}" 2>/dev/null | grep -qxF "${key}"; then
        skip "${schema##*.} ${key}: not in this image yet"
        continue
    fi
    SCHEMAS+=("${schema}") KEYS+=("${key}") ONS+=("${on}") OFFS+=("${off}")
done
if ((${#KEYS[@]} == 0)); then
    skip "no key of rounds 8 and 9 is in this image yet: nothing to hold to off"
    finish
fi
echo "# ${#KEYS[@]} keys: ${KEYS[*]}"

# The lab's Eval (81's)
EXT="${HOME_DIR}/.local/share/gnome-shell/extensions/vmlab-eval@lab"
install -d -o "${TEST_USER}" -g "${TEST_USER}" "${EXT}"
printf '{"uuid": "vmlab-eval@lab", "name": "VM lab", "description": "The lab'"'"'s Eval", "shell-version": ["49", "50", "51"]}\n' >"${EXT}/metadata.json"
printf 'export default class { enable() { global.context.unsafe_mode = true; } disable() {} }\n' >"${EXT}/extension.js"
chown -R "${TEST_USER}:" "${EXT}"
enabled="$(user_bus gsettings get org.gnome.shell enabled-extensions)"
[[ ${enabled} == *vmlab-eval@lab* ]] || user_bus gsettings set org.gnome.shell enabled-extensions "${enabled%]*}, 'vmlab-eval@lab']"

set_key() {
    local i="$1" state="$2" value
    if [[ "${state}" == on ]]; then value="${ONS[i]}"; else value="${OFFS[i]}"; fi
    user_bus gsettings set "${SCHEMAS[i]}" "${KEYS[i]}" "${value}" || not_ok "${SCHEMAS[i]##*.} ${KEYS[i]} could be set to ${value}"
}
# Each key as it was (the dconf value, or none: reset), not the image's default: what an earlier suite set is put back
as_tester() { user_bus env HOME="${HOME_DIR}" USER="${TEST_USER}" LOGNAME="${TEST_USER}" "$@"; }
dpath() { local s="${SCHEMAS[$1]}"; echo "/${s//.//}/${KEYS[$1]}"; }
declare -a ORIG=()
for i in "${!KEYS[@]}"; do ORIG[i]="$(as_tester dconf read "$(dpath "${i}")")"; done
restore() {
    local i
    for i in "${!KEYS[@]}"; do
        if [[ -z "${ORIG[i]}" ]]; then user_bus gsettings reset "${SCHEMAS[i]}" "${KEYS[i]}"; else as_tester dconf write "$(dpath "${i}")" "${ORIG[i]}"; fi
    done
    rm -rf "${WORK}"
}
trap restore EXIT
install -d -m 0700 "${WORK}"

# --- What can be seen from outside -----------------------------------------------------------------------------------------
shell_pid() { pgrep -u "${TEST_USER}" -x gnome-shell | head -n 1; }
shell_owner() {
    user_bus busctl --user --json=short call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus GetNameOwner s org.gnome.Shell 2>/dev/null |
        jq -r '.data[0]'
}
# KIND|NAME|VALUE, one line each, in order
picture() {
    local pid owner
    pid="$(shell_pid)"
    owner="$(shell_owner)"
    ps -u "${TEST_USER}" -o comm= --no-headers | grep -Ev "${PROBES}" | sort | uniq -c | awk '{ n = $1; $1 = ""; sub(/^ /, ""); print "process|" $0 "|" n }'
    # A timer by its name alone (whether it is waiting or has just run is the clock's), a path or a socket by its state too (that is what it watches)
    user_systemctl list-units --type=timer,path,socket --all --plain --no-legend 2>/dev/null | awk '{ print "unit|" $1 "|" ($1 ~ /\.timer$/ ? "" : $3 "/" $4) }'
    systemctl list-units --type=timer --all --plain --no-legend 2>/dev/null | awk '{ print "timer|" $1 "|" }'
    # A name that is owned, or only activatable (PID -): a name that gets owned is seen
    user_bus busctl --user list --no-legend 2>/dev/null | awk '$1 !~ /^:/ { print "bus|" $1 "|" ($2 == "-" ? "activatable" : "owned") }'
    if [[ -n "${owner}" && "${owner}" != null ]]; then
        user_bus busctl --user --json=short call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus.Debug.Stats GetAllMatchRules 2>/dev/null |
            jq -r --arg o "${owner}" '.data[0][$o][]? | "signal|" + . + "|"' | sed -E "s/':1\.[0-9]+'/':1.N'/g"
    fi
    [[ -n "${pid}" ]] && echo "watch|inotify|$(cat /proc/"${pid}"/fdinfo/* 2>/dev/null | grep -c '^inotify')"
}
# Lines of the second picture that the first lacks, and the first's that the second lacks (+ and -), the noise left out
difference() {
    {
        comm -13 <(sort "$1") <(sort "$2") | grep -Fvf "${WORK}/noise" | sed 's/^/+ /'
        comm -23 <(sort "$1") <(sort "$2") | grep -Fvf "${WORK}/noise" | sed 's/^/- /'
    }
}

# What is left behind: of a difference, not a process or a bus name that has gone since (an app's search provider ends by
# itself), nor a process there are fewer of, nor dconf's name, which the gsettings of this suite wakes
left_behind() {
    awk '{ split(substr($0, 3), part, "|"); kind = part[1]; name = kind "|" part[2]; line[NR] = $0; sign[NR] = substr($0, 1, 1); key[NR] = name; of[NR] = kind; n[NR] = part[3] }
        sign[NR] == "-" && (kind == "process" || kind == "bus") { before[name] = part[3] }
        END { for (i = 1; i <= NR; i++) {
            if (key[i] == "bus|ca.desrt.dconf") continue
            if (sign[i] == "-" && (of[i] == "process" || of[i] == "bus")) continue
            if (sign[i] == "+" && of[i] == "process" && (key[i] in before) && n[i] + 0 <= before[key[i]] + 0) continue
            if (sign[i] == "+" && of[i] == "bus" && n[i] == "activatable" && before[key[i]] == "owned") continue
            print line[i] } }'
}

# --- Every key off, a session started afresh ----------------------------------------------------------------------------------
for i in "${!KEYS[@]}"; do set_key "${i}" off; done
loginctl unlock-sessions
systemctl restart gdm
pill_ready() { [[ "$(ev "typeof ${P}?.state")" == function ]]; }
if ! wait_for 240 has_session || ! wait_for 120 pill_ready; then
    # The first restart is where the lab's Eval is found: once more, as 81 does
    systemctl restart gdm
    if ! wait_for 240 has_session || ! wait_for 120 pill_ready; then
        not_ok "the pill module did not start in the session"
        finish
    fi
fi
# The login's own work settles a little first (what still changes after it is the noise measured below)
sleep 10
picture >"${WORK}/off-a"
sleep 8
picture >"${WORK}/off-b"
# What changes by itself, by kind and name: left out of every comparison below
comm -3 <(sort "${WORK}/off-a") <(sort "${WORK}/off-b") | sed 's/^\t//' | awk -F'|' '{ print $1 "|" $2 "|" }' | sort -u >"${WORK}/noise"
echo "# with every key off: $(wc -l <"${WORK}/off-b") things seen, $(wc -l <"${WORK}/noise") of them change by themselves"
if grep -q '^signal|' "${WORK}/off-b"; then
    ok "the shell's match rules can be read (the signals it listens for): $(grep -c '^signal|' "${WORK}/off-b") of them"
else
    skip "signals: this bus broker does not list the shell's match rules (org.freedesktop.DBus.Debug.Stats GetAllMatchRules), so they are not compared"
fi
[[ "$(grep -c '^watch|' "${WORK}/off-b")" == 1 ]] && ok "the shell's inotify watches can be counted ($(sed -n 's/^watch|inotify|//p' "${WORK}/off-b"))" || skip "watches: the shell's inotify watches could not be counted"
# What the ideas have no business making with their keys off, whatever else changes by itself
helpers="$(ps -u "${TEST_USER}" -o args= --no-headers | grep -E '(^|/)(smbd|avahi-publish)( |$)|amethystora-(move-in-share|share|record|dictionary)' || true)"
[[ -z "${helpers}" ]] && ok "no helper of an idea runs with the keys off" || not_ok "a helper of an idea runs with the keys off" "${helpers}"
# The share sheet (R9-05) is an object the shell exports at /org/amethystora/UI/Share only while it is on, never a bus name of its own
if user_bus gdbus introspect --session --dest org.gnome.Shell --object-path /org/amethystora/UI/Share 2>/dev/null | grep -qF 'interface org.amethystora.UI.Share'; then
    not_ok "the shell exports the share sheet's object with the keys off"
else
    ok "the shell exports no object for the share sheet with the keys off"
fi
# The parts of the pill that say they are there (state() is null when they are not)
for entry in "dismissed just-dismissed" "saved saved-where"; do
    read -r part key <<<"${entry}"
    printf '%s\n' "${KEYS[@]}" | grep -qxF "${key}" || continue
    [[ "$(pst ".${part}")" == null ]] && ok "the pill's ${part} part is not there with ${key} off" || not_ok "the pill's ${part} part is there with ${key} off" "$(pst ".${part}")"
done

# --- Key by key: on, then off again -------------------------------------------------------------------------------------------
# Each key is compared with a picture of its own, taken just before it was turned on: what changes on a slower clock than the noise's (a timer that
# fired, a notification's match rule) is then not the key's
for i in "${!KEYS[@]}"; do
    name="${SCHEMAS[i]##*.} ${KEYS[i]}"
    picture >"${WORK}/ref"
    set_key "${i}" on
    sleep "${SETTLE}"
    picture >"${WORK}/on"
    added="$(difference "${WORK}/ref" "${WORK}/on")"
    echo "# ${name} on: +$(grep -c '^+' <<<"${added}") -$(grep -c '^-' <<<"${added}")"
    head -n 6 <<<"${added}" | grep -v '^$' | sed 's/^/#   /' || true
    # What GLib shares is not counted: one kernel watch serves every monitor of a folder, so a file monitor may add none. The part is asked
    case "${KEYS[i]}" in
        saved-where)
            [[ "$(pst '.saved.lists // 0')" -ge 1 ]] && ok "${name}: on, the pill watches a recent-files list" || not_ok "${name}: on, the pill watches no recent-files list" "$(pst '.saved')"
            ;;
        live)
            [[ "$(ev "!!${UI}.get('setuplive')?._monitor")" == true ]] && ok "${name}: on, the setup file is watched" || not_ok "${name}: on, nothing watches the setup file"
            ;;
    esac
    set_key "${i}" off
    sleep "${SETTLE}"
    case "${KEYS[i]}" in
        saved-where) [[ "$(pst '.saved')" == null ]] && ok "${name}: off again, the pill's part is gone" || not_ok "${name}: off again, the pill's part is still there" ;;
        live) [[ "$(ev "!!${UI}.get('setuplive')?._monitor")" == false ]] && ok "${name}: off again, nothing watches the setup file" || not_ok "${name}: off again, the setup file is still watched" ;;
    esac
    picture >"${WORK}/back"
    left="$(difference "${WORK}/ref" "${WORK}/back" | left_behind)"
    if [[ -n "${left}" ]]; then
        # Once more, a little later: an app's own helper may have started meanwhile
        sleep 5
        picture >"${WORK}/back"
        left="$(difference "${WORK}/ref" "${WORK}/back" | left_behind)"
    fi
    if [[ -z "${left}" ]]; then
        ok "${name}: off again leaves no process, timer, bus name, signal or watch of it"
    else
        not_ok "${name}: off again leaves something that was not there with it off" "${left}"
    fi
done
finish
