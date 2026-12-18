#!/usr/bin/bash
# Type that looks right (R9-03): `ame desktop letters` (desktop.just) and the theme library's letters_way and
# letters_environment, against stand-ins for gsettings and systemctl, for 20-tests.sh. One choice for every screen; each
# sets GNOME's own font keys; only Like print writes the session's variable (FreeType's stem darkening, in environment.d),
# and every other choice takes it away; balanced is the image's (no file, the keys reset); a wrong word changes nothing.
#
#   test-letters.sh [DESKTOP_JUST] [THEME_LIB]
set -euo pipefail

JUSTFILE="${1:-/usr/share/amethystora/just/desktop.just}"
LIB="${2:-/usr/lib/amethystora/theme/lib.sh}"
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
fail() {
    echo "test-letters: $*" >&2
    exit 1
}
export HOME="${T}/home" XDG_CONFIG_HOME="${T}/home/.config"
mkdir -p "${HOME}" "${T}/bin"
for tool in gsettings systemctl; do
    printf '#!/usr/bin/bash\necho "%s $*" >>"%s/log"\n' "${tool}" "${T}" >"${T}/bin/${tool}"
    chmod +x "${T}/bin/${tool}"
done
export PATH="${T}/bin:${PATH}"
ENV_FILE="${XDG_CONFIG_HOME}/environment.d/60-amethystora-letters.conf"
CHOICE="${XDG_CONFIG_HOME}/amethystora/letters"
# The recipe as it is, reading the library under test
sed "s|/usr/lib/amethystora/theme/lib.sh|${LIB}|" "${JUSTFILE}" >"${T}/desktop.just"
letters() { : >"${T}/log"; just --justfile "${T}/desktop.just" letters "$@" >"${T}/said" 2>&1; }

letters print || fail "print: $(cat "${T}/said")"
[[ "$(cat "${CHOICE}")" == print ]] || fail "print was not kept"
grep -qx 'FREETYPE_PROPERTIES="autofitter:no-stem-darkening=0 cff:no-stem-darkening=0 type1:no-stem-darkening=0 t1cid:no-stem-darkening=0"' \
    "${ENV_FILE}" || fail "the session's variable: $(cat "${ENV_FILE}" 2>&1)"
grep -qx "gsettings set org.gnome.desktop.interface font-rendering manual" "${T}/log" || fail "print's keys"
grep -qx "gsettings set org.gnome.desktop.interface font-hinting slight" "${T}/log" || fail "print hints lightly (darkening needs it)"
grep -qx "gsettings set org.gnome.desktop.interface font-antialiasing grayscale" "${T}/log" || fail "print's smoothing"
grep -q "systemctl --user set-environment FREETYPE_PROPERTIES=autofitter:no-stem-darkening=0" "${T}/log" || fail "apps opened now"
[[ "$(bash -c "source '${LIB}'; letters_way")" == print ]] || fail "letters_way"

letters sharp || fail "sharp"
[[ ! -e "${ENV_FILE}" ]] || fail "sharp left the session's variable"
grep -qx "gsettings set org.gnome.desktop.interface font-hinting full" "${T}/log" || fail "sharp's keys"
grep -qx "systemctl --user unset-environment FREETYPE_PROPERTIES" "${T}/log" || fail "sharp left the variable for apps opened now"
[[ "$(cat "${CHOICE}")" == sharp ]] || fail "sharp was not kept"

letters balanced || fail "balanced"
[[ ! -e "${CHOICE}" && ! -e "${ENV_FILE}" ]] || fail "balanced is not the image's"
for key in font-rendering font-hinting font-antialiasing; do
    grep -qx "gsettings reset org.gnome.desktop.interface ${key}" "${T}/log" || fail "balanced did not reset ${key}"
done
[[ "$(bash -c "source '${LIB}'; letters_way")" == balanced ]] || fail "letters_way with no file"

letters print
letters bold && fail "took bold"
[[ ! -s "${T}/log" && "$(cat "${CHOICE}")" == print && -e "${ENV_FILE}" ]] || fail "a wrong word changed something"
# A file written by hand with anything else is balanced, and the variable follows the file
echo '$(touch /tmp/x)' >"${CHOICE}"
[[ "$(bash -c "source '${LIB}'; letters_way")" == balanced ]] || fail "letters_way took a wrong word"
bash -c "source '${LIB}'; letters_environment"
[[ ! -e "${ENV_FILE}" ]] || fail "letters_environment kept the variable for balanced"
echo "letters: ok"
