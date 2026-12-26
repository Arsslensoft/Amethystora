#!/usr/bin/bash
# Open safely (ame apps open-safely, Files' Scripts menu), for 20-tests.sh and tests/ci: the app chosen for a type and the refusal
# when there is none, the copy taken through one descriptor (never a link, a folder or a pipe, a name that starts with a dash
# included), the closed flags of every run, and the stand-in portal's refusals. Nothing is started.
#   bash test-open-safely.sh [HELPER]

set -euo pipefail

HELPER="${1:-/usr/libexec/amethystora-open-safely}"
# `ame` runs a recipe in the folder of the recipes unless it says no-cd: the files a person names are in theirs
RECIPES="$(dirname "$0")/../../system_files/shared/usr/share/amethystora/just/apps.just"
[ -r "${RECIPES}" ] || RECIPES=/usr/share/amethystora/just/apps.just
for recipe in open-safely; do
    awk -v recipe="${recipe}" '/^\[no-cd\]$/ { found = 1 } $1 == recipe { exit !found } /^$/ { found = 0 }' "${RECIPES}" ||
        { echo "test-open-safely: the recipe ${recipe} does not start in the folder of the person" >&2; exit 1; }
done
T="$(realpath "$(mktemp -d)")"
trap 'rm -rf "${T}"' EXIT
fail() { echo "test-open-safely: $*" >&2; exit 1; }

[[ "$("${HELPER}" >/dev/null 2>&1; echo $?)" == 64 ]] || fail "no arguments"
[[ "$("${HELPER}" "${T}/x" >/dev/null 2>&1; echo $?)" == 64 ]] || fail "a path without --"

mkdir "${T}/in" "${T}/out"
printf 'hello\n' >"${T}/in/-dash.txt"
printf 'secret\n' >"${T}/in/secret"
ln -s secret "${T}/in/link"
mkfifo "${T}/in/pipe"

PYTHONDONTWRITEBYTECODE=1 python3 - "${HELPER}" "${T}" <<'PY'
import importlib.machinery, importlib.util, os, stat, sys

helper, work = sys.argv[1:]
loader = importlib.machinery.SourceFileLoader("opensafely", helper)
spec = importlib.util.spec_from_loader("opensafely", loader)
m = importlib.util.module_from_spec(spec)
loader.exec_module(m)


def fail(what):
    sys.exit(f"test-open-safely: {what}")


# The app for a type: the account's Flatpak default, then the image's, then nothing
none = lambda _t: None
yes = lambda _a: True
no = lambda _a: False
if m.choose_app("image/png", yes, none) != ("org.gnome.Loupe", True):
    fail("an image")
if m.choose_app("application/pdf", no, none) != ("org.gnome.Papers", False):
    fail("an app not installed is offered, not run")
if m.choose_app("text/html", yes, none)[0] != "org.gnome.TextEditor":
    fail("a web page opens as text")
if m.choose_app("text/plain", yes, lambda _t: "com.example.Editor") != ("com.example.Editor", True):
    fail("the account's Flatpak default")
if m.choose_app("text/plain", no, lambda _t: "com.example.Editor") != ("org.gnome.TextEditor", False):
    fail("a default that is gone")
if m.choose_app("application/vnd.openxmlformats-officedocument.wordprocessingml.document", yes, none)[0] != "org.libreoffice.LibreOffice":
    fail("an office file")
if m.choose_app("application/x-executable", yes, none) != (None, False):
    fail("a program is not opened")

# The copy: a plain file only, read-only, its name kept, a dash included
out = os.path.join(work, "out")
copy = m.copy_in(os.path.join(work, "in", "-dash.txt"), out)
if copy != os.path.join(out, "-dash.txt") or open(copy).read() != "hello\n" or stat.S_IMODE(os.stat(copy).st_mode) != 0o400:
    fail("the copy")
for bad in ("link", "pipe", ".", "gone"):
    try:
        m.copy_in(os.path.join(work, "in", bad), out)
    except (ValueError, OSError):
        continue
    fail(f"{bad} was copied")

# Every run is closed: the app's and each sandbox it asks for
app_args = m.closed_args("org.gnome.Loupe", extra=["--socket=wayland"], bus=True)
spawned = m.closed_args("org.gnome.Loupe", command="prlimit")
for args in (app_args, spawned):
    for flag in ("--sandbox", "--unshare=network", "--nofilesystem=host", "--nofilesystem=home", "--no-documents-portal",
                 "--nosocket=x11", "--die-with-parent"):
        if flag not in args:
            fail(f"a run without {flag}: {args}")
    if args[-1] != "org.gnome.Loupe":
        fail("the app is not last")
if "--no-session-bus" not in spawned or any(a.startswith("--filesystem") for a in spawned):
    fail("a sandbox the app asked for reaches more than itself")

# What the stand-in portal takes
ok = m.spawn_request([[112, 0], [45, 120, 0]], {0: 0, 15: 1}, 2)
if ok != ["p", "-x"]:
    fail(f"a loader's request: {ok}")
for argv, targets, count in (
        ([], {}, 0),
        ([b"-evil\0"], {}, 0),
        ([b"x\0"], {99: 0}, 1),
        ([b"x\0"], {1: 3}, 1),
        ([b"x\0"] * 40, {}, 0),
        ([b"x" * 9000 + b"\0"], {}, 0),
        ([b"a\0b\0"], {}, 0),
        ([b"\xff\xfe\0"], {}, 0),
        ([b"x\0"], {i: i for i in range(9)}, 9),
):
    try:
        m.spawn_request(argv, targets, count)
    except ValueError:
        continue
    fail(f"took {argv!r:.60} {targets}")

# The scanner off: nothing is scanned. On: found refuses, an error is "unscanned"
class Done:
    def __init__(self, code, stdout=b""):
        self.returncode, self.stdout = code, stdout


def runner(config, scanned, said=b"/x: Eicar-Signature FOUND\n"):
    def run(argv, **_k):
        if argv[0].endswith("security-config"):
            return Done(config)
        if "--alert-exceeds-max=yes" not in argv:
            fail("clamscan is not asked to say what is past its limits, which it calls OK")
        return Done(scanned, said)
    return run


if m.scan("x", runner(1, 1)) is not None:
    fail("scanned with the scanner off")
for code, word in ((0, "clean"), (1, "found"), (2, "unscanned"), (40, "unscanned")):
    os.environ.pop("WAYLAND_DISPLAY", None)
    if m.scan("x", runner(0, code)) != word:
        fail(f"clamscan's {code} is not {word}")
# Past the scanner's limits is not found, and not clean; a name that says so is only a name
if m.scan("x", runner(0, 1, b"/x: Heuristics.Limits.Exceeded.MaxFileSize FOUND\n")) != "too-large":
    fail("a file past the scanner's limits")
if m.scan("x", runner(0, 1, b"/x: Heuristics.Limits.Exceeded FOUND\ny: Eicar-Signature FOUND\n")) != "found":
    fail("a file named after the limits hid what was found")
PY

# It never touches an app's saved permissions and runs no shell
grep -qE 'flatpak override|"override"|shell=True|os\.system' <<<"$(grep -vh '^ *#' "${HELPER}")" && fail "it changes permissions or runs a shell"
echo "test-open-safely: ok"
