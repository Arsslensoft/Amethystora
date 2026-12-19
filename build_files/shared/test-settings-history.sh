#!/usr/bin/bash
# Settings with a past (R8-17): /usr/libexec/amethystora-settings-history and the `ame` that feeds it, against stand-ins for dconf
# and just, for 20-tests.sh. What it keeps is its allow-list only: never a name, a place, a command, a path or a secret, and
# nothing Security sets; Put back writes the value before and nothing else; with the history off `ame` keeps nothing.
#
#   test-settings-history.sh [HELPER] [AME]
set -euo pipefail

HELPER="${1:-/usr/libexec/amethystora-settings-history}"
AME="${2:-/usr/bin/ame}"
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
fail() {
    echo "test-settings-history: $*" >&2
    exit 1
}
export XDG_STATE_HOME="${T}/state"
# The settings' database file, which ame asks first whether anything was written (dconf replaces it on every write)
export XDG_CONFIG_HOME="${T}/cfg" XDG_RUNTIME_DIR="${T}/run"
mkdir -p "${XDG_CONFIG_HOME}/dconf" "${XDG_RUNTIME_DIR}"
: >"${XDG_CONFIG_HOME}/dconf/user"
sleep 0.05
FILE="${XDG_STATE_HOME}/amethystora/settings-history.json"
CANARY="CANARY-R8-17-$$"

# dconf: dump prints ${T}/now, write and reset are logged
mkdir -p "${T}/bin"
cat >"${T}/bin/dconf" <<EOF
#!/usr/bin/bash
case "\$1" in
    dump) echo dump >>"${T}/dumps"; cat "${T}/now" ;;
    write|reset) printf '%s\n' "\$*" >>"${T}/written"; [[ -n "\${DCONF_AFTER:-}" ]] && cp "\${DCONF_AFTER}" "${T}/now"; exit 0 ;;
    *) exit 1 ;;
esac
EOF
# just: the recipe "changes" the settings to ${T}/after, as a command run through ame would; JUST_WAIT makes it a long one
# that says which signal it got, JUST_ASK one that asks on its stdin
cat >"${T}/bin/just" <<EOF
#!/usr/bin/bash
# JUST_NEST: this recipe runs another ame (as a recipe that calls ame does), which must not record on its own
if [[ -n "\${JUST_NEST:-}" && -z "\${NEST_INNER:-}" ]]; then NEST_INNER=1 bash -c 'cd "\${JUST_NEST_CD:-.}" && bash "\$1" desktop inner' _ "\${JUST_NEST}"; exit; fi
[[ -e "${T}/after" ]] && cp "${T}/after" "${T}/now" && [[ -z "\${JUST_QUIET_DB:-}" ]] && touch "${T}/cfg/dconf/user"
echo "just \$*" >>"${T}/ran"
if [[ -n "\${JUST_WAIT:-}" ]]; then
    trap 'echo TERM >"${T}/signal"; exit 143' TERM
    trap 'echo HUP >"${T}/signal"; exit 129' HUP
    trap 'echo INT >"\${JUST_WAIT}"; exit \${JUST_INT_CODE:-130}' INT
    echo ready >"${T}/ready"
    sleep 20 & wait
fi
if [[ -n "\${JUST_ASK:-}" ]]; then
    [[ -t 0 ]] && echo "a terminal" || echo "no terminal"
    read -r answer && echo "got \${answer}"
