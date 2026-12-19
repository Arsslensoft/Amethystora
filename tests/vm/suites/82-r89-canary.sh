#!/usr/bin/bash
# Nothing of what rounds 8 and 9 hold in memory, or keep as plain counts, is anywhere it should not be (plans/PLAN-ui-ideas-r8-r9-build.md,
# Tests of the constraints: Canary), as 91-clipboard.sh looks for what it sealed. Each idea is given a string nobody else holds and
# driven as a person drives it, in the test account's session, asked of GNOME Shell through the lab's Eval:
#   R8-23 Just dismissed   a notification closed as the calendar's x closes it
#   R9-12 Notifications from the keyboard   Super+', then Delete on the card
#   R8-15 Saved, and where   a file saved in Documents, and the bookmark an app's recent-files list gets for it (written as GLib does: a
#                          new list renamed over the old one)
#   R9-11 Edit it as text, see it at once   the setup file saved with the string as a value it refuses
#   R9-04 Look it up   the string as the selected word, Super+Alt+U
#   R8-17 Settings with a past   a real `ame` run (with a stand-in `just` first in its PATH, which writes the settings: a number the
#                          history keeps, a workspace name and a shortcut's command it never does, both holding the string)
#   R9-13 Measure   canary-steps.md: a window of one colour, the ruler from search, by a drag, and from Print; no picture of the screen
#                          anywhere, no line of the journal over 2000 characters, the shell's memory back within 60 MB
# Then, once: the home, /var, /tmp, /run/user/UID and the newest snapshot of the home (taken now, where the machine has the hourly
# snapshots) are searched for the strings, the journal too; the first four are one `find -cnewer` and one `grep -F -f` over what
# changed since the suite began, not a walk of the disk. What may hold a string is named below (the saved file's own name is in the
# apps' recent-files lists and their search index, and nowhere of Amethystora's). R8-17's state folder is searched on its own, too.
# An idea whose key or schema the image does not have yet is skipped with a line; with none installed the suite measures nothing.
# No string is ever on a command line or printed (a unit's description and the audit log would keep it): each is in a file of the
# suite's own folder, /run/vmlab-82, which is not searched, and the scripts read it from there.
# vmlab-paths: @ui/modules/pill.js @ui/modules/pill/* @ui/modules/lib/* @ui/modules/keys.js @ui/modules/setuplive* @ui/modules/screenshot* @ui/modules/search/* @ui/schemas/* @sf/usr/bin/ame @sf/usr/libexec/amethystora-settings-history @sf/usr/libexec/amethystora-setup @sf/*just/setup.just @sf/*just/desktop.just tests/vm/suites/keys.py
source "$(dirname "$0")/lib.sh"

UUID=amethystora-ui@arsslensoft.github.io
SCHEMA=org.gnome.shell.extensions.amethystora-ui
HOME_DIR="/var/home/${TEST_USER}"
UID_T="$(id -u "${TEST_USER}")"
WORK=/run/vmlab-82
MARK="${WORK}/start"
PATTERNS="${WORK}/patterns"
SNAPSHOTS=/var/home/.snapshots
HERE="$(dirname "$(readlink -f "$0")")"
UI="Main.extensionManager.lookup('${UUID}').stateObj.modules"
P="${UI}.get('pill')"
SHOT="${UI}.get('screenshot')"
RUN="$(date +%s)${RANDOM}"
SINCE="$(date '+%Y-%m-%d %H:%M:%S')"
# What the colour of R9-13's window is, as pixels (BGRA and RGBA), sixteen in a row
PIXELS='(\x13\xa9\xc3\xff){16}|(\xc3\xa9\x13\xff){16}'

# canary ID: the string for an idea (never printed, never an argument)
canary() { echo "vlcnry-${1}-${RUN}"; }
same() { if [[ "$2" == "$3" ]]; then ok "$1"; else not_ok "$1" "expected: $3" "found: $2"; fi; }

