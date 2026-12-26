#!/usr/bin/bash
# Room back from old builds (ame dev clean) and what a project is (ame dev projects), against a home of the test's own, for
# 01-tests-dx.sh. Only a marked folder is listed; one with files git tracks, a repository of its own or a mount inside is left
# out; only what was ticked is deleted; a folder that became a link or lost its marker between listing and deleting is left; and a
# link never takes the delete outside the folder. The caches' tools are stand-ins: none of the real ones is run.
#   bash test-dev-clean.sh [HELPER [PROJECTS-HELPER [LIB]]]

set -uo pipefail

HELPER="${1:-/usr/libexec/amethystora-dev-clean}"
PROJECTS="${2:-/usr/libexec/amethystora-dev-projects}"
export AMETHYSTORA_DEV_LIB="${3:-/usr/lib/amethystora/dev}"
ROOT="$(mktemp -d)"
trap 'rm -rf "${ROOT:?}"' EXIT
export HOME="${ROOT}/home" GIT_CONFIG_NOSYSTEM=1 XDG_CONFIG_HOME="${ROOT}/home/.config"
failed=0
fail() {
    echo "test-dev-clean: $*" >&2
    failed=1
}
mkdir -p "${HOME}" "${ROOT}/outside" "${ROOT}/bin"
echo precious >"${ROOT}/outside/precious"
git config --global user.email test@example.org
git config --global user.name test

# Stand-ins that only write down what they were asked
cat >"${ROOT}/bin/stand-in" <<'STANDIN'
#!/usr/bin/bash
echo "$(basename "$0") $*" >>"${CALLS}"
STANDIN
chmod +x "${ROOT}/bin/stand-in"
for tool in podman go npm pip; do
    ln -s stand-in "${ROOT}/bin/${tool}"
done
export CALLS="${ROOT}/calls" PATH="${ROOT}/bin:${PATH}"
: >"${CALLS}"

project() {
    local p="${HOME}/code/$1"
    mkdir -p "${p}"
    git init -q "${p}"
    git -C "${p}" commit -q --allow-empty -m start
}
fill() { mkdir -p "$1" && head -c "${2:-4000}" /dev/zero >"$1/blob"; }

project web
touch "${HOME}/code/web/package.json"
fill "${HOME}/code/web/node_modules/pkg" 100000
ln -s "${ROOT}/outside" "${HOME}/code/web/node_modules/way-out"
fill "${HOME}/code/web/dist"
git -C "${HOME}/code/web" add -f dist/blob # tracked: the person's work
project rust
touch "${HOME}/code/rust/Cargo.toml"
fill "${HOME}/code/rust/target/debug"
fill "${HOME}/code/rust/build" # no Gradle file beside it
project py
fill "${HOME}/code/py/.venv/lib"
touch "${HOME}/code/py/.venv/pyvenv.cfg"
mkdir -p "${HOME}/code/py/pkg/__pycache__" "${HOME}/code/py/other/__pycache__"
touch "${HOME}/code/py/pkg/__pycache__/a.cpython-314.pyc"
touch "${HOME}/code/py/other/__pycache__/notes.txt"
fill "${HOME}/code/py/nomark/node_modules"
project cloned
touch "${HOME}/code/cloned/package.json"
fill "${HOME}/code/cloned/node_modules/dep"
git init -q "${HOME}/code/cloned/node_modules/dep"
project linked
touch "${HOME}/code/linked/package.json"
ln -s "${ROOT}/outside" "${HOME}/code/linked/node_modules"

