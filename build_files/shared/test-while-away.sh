#!/usr/bin/bash
# While you were away (amethystora-while-away), for 01-tests-dx.sh and tests/ci: what of the journal is counted and said (a
# forged adapter line from an account is not), the battery's history, what changed between two starts with and without an
# update, a start's changes said once a boot, nothing while the switch is off, and the refusals. Against stand-ins.
#   bash test-while-away.sh [HELPER]

set -euo pipefail

HELPER="${1:-/usr/libexec/amethystora-while-away}"
T="$(realpath "$(mktemp -d)")"
trap 'rm -rf "${T}"' EXIT
fail() { echo "test-while-away: $*" >&2; exit 1; }

[[ "$("${HELPER}" >/dev/null 2>&1; echo $?)" == 64 ]] || fail "no arguments"
[[ "$("${HELPER}" since 'now;id' >/dev/null 2>&1; echo $?)" == 64 ]] || fail "a time that is not a number"
[[ ${EUID} -eq 0 || "$("${HELPER}" measure >/dev/null 2>&1; echo $?)" == 77 ]] || fail "an account measured a start"

PYTHONDONTWRITEBYTECODE=1 XDG_STATE_HOME="${T}/state" python3 - "${HELPER}" "${T}" <<'PY'
import importlib.machinery, importlib.util, io, json, os, sys, contextlib

helper, work = sys.argv[1:]
loader = importlib.machinery.SourceFileLoader("away", helper)
m = importlib.util.module_from_spec(importlib.util.spec_from_loader("away", loader))
loader.exec_module(m)


def fail(what):
    sys.exit(f"test-while-away: {what}")


kernel = lambda text: {"MESSAGE": text, "_TRANSPORT": "kernel"}
gdm = lambda text: {"MESSAGE": text, "_EXE": "/usr/libexec/gdm-session-worker"}
entries = [kernel("usb 1-2: New USB device found, idVendor=1234"), kernel("usb 1-2: Product: Evil\x1b[2J Keyboard"),
           kernel("usb 1-3: New USB device found, idVendor=9999"), kernel("PM: suspend exit"),
           gdm("pam_unix(gdm-password:auth): authentication failure; logname="), gdm("pam_unix(gdm-password:session): opened"),
           {"MESSAGE": "Lid opened.", "_SYSTEMD_UNIT": "systemd-logind.service"},
           {"MESSAGE": "held eth1", "SYSLOG_IDENTIFIER": "amethystora-adapter-hold", "_UID": "0"},
           {"MESSAGE": "faked", "SYSLOG_IDENTIFIER": "amethystora-adapter-hold", "_UID": "1000"},
           {"MESSAGE": "authentication failure", "_EXE": "/usr/bin/logger"}]
found = m.from_journal(entries)
if found != {"passwords": 1, "lid": 1, "woke": 1, "devices": ["Evil[2J Keyboard", ""], "adapters": ["held eth1"]}:
    fail(f"the journal: {found}")
lines = m.away_lines(found, True)
if len(lines) != 5 or "\x1b" in "".join(lines) or not any("unnamed" in l for l in lines):
    fail(f"the lines: {lines}")
if m.away_lines(m.from_journal([]), False):
    fail("something said about nothing")

if not m.mains_removed([(200, 80, 2), (50, 90, 4)], 100):
    fail("unplugged while locked")
if m.mains_removed([(200, 80, 2), (50, 90, 2)], 100) or m.mains_removed([(200, 90, 1), (50, 90, 2)], 100):
    fail("already on battery, or plugged in, counted as unplugged")

start = lambda **over: {"boot_id": "b1", "identity": "same", "secureboot": "SecureBoot enabled",
                        "pcrs": {n: "00" for n in m.FIRMWARE_PCRS + m.SYSTEM_PCRS}, "failures": ["a"], **over}
if m.compare_boots({}, start()) != ([], False) or m.compare_boots(start(), start()) != ([], False):
    fail("no change")
changed = start(pcrs={**start()["pcrs"], "4": "11"})
if m.compare_boots(start(), changed) != (["loader"], False):
    fail("the loader changed with no update")
if m.compare_boots(start(), {**changed, "identity": "new"}) != ([], True):
    fail("an update counted as a change")
worse = start(secureboot="SecureBoot disabled", pcrs={**start()["pcrs"], "7": "11"}, failures=["a", "b"])
if m.compare_boots(start(), worse)[0] != ["secureboot", "firmware", "protections"]:
    fail("what changed")
if m.firmware_failures('{"SecurityAttributes":[{"AppstreamId":"x","Flags":["success"]},{"AppstreamId":"y","Flags":[]},'
                       '{"AppstreamId":"z","Flags":["missing-data"]}]}') != ["y"] or m.firmware_failures("nonsense"):
    fail("the firmware's checks")

boot = os.path.join(work, "boot.json")
m.measure(boot, start)
m.measure(boot, lambda: {**worse, "boot_id": "b1"})
if m.read_json(boot)["secureboot"] != "SecureBoot enabled":
    fail("a second measurement of one boot replaced the first")
m.measure(boot, lambda: {**worse, "boot_id": "b2"})
saved = m.read_json(boot)
if saved["changes"] != ["secureboot", "firmware", "protections"] or oct(os.stat(boot).st_mode & 0o777) != "0o644":
    fail(f"the record: {saved}")
m.BOOT, m.boot_id = boot, lambda: "b2"
m.journal, m.battery_history = lambda since: [], lambda since: []
if len(m.report(None)) != 3 or m.report(None) != [] or m.report(100) != []:
    fail("a start's changes are not said once")

# Off: the helper reads nothing and says nothing
m.enabled = lambda: False
m.journal = lambda since: fail("the journal was read while off")
out = io.StringIO()
with contextlib.redirect_stdout(out):
    m.main(["since", "100"])
if json.loads(out.getvalue()) != {"lines": []}:
    fail("off")
PY
echo "test-while-away: ok"
