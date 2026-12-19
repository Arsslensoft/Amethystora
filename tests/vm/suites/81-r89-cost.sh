#!/usr/bin/bash
# What rounds 8 and 9 cost the shell at rest (plans/PLAN-ui-ideas-r8-r9-build.md, Performance), as 71-r7-cost.sh does for round 7:
# every new key of the two rounds off, then on, each measured on a fresh login after the same rest (R89_COST_IDLE seconds, 600 by
# default): the shell's memory, how often it wakes, the CPU it uses and the frames it draws while nothing happens, and how long it
# takes to start. "On" is held to "off" by 71's limits, and, with 81-r89-cost.baseline beside this file (71's last green medians,
# the maintainer's lab), to that baseline too. Only the maintainer raises a limit. A key whose schema or key the image does not have
# yet is skipped with a line, so the suite is green before the ideas land; with none installed it measures nothing.
# R89_COST_ROUNDS=N measures off and on N times each, alternating, and compares the medians (1 by default; the baseline is a median of 3).
# The lab renders in software, so frame times are the real machine's to check; memory and wakeups count here.
# vmlab-paths: @sf/usr/share/gnome-shell/extensions/amethystora-ui@*/* @sf/usr/lib/systemd/user/amethystora-* @sf/usr/share/glib-2.0/schemas/*
source "$(dirname "$0")/lib.sh"

