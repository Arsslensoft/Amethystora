#!/usr/bin/bash
# Bring your dotfiles (R9-09): /usr/libexec/amethystora-dotfiles against the image's real schemas (GSettings in memory), run from 20-tests.sh and by
# hand (`bash build_files/shared/test-dotfiles.sh [HELPER [SETUP]]`). The fixtures are written from the two formats' public descriptions, not from
# anybody's files. It checks what the helper promises:
#  - both formats are read (variables, blocks, includes inside the home only, a loop of includes, a file that is too large or not text), and
#    garbage of every shape costs no more than its size and never ends in anything but a sentence
#  - each key lands where it should: the same key is said to be the same, a free key is added to the action's own list, a taken key is a clash
#    that is asked and never overwritten, a key that starts a program is only shown, and nothing of the old file's commands is ever written
#  - gaps and the frame come within the schema's ranges, the colour comes to the nearest accent
#  - nothing is written without Apply (--json writes nothing, a "no" writes nothing); what is written is a setup file the setup tool accepts, 0600,
#    with the file that puts back what it replaced
set -uo pipefail

HELPER="${1:-$(dirname "$0")/../../system_files/shared/usr/libexec/amethystora-dotfiles}"
SETUP="${2:-$(dirname "$0")/../../system_files/shared/usr/libexec/amethystora-setup}"
HERE="$(dirname "$(realpath "$0")")"
fail() {
    echo "test-dotfiles: $*" >&2
    exit 1
}
[[ -f "${HELPER}" ]] || fail "no helper at ${HELPER}"
python3 -I -c "import ast,sys; ast.parse(open(sys.argv[1], encoding='utf-8').read())" "${HELPER}" || fail "the helper does not parse"
T="$(realpath "$(mktemp -d)")"
trap 'rm -rf "${T}"' EXIT
mkdir -p "${T}/home" "${T}/schemas" "${T}/bin"

# The image's schemas as this change has them, compiled over the system's, and GSettings in memory: nothing of the real session is read or written
UI_SCHEMAS="${HERE}/../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/schemas"
[[ -d "${UI_SCHEMAS}" ]] || UI_SCHEMAS=/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/schemas
find /usr/share/glib-2.0/schemas -maxdepth 1 -type f \( -name '*.xml' -o -name '*.gschema.override' \) -exec cp -t "${T}/schemas" {} +
cp "${UI_SCHEMAS}"/*.gschema.xml "${T}/schemas/"
glib-compile-schemas "${T}/schemas" 2>"${T}/schemas.log" || { cat "${T}/schemas.log"; fail "the schemas do not compile"; }
export GSETTINGS_SCHEMA_DIR="${T}/schemas" GSETTINGS_BACKEND=memory
export HOME="${T}/home" XDG_CONFIG_HOME="${T}/home/.config" XDG_DATA_HOME="${T}/home/.local/share" XDG_STATE_HOME="${T}/home/.local/state"
export PATH="${T}/bin:${PATH}" LOG="${T}/log"
: >"${LOG}"
# What the setup tool asks of the machine besides GSettings, as test-setup.sh has it
cat >"${T}/bin/flatpak" <<'STUB'
#!/usr/bin/bash
exit 0
STUB
chmod +x "${T}/bin/flatpak"

python3 -I "${HERE}/test-dotfiles.py" "${HELPER}" "${SETUP}" "${T}" || fail "the checks failed"
echo "test-dotfiles: ok"
