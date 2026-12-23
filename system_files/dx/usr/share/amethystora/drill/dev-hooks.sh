# shellcheck shell=bash disable=SC2034
# A hook Python runs at every start, which imports a module of its own library and does nothing
KEY=DEV_HOOKS FINDING=dev-hooks TECHNIQUE=T1546.018 NEEDS=""
standin_what() { gettext "a new startup hook for Python (it does nothing)"; }
drill_pth() {
    local version
    version="$(/usr/bin/python3 -I -c 'import sys; print("%d.%d" % sys.version_info[:2])')"
    echo "${DRILL_HOME:?}/.local/lib/python${version:?}/site-packages/amethystora_drill_${DRILL_TOKEN:?}.pth"
}
standin_ready() { :; }
standin_plant() {
    local path
    path="$(drill_pth)"
    printf 'import sys # amethystora fire drill\n' | drill_create "${path}" dev-hooks
    drill_planted "${path}"
    drill_expect dev-hooks "${path}" "^$(drill_re "~${path#"${DRILL_HOME}"}") runs code at every start of Python: import sys # amethystora fire drill\$"
}
standin_clean() {
    local path
    path="$(drill_pth)"
    drill_remove dev-hooks "${path}"
    drill_removed "${path}"
}