# ---------------------------------------------------------------------------------------------------------------------------------
# r89-keys: THE KEYS OF ROUNDS 8 AND 9. A build agent adds its idea's key here, one line each, in idea order:
#     'SCHEMA KEY VALUE-ON [VALUE-OFF]'   # idea id
# VALUE-ON is the value that turns the idea on (with its other keys at their defaults); VALUE-OFF, in gsettings' syntax too, is
# needed unless VALUE-ON is `true` (then off is `false`). A value with spaces cannot be written here: give the idea a boolean.
R89_KEYS=(
    # 'org.gnome.shell.extensions.amethystora-ui.tiling example-key true'   # R8-NN (an example: delete nothing above, add below)
    'org.gnome.shell.extensions.amethystora-ui.appgrid plates true'   # R8-20
    'org.gnome.shell.extensions.amethystora-ui.pointer hide-typing true'   # R8-22
    'org.gnome.shell.extensions.amethystora-ui.pointer edges true'   # R8-08
    'org.gnome.shell.extensions.amethystora-ui.search actions true'   # R8-24
    'org.gnome.shell.extensions.amethystora-ui.hints short-way true'   # R8-12
    'org.gnome.shell.extensions.amethystora-ui.screenshot measure true'   # R9-13
    'org.gnome.shell.extensions.amethystora-ui.quit frozen-gentle true'   # R8-04
    'org.gnome.shell.extensions.amethystora-ui.quick app-outputs true'   # R8-10
    'org.gnome.shell.extensions.amethystora-ui.audio calls-to-headset true'   # R8-10 (offered)
    'org.gnome.shell.extensions.amethystora-ui.tools open-with-ask true'   # R8-13
    'org.gnome.shell.extensions.amethystora-ui.windows come-back true'   # R8-03
    'org.gnome.shell.extensions.amethystora-ui.pill just-dismissed true'   # R8-23
    'org.gnome.shell.extensions.amethystora-ui.pill quiet-ignored true'   # R8-14
    'org.gnome.shell.extensions.amethystora-ui.pill saved-where true'   # R8-15
    "org.gnome.shell.extensions.amethystora-ui.keys notification-mode ['<Super>apostrophe'] []"   # R9-12
    "org.gnome.shell.extensions.amethystora-ui.keys leader ['<Super>semicolon'] []"   # R9-07 (one key bound; the card exists only while open)
    "org.gnome.shell.extensions.amethystora-ui.windows drop-down-app ['org.gnome.Calculator.desktop'] []"   # R9-10 (offered: nothing is open until the key is pressed)
    "org.gnome.shell.extensions.amethystora-ui.keys look-up ['<Super><Alt>u'] []"   # R9-04 (one key bound; the helper runs only on the press)
    "org.gnome.desktop.input-sources xkb-options ['ctrl:swap_lalt_lctl_lwin'] []"   # R9-01 (one xkb option: nothing of ours runs, the keys are read by Mutter)
    'org.gnome.shell.extensions.amethystora-ui.setup history true'   # R8-17 (read by ame, not the shell: on costs the shell nothing)
    'org.gnome.shell.extensions.amethystora-ui.setup live true'      # R9-11 (one file monitor while on)
    'org.gnome.shell.extensions.amethystora-ui.tiling keep-typing-focus true'   # R8-01
    'org.gnome.shell.extensions.amethystora-ui.tiling learn-widths true'   # R8-02
    'org.gnome.shell.extensions.amethystora-ui.tiling fold-idle true'   # R8-25
    'org.gnome.shell.extensions.amethystora-ui.tiling back-after-jump true'   # R8-09
    'org.gnome.shell.extensions.amethystora-ui.tiling pairs true'   # R8-06 (nothing is paired in the lab: the key's idle cost only)
    'org.gnome.shell.extensions.amethystora-ui.tiling whole-strip true'   # R9-15
    'org.gnome.shell.extensions.amethystora-ui.tiling wallpaper-drift true'   # R9-16
    'org.gnome.shell.extensions.amethystora-ui.tiling carry-drift true'   # R8-05
    'org.gnome.shell.extensions.amethystora-ui.tiling rest-hidden true'   # R8-19 (rest-apps is empty and the VM is on mains: the switch's idle cost only; the rest itself is measured on a real machine)
    'org.gnome.shell.extensions.amethystora-ui.desks screen-sizes true'   # R8-07 (the lab has one virtual screen: the key's idle cost only; a connected screen's card is the real machine's)
    'org.gnome.shell.extensions.amethystora-ui.quit unsaved-shutdown true'   # R8-21 (nothing exists while the dialog is closed: one signal)
    'org.gnome.shell.extensions.amethystora-ui.tools share-sheet true'   # R9-05 (one exported D-Bus method while on; nothing between sheets)
    'org.gnome.shell.extensions.amethystora-ui.screenshot howto true'   # R9-06 (wraps the bar's start and stop of a recording; nothing runs between recordings)
    'org.gnome.shell.extensions.amethystora-ui.pill plugged true'   # R8-18 (one GUdev client on input and video4linux while on; nothing between plugs)
)
# ---------------------------------------------------------------------------------------------------------------------------------

IDLE="${R89_COST_IDLE:-600}"
ROUNDS="${R89_COST_ROUNDS:-1}"
BASELINE="$(dirname "$0")/81-r89-cost.baseline"
NAMES=(shell_start_ms shell_rss_mb shell_wakeups_per_min shell_ticks_per_min shell_frames_per_min shell_rss_after_idle_mb)

ev() {
    user_bus gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell --method org.gnome.Shell.Eval "$1" |
        sed -E -e "s/^\(true, '(.*)'\)\$/\1/" -e 's/^"(.*)"$/\1/'
}
field() { awk -v k="$2" '$1 == k { print $2 }' "$1"; }

if ! wait_for 90 has_session; then
    systemctl restart gdm
    if ! wait_for 120 has_session; then
        skip "no session for ${TEST_USER} (10-account.sh)"
        finish
    fi
fi