fi
exit "\${JUST_CODE:-0}"
EOF
# ame as it is, with the helper under test where it runs the installed one
printf '#!/usr/bin/bash\nexec python3 -I %q "$@"\n' "${HELPER}" >"${T}/bin/history"
# (and without its check for root, which the image's build runs this as; itself where it looks for an outer ame)
grep -qF 'if [[ "${EUID}" -eq 0 ||' "${AME}" || fail "ame no longer leaves root out"
sed -e "s|^HISTORY=.*|HISTORY=${T}/bin/history|" -e "s|^SELF=.*|SELF=${T}/ame|" -e 's/if \[\[ "${EUID}" -eq 0 ||/if [[/' "${AME}" >"${T}/ame"
# The keys are asked of their compiled schemas: the image's, and Amethystora UI's next to the helper under test
SCHEMAS="$(dirname "${HELPER}")/../share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/schemas"
if compgen -G "${SCHEMAS}/*.gschema.xml" >/dev/null; then
    mkdir -p "${T}/schemas"
    cp "${SCHEMAS}"/*.gschema.xml "${T}/schemas/"
    glib-compile-schemas "${T}/schemas"
    export GSETTINGS_SCHEMA_DIR="${T}/schemas"
fi
chmod +x "${T}/bin/dconf" "${T}/bin/just" "${T}/bin/history"
export PATH="${T}/bin:${PATH}"

cat >"${T}/before" <<EOF
[org/gnome/desktop/interface]
color-scheme='default'
font-name='Inter 11'

[org/gnome/desktop/privacy]
remember-recent-files=true

[org/gnome/desktop/wm/keybindings]
close=['<Alt>F4']

[org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom0]
command='true'
name='Mine'

[org/gnome/shell/extensions/amethystora-ui/dock]
icon-size=36

[org/gnome/shell/extensions/amethystora-ui/tiling]
workspace-names=['Work']
EOF
cat >"${T}/after" <<EOF
[org/gnome/desktop/interface]
color-scheme='prefer-dark'
font-name='Inter 11'
gtk-theme='${CANARY}/../x'
cursor-theme='ghp_${CANARY//-/}0123456789abcdef'
icon-theme='${CANARY} for Alice'
font-hinting='slight'

[org/gnome/desktop/wm/keybindings]
close=['<Super>q']

[org/gnome/desktop/privacy]
remember-recent-files=false

[org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom0]
command='echo ${CANARY}'
name='${CANARY}'

[org/gnome/shell/extensions/amethystora-ui/dock]
icon-size=48
edge='/var/home/someone/${CANARY}'

[org/gnome/shell/extensions/amethystora-ui/tiling]
workspace-names=['${CANARY}']

[org/gnome/shell/extensions/amethystora-ui/windows]
see-through-apps=['$(printf 'a%.0s' {1..400})']

[org/gnome/shell/extensions/amethystora-ui/dock]
folders={'Taxes ${CANARY}': ['a.desktop', 'b.desktop']}

[org/gnome/shell/extensions/amethystora-ui/focus]
work-set='Project ${CANARY}'
games-set='${CANARY}'

[org/gnome/shell/extensions/amethystora-ui/pill]
muted-alerts=['{"appName":"Signal","title":"Message from ${CANARY}"}']

[org/gnome/shell/extensions/amethystora-ui/audio]
presets={'alsa_output.${CANARY}': 'loud'}

[org/gnome/shell/extensions/amethystora-ui/setup]
live=true

[org/gnome/shell]
favorite-apps=['ghp_${CANARY//-/}0123456789abcdef.desktop']

[org/gnome/desktop/sound]
theme-name='<Super>${CANARY//-/}'
EOF

# --- ame records once, as who asked, with the group and recipe only --------------------------------------------------
cp "${T}/before" "${T}/now"
AMETHYSTORA_BY=control bash "${T}/ame" desktop accent "${CANARY}" >/dev/null 2>&1 || fail "ame failed"
[[ -f "${FILE}" ]] || fail "nothing was kept"
[[ "$(stat -c %a "${FILE}")" == 600 ]] || fail "the history is not 0600"
rows="$(cat "${FILE}")"
grep -q "${CANARY}" <<<"${rows}" && fail "a name, a path, a command or a typed text was kept: ${rows}"
grep -q "/home" <<<"${rows}" && fail "a home path was kept"
grep -qi "canary" <<<"${rows}" && fail "a folder's, a set's or a device's name, a notification or a token was kept: ${rows}"
[[ "$(jq -r 'map(.path) | sort | join(" ")' <<<"${rows}")" == \
    "/org/gnome/desktop/interface/color-scheme /org/gnome/desktop/wm/keybindings/close /org/gnome/shell/extensions/amethystora-ui/dock/icon-size" ]] ||
    fail "kept the wrong settings: $(jq -c 'map(.path)' <<<"${rows}")"
[[ "$(jq -r '.[0] | [.by, .how, .old, .new] | join("|")' <<<"${rows}")" == "control|ame desktop accent|'default'|'prefer-dark'" ]] ||
    fail "the change is not as it happened: $(jq -c '.[0]' <<<"${rows}")"
grep -q "privacy" <<<"${rows}" && fail "a security setting was kept"

# --- listed for Control, newest first, in words -----------------------------------------------------------------------
listed="$(python3 -I "${HELPER}" list --json)"
[[ "$(jq -r '.rows | length' <<<"${listed}")" == 3 ]] || fail "list: ${listed}"
jq -e '.rows[] | select(.title == "Dark style") | .from == "default" and .to == "prefer-dark" and .by == "by Control"' \
    <<<"${listed}" >/dev/null || fail "list words: ${listed}"
grep -q "Dock size: 36 → 48" < <(python3 -I "${HELPER}" list) || fail "the terminal's list"

# --- Put back writes the value before, of a change it listed, and nothing else ------------------------------------------
id="$(jq -r '.[] | select(.path | endswith("color-scheme")) | .id' <<<"${rows}")"
python3 -I "${HELPER}" put-back "${id}" >/dev/null || fail "put-back failed"
[[ "$(cat "${T}/written")" == "write /org/gnome/desktop/interface/color-scheme 'default'" ]] || fail "put-back wrote: $(cat "${T}/written")"
for bad in 1-1 "../x" "${id} x" ""; do
    python3 -I "${HELPER}" put-back "${bad}" >/dev/null 2>&1 && fail "put-back took ${bad}"
done
# A row planted by hand outside the allow-list is neither listed nor put back
jq -c '. + [{"id": "1-9", "time": now | floor, "by": "ame", "path": "/org/gnome/desktop/privacy/remember-recent-files", "old": "true", "new": "false"}]' \
    "${FILE}" >"${T}/planted" && cp "${T}/planted" "${FILE}"
python3 -I "${HELPER}" put-back 1-9 >/dev/null 2>&1 && fail "put back a setting outside the allow-list"
# ...nor one key of how letters are drawn, which only ame desktop letters puts back, nor a free-text key planted with a name
jq -c '. + [{"id": "1-10", "time": now | floor, "by": "ame", "path": "/org/gnome/desktop/interface/font-hinting", "old": "'"'full'"'", "new": "'"'slight'"'"},
            {"id": "1-11", "time": now | floor, "by": "ame", "path": "/org/gnome/shell/extensions/amethystora-ui/focus/work-set", "old": "'"'Mine'"'", "new": null}]' \
    "${FILE}" >"${T}/planted" && cp "${T}/planted" "${FILE}"
python3 -I "${HELPER}" put-back 1-10 >/dev/null 2>&1 && fail "put back one key of how letters are drawn"
python3 -I "${HELPER}" put-back 1-11 >/dev/null 2>&1 && fail "put back a free-text key"
grep -q privacy < <(python3 -I "${HELPER}" list --json) && fail "listed a setting outside the allow-list"
[[ "$(wc -l <"${T}/written")" == 1 ]] || fail "wrote more than the one put back"

# --- An unchanged command keeps nothing; the history off keeps nothing ---------------------------------------------------
before_rows="$(cat "${FILE}")"
cp "${T}/after" "${T}/now"
bash "${T}/ame" desktop accent teal >/dev/null 2>&1 || fail "ame failed"
[[ "$(cat "${FILE}")" == "${before_rows}" ]] || fail "a command that changed nothing was kept"
{ cat "${T}/before"; printf '\n[org/gnome/shell/extensions/amethystora-ui/setup]\nhistory=false\n'; } >"${T}/now"
JUST_CODE=3 bash "${T}/ame" desktop accent teal >/dev/null 2>&1 && fail "ame lost the command's exit code"
[[ "$(cat "${FILE}")" == "${before_rows}" ]] || fail "the history was kept while it is off"
grep -q "just --justfile /usr/share/amethystora/just/00-entry.just desktop accent teal" "${T}/ran" || fail "ame did not run the recipe"
# A failing command still keeps what it changed, and keeps its exit code
cp "${T}/before" "${T}/now"
code=0
JUST_CODE=5 bash "${T}/ame" desktop accent teal >/dev/null 2>&1 || code=$?
[[ "${code}" == 5 ]] || fail "ame lost the command's exit code"
# (a row planted by hand outside the allow-list is dropped as the file is read: count the ones record wrote)
real='[.[] | select(.id | startswith("1-") | not)] | length'
[[ "$(jq "${real}" "${FILE}")" -gt "$(jq "${real}" <<<"${before_rows}")" ]] || fail "a failing command's change was not kept"

# --- Turning the history off is no row; a run whose regex look misses the key still keeps nothing -----------------------
rows_now="$(cat "${FILE}")"
cp "${T}/before" "${T}/now"
cp "${T}/after" "${T}/after.kept"
{ cat "${T}/before"; printf '\n[org/gnome/shell/extensions/amethystora-ui/setup]\nhistory=false\n'; } >"${T}/after"
bash "${T}/ame" setup history >/dev/null 2>&1 || fail "ame failed"
[[ "$(cat "${FILE}")" == "${rows_now}" ]] || fail "turning the history off was kept"
{ printf '[org/gnome/shell/extensions/amethystora-ui/setup]\naaa-list=[1]\nhistory=false\n\n'; cat "${T}/before"; } >"${T}/now"
{ printf '[org/gnome/shell/extensions/amethystora-ui/setup]\naaa-list=[1]\nhistory=false\n\n'; cat "${T}/after.kept"; } >"${T}/after"
bash "${T}/ame" desktop accent teal >/dev/null 2>&1 || fail "ame failed"
[[ "$(cat "${FILE}")" == "${rows_now}" ]] || fail "kept a change while the history is off"
cp "${T}/after.kept" "${T}/after"

# --- Nested only inside a running ame: a stale or another program's AMETHYSTORA_HISTORY_RUN is no outer ame ------------
for stale in "$$" 999999999 x; do
    cp "${T}/before" "${T}/now"
    n="$(jq length "${FILE}")"
    AMETHYSTORA_HISTORY_RUN="${stale}" bash "${T}/ame" desktop accent teal >/dev/null 2>&1 || fail "ame failed"
    [[ "$(jq length "${FILE}")" -gt "${n}" ]] || fail "AMETHYSTORA_HISTORY_RUN=${stale} kept ame from recording"
done

# The outer ame under another name for the same file (/bin/ame, a PATH with /bin first) is still the outer ame
cp "${T}/before" "${T}/now"
n="$(jq length "${FILE}")"
bash "${T}/ame" desktop accent teal >/dev/null 2>&1
each=$(( $(jq length "${FILE}") - n ))
ln -sf "${T}/ame" "${T}/ame-link"
cp "${T}/before" "${T}/now"
n="$(jq length "${FILE}")"
JUST_NEST="${T}/ame" bash "${T}/ame-link" desktop accent teal >/dev/null 2>&1 || fail "nested ame failed"
[[ "$(( $(jq length "${FILE}") - n ))" == "${each}" ]] || fail "an ame inside ame, started under another name, recorded again"

# ...and started by a path relative to where it was, while the inner one runs somewhere else
cp "${T}/before" "${T}/now"
n="$(jq length "${FILE}")"
( cd "${T}" && JUST_NEST="${T}/ame" JUST_NEST_CD=/ bash ./ame desktop accent teal >/dev/null 2>&1 ) || fail "nested ame failed"
[[ "$(( $(jq length "${FILE}") - n ))" == "${each}" ]] || fail "an ame started by a relative path was not seen as the outer one"

# A top-level recipe is recorded by its name only, never its argument; no dump for the list of commands or an option
cp "${T}/before" "${T}/now"
bash "${T}/ame" restore-setup a1b2c3 >/dev/null 2>&1 || fail "ame failed"
[[ "$(jq -r '.[-1].how' "${FILE}")" == "ame restore-setup" ]] || fail "how: $(jq -r '.[-1].how' "${FILE}")"
: >"${T}/dumps"
bash "${T}/ame" >/dev/null 2>&1
bash "${T}/ame" --list >/dev/null 2>&1
[[ ! -s "${T}/dumps" ]] || fail "ame took a dump for the list of commands"

# --- A long command's rows are during it, not by it; records at once all land, apart; a spoilt row stops nothing -----------
cp "${T}/after.kept" "${T}/now"
python3 -I "${HELPER}" record --by control --how desktop accent --took 30 <"${T}/before" || fail "record failed"
jq -e 'map(select(.during == true)) | length > 0' "${FILE}" >/dev/null || fail "a long command's change was not marked during it"
grep -q "while ame desktop accent ran" < <(python3 -I "${HELPER}" list) || fail "during is not said"
jq -c '. + [{"id": "2-1", "time": "spoilt", "path": 3}, 7]' "${FILE}" >"${T}/spoilt" && cp "${T}/spoilt" "${FILE}"
n="$(python3 -I "${HELPER}" list --json | jq '.rows | length')"
for _ in 1 2 3 4; do python3 -I "${HELPER}" record --by ame <"${T}/before" & done
wait
[[ "$(python3 -I "${HELPER}" list --json | jq '.rows | length')" == $((n + 12)) ]] || fail "records at once were lost"
[[ "$(jq -r 'map(.id) | (length == (unique | length))' "${FILE}")" == true ]] || fail "two rows share an id"

# A row whose path is not a setting's cannot stop the text list; forget waits for a record and sweeps a half-written copy
jq -c '. + [{"id": "2-2", "time": now | floor, "by": "ame", "path": "abc", "old": null, "new": null}]' "${FILE}" >"${T}/spoilt" && cp "${T}/spoilt" "${FILE}"
python3 -I "${HELPER}" list >/dev/null 2>&1 || fail "a row with a path that is no setting's stopped the list"
touch "$(dirname "${FILE}")/.settings-history.abc123"
if command -v flock >/dev/null; then
    ( flock "${FILE}.lock" sleep 1 ) &
    sleep 0.2
    start="$(date +%s%N)"
    python3 -I "${HELPER}" forget >/dev/null || fail "forget failed"
    [[ "$(( ($(date +%s%N) - start) / 1000000 ))" -ge 400 ]] || fail "forget did not wait for the history's lock"
    wait
else
    python3 -I "${HELPER}" forget >/dev/null || fail "forget failed"
fi
[[ ! -e "${FILE}" && ! -e "$(dirname "${FILE}")/.settings-history.abc123" ]] || fail "forget left the history or a half-written copy"
cp "${T}/before" "${T}/now"
bash "${T}/ame" desktop accent teal >/dev/null 2>&1

# --- Signals: TERM and HUP sent to ame reach the command, which is kept; Ctrl+C ends ame by SIGINT ---------------------------
for signal in TERM HUP; do
    cp "${T}/before" "${T}/now"
    rm -f "${T}/ready" "${T}/signal"
    n="$(jq length "${FILE}")"
    JUST_WAIT="${T}/int" bash "${T}/ame" desktop accent teal >/dev/null 2>&1 &
    pid=$!
    for _ in $(seq 50); do [[ -e "${T}/ready" ]] && break; sleep 0.1; done
    kill -s "${signal}" "${pid}"
    { wait "${pid}" || true; } 2>/dev/null
    [[ "$(cat "${T}/signal" 2>/dev/null)" == "${signal}" ]] || fail "${signal} to ame did not reach the command"
    [[ "$(jq length "${FILE}")" -gt "${n}" ]] || fail "a command ended by ${signal} was not kept"
done
cp "${T}/before" "${T}/now"
rm -f "${T}/ready" "${T}/int"
died="$(JUST_WAIT="${T}/int" python3 -I - "${T}/ame" "${T}/ready" <<'PY'
import os, signal, subprocess, sys, time
child = subprocess.Popen(["bash", sys.argv[1], "desktop", "accent", "teal"], start_new_session=True,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
for _ in range(50):
    if os.path.exists(sys.argv[2]):
        break
    time.sleep(0.1)
os.killpg(child.pid, signal.SIGINT)
print(child.wait(timeout=20))
PY
)"
[[ -e "${T}/int" ]] || fail "Ctrl+C did not reach the command"
[[ "${died}" == -2 ]] || fail "after Ctrl+C ame ended with ${died}, not by SIGINT"
# (on one CPU, where the race shows in about one run of two)
ONE_CPU=()
taskset -c 0 true 2>/dev/null && ONE_CPU=(taskset -c 0)
# A command that handles Ctrl+C itself and ends with a code of its own keeps that code: ame's wait is not cut short by the
# signal, whatever the order the two are seen in (the loop is the race: it went wrong in about one run of eight)
for _ in $(seq "${INT_RUNS:-25}"); do
    cp "${T}/before" "${T}/now"
    rm -f "${T}/ready" "${T}/int"
    code="$(JUST_INT_CODE=1 JUST_WAIT="${T}/int" ${ONE_CPU[@]+"${ONE_CPU[@]}"} python3 -I - "${T}/ame" "${T}/ready" <<'PY'
import os, signal, subprocess, sys, time
child = subprocess.Popen(["bash", sys.argv[1], "desktop", "accent", "teal"], start_new_session=True,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
for _ in range(50):
    if os.path.exists(sys.argv[2]):
        break
    time.sleep(0.02)
os.killpg(child.pid, signal.SIGINT)
print(child.wait(timeout=20))
PY
)"
    [[ "${code}" == 1 ]] || fail "after Ctrl+C a command that ended with 1 made ame end with ${code}"
done
# The command keeps the terminal: its stdin is the terminal, and it reads it
if command -v script >/dev/null; then
    said="$(printf 'bob\n' | JUST_ASK=1 script -qec "bash ${T}/ame ask" /dev/null | tr -d '\r')"
    { grep -q "a terminal" <<<"${said}" && grep -q "got bob" <<<"${said}"; } || fail "the command lost the terminal: ${said}"
fi

# --- The second dump is asked for only when the settings' database was written ------------------------------------------------
cp "${T}/before" "${T}/now"
{ cat "${T}/before"; printf '\n[org/gnome/desktop/interface]\ncolor-scheme='"'prefer-dark'"'\n'; } >"${T}/after"
python3 -I "${HELPER}" forget >/dev/null
# the file is not newer than the marker: nothing was written by this command (as far as dconf's file says), no second dump
JUST_QUIET_DB=1 bash "${T}/ame" desktop accent teal >/dev/null 2>&1 || fail "ame failed"
[[ ! -e "${FILE}" ]] || fail "a database that was not written was diffed"
[[ -z "$(ls -A "${XDG_RUNTIME_DIR}")" ]] || fail "ame left its marker: $(ls -A "${XDG_RUNTIME_DIR}")"
# written: kept, and the marker goes
cp "${T}/before" "${T}/now"
bash "${T}/ame" desktop accent teal >/dev/null 2>&1 || fail "ame failed"
[[ "$(jq length "${FILE}")" == 1 ]] || fail "a written database was not diffed: $(cat "${FILE}" 2>&1)"
[[ -z "$(ls -A "${XDG_RUNTIME_DIR}")" ]] || fail "ame left its marker after a change"
# a failing command leaves no marker either
cp "${T}/before" "${T}/now"
JUST_CODE=4 bash "${T}/ame" desktop accent teal >/dev/null 2>&1 || true
[[ -z "$(ls -A "${XDG_RUNTIME_DIR}")" ]] || fail "ame left its marker after a failure"
# no database file, or another profile: the second dump decides, whether or not a file was touched
for how in nofile profile; do
    python3 -I "${HELPER}" forget >/dev/null
    cp "${T}/before" "${T}/now"
    if [[ "${how}" == nofile ]]; then
        mv "${XDG_CONFIG_HOME}/dconf/user" "${T}/user.saved"
        JUST_QUIET_DB=1 bash "${T}/ame" desktop accent teal >/dev/null 2>&1 || fail "ame failed"
        mv "${T}/user.saved" "${XDG_CONFIG_HOME}/dconf/user"
    else
        DCONF_PROFILE=other JUST_QUIET_DB=1 bash "${T}/ame" desktop accent teal >/dev/null 2>&1 || fail "ame failed"
    fi
    [[ "$(jq length "${FILE}" 2>/dev/null)" == 1 ]] || fail "${how}: the second dump did not decide"
done
# the history off: no marker, the command as it ran
{ cat "${T}/before"; printf '\n[org/gnome/shell/extensions/amethystora-ui/setup]\nhistory=false\n'; } >"${T}/now"
bash "${T}/ame" desktop accent teal >/dev/null 2>&1
[[ -z "$(ls -A "${XDG_RUNTIME_DIR}")" ]] || fail "ame made a marker with the history off"
rm -f "${T}/after"
python3 -I "${HELPER}" forget >/dev/null

# --- What it may keep: no security setting, nothing that holds a command ------------------------------------------------
allow="$(python3 -I - "${HELPER}" <<'EOF'
import importlib.machinery, importlib.util, sys
loader = importlib.machinery.SourceFileLoader("history", sys.argv[1])
spec = importlib.util.spec_from_loader("history", loader)
module = importlib.util.module_from_spec(spec)
loader.exec_module(module)
print("\n".join(module.ALLOW))
for path in ("/org/gnome/desktop/privacy/x", "/org/gnome/desktop/screensaver/lock-enabled", "/org/gnome/desktop/lockdown/x",
             "/org/gnome/desktop/remote-desktop/x", "/org/gnome/desktop/media-handling/automount",
             "/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom0/command",
             "/org/gnome/shell/command-history", "/org/gnome/shell/extensions/amethystora-ui/found/line",
             "/org/gnome/shell/extensions/amethystora-ui/tiling/workspace-directories"):
    if module.kept(path):
        print("KEPT " + path)
EOF
)"
grep -q "^KEPT" <<<"${allow}" && fail "the allow-list keeps: $(grep '^KEPT' <<<"${allow}")"
grep -qE "privacy|screensaver|lockdown|remote-desktop|media-handling|session" <<<"${allow}" && fail "a security folder is allowed"

python3 -I "${HELPER}" forget >/dev/null
[[ ! -e "${FILE}" ]] || fail "forget left the history"

# --- How letters are drawn: one row for the choice (the three font keys are never rows), put back through the recipe ------
printf '[org/gnome/desktop/interface]\ncolor-scheme='"'default'"'\n' >"${T}/before"
printf "[org/gnome/desktop/interface]\ncolor-scheme='default'\nfont-rendering='manual'\nfont-hinting='slight'\nfont-antialiasing='grayscale'\n" >"${T}/after"
cp "${T}/before" "${T}/now"
bash "${T}/ame" desktop letters print >/dev/null 2>&1 || fail "ame letters failed"
rows="$(cat "${FILE}")"
[[ "$(jq -r 'map(.path + " " + .old + " " + .new) | join("|")' <<<"${rows}")" == "/org/gnome/desktop/interface/letters balanced print" ]] ||
    fail "letters kept as: ${rows}"
grep -q "font-" <<<"${rows}" && fail "a font key was kept by itself"
python3 -I "${HELPER}" list | grep -q "How letters are drawn: Balanced → Like print" || fail "letters in words: $(python3 -I "${HELPER}" list)"
# a hinting a person set by hand is not a choice there is a word for: no row
printf "[org/gnome/desktop/interface]\ncolor-scheme='default'\nfont-hinting='full'\n" >"${T}/after"
cp "${T}/before" "${T}/now"
bash "${T}/ame" desktop mono-font x >/dev/null 2>&1 || fail "ame failed"
[[ "$(jq length "${FILE}")" == 1 ]] || fail "a font key set alone was kept: $(cat "${FILE}")"
# Put back runs `ame desktop letters WORD` and writes no key itself; a planted word that is not a choice is refused
printf '#!/usr/bin/bash\necho "$*" >"%s/letters-ran"\n' "${T}" >"${T}/fake-ame"
chmod +x "${T}/fake-ame"
: >"${T}/written"
id="$(jq -r '.[0].id' "${FILE}")"
python3 -I - "${HELPER}" "${T}/fake-ame" "${id}" <<'EOF2' || fail "put back of letters"
import importlib.machinery, importlib.util, sys
loader = importlib.machinery.SourceFileLoader("history", sys.argv[1])
spec = importlib.util.spec_from_loader("history", loader)
module = importlib.util.module_from_spec(spec)
loader.exec_module(module)
module.AME = sys.argv[2]
sys.exit(module.put_back(sys.argv[3]))
EOF2
[[ "$(cat "${T}/letters-ran")" == "desktop letters balanced" ]] || fail "letters put back ran: $(cat "${T}/letters-ran")"
[[ ! -s "${T}/written" ]] || fail "letters put back wrote a key: $(cat "${T}/written")"
jq -c '. + [{"id": "1-12", "time": now | floor, "by": "ame", "path": "/org/gnome/desktop/interface/letters", "old": "bold; touch x", "new": "print"}]' \
    "${FILE}" >"${T}/planted" && cp "${T}/planted" "${FILE}"
python3 -I "${HELPER}" put-back 1-12 >/dev/null 2>&1 && fail "put back a letters row with a word that is not a choice"

python3 -I "${HELPER}" forget >/dev/null
[[ ! -e "${FILE}" ]] || fail "forget left the history"
echo "settings history: ok"