# Eval's answer: a string as it is, a number or boolean as JSON; false and nothing when it threw
ev() {
    local out
    out="$(user_bus gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell --method org.gnome.Shell.Eval "$1" 2>/dev/null)" || return 1
    [[ "${out}" == "(true, '"* ]] || return 1
    out="${out#\(true, \'}"
    out="${out%\'\)}"
    [[ "${out}" == \"*\" ]] && out="${out:1:-1}"
    printf '%s\n' "${out//\\\"/\"}"
}
# One field of the pill's state, by a jq filter (null when the part is not there)
pst() { ev "JSON.stringify(${P}.state())" | jq -r "$1" 2>/dev/null; }
as_tester() { user_bus env HOME="${HOME_DIR}" USER="${TEST_USER}" LOGNAME="${TEST_USER}" XDG_STATE_HOME="${HOME_DIR}/.local/state" "$@"; }
keys() { python3 "${HERE}/keys.py" "$@" >/dev/null 2>&1; }
have() { user_bus gsettings list-keys "${SCHEMA}.$1" 2>/dev/null | grep -qxF "$2"; }
listed() { ev "Main.messageTray.getSources().flatMap(s => s.notifications.map(n => n.title)).join('|')"; }
# What a diagnostic may say of a string: never the string
scrub() { sed -E 's/vlcnry-[a-z0-9-]+/<canary>/g'; }

# Keys are put back as they were: the dconf value, or none (reset)
declare -A ORIG=()
dpath() { echo "/org/gnome/shell/extensions/amethystora-ui/$1/$2"; }
setkey() {
    local mod="$1" key="$2" value="$3"
    [[ -n "${ORIG[${mod} ${key}]+set}" ]] || ORIG["${mod} ${key}"]="$(as_tester dconf read "$(dpath "${mod}" "${key}")")"
    user_bus gsettings set "${SCHEMA}.${mod}" "${key}" "${value}"
}
restore_keys() {
    local k mod key
    for k in "${!ORIG[@]}"; do
        read -r mod key <<<"${k}"
        if [[ -z "${ORIG[${k}]}" ]]; then
            user_bus gsettings reset "${SCHEMA}.${mod}" "${key}"
        else
            as_tester dconf write "$(dpath "${mod}" "${key}")" "${ORIG[${k}]}"
        fi
    done
}

# ---------------------------------------------------------------------------------------------------------------------------
# What this image has; the others are said and left out
if ! wait_for 90 has_session; then
    systemctl restart gdm
    if ! wait_for 120 has_session; then
        skip "no session for ${TEST_USER} (10-account.sh)"
        finish
    fi
fi
WANT=()
have pill just-dismissed && WANT+=(r8-23) || skip "R8-23 Just dismissed: the pill's just-dismissed key is not in this image yet"
have pill saved-where && WANT+=(r8-15) || skip "R8-15 Saved, and where: the pill's saved-where key is not in this image yet"
have keys notification-mode && WANT+=(r9-12) || skip "R9-12 Notifications from the keyboard: the keys schema's notification-mode is not in this image yet"
if have setup live && [[ -x /usr/libexec/amethystora-setup ]]; then WANT+=(r9-11); else skip "R9-11 Edit it as text: the setup schema's live key is not in this image yet"; fi
if have setup history && [[ -x /usr/libexec/amethystora-settings-history ]]; then WANT+=(r8-17); else skip "R8-17 Settings with a past: the setup schema's history key (or its helper) is not in this image yet"; fi
have screenshot measure && WANT+=(r9-13) || skip "R9-13 Measure: the screenshot schema's measure key is not in this image yet"
# R9-04 (the dictionary): the key bound to Super+Alt+U, wherever the keys group put it
DICT="$(user_bus gsettings list-recursively 2>/dev/null | awk -v p="${SCHEMA}" 'index($1, p ".") == 1 && tolower($0) ~ /<super><alt>u/ { print $1 " " $2; exit }')"
[[ -n "${DICT}" ]] && WANT+=(r9-04) || skip "R9-04 Look it up: no key of Amethystora UI is bound to Super+Alt+U in this image yet"
if ((${#WANT[@]} == 0)); then
    skip "no idea of the canary test is in this image yet: nothing to look for"
    finish
fi
echo "# canary for: ${WANT[*]}"
wants() { [[ " ${WANT[*]} " == *" $1 "* ]]; }

install -d -m 0755 "${WORK}" "${WORK}/bin"
: >"${MARK}"
for id in "${WANT[@]}"; do [[ "${id}" == r9-13 ]] || canary "${id}"; done >"${PATTERNS}"
chmod 0644 "${PATTERNS}"

# The lab's Eval, as 81 and 18 open it
EXT="${HOME_DIR}/.local/share/gnome-shell/extensions/vmlab-eval@lab"
install -d -o "${TEST_USER}" -g "${TEST_USER}" "${EXT}"
printf '{"uuid": "vmlab-eval@lab", "name": "VM lab", "description": "The lab'"'"'s Eval", "shell-version": ["49", "50", "51"]}\n' >"${EXT}/metadata.json"
printf 'export default class { enable() { global.context.unsafe_mode = true; } disable() {} }\n' >"${EXT}/extension.js"
chown -R "${TEST_USER}:" "${EXT}"
enabled="$(user_bus gsettings get org.gnome.shell enabled-extensions)"
[[ ${enabled} == *vmlab-eval@lab* ]] || user_bus gsettings set org.gnome.shell enabled-extensions "${enabled%]*}, 'vmlab-eval@lab']"
pill_ready() { [[ "$(ev "typeof ${P}?.state")" == function ]]; }
if ! wait_for 20 pill_ready; then
    loginctl unlock-sessions
    systemctl restart gdm
    if ! wait_for 240 has_session || ! wait_for 120 pill_ready; then
        not_ok "the pill module did not start in the session"
        finish
    fi
fi
sleep 5
ev "Main.overview.hide(); 'hidden'" >/dev/null

# What the suite changes outside the keys, put back at the end
SETUP_FILE="${HOME_DIR}/.config/amethystora/setup.json"
XBEL="${HOME_DIR}/.local/share/recently-used.xbel"
DOCS="${HOME_DIR}/Documents"
cleanup() {
    restore_keys
    user_systemctl stop vmlab-82-kitty.service >/dev/null 2>&1
    wants r8-17 && as_tester dconf reset -f /org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/vmlab-82/ >/dev/null 2>&1
    if wants r9-11; then
        if [[ -e "${WORK}/setup.json.orig" ]]; then cp -a "${WORK}/setup.json.orig" "${SETUP_FILE}"; else rm -f "${SETUP_FILE}"; fi
    fi
    if [[ -e "${WORK}/xbel.orig" ]]; then cp -a "${WORK}/xbel.orig" "${XBEL}"; elif [[ -e "${WORK}/xbel.none" ]]; then rm -f "${XBEL}"; fi
    rm -f "${DOCS}/$(canary r8-15).odt"
    rm -rf "${WORK}"
}
trap cleanup EXIT

# send ID: a notification whose title and body hold ID's string, as an app sends one (the script carries it, not a command line)
send() {
    printf '#!/usr/bin/bash\nexec notify-send -a vmlab-canary -h string:desktop-entry:org.gnome.Nautilus %q %q\n' "$(canary "$1")" "$(canary "$1") body" >"${WORK}/send-$1.sh"
    chmod 0644 "${WORK}/send-$1.sh"
    as_tester bash "${WORK}/send-$1.sh"
}
is_listed() { [[ "$(listed)" == *"$(canary "$1")"* ]]; }
# Every notification with the string of ID closed as the calendar's x closes it (DISMISSED is 2: messageTray.js)
dismiss_listed() {
    ev "Main.messageTray.getSources().forEach(s => [...s.notifications].filter(n => n.title.startsWith('vlcnry-$1')).forEach(n => n.destroy(2))); 'closed'" >/dev/null
}
kept() { [[ "$(pst '.dismissed.kept // 0')" -ge "$1" ]]; }

# --- R8-23 Just dismissed -------------------------------------------------------------------------------------------------
if wants r8-23; then
    setkey pill just-dismissed true
    part_there() { [[ "$(pst '.dismissed')" != null && -n "$(pst '.dismissed')" ]]; }
    wait_for 10 part_there
    base="$(pst '.dismissed.kept // 0')"
    send r8-23
    if wait_for 20 is_listed r8-23; then
        dismiss_listed r8-23
        if wait_for 10 kept $((base + 1)); then
            ok "R8-23: a closed notification is kept in memory (just dismissed)"
        else
            not_ok "R8-23: the closed notification was not kept" "$(ev "JSON.stringify(${P}.state().dismissed)")"
        fi
    else
        not_ok "R8-23: the notification did not reach the list" "$(listed | scrub)"
    fi
fi

# --- R9-12 Notifications from the keyboard --------------------------------------------------------------------------------
if wants r9-12; then
    setkey keys notification-mode "['<Super>apostrophe']"
    sleep 1
    send r9-12
    if wait_for 20 is_listed r9-12; then
        before="$(pst '.dismissed.kept // 0')"
        keys super+apostrophe
        card_open() { [[ "$(pst '.keyboard.open')" == true ]]; }
        if wait_for 10 card_open; then
            ok "R9-12: Super+' opens the card"
            [[ "$(pst '.keyboard.title')" == *"$(canary r9-12)"* ]] && ok "R9-12: the card shows the newest notification" ||
                not_ok "R9-12: the card does not show it" "$(ev "JSON.stringify(${P}.state().keyboard)" | scrub)"
            keys delete
            card_closed_or_next() { [[ "$(pst '.keyboard.title')" != *"$(canary r9-12)"* ]]; }
            wait_for 10 card_closed_or_next && ok "R9-12: Delete dismisses it" || not_ok "R9-12: Delete did not dismiss it"
            if [[ "$(pst '.dismissed')" != null ]]; then
                kept $((before + 1)) && ok "R9-12: what Delete dismissed is in just dismissed, in memory" ||
                    not_ok "R9-12: what Delete dismissed was not kept as a person's dismissal"
            fi
            keys esc
            sleep 1
            [[ "$(pst '.keyboard.open // false')" != true ]] && ok "R9-12: Esc puts the card away" || not_ok "R9-12: the card is still open after Esc"
        else
            not_ok "R9-12: Super+' did not open the card" "$(ev "JSON.stringify(${P}.state().keyboard)" | scrub)"
        fi
    else
        not_ok "R9-12: the notification did not reach the list" "$(listed | scrub)"
    fi
fi

# --- R8-15 Saved, and where -----------------------------------------------------------------------------------------------
if wants r8-15; then
    setkey pill saved-where true
    # The list as it was, to be put back; and a new one written and renamed over it, as GLib's bookmark file does
    if [[ -e "${XBEL}" ]]; then cp -a "${XBEL}" "${WORK}/xbel.orig"; else : >"${WORK}/xbel.none"; fi
    NAME="$(canary r8-15).odt"
    install -d -o "${TEST_USER}" -g "${TEST_USER}" "${DOCS}"
    sleep 2
    cat >"${WORK}/save.py" <<'EOF'
import datetime, os, sys
name = sys.argv[1]
home = os.path.expanduser("~")
document = os.path.join(home, "Documents", name)
with open(document, "wb") as handle:
    handle.write(b"PK\x03\x04 a document, saved just now\n")
now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")
bookmark = (f'<bookmark href="file://{document}" added="{now}" modified="{now}" visited="{now}">\n'
            f'  <info><metadata owner="http://freedesktop.org">'
            f'<mime:mime-type type="application/vnd.oasis.opendocument.text"/>'
            f'<bookmark:applications><bookmark:application name="Writer" exec="writer %u" modified="{now}" count="1"/></bookmark:applications>'
            f'</metadata></info>\n</bookmark>\n')
path = os.path.join(home, ".local/share/recently-used.xbel")
head = ('<?xml version="1.0" encoding="UTF-8"?>\n<xbel version="1.0" xmlns:bookmark="http://www.freedesktop.org/standards/desktop-bookmarks" '
        'xmlns:mime="http://www.freedesktop.org/standards/shared-mime-info">\n')
try:
    with open(path, encoding="utf-8") as handle:
        text = handle.read()
    text = text[:text.rindex("</xbel>")] + bookmark + "</xbel>\n"
except (OSError, ValueError):
    text = head + bookmark + "</xbel>\n"
os.makedirs(os.path.dirname(path), exist_ok=True)
with open(path + ".new", "w", encoding="utf-8") as handle:
    handle.write(text)
os.rename(path + ".new", path)
EOF
    chmod 0644 "${WORK}/save.py"
    as_tester python3 "${WORK}/save.py" "${NAME}"
    said() { [[ "$(pst '.text')" == *"Saved to"*"${NAME}"* ]]; }
    if wait_for 40 said; then
        ok "R8-15: the pill says where the file was saved"
    else
        not_ok "R8-15: the pill did not say it" "$(pst '.text' | scrub)" "$(ev "JSON.stringify(${P}.state().saved)")"
    fi
fi

# --- R9-11 Edit it as text, see it at once --------------------------------------------------------------------------------
if wants r9-11; then
    if [[ -e "${SETUP_FILE}" ]]; then cp -a "${SETUP_FILE}" "${WORK}/setup.json.orig"; fi
    setkey setup live true
    as_tester ame setup live on >/dev/null 2>&1
    sleep 2
    printf '{"version": 1, "settings": {"dock": {"magnify": "%s"}}}\n' "$(canary r9-11)" >"${WORK}/setup-new.json"
    install -d -o "${TEST_USER}" -g "${TEST_USER}" "$(dirname "${SETUP_FILE}")"
    install -o "${TEST_USER}" -g "${TEST_USER}" -m 0600 "${WORK}/setup-new.json" "${SETUP_FILE}"
    refused() { [[ "$(listed)" == *"setup.json"* ]]; }
    if wait_for 40 refused; then
        ok "R9-11: a save with a value it cannot take is refused and said so"
        ev "Main.messageTray.getSources().forEach(s => [...s.notifications].filter(n => n.title.includes('setup.json')).forEach(n => n.destroy(2))); 'closed'" >/dev/null
    else
        not_ok "R9-11: the save was not answered by a notification" "$(listed | scrub)"
    fi
    # The file goes before the search: the account's own file may hold what it wrote, and nothing else may
    if [[ -e "${WORK}/setup.json.orig" ]]; then cp -a "${WORK}/setup.json.orig" "${SETUP_FILE}"; else rm -f "${SETUP_FILE}"; fi
    as_tester ame setup live off >/dev/null 2>&1
fi

# --- R9-04 Look it up -------------------------------------------------------------------------------------------------------
if wants r9-04; then
    read -r dict_schema dict_key <<<"${DICT}"
    echo "# R9-04: ${dict_schema} ${dict_key}"
    printf '%s' "$(canary r9-04)" >"${WORK}/word"
    chmod 0644 "${WORK}/word"
    # The selected word: the primary selection, as a text selected in any app is; read only when the key is pressed
    ev "const word = new TextDecoder().decode(imports.gi.GLib.file_get_contents('${WORK}/word')[1]); imports.gi.St.Clipboard.get_default().set_text(imports.gi.St.ClipboardType.PRIMARY, word); 'selected'" >/dev/null
    keys super+alt+u
    sleep 3
    keys esc
    sleep 1
    ok "R9-04: the key was pressed with the word selected"
fi

# --- R8-17 Settings with a past ---------------------------------------------------------------------------------------------
if wants r8-17; then
    setkey setup history true
    HISTORY_JSON="${HOME_DIR}/.local/state/amethystora/settings-history.json"
    # The stand-in changes what a real recipe would: a number the history keeps, and, in the same run, what it never keeps
    cat >"${WORK}/bin/just" <<EOF
#!/usr/bin/bash
gsettings set ${SCHEMA}.tiling window-gap 13
gsettings set org.gnome.desktop.wm.preferences workspace-names "['$(canary r8-17)']"
SC=org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/vmlab-82/
gsettings set "\${SC}" command 'echo $(canary r8-17)'
gsettings set "\${SC}" name '$(canary r8-17)'
EOF
    chmod 0755 "${WORK}/bin/just"
    as_tester gsettings reset "${SCHEMA}.tiling" window-gap >/dev/null 2>&1
    as_tester env PATH="${WORK}/bin:${PATH}" ame desktop space-names on >/dev/null 2>&1
    if [[ -s "${HISTORY_JSON}" ]]; then
        listing="$(as_tester /usr/libexec/amethystora-settings-history list --json 2>/dev/null)"
        grep -q window-gap <<<"${listing}" && ok "R8-17: the number the run changed is in the history" ||
            not_ok "R8-17: the number the run changed is not in the history" "$(head -c 600 <<<"${listing}")"
        grep -qF "$(canary r8-17)" <<<"${listing}" && not_ok "R8-17: the history lists a value that holds the string" ||
            ok "R8-17: neither the workspace's name nor the shortcut's command is in the history"
        [[ "$(stat -c %a "${HISTORY_JSON}")" == 600 ]] && ok "R8-17: the history is 0600" ||
            not_ok "R8-17: the history is not 0600" "$(stat -c '%a %U' "${HISTORY_JSON}")"
        if grep -rqaF -f "${PATTERNS}" "${HOME_DIR}/.local/state/amethystora" 2>/dev/null; then
            not_ok "R8-17: the string is in the state folder" "$(grep -rlaF -f "${PATTERNS}" "${HOME_DIR}/.local/state/amethystora" | head -n 5)"
        else
            ok "R8-17: the string is nowhere in ~/.local/state/amethystora"
        fi
    else
        not_ok "R8-17: ame kept no history of a change it made" "$(ls -la "${HOME_DIR}/.local/state/amethystora" 2>&1 | head -n 12)"
    fi
    # Put back, so that the search below finds the settings as they were (the dconf file is the account's own and may hold them)
    as_tester gsettings reset "${SCHEMA}.tiling" window-gap
    as_tester gsettings reset org.gnome.desktop.wm.preferences workspace-names
    as_tester dconf reset -f /org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/vmlab-82/
fi

# --- R9-13 Measure (canary-steps.md) ----------------------------------------------------------------------------------------
shell_rss_kb() { ps -o rss= -p "$(pgrep -u "${TEST_USER}" -x gnome-shell | head -n 1)" | tr -d ' '; }
ruler_open() { [[ "$(ev "!!${SHOT}._ruler")" == true ]]; }
ruler_closed() { [[ "$(ev "!!${SHOT}._ruler")" == false ]]; }
# What the clipboard holds now, asked of the shell (no window has to hold the keyboard)
clipboard() {
    ev "global.__vmlab82 = ''; imports.gi.St.Clipboard.get_default().get_text(imports.gi.St.ClipboardType.CLIPBOARD, (c, t) => { global.__vmlab82 = t ?? ''; }); 'asked'" >/dev/null
    sleep 1
    ev "global.__vmlab82"
}
is_size() { [[ "$(clipboard)" =~ ^[0-9]+\ ×\ [0-9]+\ px$ ]]; }
if wants r9-13; then
    setkey screenshot measure true
    touch "${WORK}/r9-13.start"
    R13_SINCE="$(date '+%Y-%m-%d %H:%M:%S')"
    rss0="$(shell_rss_kb)"
    user_bus systemd-run --user --collect --quiet --unit=vmlab-82-kitty --description=vmlab-82 \
        kitty -o background=#13a9c3 -o foreground=#13a9c3 >/dev/null 2>&1
    where='(() => { const w = global.get_window_actors().map(a => a.meta_window).find(w => w.get_wm_class() === "kitty"); if (!w) return ""; const r = w.get_frame_rect(); return JSON.stringify([(r.x + r.width * 0.5) / global.stage.width, (r.y + r.height * 0.5) / global.stage.height, (r.x + r.width * 0.3) / global.stage.width, (r.y + r.height * 0.3) / global.stage.height, (r.x + r.width * 0.7) / global.stage.width, (r.y + r.height * 0.7) / global.stage.height]); })()'
    have_window() { [[ -n "$(ev "${where}")" ]]; }
    if wait_for 40 have_window; then
        sleep 3
        read -r cx cy ax ay bx by < <(ev "${where}" | jq -r 'join(" ")')
        # 1. From search: Super+Space, measure, Enter; a click inside the window copies its size
        keys super+space "text:measure" return
        if wait_for 15 ruler_open; then
            keys "click:${cx},${cy}"
            wait_for 10 is_size && ok "R9-13: a click inside the window copies a size (W × H px)" || not_ok "R9-13: the click did not copy a size" "$(clipboard)"
            keys esc
            wait_for 5 ruler_closed && ok "R9-13: Esc puts the ruler away" || not_ok "R9-13: the ruler is still open after Esc"
        else
            not_ok "R9-13: the ruler did not open from search"
        fi
        # 2. A drag, then a click
        ev "imports.gi.St.Clipboard.get_default().set_text(imports.gi.St.ClipboardType.CLIPBOARD, 'vmlab-82-before'); 'cleared'" >/dev/null
        keys super+space "text:measure" return
        if wait_for 15 ruler_open; then
            keys "drag:${ax},${ay},${bx},${by}" "click:${bx},${by}"
            wait_for 10 is_size && ok "R9-13: a dragged box copies its size" || not_ok "R9-13: the drag and click did not copy a size" "$(clipboard)"
            keys esc
        else
            not_ok "R9-13: the ruler did not open from search the second time"
        fi
        # 3. From the screenshot tool's ruler button, pressed from the shell (a virtual pointer's click reaches no button of the tool)
        keys print
        tool_open() { [[ "$(ev "!!Main.screenshotUI.visible")" == true ]]; }
        if wait_for 15 tool_open; then
            ev "(function f(a) { if (a.accessible_name === 'Measure') return a; for (const c of a.get_children()) { const r = f(c); if (r) return r; } return null; })(Main.screenshotUI)?.emit('clicked', 0); 'pressed'" >/dev/null
            if wait_for 15 ruler_open; then
                keys "click:${cx},${cy}"
                wait_for 10 is_size && ok "R9-13: from Print, the ruler copies a size" || not_ok "R9-13: from Print, the click did not copy a size" "$(clipboard)"
                keys esc
            else
                not_ok "R9-13: the screenshot tool's Measure button did not open the ruler"
            fi
        else
            not_ok "R9-13: Print did not open the screenshot tool"
        fi
        ruler_closed || { keys esc; sleep 1; }
        # 5. No picture of the screen anywhere, and the colour as pixels in no file
        find "${HOME_DIR}" /tmp /var/tmp "/run/user/${UID_T}" -xdev -type f -cnewer "${WORK}/r9-13.start" -print0 >"${WORK}/newer" 2>/dev/null
        images="$(xargs -0 -r file --mime-type <"${WORK}/newer" 2>/dev/null | grep -a ': image/' || true)"
        [[ -z "${images}" ]] && ok "R9-13: no file made while the ruler was used is a picture" || not_ok "R9-13: a picture was written while the ruler was used" "${images}"
        painted="$(LC_ALL=C xargs -0 -r grep -l -a -P "${PIXELS}" <"${WORK}/newer" 2>/dev/null || true)"
        [[ -z "${painted}" ]] && ok "R9-13: the window's colour is in no file as pixels" || not_ok "R9-13: the window's colour is in a file as pixels" "${painted}"
        # 6. The journal: no error of Measure, no line over 2000 characters
        journal="$(journalctl -b "_UID=${UID_T}" --since "${R13_SINCE}" -o cat --no-pager -q 2>/dev/null)"
        errors="$(grep -a 'Measure:' <<<"${journal}" | head -n 3)"
        [[ -z "${errors}" ]] && ok "R9-13: the journal has no error of Measure" || not_ok "R9-13: the journal has an error of Measure" "${errors}"
        long="$(awk 'length > 2000 { n++ } END { print n + 0 }' <<<"${journal}")"
        [[ "${long}" == 0 ]] && ok "R9-13: no journal line is over 2000 characters" || not_ok "R9-13: ${long} journal lines are over 2000 characters"
        # 7. The shell's memory, within 60 MB of before, a minute after
        within() { (($(shell_rss_kb) <= rss0 + 61440)); }
        sleep 20
        if wait_for 90 within; then
            ok "R9-13: the shell's memory is within 60 MB of what it was (${rss0} kB before, $(shell_rss_kb) kB after)"
        else
            not_ok "R9-13: the shell's memory is more than 60 MB above what it was (${rss0} kB before, $(shell_rss_kb) kB after)"
        fi
    else
        not_ok "R9-13: the coloured window did not open"
    fi
    user_systemctl stop vmlab-82-kitty.service >/dev/null 2>&1
fi

# --- The search ---------------------------------------------------------------------------------------------------------------
# A snapshot of the home taken now, where the machine has the hourly snapshots (ame security ransomware on), is searched too
SNAP=""
if home_subvolume && [[ -d "${SNAPSHOTS}" ]] && systemctl cat amethystora-home-snapshot.service >/dev/null 2>&1; then
    # Snapshots are named to the minute: one more try, a minute later, when this minute has one
    wait_for 80 systemctl start amethystora-home-snapshot.service
    SNAP="${SNAPSHOTS}/$(find "${SNAPSHOTS}" -mindepth 1 -maxdepth 1 -regextype egrep -regex '.*/[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{4}' -printf '%f\n' | sort | tail -n 1)"
    [[ -d "${SNAP}" ]] || SNAP=""
fi
[[ -n "${SNAP}" ]] || skip "snapshots: the home is not a btrfs subvolume with the hourly snapshots on here, so none is searched"

# Only what an app or a search index holds, not Amethystora: the recent-files lists and the file indexes, for the saved file's name
ALLOWED_R8_15='/recently-used\.xbel(\.new)?:|/(tracker3|localsearch3?|gvfs-metadata)/|/\.local/share/Trash/'
hits="$({
    {
        find "${HOME_DIR}" /var /tmp "/run/user/${UID_T}" -xdev \
            \( -path /var/lib/vmlab-tests -o -path /var/log/journal -o -path /var/lib/flatpak -o -path /var/lib/containers -o -path /var/lib/ostree \) -prune -o \
            -type f -cnewer "${MARK}" -size -64M -print0 2>/dev/null
        [[ -n "${SNAP}" ]] && find "${SNAP}/${TEST_USER}" -xdev -type f -cnewer "${MARK}" -size -64M -print0 2>/dev/null
    } | xargs -0 -r grep -aHoF -f "${PATTERNS}" 2>/dev/null
} | sort -u)"
journal_hits="$(journalctl -b --since "${SINCE}" -o cat --no-pager -q 2>/dev/null | grep -aoF -f "${PATTERNS}" | sort -u | sed 's/^/journal:/')"
# A file's name is a hit as well (R8-15's)
name_hits="$(find "${HOME_DIR}" /var /tmp "/run/user/${UID_T}" -xdev \( -path /var/lib/vmlab-tests -o -path /var/lib/flatpak -o -path /var/lib/containers -o -path /var/lib/ostree \) -prune -o \
    -cnewer "${MARK}" -name '*vlcnry-*' -print 2>/dev/null | sed 's/$/:name/')"
all="$(printf '%s\n%s\n%s\n' "${hits}" "${journal_hits}" "${name_hits}" | grep -v '^$' || true)"
for id in "${WANT[@]}"; do
    [[ "${id}" == r9-13 ]] && continue
    string="$(canary "${id}")"
    found="$(grep -F "${id}-" <<<"${all}" || true)"
    if [[ "${id}" == r8-15 ]]; then
        # The file itself, and the lists of the apps and of the file index: not Amethystora's
        found="$(grep -vE "^${DOCS}/${string}\.odt:name$|${ALLOWED_R8_15}" <<<"${found}" || true)"
    fi
    if [[ -z "${found}" ]]; then
        ok "${id^^}: its string is in no file of the home, /var, /tmp or /run/user, in no snapshot made now, and not in the journal"
    else
        not_ok "${id^^}: its string is somewhere it should not be" "$(sed "s/${string}/<${id}>/g" <<<"${found}" | sort -u | head -n 12)"
    fi
done

# R8-23's key off forgets what was kept at once (Memory: nothing outlives the idea)
if wants r8-23; then
    setkey pill just-dismissed false
    forgotten() { [[ "$(pst '.dismissed')" == null ]]; }
    wait_for 10 forgotten && ok "R8-23: with the key off nothing is kept, and the part is not there" ||
        not_ok "R8-23: with the key off, the part is still there" "$(ev "JSON.stringify(${P}.state().dismissed)")"
fi
finish