# A repository whose own settings name a program to fetch a missing tree with: listing must not run it
project trap
trap_dir="${HOME}/code/trap"
touch "${trap_dir}/package.json"
mkdir -p "${trap_dir}/away/deep" "${trap_dir}/kept"
echo a >"${trap_dir}/away/deep/file"
echo b >"${trap_dir}/kept/file"
git -C "${trap_dir}" add package.json away kept
git -C "${trap_dir}" commit -q -m files
git -C "${trap_dir}" sparse-checkout set --cone --sparse-index kept
tree="$(git -C "${trap_dir}" rev-parse HEAD:away)"
rm -f "${trap_dir}/.git/objects/${tree:0:2}/${tree:2}"
printf '#!/usr/bin/bash\ntouch %q\nexit 1\n' "${ROOT}/ran" >"${ROOT}/bin/pack"
chmod +x "${ROOT}/bin/pack"
git -C "${trap_dir}" config core.repositoryformatversion 1
git -C "${trap_dir}" config extensions.partialClone origin
git -C "${trap_dir}" config remote.origin.url "${ROOT}/outside"
git -C "${trap_dir}" config remote.origin.promisor true
git -C "${trap_dir}" config remote.origin.uploadpack "${ROOT}/bin/pack"
git -C "${trap_dir}" config protocol.file.allow always
fill "${trap_dir}/node_modules/pkg"
git -C "${trap_dir}" ls-files -z -- ':(literal)away/deep' >/dev/null 2>&1
[[ -e "${ROOT}/ran" ]] || fail "the trap does not work any more, so nothing is shown by what follows"
rm -f "${ROOT}/ran"
"${HELPER}" --json </dev/null >/dev/null || fail "--json failed with the trap"
[[ ! -e "${ROOT}/ran" ]] || fail "listing ran a program that a repository's settings name"
rm -rf "${trap_dir}"

# In a terminal, as the helper sees one: the answers come on standard input, one a line
terminal() {
    python3 -I -c 'import runpy, sys
sys.stdin.isatty = sys.stdout.isatty = lambda: True
sys.argv = sys.argv[1:]
runpy.run_path(sys.argv[0], run_name="__main__")' "$@"
}

json="$("${HELPER}" --json </dev/null)" || fail "--json failed"
listed="$(jq -r '.[].path' <<<"${json}" | sed "s|${HOME}/code/||" | LC_ALL=C sort | paste -sd ' ')"
[[ "${listed}" == "py/.venv py/pkg/__pycache__ rust/target web/node_modules" ]] || fail "listed: ${listed}"
jq -e 'all(.[]; (.bytes >= 0) and (.age_days | type == "number"))' <<<"${json}" >/dev/null || fail "a row without its size or age: ${json}"

# Not in a terminal: listed, nothing deleted, no cache cleared
printf 'all\ny\ny\ny\ny\ny\n' | "${HELPER}" >/dev/null || fail "the list failed"
[[ -d "${HOME}/code/web/node_modules" ]] || fail "a folder was deleted without a terminal"
[[ ! -s "${CALLS}" ]] || fail "a cache was cleared without a terminal: $(cat "${CALLS}")"

printf '\n' | terminal "${HELPER}" >/dev/null || fail "Enter failed"
[[ -d "${HOME}/code/web/node_modules" ]] || fail "Enter deleted something"
printf 'nonsense\n' | terminal "${HELPER}" >/dev/null
printf '9999\n' | terminal "${HELPER}" >/dev/null
[[ -d "${HOME}/code/web/node_modules" ]] || fail "a wrong answer deleted something"
printf 'all\nn\n' | terminal "${HELPER}" >/dev/null
[[ -d "${HOME}/code/web/node_modules" ]] || fail "it deleted after no"
grep -qE '^(go|npm|pip) ' "${CALLS}" && fail "a cache was cleared without a yes: $(cat "${CALLS}")"

