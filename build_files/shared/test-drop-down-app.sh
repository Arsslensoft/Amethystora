#!/usr/bin/bash
# Any app as a drop-down (R9-10): `ame desktop windows drop-down-app` (desktop.just) against a stand-in for gsettings, for 20-tests.sh.
# A launcher that is installed is kept as a list of one; terminal puts the image's value back; anything else (a path, a command, an app
# that is not there, two words) changes nothing and runs nothing.
#
#   test-drop-down-app.sh [DESKTOP_JUST]
set -euo pipefail

JUSTFILE="${1:-/usr/share/amethystora/just/desktop.just}"
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
fail() {
    echo "test-drop-down-app: $*" >&2
    exit 1
}
export HOME="${T}/home" XDG_DATA_HOME="${T}/home/.local/share" XDG_DATA_DIRS="${T}/share"
mkdir -p "${HOME}" "${T}/bin" "${T}/share/applications"
touch "${T}/share/applications/org.gnome.Calculator.desktop"
VALUE="${T}/value"
echo "@as []" >"${VALUE}"
cat >"${T}/bin/gsettings" <<STUB
#!/usr/bin/bash
echo "gsettings \$*" >>"${T}/log"
case "\$1 \$3" in
    "get drop-down-app") cat "${VALUE}" ;;
    "set drop-down-app") printf '%s\n' "\$4" >"${VALUE}" ;;
    "reset drop-down-app") echo "@as []" >"${VALUE}" ;;
    *) echo false ;;
esac
STUB
chmod +x "${T}/bin/gsettings"
export PATH="${T}/bin:${PATH}"
app() { : >"${T}/log"; just --justfile "${JUSTFILE}" windows drop-down-app "$@" >"${T}/said" 2>&1; }

app org.gnome.Calculator.desktop || fail "an installed app: $(cat "${T}/said")"
[[ "$(cat "${VALUE}")" == "['org.gnome.Calculator.desktop']" ]] || fail "kept as $(cat "${VALUE}")"
listing="$(just --justfile "${JUSTFILE}" windows)"
grep -qx "drop-down-app \['org.gnome.Calculator.desktop'\]" <<<"${listing}" || fail "not listed: ${listing}"
app terminal || fail "terminal"
[[ "$(cat "${VALUE}")" == "@as []" ]] || fail "terminal left $(cat "${VALUE}")"
app org.gnome.Calculator.desktop
for args in "nothere.desktop" "../etc/x.desktop" "calc" "a.desktop b.desktop" "x;touch${IFS}${T}/pwn.desktop" '$(touch${IFS}x).desktop' "-h"; do
    : >"${T}/log"
    # shellcheck disable=SC2086
    app ${args} && fail "took: ${args}"
    [[ "$(cat "${VALUE}")" == "['org.gnome.Calculator.desktop']" ]] || fail "'${args}' changed it: $(cat "${VALUE}")"
done
[[ ! -e "${T}/pwn.desktop" ]] || fail "something was run"
echo "test-drop-down-app: ok"
