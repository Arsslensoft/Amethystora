#!/usr/bin/bash
# Known vulnerabilities (ADVISORIES, amethystora-advisories), for 20-tests.sh and tests/ci: the comparison of a made-up answer of
# Bodhi's with a made-up list of packages (older, equal, newer, a package Fedora did not build, a fix in the waiting image),
# what of the server's text is kept, the request (which says the release and nothing about the machine), the month's full fetch,
# the notice said once, and a failed check keeping the last findings. Nothing is contacted and nothing is written outside a
# temporary folder.
#   bash test-advisories.sh [HELPER]

set -euo pipefail

HELPER="${1:-/usr/libexec/amethystora-advisories}"
T="$(realpath "$(mktemp -d)")"
trap 'rm -rf "${T}"' EXIT
fail() { echo "test-advisories: $*" >&2; exit 1; }

[[ "$("${HELPER}" >/dev/null 2>&1; echo $?)" == 64 ]] || fail "no arguments"
[[ ${EUID} -eq 0 || "$("${HELPER}" check >/dev/null 2>&1; echo $?)" == 77 ]] || fail "an account ran the check"

PYTHONDONTWRITEBYTECODE=1 python3 - "${HELPER}" "${T}" <<'PY'
import importlib.machinery, importlib.util, io, json, os, sys, urllib.parse

helper, work = sys.argv[1:]
loader = importlib.machinery.SourceFileLoader("advisories", helper)
spec = importlib.util.spec_from_loader("advisories", loader)
m = importlib.util.module_from_spec(spec)
loader.exec_module(m)


def fail(what):
    sys.exit(f"test-advisories: {what}")


def update(alias, severity, nvr, stable="2026-12-01 10:00:00", epoch=0, **more):
    return {"alias": alias, "severity": severity, "date_stable": stable, "builds": [{"nvr": nvr, "epoch": epoch}],
            "bugs": [{"bug_id": 7, "title": "\x1b[31mhostile"}], "title": "x\x1b[2J", **more}


ANSWER = [update("FEDORA-2026-aaaaaaaaaa", "high", "curl-8.1.0-2.fc45"),
          update("FEDORA-2026-bbbbbbbbbb", "medium", "curl-8.1.0-3.fc45"),
          update("FEDORA-2026-cccccccccc", "urgent", "kernel-6.20.1-200.fc45", stable="2026-12-20 10:00:00"),
          update("FEDORA-2026-dddddddddd", "urgent", "bash-5.3-1.fc45"),
          update("FEDORA-2026-eeeeeeeeee", "high", "mesa-30.0-1.fc45"),
          update("bad alias; rm", "urgent", "zlib-9.9-1.fc45"),
          update("FEDORA-2026-ffffffffff", "catastrophic", "evil\x1b-1-1")]

# Only the fields kept, each held to its shape
kept = dict(filter(None, map(m.read_update, ANSWER + [None, 3, {}])))
if len(kept) != 6 or "title" in json.dumps(kept) or "\x1b" in json.dumps(kept):
    fail(f"what was kept: {kept}")
if kept["FEDORA-2026-ffffffffff"] != {"severity": "unspecified", "stable": 1796119200, "builds": [], "bugs": [7]}:
    fail(f"a severity or a build not taken: {kept['FEDORA-2026-ffffffffff']}")

# The request names the release and nothing else
seen = []


class Answer(io.BytesIO):
    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False


def opener(request, timeout):
    seen.append(request.full_url)
    return Answer(json.dumps({"updates": ANSWER, "pages": 1}).encode())


m.fetch_page("45", 1, 0, opener)
query = urllib.parse.parse_qs(urllib.parse.urlsplit(seen[0]).query)
if sorted(query) != ["page", "releases", "rows_per_page", "status", "type"] or query["releases"] != ["F45"]:
    fail(f"the request: {query}")
if not seen[0].startswith("https://bodhi.fedoraproject.org/updates/?"):
    fail("another server")
for bad in (b"[]", b"{}", b"x", b" " * (m.MOST_BYTES + 2)):
    try:
        m.fetch_page("45", 1, 0, lambda *a, **k: Answer(bad))
        fail("took a bad answer")
    except ValueError:
        pass

# The whole list at first and after a month, what was pushed lately otherwise; never more pages than a release has
pages = lambda release, page, since: (seen.append(since), {"updates": ANSWER, "pages": 1})[1]
cache = m.fetch("45", {}, 10**9, pages)
if seen[-1] != 0 or len(cache["updates"]) != 6:
    fail("the first fetch")
m.fetch("45", cache, 10**9 + 86400, pages)
if seen[-1] != 10**9 - 3 * 86400:
    fail("the daily fetch")
m.fetch("45", cache, 10**9 + 40 * 86400, pages)
if seen[-1] != 0:
    fail("the monthly fetch")
m.fetch("46", cache, 10**9, pages)
if seen[-1] != 0:
    fail("a new release")
try:
    m.fetch("45", {}, 10**9, lambda r, p, s: {"updates": [], "pages": 10**6})
    fail("an endless list")
except ValueError:
    pass

