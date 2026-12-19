#!/usr/bin/bash
# A letter for every app (R9-07): `ame desktop app-letters` (desktop.just) against a stand-in for gsettings that keeps the keys schema's
# `leader` and `letters` in files, for 20-tests.sh. A choice is one letter or digit and an installed launcher's file; a wrong word, a
# path, an app that is not there or a second choice for a letter changes nothing wrong; clear takes one away; on and off are the
# leader key's own list; nothing is run, and nothing but the two keys is written.
#
#   test-app-letters.sh [DESKTOP_JUST]
set -euo pipefail

JUSTFILE="${1:-/usr/share/amethystora/just/desktop.just}"
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
fail() {
    echo "test-app-letters: $*" >&2
    exit 1
}
export HOME="${T}/home" XDG_DATA_HOME="${T}/home/.local/share" XDG_DATA_DIRS="${T}/share"
mkdir -p "${HOME}" "${T}/bin" "${T}/share/applications" "${XDG_DATA_HOME}/applications"
touch "${T}/share/applications/kitty.desktop" "${T}/share/applications/org.gnome.Ptyxis.desktop" "${XDG_DATA_HOME}/applications/mine.desktop"
LETTERS="${T}/letters"
LEADER="${T}/leader"
echo "@as []" >"${LETTERS}"
echo "['<Super>semicolon']" >"${LEADER}"
cat >"${T}/bin/gsettings" <<STUB
#!/usr/bin/bash
echo "gsettings \$*" >>"${T}/log"
file="${T}/\$3"
case "\$1" in
    get) cat "\${file}" ;;
    set) printf '%s\n' "\$4" >"\${file}" ;;
    reset) case "\$3" in letters) echo "@as []" >"\${file}" ;; leader) echo "['<Super>semicolon']" >"\${file}" ;; esac ;;
esac
STUB
chmod +x "${T}/bin/gsettings"
export PATH="${T}/bin:${PATH}"
letters() { : >"${T}/log"; just --justfile "${JUSTFILE}" app-letters "$@" >"${T}/said" 2>&1; }
has() { [[ "$(cat "${LETTERS}")" == "$1" ]]; }

letters list || fail "list: $(cat "${T}/said")"
grep -q "No letters chosen" "${T}/said" || fail "an empty list says so: $(cat "${T}/said")"
letters || fail "no argument lists"

letters set t kitty.desktop || fail "set: $(cat "${T}/said")"
has "['t=kitty.desktop']" || fail "set wrote $(cat "${LETTERS}")"
letters set T org.gnome.Ptyxis || fail "set with a capital and no .desktop: $(cat "${T}/said")"
has "['t=org.gnome.Ptyxis.desktop']" || fail "a second choice for a letter replaces the first: $(cat "${LETTERS}")"
letters set m mine.desktop || fail "an app of the account's own"
has "['t=org.gnome.Ptyxis.desktop', 'm=mine.desktop']" || fail "two choices: $(cat "${LETTERS}")"
letters list
grep -qx "m=mine.desktop" "${T}/said" && grep -qx "t=org.gnome.Ptyxis.desktop" "${T}/said" || fail "list: $(cat "${T}/said")"
letters clear t || fail "clear"
has "['m=mine.desktop']" || fail "clear took the wrong one: $(cat "${LETTERS}")"
letters clear z || fail "clearing a letter that has none is fine"
has "['m=mine.desktop']" || fail "clearing nothing changed it"

# What is refused changes nothing, and writes nothing
before="$(cat "${LETTERS}")"
for args in "set ab kitty.desktop" "set ; kitty.desktop" "set é kitty.desktop" "set t nothere.desktop" "set t ../etc/passwd" "set t /usr/share/applications/kitty.desktop" \
    "set t kitty.desktop;touch${IFS}${T}/pwn" "set t \$(touch${IFS}${T}/pwn).desktop" "set t" "set" "clear" "clear ab" "bogus" "on now"; do
    # shellcheck disable=SC2086
    letters ${args} && fail "took: ${args}"
    [[ "$(cat "${LETTERS}")" == "${before}" ]] || fail "'${args}' changed the list: $(cat "${LETTERS}")"
    grep -q "gsettings set" "${T}/log" && fail "'${args}' wrote"
done
[[ ! -e "${T}/pwn" ]] || fail "something was run"

letters off || fail "off"
[[ "$(cat "${LEADER}")" == "@as []" ]] || fail "off is an empty list: $(cat "${LEADER}")"
letters list
grep -q "is off" "${T}/said" || fail "list does not say it is off"
letters on || fail "on"
[[ "$(cat "${LEADER}")" == "['<Super>semicolon']" ]] || fail "on is the image's key: $(cat "${LEADER}")"
letters reset || fail "reset"
has "@as []" || fail "reset left $(cat "${LETTERS}")"
echo "test-app-letters: ok"