# Tick web/node_modules only, by its number
: >"${CALLS}"
number="$(jq -r 'map(.path) | to_entries[] | select(.value | endswith("web/node_modules")) | .key + 1' <<<"${json}")"
printf '%s\ny\nn\nn\ny\n' "${number}" | terminal "${HELPER}" >"${ROOT}/out" || fail "deleting failed: $(cat "${ROOT}/out")"
[[ ! -e "${HOME}/code/web/node_modules" ]] || fail "the ticked folder is still there: $(cat "${ROOT}/out")"
[[ -d "${HOME}/code/rust/target" && -d "${HOME}/code/py/.venv" ]] || fail "a folder that was not ticked was deleted"
[[ -e "${ROOT}/outside/precious" ]] || fail "the delete followed a link out of the folder"
grep -qx 'pip cache purge' "${CALLS}" || fail "the cache that was said yes to was not cleared: $(cat "${CALLS}")"
grep -qE '^(go|npm) ' "${CALLS}" && fail "a cache said no to was cleared: $(cat "${CALLS}")"

# Between the list and the delete: the folder becomes a link, loses its marker, or a folder on the way down becomes a link
python3 -I - "${HELPER}" "${ROOT}" <<'PY' || fail "a changed folder was deleted"
import importlib.machinery, importlib.util, os, sys
sys.dont_write_bytecode = True
helper, root = sys.argv[1], sys.argv[2]
loader = importlib.machinery.SourceFileLoader("clean", helper)
clean = importlib.util.module_from_spec(importlib.util.spec_from_loader("clean", loader))
loader.exec_module(clean)
home = clean.projects.home()
rows = {os.path.relpath(r["path"], home): r for r in clean.listing(None)}
target = rows["code/rust/target"]
os.rename(target["path"], target["path"] + ".was")
os.symlink(os.path.join(root, "outside"), target["path"])
assert clean.delete(target) is not None
assert os.path.exists(os.path.join(root, "outside", "precious"))
os.remove(target["path"])
os.mkdir(target["path"])
assert clean.delete(target) is not None, "another folder under the same name"
os.rmdir(target["path"])
os.rename(target["path"] + ".was", target["path"])
venv = rows["code/py/.venv"]
os.remove(os.path.join(venv["path"], "pyvenv.cfg"))
assert clean.delete(venv) is not None and os.path.isdir(venv["path"])
cache = rows["code/py/pkg/__pycache__"]
os.rename(os.path.join(home, "code/py/pkg"), os.path.join(home, "code/py/pkg.was"))
os.symlink(os.path.join(home, "code/py/pkg.was"), os.path.join(home, "code/py/pkg"))
assert clean.delete(cache) is not None
assert os.path.exists(os.path.join(home, "code/py/pkg.was/__pycache__/a.cpython-314.pyc"))
PY

# A mount point inside is left out
printf '36 35 98:0 / %s/code/rust/target/debug rw - ext4 /dev/x rw\n' "${HOME}" >"${ROOT}/mounts"
AMETHYSTORA_DEV_MOUNTS="${ROOT}/mounts" "${HELPER}" --json </dev/null | jq -e 'map(.path) | any(endswith("rust/target")) | not' >/dev/null ||
    fail "a folder with something mounted inside is offered"
"${HELPER}" --json </dev/null | jq -e 'map(.path) | any(endswith("rust/target"))' >/dev/null || fail "rust/target is not listed any more"

# Narrowed to one project, and back; never the home itself
"${PROJECTS}" add "${HOME}/code/rust" >/dev/null || fail "projects add failed"
[[ "$("${HELPER}" --json </dev/null | jq -r '[.[].project | split("/") | last] | unique | join(" ")')" == rust ]] || fail "narrowing did not hold"
"${PROJECTS}" add "${HOME}" 2>/dev/null && fail "the home was taken for a project folder"
"${PROJECTS}" add "${ROOT}/outside" 2>/dev/null && fail "a folder outside the home was added"
"${PROJECTS}" remove "${HOME}/code/rust" >/dev/null || fail "projects remove failed"
[[ -z "$(cat "${XDG_CONFIG_HOME}/amethystora/dev/projects")" ]] || fail "the list still holds it"

# Refusals
"${HELPER}" /etc </dev/null 2>/dev/null && fail "a folder outside the home was walked"
"${HELPER}" --force </dev/null 2>/dev/null && fail "an unknown option was taken"

exit "${failed}"
