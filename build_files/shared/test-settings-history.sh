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
FILE="${XDG_STATE_HOME}/amethystora/settings-history.json"
CANARY="CANARY-R8-17-$$"

# dconf: dump prints ${T}/now, write and reset are logged
mkdir -p "${T}/bin"
cat >"${T}/bin/dconf" <<EOF
#!/usr/bin/bash
case "\$1" in
    dump) cat "${T}/now" ;;
    write|reset) printf '%s\n' "\$*" >>"${T}/written"; [[ -n "\${DCONF_AFTER:-}" ]] && cp "\${DCONF_AFTER}" "${T}/now"; exit 0 ;;
    *) exit 1 ;;
esac
EOF
# just: the recipe "changes" the settings to ${T}/after, as a command run through ame would
cat >"${T}/bin/just" <<EOF
#!/usr/bin/bash
[[ -e "${T}/after" ]] && cp "${T}/after" "${T}/now"
echo "just \$*" >>"${T}/ran"
exit "\${JUST_CODE:-0}"
EOF
# ame as it is, with the helper under test where it runs the installed one
printf '#!/usr/bin/bash\nexec python3 -I %q "$@"\n' "${HELPER}" >"${T}/bin/history"
# (and without its check for root, which the image's build runs this as)
grep -qF '|| "${EUID}" -eq 0 ||' "${AME}" || fail "ame no longer leaves root out"
sed -e "s|^HISTORY=.*|HISTORY=${T}/bin/history|" -e 's/|| "${EUID}" -eq 0 ||/||/' "${AME}" >"${T}/ame"
chmod +x "${T}/bin/dconf" "${T}/bin/just" "${T}/bin/history"
export PATH="${T}/bin:${PATH}"

cat >"${T}/before" <<EOF
[org/gnome/desktop/interface]
color-scheme='default'
font-name='Inter 11'

[org/gnome/desktop/privacy]
remember-recent-files=true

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
EOF

# --- ame records once, as who asked, with the group and recipe only --------------------------------------------------
cp "${T}/before" "${T}/now"
AMETHYSTORA_BY=control bash "${T}/ame" desktop accent "${CANARY}" >/dev/null 2>&1 || fail "ame failed"
[[ -f "${FILE}" ]] || fail "nothing was kept"
[[ "$(stat -c %a "${FILE}")" == 600 ]] || fail "the history is not 0600"
rows="$(cat "${FILE}")"
grep -q "${CANARY}" <<<"${rows}" && fail "a name, a path, a command or a typed text was kept: ${rows}"
grep -q "/home" <<<"${rows}" && fail "a home path was kept"
[[ "$(jq -r 'map(.path) | sort | join(" ")' <<<"${rows}")" == \
    "/org/gnome/desktop/interface/color-scheme /org/gnome/shell/extensions/amethystora-ui/dock/icon-size" ]] ||
    fail "kept the wrong settings: $(jq -c 'map(.path)' <<<"${rows}")"
[[ "$(jq -r '.[0] | [.by, .how, .old, .new] | join("|")' <<<"${rows}")" == "control|ame desktop accent|'default'|'prefer-dark'" ]] ||
    fail "the change is not as it happened: $(jq -c '.[0]' <<<"${rows}")"
grep -q "privacy" <<<"${rows}" && fail "a security setting was kept"

# --- listed for Control, newest first, in words -----------------------------------------------------------------------
listed="$(python3 -I "${HELPER}" list --json)"
[[ "$(jq -r '.rows | length' <<<"${listed}")" == 2 ]] || fail "list: ${listed}"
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
[[ "$(jq length "${FILE}")" -gt "$(jq length <<<"${before_rows}")" ]] || fail "a failing command's change was not kept"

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
echo "settings history: ok"
