#!/usr/bin/bash
# Keys from where you came from (R9-01): `ame desktop keyboard preset alt|super|off|sync` (desktop.just) against a stand-in
# for gsettings that keeps the input sources' xkb-options in a file, for 20-tests.sh. The preset is exactly one xkb option
# (ctrl:swap_lalt_lctl_lwin or ctrl:swap_lwin_lctl) and the other options stay (Caps Lock as Escape, the layout switch);
# the terminal's two lines are written into ~/.config/amethystora/kitty.conf while a preset is on and taken out with it,
# beside what `ame desktop command-done` keeps there; a wrong word changes nothing; sync follows the options.
#
#   test-keyboard-preset.sh [DESKTOP_JUST]
set -euo pipefail

JUSTFILE="${1:-/usr/share/amethystora/just/desktop.just}"
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
fail() {
    echo "test-keyboard-preset: $*" >&2
    exit 1
}
export HOME="${T}/home" XDG_CONFIG_HOME="${T}/home/.config"
mkdir -p "${HOME}" "${T}/bin"
OPTIONS="${T}/xkb-options"
KITTY="${XDG_CONFIG_HOME}/amethystora/kitty.conf"
# gsettings: get and set of xkb-options (a file), and a record of what was run; pkill: a record
cat >"${T}/bin/gsettings" <<STUB
#!/usr/bin/bash
echo "gsettings \$*" >>"${T}/log"
case "\$1 \$3" in
    "get xkb-options") cat "${OPTIONS}" ;;
    "set xkb-options") printf '%s\n' "\$4" >"${OPTIONS}" ;;
    *) echo "false" ;;
esac
STUB
printf '#!/usr/bin/bash\necho "pkill $*" >>"%s/log"\n' "${T}" >"${T}/bin/pkill"
chmod +x "${T}/bin/gsettings" "${T}/bin/pkill"
export PATH="${T}/bin:${PATH}"
preset() { : >"${T}/log"; just --justfile "${JUSTFILE}" keyboard preset "$@" >"${T}/said" 2>&1; }
options() { tr -d "[]' " <"${OPTIONS}" | tr ',' ' '; }
now() { just --justfile "${JUSTFILE}" keyboard 2>&1 | sed -n 's/^preset: //p'; }
LINES_ON=$'# Keys from where you came from (ame desktop keyboard preset)\nmap ctrl+c copy_or_interrupt\nmap ctrl+v paste_from_clipboard'

echo "@as []" >"${OPTIONS}"
[[ "$(now)" == off ]] || fail "a machine with no options is off: $(now)"
[[ ! -e "${KITTY}" ]] || fail "the terminal's file exists before anything"

preset alt || fail "alt: $(cat "${T}/said")"
[[ "$(options)" == ctrl:swap_lalt_lctl_lwin ]] || fail "alt's option: $(cat "${OPTIONS}")"
[[ "$(now)" == alt ]] || fail "alt is read back as $(now)"
[[ "$(cat "${KITTY}")" == "${LINES_ON}" ]] || fail "alt's terminal lines: $(cat "${KITTY}")"
grep -q "^pkill -USR1 " "${T}/log" || fail "open terminals were not told"

# The same again changes nothing more; the other keyboard replaces it, never both
preset alt || fail "alt again"
[[ "$(options)" == ctrl:swap_lalt_lctl_lwin && "$(grep -c copy_or_interrupt "${KITTY}")" == 1 ]] || fail "alt twice: $(cat "${OPTIONS}") / $(cat "${KITTY}")"
preset super || fail "super: $(cat "${T}/said")"
[[ "$(options)" == ctrl:swap_lwin_lctl && "$(now)" == super ]] || fail "super replaces alt: $(cat "${OPTIONS}")"
[[ "$(cat "${KITTY}")" == "${LINES_ON}" ]] || fail "super's terminal lines: $(cat "${KITTY}")"

# Other options stay, the preset's place is kept among them, and Caps Lock's own change keeps it
echo "['grp:alt_shift_toggle', 'caps:escape', 'ctrl:swap_lwin_lctl']" >"${OPTIONS}"
preset alt || fail "alt among others"
[[ "$(options)" == "grp:alt_shift_toggle caps:escape ctrl:swap_lalt_lctl_lwin" ]] || fail "other options: $(cat "${OPTIONS}")"
just --justfile "${JUSTFILE}" keyboard caps ctrl >/dev/null 2>&1 || fail "caps"
[[ "$(options)" == "grp:alt_shift_toggle ctrl:swap_lalt_lctl_lwin ctrl:nocaps" ]] || fail "caps left the preset alone: $(cat "${OPTIONS}")"

# What `ame desktop command-done` keeps in the same file stays, and the preset's lines go with the preset
printf '# Written by `ame desktop command-done`. Your own settings go in ~/.config/kitty/kitty.conf.\nnotify_on_cmd_finish never\n' >"${KITTY}"
preset alt || fail "alt beside command-done"
grep -qx "notify_on_cmd_finish never" "${KITTY}" && grep -qx "map ctrl+c copy_or_interrupt" "${KITTY}" || fail "beside command-done: $(cat "${KITTY}")"
preset off || fail "off: $(cat "${T}/said")"
[[ "$(options)" == "grp:alt_shift_toggle ctrl:nocaps" && "$(now)" == off ]] || fail "off keeps the rest: $(cat "${OPTIONS}")"
grep -q "copy_or_interrupt\|paste_from_clipboard\|Keys from where" "${KITTY}" && fail "off left the terminal's lines: $(cat "${KITTY}")"
grep -qx "notify_on_cmd_finish never" "${KITTY}" || fail "off took command-done's line away"
# With nothing else in the file, it goes
rm -f "${KITTY}"
preset alt
preset off
[[ ! -e "${KITTY}" ]] || fail "an empty file stays: $(cat "${KITTY}")"

# sync follows the options, set some other way (a setup file)
echo "['ctrl:swap_lwin_lctl']" >"${OPTIONS}"
preset sync || fail "sync: $(cat "${T}/said")"
[[ "$(cat "${KITTY}")" == "${LINES_ON}" && "$(cat "${OPTIONS}")" == "['ctrl:swap_lwin_lctl']" ]] || fail "sync on"
echo "@as []" >"${OPTIONS}"
preset sync
[[ ! -e "${KITTY}" ]] || fail "sync off left the file"

# A wrong word changes nothing, a name that is a brand is not one
echo "['caps:escape']" >"${OPTIONS}"
for word in mac apple pc "alt;rm" ""; do
    : >"${T}/log"
    preset "${word}" && fail "took ${word}"
    [[ ! -s "${T}/log" || "$(grep -c "gsettings set" "${T}/log")" == 0 ]] || fail "${word} changed something"
done
[[ "$(cat "${OPTIONS}")" == "['caps:escape']" && ! -e "${KITTY}" ]] || fail "a wrong word changed the options"
echo "test-keyboard-preset: ok"