# The keys this image has; the others are said and left out
SCHEMAS=() KEYS=() ONS=() OFFS=()
for line in "${R89_KEYS[@]}"; do
    read -r schema key on off extra <<<"${line}"
    if [[ -z "${on}" || -n "${extra}" ]]; then
        not_ok "r89-keys line '${line}' is SCHEMA KEY VALUE-ON [VALUE-OFF]"
        continue
    fi
    if [[ -z "${off}" ]]; then
        if [[ "${on}" != true ]]; then
            not_ok "r89-keys line '${line}' needs a VALUE-OFF (VALUE-ON is not true)"
            continue
        fi
        off=false
    fi
    if ! user_bus gsettings list-keys "${schema}" 2>/dev/null | grep -qxF "${key}"; then
        skip "${schema} ${key}: not in this image yet"
        continue
    fi
    SCHEMAS+=("${schema}") KEYS+=("${key}") ONS+=("${on}") OFFS+=("${off}")
done
if ((${#KEYS[@]} == 0)); then
    skip "no key of rounds 8 and 9 is in this image yet: nothing to measure"
    finish
fi
echo "# measuring ${#KEYS[@]} keys: ${KEYS[*]}"

# The lab's Eval (as 71 and 13), for the frame count
EXT="/var/home/${TEST_USER}/.local/share/gnome-shell/extensions/vmlab-eval@lab"
install -d -o "${TEST_USER}" -g "${TEST_USER}" "${EXT}"
printf '{"uuid": "vmlab-eval@lab", "name": "VM lab", "description": "The lab'"'"'s Eval", "shell-version": ["49", "50", "51"]}\n' >"${EXT}/metadata.json"
printf 'export default class { enable() { global.context.unsafe_mode = true; } disable() {} }\n' >"${EXT}/extension.js"
chown -R "${TEST_USER}:" "${EXT}"
enabled="$(user_bus gsettings get org.gnome.shell enabled-extensions)"
[[ ${enabled} == *vmlab-eval@lab* ]] || user_bus gsettings set org.gnome.shell enabled-extensions "${enabled%]*}, 'vmlab-eval@lab']"

set_keys() {
    local i value
    for i in "${!KEYS[@]}"; do
        if [[ "$1" == on ]]; then value="${ONS[i]}"; else value="${OFFS[i]}"; fi
        user_bus gsettings set "${SCHEMAS[i]}" "${KEYS[i]}" "${value}" ||
            not_ok "${SCHEMAS[i]} ${KEYS[i]} could be set to ${value}"
    done
}

# One measurement on a fresh login, its numbers appended to the file $1
measure() {
    local out="$1" unit pid started ready ctx0 ticks0 ctx1 ticks1 frames
    record() { echo "# cost ${phase} $1 $2"; printf '%s %s\n' "$1" "$2" >>"${out}"; }
    loginctl unlock-sessions
    systemctl restart gdm
    eval_ready() { [[ "$(ev "typeof global.stage")" == object ]]; }
    # GDM 51 now and then shows its greeter instead of signing the account in again: once more (as live.mjs does)
    if ! wait_for 90 eval_ready; then
        systemctl restart gdm
        if ! wait_for 120 eval_ready; then
            not_ok "the session came back with the lab's Eval (${phase})"
            return 1
        fi
    fi
    # GNOME 51's unit is @user, GNOME 50's @wayland
    for unit in org.gnome.Shell@user.service org.gnome.Shell@wayland.service; do
        pid="$(user_systemctl show "${unit}" -p MainPID --value)"
        [[ -n "${pid}" && "${pid}" != 0 ]] && break
    done
    if [[ -z "${pid}" || "${pid}" == 0 ]]; then
        not_ok "GNOME Shell's process is known (${phase})"
        return 1
    fi
    started="$(user_systemctl show "${unit}" -p InactiveExitTimestampMonotonic --value)"
    ready="$(user_systemctl show "${unit}" -p ActiveEnterTimestampMonotonic --value)"
    [[ "${ready:-0}" -gt "${started:-0}" ]] && record shell_start_ms "$(((ready - started) / 1000))"
    # Let the login's work settle before anything is measured
    sleep 60
    ctx() { awk '/^(non)?voluntary_ctxt_switches/ { n += $2 } END { print n }' "/proc/${pid}/status"; }
    ticks() { awk '{ print $14 + $15 }' "/proc/${pid}/stat"; }
    record shell_rss_mb "$(awk '/^VmRSS/ { print int($2 / 1024) }' "/proc/${pid}/status")"
    ev "global.__r89cost = {frames: 0}; global.__r89cost.id = global.stage.connect('after-paint', () => { global.__r89cost.frames++; }); 0" >/dev/null
    ctx0="$(ctx)" ticks0="$(ticks)"
    sleep "${IDLE}"
    ctx1="$(ctx)" ticks1="$(ticks)"
    frames="$(ev "global.stage.disconnect(global.__r89cost.id); global.__r89cost.frames")"
    record shell_wakeups_per_min "$(((ctx1 - ctx0) * 60 / IDLE))"
    record shell_ticks_per_min "$(((ticks1 - ticks0) * 60 / IDLE))"
    [[ "${frames}" =~ ^[0-9]+$ ]] && record shell_frames_per_min "$((frames * 60 / IDLE))"
    record shell_rss_after_idle_mb "$(awk '/^VmRSS/ { print int($2 / 1024) }' "/proc/${pid}/status")"
    check "the shell did not restart while it was measured (${phase})" test "$(user_systemctl show "${unit}" -p MainPID --value)" == "${pid}"
}

# The median of each number over the rounds, as NAME VALUE lines
medians() {
    local name
    for name in "${NAMES[@]}"; do
        awk -v k="${name}" '$1 == k { v[n++] = $2 } END { if (!n) exit; asort(v); print k, v[int((n + 1) / 2)] }' "$1"
    done
}

OFF_RAW="$(mktemp)" ON_RAW="$(mktemp)" OFF="$(mktemp)" ON="$(mktemp)"
for ((round = 1; round <= ROUNDS; round++)); do
    phase=off; set_keys off; measure "${OFF_RAW}"
    phase=on; set_keys on; measure "${ON_RAW}"
done
medians "${OFF_RAW}" >"${OFF}"
medians "${ON_RAW}" >"${ON}"
# The image's defaults again for the suites after this one
for i in "${!KEYS[@]}"; do user_bus gsettings reset "${SCHEMAS[i]}" "${KEYS[i]}"; done

# NOW within EXTRA of BASE, for NAME (labels say against what)
within() {
    local against="$1" basefile="$2" name="$3" extra="$4" base now
    base="$(field "${basefile}" "${name}")" now="$(field "${ON}" "${name}")"
    if [[ -z "${base}" || -z "${now}" ]]; then
        skip "${name} (on against ${against}): no number to compare (${against}: ${base:-none}, on: ${now:-none})"
    elif ((now <= base + extra)); then
        ok "${name}: on ${now}, within ${extra} of ${against}'s ${base}"
    else
        not_ok "${name}: on ${now}, more than ${extra} above ${against}'s ${base}"
    fi
}
# 71's limits. One run decides little on a busy lab (71: 14 MB and 47 wakeups a minute between two runs of the same code on a loaded
# host); off and on here are measured on the same machine one after the other, which is the comparison that holds on any lab
limits() {
    within "$1" "$2" shell_rss_mb 15
    within "$1" "$2" shell_start_ms 100
    within "$1" "$2" shell_wakeups_per_min 6
    within "$1" "$2" shell_ticks_per_min 3
    within "$1" "$2" shell_frames_per_min 1
}
limits off "${OFF}"
if [[ ! -s "${BASELINE}" ]]; then
    skip "no baseline beside this suite: on is held to off alone"
elif [[ -n "${VMLAB_RECORD_ONLY:-}" ]]; then
    # The baseline is the numbers of the maintainer's own lab, which only the maintainer raises; another machine's are not comparable
    skip "this machine is not the baseline's (VMLAB_RECORD_ONLY): on is held to off alone"
else
    limits "the baseline" "${BASELINE}"
fi
rm -f "${OFF_RAW}" "${ON_RAW}" "${OFF}" "${ON}"
finish
