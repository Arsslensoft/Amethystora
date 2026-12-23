#!/usr/bin/bash
# ame dev audit (amethystora-dev-audit), for 01-tests-dx.sh and tests/ci: which lists a project's lock files ask for, a list
# downloaded whole or not at all, what of the scanner's answer is shown (the fixed version to move to, the rest counted), the
# sandbox the scanner runs in, the weekly refresh's condition and the refusals. Nothing is contacted or fetched.
#   bash test-dev-audit.sh [HELPER]

set -euo pipefail

HELPER="${1:-/usr/libexec/amethystora-dev-audit}"
# `ame` runs a recipe in the folder of the recipes unless it says no-cd: the files a person names are in theirs
RECIPES="$(dirname "$0")/../../system_files/shared/usr/share/amethystora/just/dev.just"
[ -r "${RECIPES}" ] || RECIPES=/usr/share/amethystora/just/dev.just
for recipe in audit; do
    awk -v recipe="${recipe}" '/^\[no-cd\]$/ { found = 1 } $1 == recipe { exit !found } /^$/ { found = 0 }' "${RECIPES}" ||
        { echo "test-dev-audit: the recipe ${recipe} does not start in the folder of the person" >&2; exit 1; }
done
T="$(realpath "$(mktemp -d)")"
trap 'rm -rf "${T}"' EXIT
fail() { echo "test-dev-audit: $*" >&2; exit 1; }

[[ "$("${HELPER}" --nonsense >/dev/null 2>&1; echo $?)" == 64 ]] || fail "an unknown option"
[[ "$("${HELPER}" a b >/dev/null 2>&1; echo $?)" == 64 ]] || fail "two folders"
[[ "$("${HELPER}" refresh sometimes >/dev/null 2>&1; echo $?)" == 64 ]] || fail "an unknown refresh"
mkdir "${T}/empty"
[[ ${EUID} -eq 0 || "$("${HELPER}" "${T}/empty" >/dev/null 2>&1; echo $?)" == 2 ]] || fail "a folder with no lock file"

PYTHONDONTWRITEBYTECODE=1 python3 - "${HELPER}" "${T}" <<'PY'
import importlib.machinery, importlib.util, io, json, os, sys, zipfile

helper, work = sys.argv[1:]
loader = importlib.machinery.SourceFileLoader("audit", helper)
spec = importlib.util.spec_from_loader("audit", loader)
m = importlib.util.module_from_spec(spec)
loader.exec_module(m)


def fail(what):
    sys.exit(f"test-dev-audit: {what}")


def touch(path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, "w").close()


project = os.path.join(work, "project")
touch(os.path.join(project, "package-lock.json"))
touch(os.path.join(project, "tools", "go.mod"))
touch(os.path.join(project, "node_modules", "x", "Cargo.lock"))
os.makedirs(os.path.join(work, "outside"))
touch(os.path.join(work, "outside", "poetry.lock"))
os.symlink(os.path.join(work, "outside"), os.path.join(project, "link"))
if m.ecosystems(project) != ["Go", "npm"]:
    fail(f"the ecosystems: {m.ecosystems(project)}")


class Answer(io.BytesIO):
    headers = {"Content-Length": "3145728"}

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False


asked = []


def serve(data):
    def opener(request, timeout):
        asked.append((request.get_method(), request.full_url))
        return Answer(data)

    return opener


packed = io.BytesIO()
with zipfile.ZipFile(packed, "w") as z:
    z.writestr("a.json", "{}")
cache = os.path.join(work, "cache")
if m.size_of("npm", serve(b"")) != 3145728 or asked[-1] != ("HEAD", "https://osv-vulnerabilities.storage.googleapis.com/npm/all.zip"):
    fail("the size asked")
m.download("npm", cache, serve(packed.getvalue()))
for bad in (b"<html>sorry</html>", b""):
    try:
        m.download("npm", cache, serve(bad))
        fail("took what is not a list")
    except ValueError:
        pass
if open(m.list_path("npm", cache), "rb").read() != packed.getvalue() or len(os.listdir(os.path.dirname(m.list_path("npm", cache)))) != 1:
    fail("the old list was not kept, or a part was left")


def hole(ident, *fixed, name="lodash", kind="SEMVER"):
    events = [{"introduced": "0"}] + [{"fixed": f} for f in fixed]
    return {"id": ident, "summary": "bad\x1b[2J thing", "affected": [{"package": {"name": name}, "ranges": [{"type": kind, "events": events}]}]}


answer = {"results": [{"source": {"path": "/p/package-lock.json"}, "packages": [
    {"package": {"name": "lodash", "version": "4.17.4"}, "vulnerabilities": [
        hole("A", "4.17.11", "3.0.0"), hole("B", "4.17.21"), hole("B", "4.17.21"), hole("C"), hole("D", "1.0", name="other"),
        hole("E", "abc123", kind="GIT")]},
    {"package": {"name": "quiet", "version": "1.0"}, "vulnerabilities": [hole("F", name="quiet")]},
]}]}
found, rest = m.fixes(answer)
if len(found) != 1 or found[0]["move_to"] != "4.17.21" or [h["id"] for h in found[0]["holes"]] != ["A", "B"] or rest != 4:
    fail(f"what is shown: {found} {rest}")
if "\x1b" in json.dumps(found, ensure_ascii=False):
    fail("control characters kept")
if not m.key("1.0.0-rc1") < m.key("1.0.0") < m.key("1.0.1") < m.key("1.0.10") < m.key("v2"):
    fail("the order of versions")

argv = m.sandboxed("/c/osv-scanner", "/p", "/c/osv", "/c/empty.toml")
tail = argv[argv.index("--") + 1:]
if "--unshare-all" not in argv or "--share-net" in argv or "--bind" in argv or "--offline" not in tail or "--offline-vulnerabilities" not in tail:
    fail("the sandbox")
if tail[tail.index("--config") + 1] != "/c/empty.toml" or "--call-analysis=rust" in tail or "--no-call-analysis=rust" not in tail:
    fail("the project's own configuration, or a build of it")

power = os.path.join(work, "power")
for name, kind, online in (("AC", "Mains", "0"), ("BAT0", "Battery", "")):
    os.makedirs(os.path.join(power, name))
    open(os.path.join(power, name, "type"), "w").write(kind + "\n")
    open(os.path.join(power, name, "online"), "w").write(online + "\n")
if m.on_mains(power) or not m.on_mains(os.path.join(work, "empty")):
    fail("on mains")
if m.confirm("download?"):
    fail("downloaded with nobody to ask")
PY
echo "test-dev-audit: ok"