# rpm's order, held to rpm's own where rpm is there to ask
ORDER = [("1.0", "1.0", 0), ("1.0", "1.1", -1), ("2.0.1", "2.0", 1), ("1.0a", "1.0", 1), ("1.0", "1.a", 1),
         ("10", "9", 1), ("1.05", "1.5", 0), ("1.0~rc1", "1.0", -1), ("1.0~rc1", "1.0~rc2", -1), ("1.0^", "1.0", 1),
         ("1.0^git1", "1.0.1", -1), ("1.0^git1", "1.0^git2", -1), ("1.0~rc1^git1", "1.0~rc1", 1), ("1_0", "1.0", 0),
         ("2a", "2.0", -1), ("fc45", "fc44", 1), ("1.fc45", "1.fc45.1", -1)]
for first, second, expected in ORDER:
    if m.vercmp(first, second) != expected or m.vercmp(second, first) != -expected:
        fail(f"the order of {first} and {second}: {m.vercmp(first, second)}")
    if os.path.exists("/usr/bin/rpm"):
        import subprocess
        said = subprocess.run(["rpm", "--eval", f'%{{lua:print(rpm.vercmp("{first}","{second}"))}}'],
                              capture_output=True, text=True).stdout.strip()
        if said in ("-1", "0", "1") and int(said) != expected:
            fail(f"rpm orders {first} and {second} as {said}")
if m.rpm_compare(("1", "1.0", "1"), ("0", "9.0", "1")) != 1:
    fail("the epoch comes first")

# The comparison
packages = m.installed_packages("\n".join([
    "curl\t0\tcurl-8.1.0-1.fc45.src.rpm\tFedora Project",
    "libcurl\t0\tcurl-8.1.0-1.fc45.src.rpm\tFedora Project",
    "kernel-core\t0\tkernel-6.19.0-100.fc45.src.rpm\tFedora Project",
    "bash\t0\tbash-5.3-1.fc45.src.rpm\tFedora Project",
    "mesa\t0\tmesa-31.0-1.fc45.src.rpm\tFedora Project",
    "ffmpeg\t0\tffmpeg-7.0-1.fc45.src.rpm\tnegativo17",
    "gpg-pubkey\t0\t(none)\t(none)",
    "broken line",
]))
waiting = {"system": {"built": 1796300000}, "packages": []}
findings, uncovered = m.compare(packages, kept, waiting)
by = {f["package"]: f for f in findings}
if sorted(by) != ["curl", "kernel"]:
    fail(f"equal or newer counted, or older missed: {sorted(by)}")
if by["curl"]["severity"] != "high" or by["curl"]["fixed"] != "8.1.0-3.fc45" or len(by["curl"]["advisories"]) != 2:
    fail(f"curl: {by['curl']}")
if by["curl"]["waiting"] != "fixes" or by["kernel"]["waiting"] != "not-yet" or findings[0]["package"] != "kernel":
    fail(f"the waiting image or the order: {findings}")
if not by["curl"]["url"].endswith("bbbbbbbbbb"):
    fail("the advisory linked is not the one with the newest fix")
if uncovered != {"negativo17": 1}:
    fail(f"not covered: {uncovered}")
if m.compare(packages, kept, {})[0][0]["waiting"] is not None:
    fail("no update waits")

# Said once for each advisory
said = []
m.notify(findings, work, run=lambda argv, **k: said.append(argv))
m.notify(findings, work, run=lambda argv, **k: said.append(argv))
if len(said) != 1 or "--admins" not in said[0] or "--security" not in said[0]:
    fail(f"the notice: {said}")

# A check that fails keeps what the last one found, and says why
folder = os.path.join(work, "state")
os.makedirs(folder)
with open(os.path.join(folder, "status.json"), "w") as out:
    json.dump({"checked": 1, "findings": findings, "total": 2}, out)


def broken(*_):
    raise OSError("no\x1b network")


with open("/etc/os-release") as handle:
    release = m.release_of(handle.read())
if release:
    with open(os.path.join(folder, "cache.json"), "w") as out:
        json.dump({"release": release, "fetched": 0, "full": 0, "updates": {}}, out)
if m.check(folder, broken) != 1:
    fail("a failed check succeeded")
status = m.read_json(os.path.join(folder, "status.json"), {})
if status["total"] != 2 or "network" not in status["error"] or "\x1b" in status["error"]:
    fail(f"after a failure: {status}")
# Within the day, a check compares again and downloads nothing
if release and os.path.exists("/usr/bin/rpm"):
    import time
    with open(os.path.join(folder, "cache.json"), "w") as out:
        json.dump({"release": release, "fetched": int(time.time()) - 3600, "full": int(time.time()), "updates": {}}, out)
    if m.check(folder, broken) != 0 or m.read_json(os.path.join(folder, "status.json"), {})["total"] != 0:
        fail("a second check of the day downloaded")
    with open(os.path.join(folder, "status.json"), "w") as out:
        json.dump({**status, "findings": findings}, out)
text = io.StringIO()
m.show(status, text)
if "kernel" not in text.getvalue() or "failed" not in text.getvalue():
    fail("the words")
PY
echo "test-advisories: ok"
