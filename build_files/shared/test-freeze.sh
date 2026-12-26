#!/usr/bin/bash
# Freeze what happened (ame security freeze), for 01-tests-dx.sh and tests/ci: the process table without environments unless asked,
# start-up files never read through a link an account made, a command's output bounded, a memory program that is not the pinned one
# never run, the timeline in order with text made harmless, the list of hashes, and the refusals. Against stand-ins in a
# temporary folder; nothing is collected from the machine but this test's own process.
#   bash test-freeze.sh [HELPER]

set -euo pipefail

HELPER="${1:-/usr/libexec/amethystora-freeze}"
# `ame` runs a recipe in the folder of the recipes unless it says no-cd: the files a person names are in theirs
RECIPES="$(dirname "$0")/../../system_files/shared/usr/share/amethystora/just/security.just"
[ -r "${RECIPES}" ] || RECIPES=/usr/share/amethystora/just/security.just
for recipe in freeze; do
    awk -v recipe="${recipe}" '/^\[no-cd\]$/ { found = 1 } $1 == recipe { exit !found } /^$/ { found = 0 }' "${RECIPES}" ||
        { echo "test-freeze: the recipe ${recipe} does not start in the folder of the person" >&2; exit 1; }
done
T="$(realpath "$(mktemp -d)")"
trap 'rm -rf "${T}"' EXIT
fail() { echo "test-freeze: $*" >&2; exit 1; }

[[ "$("${HELPER}" >/dev/null 2>&1; echo $?)" == 64 ]] || fail "no arguments"
[[ ${EUID} -eq 0 || "$("${HELPER}" list >/dev/null 2>&1; echo $?)" == 77 ]] || fail "an account listed bundles"

PYTHONDONTWRITEBYTECODE=1 SECRET_TOKEN=do-not-keep python3 - "${HELPER}" "${T}" <<'PY'
import hashlib, importlib.machinery, importlib.util, io, json, os, sys

helper, work = sys.argv[1:]
loader = importlib.machinery.SourceFileLoader("freeze", helper)
spec = importlib.util.spec_from_loader("freeze", loader)
m = importlib.util.module_from_spec(spec)
loader.exec_module(m)


def fail(what):
    sys.exit(f"test-freeze: {what}")


def put(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as out:
        out.write(data)


# Environments only when asked
table, held, env = m.processes()
me = [p for p in table if p["pid"] == os.getpid()]
if env or not me or not me[0]["sha256"] or "do-not-keep" in json.dumps(table) + json.dumps(held):
    fail("the process table holds an environment, or not this process")
if "do-not-keep" not in json.dumps(m.processes(environments=True)[2]):
    fail("asked for environments, none kept")

# What starts by itself: a link an account made is never followed, at the end or on the way
home = os.path.join(work, "home", "eve")
put(os.path.join(work, "secret"), b"root only words")
put(os.path.join(home, ".bashrc"), b"alias ll='ls -l'\n")
put(os.path.join(home, ".config", "autostart", "a.desktop"), b"[Desktop Entry]\n")
os.symlink(os.path.join(work, "secret"), os.path.join(home, ".profile"))
os.symlink(os.path.join(work, "secret"), os.path.join(home, ".config", "autostart", "b.desktop"))
os.symlink(work, os.path.join(home, ".local"))
put(os.path.join(work, "bin", "x"), b"root only words")
# A folder beside the files, as every UNIT.d is, once ended the whole freeze; a pipe must not hold it either
put(os.path.join(home, ".config", "autostart", "kept.d", "override.conf"), b"[Service]\n")
os.mkfifo(os.path.join(home, ".config", "autostart", "pipe.desktop"))
bundle = m.Bundle(os.path.join(work, "bundle"))
os.mkdir(bundle.path, 0o700)
m.home_startup(bundle, [home])
kept = [json.loads(line)["path"] for line in open(os.path.join(bundle.path, "startup", "homes.jsonl"))]
if sorted(kept) != [".bashrc", ".config/autostart/a.desktop", ".config/autostart/kept.d/override.conf"]:
    fail(f"start-up files: {kept}")
for name in os.listdir(os.path.join(bundle.path, "startup", "homes")):
    if b"root only" in open(os.path.join(bundle.path, "startup", "homes", name), "rb").read():
        fail("a link was followed")

for link in (".profile", ".config/autostart/b.desktop", ".local"):
    if not any(f"eve: {link} is a link to {work}" in f for f in bundle.failed):
        fail(f"a link that was not followed is not said: {link} {bundle.failed}")

# Names made to sort first do not hide the others: the cut is said, and a unit's drop-ins are read
full = os.path.join(work, "home", "mallory")
for number in range(201):
    put(os.path.join(full, ".config", "autostart", f"{number:03d}.desktop"), b"x")
for wanted in (".config/systemd/user/a.service.d/override.conf", ".local/share/systemd/user/b.service", ".zshenv", ".bash_login",
               ".config/fish/config.fish", ".bashrc.d/c"):
    put(os.path.join(full, wanted), b"x")
os.makedirs(os.path.join(full, ".config/systemd/user/default.target.wants"))
os.symlink("../a.service", os.path.join(full, ".config/systemd/user/default.target.wants/a.service"))
os.makedirs(os.path.join(full, ".config/systemd/user/default.target.upholds"))
os.symlink("../b.service", os.path.join(full, ".config/systemd/user/default.target.upholds/b.service"))
put(os.path.join(full, ".config/systemd/user.control/b.service.d/50.conf"), b"x")
cut = m.Bundle(os.path.join(work, "cut"))
os.mkdir(cut.path, 0o700)
m.home_startup(cut, [full])
kept = [json.loads(line)["path"] for line in open(os.path.join(cut.path, "startup", "homes.jsonl"))]
if cut.failed != ["startup of mallory: .config/autostart: 1 more names not copied"]:
    fail(f"the cut: {cut.failed}")
for wanted in (".config/systemd/user/a.service.d/override.conf", ".local/share/systemd/user/b.service", ".zshenv", ".bash_login",
               ".config/fish/config.fish", ".bashrc.d/c"):
    if wanted not in kept:
        fail(f"not in the bundle: {wanted}")

if ".config/systemd/user.control/b.service.d/50.conf" not in kept:
    fail("systemctl's own drop-ins are not in the bundle")
turned = [json.loads(line) for line in open(os.path.join(cut.path, "startup", "enabled.jsonl"))]
if sorted(turned, key=lambda one: one["to"]) != [{"account": "mallory", "path": f".config/systemd/user/default.target.{how}/{one}.service", "to": f"../{one}.service"} for how, one in (("wants", "a"), ("upholds", "b"))]:
    fail(f"the units turned on: {turned}")

# A command's output is bounded, one that is missing is said
bundle.command("logs/endless", ["yes"], seconds=20, most=10000)
if os.path.getsize(os.path.join(bundle.path, "logs", "endless")) != 10000:
    fail("an endless program was not cut")
bundle.command("logs/silent", ["sleep", "30"], seconds=1)
if not any("logs/silent" in f for f in bundle.failed):
    fail("a silent program was waited for")
bundle.command("logs/none", ["/no/such/program"])
if not any("logs/none" in f for f in bundle.failed):
    fail("a missing program was not said")

# Memory: only the pinned program runs
pin = os.path.join(work, "pin.json")
put(pin, json.dumps({"sha256": hashlib.sha256(b"the pinned one").hexdigest()}).encode())
program = os.path.join(work, "evil")
put(program, f"#!/bin/sh\ntouch {work}/ran\n".encode())
os.chmod(program, 0o755)
m.memory(bundle, program, pin)
if os.path.exists(os.path.join(work, "ran")) or os.path.exists(os.path.join(bundle.path, "acquire")):
    fail("a program that is not the pinned one ran or was kept")
if not any("not the one" in f for f in bundle.failed):
    fail("nothing said of the wrong program")

# The timeline: in order, control characters gone, a broken line skipped
line = m.timeline([{"started": 200.0, "name": "b", "pid": 2, "exe": "/b"}],
                  '{"time": 100, "level": "critical", "text": "a\\u001b[2Jx"}\nnot json\n{"time":"z"}\n',
                  "150.5 host kernel: hello\nbroken\n")
rows = line.splitlines()
if len(rows) != 3 or "watcher" not in rows[0] or "journal" not in rows[1] or "started" not in rows[2] or "\x1b" in line:
    fail(f"the timeline: {rows}")

# The list of hashes covers the files and not itself
text = m.manifest(bundle.path)
if "startup/homes.jsonl" not in text or "manifest" in text:
    fail("the manifest")

# Names and signatures
for bad in ("..", "../../etc", "20260101-00000", "x"):
    try:
        m.bundle_path(bad, work)
    except SystemExit:
        continue
    fail(f"took {bad} for a bundle")
os.mkdir(os.path.join(work, "20260101-000000"))
try:
    m.place("20260101-000000", "sig", io.BytesIO(b"x" * 20000), work)
    fail("an endless signature was kept")
except SystemExit:
    pass
m.place("20260101-000000", "sig", io.BytesIO(b"sig"), work)
try:
    m.place("20260101-000000", "sig", io.BytesIO(b"other"), work)
    fail("a signature was written over")
except FileExistsError:
    pass

# A full disk (a largest file size stands for it): said, the rest goes on, and a bundle that did not end says so
import collections, contextlib, resource
m.shutil.disk_usage = lambda _path: collections.namedtuple("usage", "free")(1 << 60)
m.COMMANDS, m.LOGS = (), ()
m.homes, m.snapshot = (lambda: []), (lambda _bundle: None)
m.NET_EVIDENCE = m.AUDIT_LOG = m.EVENTS = m.STATUS = os.path.join(work, "none")
m.Bundle.command = lambda self, name, argv, **kwargs: None


@contextlib.contextmanager
def room_for(size):
    before = resource.getrlimit(resource.RLIMIT_FSIZE)
    resource.setrlimit(resource.RLIMIT_FSIZE, (size, before[1]))
    try:
        yield
    finally:
        resource.setrlimit(resource.RLIMIT_FSIZE, before)


def frozen(shelf, started):
    m.processes = lambda environments=False: ([{"started": started, "name": "n" * 100, "pid": n, "exe": "/x"}
                                               for n in range(50)], [], [])
    said = io.StringIO()
    with contextlib.redirect_stderr(said), contextlib.redirect_stdout(io.StringIO()), room_for(2000):
        status = m.collect(False, None, shelf)
    with contextlib.redirect_stdout(io.StringIO()) as listed:
        m.listing(shelf)
    return status, listed.getvalue().split(), said.getvalue()


status, listed, said = frozen(os.path.join(work, "full"), 100.0)
if status != 1 or listed[1:] != ["(unfinished)"] or "freeze remove" not in said:
    fail(f"a freeze a full disk ended: {status} {listed} {said}")
with contextlib.redirect_stdout(io.StringIO()) as shown:
    m.show(listed[0], os.path.join(work, "full"))
if "unfinished" not in shown.getvalue():
    fail("an unfinished bundle is shown as a whole one")
status, listed, said = frozen(os.path.join(work, "part"), 0)
if status != 0 or len(listed) != 1 or "processes.jsonl: not written whole" not in said:
    fail(f"one part that did not fit: {status} {listed} {said}")
pinned = f"#!/bin/sh\ntouch {work}/ran-in-part\n#{'x' * 5000}\n".encode()
put(pin, json.dumps({"sha256": hashlib.sha256(pinned).hexdigest()}).encode())
put(program, pinned)
with room_for(2000):
    m.memory(bundle, program, pin)
if os.path.exists(os.path.join(work, "ran-in-part")) or os.path.exists(os.path.join(bundle.path, "acquire")):
    fail("a program written in part ran or was kept")

# Removing: the one named, or all of them, never through a link and never anything but a bundle
shelf = os.path.join(work, "shelf")
for name in ("20260101-000000", "20260102-000000", "20260103-000000"):
    put(os.path.join(shelf, name, "net-guard", "proof"), b"packets")
put(os.path.join(shelf, "notes", "mine"), b"not a bundle")
os.symlink(os.path.join(work, "bin"), os.path.join(shelf, "20260101-000000", "way-out"))
os.symlink(os.path.join(work, "bin"), os.path.join(shelf, "20260104-000000"))
for bad in ("notes", "..", "20260104-000000", "20260109-000000"):
    try:
        m.remove(bad, shelf)
        fail(f"removed {bad}")
    except SystemExit:
        pass
m.remove("20260101-000000", shelf)
if sorted(os.listdir(shelf)) != ["20260102-000000", "20260103-000000", "20260104-000000", "notes"]:
    fail(f"after removing one: {os.listdir(shelf)}")
os.unlink(os.path.join(shelf, "20260104-000000"))
m.remove("all", shelf)
if os.listdir(shelf) != ["notes"] or not os.path.exists(os.path.join(work, "bin", "x")):
    fail(f"after removing all: {os.listdir(shelf)}")
PY
echo "test-freeze: ok"
