#!/usr/bin/bash
# Why did it crash? (ame dev crash) against stand-ins for journalctl and gsettings, for 01-tests-dx.sh: a crash of a
# project's program is described with the top of its stack, another program's is not; only the named fields are ever
# asked for, never the environment or the command line; a name from a crash cannot act on a terminal; and the switch.
#   bash test-dev-crash.sh [HELPER [LIB-FOLDER]]

set -uo pipefail

HELPER="$(realpath "${1:-/usr/libexec/amethystora-dev-crash}")"
AMETHYSTORA_DEV_LIB="$(realpath "${2:-/usr/lib/amethystora/dev}")"
export AMETHYSTORA_DEV_LIB
ROOT="$(mktemp -d)"
ROOT="$(realpath "${ROOT}")"
trap 'rm -rf "${ROOT:?}"' EXIT
export HOME="${ROOT}/home" ROOT PYTHONDONTWRITEBYTECODE=1
export AMETHYSTORA_DEV_COREDUMP_OFF="${ROOT}/off.conf"
unset XDG_CONFIG_HOME
mkdir -p "${HOME}/project/.git" "${HOME}/project/build" "${HOME}/elsewhere" "${ROOT}/bin"
failed=0
fail() {
    echo "test-dev-crash: $*" >&2
    failed=1
}

# journalctl: the entries of $ROOT/journal, newest first, filtered as the helper asks
cat >"${ROOT}/bin/journalctl" <<'STANDIN'
#!/usr/bin/python3
import json, os, sys
args = sys.argv[1:]
root = os.environ["ROOT"]
with open(os.path.join(root, "calls"), "a") as calls:
    calls.write("journalctl " + " ".join(args) + "\n")
fields = next(a for a in args if a.startswith("--output-fields=")).split("=", 1)[1].split(",")
matches = dict(a.split("=", 1) for a in args if a.startswith(("COREDUMP_PID=", "COREDUMP_UID=")))
count = int(args[args.index("-n") + 1])
with open(os.path.join(root, "journal")) as journal:
    entries = [json.loads(line) for line in journal]
for entry in [e for e in entries if all(str(e.get(k)) == v for k, v in matches.items())][:count]:
    print(json.dumps({k: v for k, v in entry.items() if k in fields or k == "__REALTIME_TIMESTAMP"}))
STANDIN
cat >"${ROOT}/bin/gsettings" <<'STANDIN'
#!/usr/bin/bash
echo "gsettings $*" >>"${ROOT}/calls"
if [[ "$1" == set ]]; then echo "$4" >"${ROOT}/$3"; else cat "${ROOT}/$3" 2>/dev/null || echo false; fi
STANDIN
printf '#!/bin/sh\necho "coredumpctl $*" >>"%s/calls"\n' "${ROOT}" >"${ROOT}/bin/coredumpctl"
chmod +x "${ROOT}/bin/"*
export PATH="${ROOT}/bin:${PATH}"
: >"${ROOT}/calls"

python3 - <<'PY'
import json, os
root, home, uid = os.environ["ROOT"], os.environ["HOME"], os.getuid()
def entry(pid, exe, cwd, message):
    return {"COREDUMP_PID": str(pid), "COREDUMP_UID": str(uid), "COREDUMP_EXE": exe, "COREDUMP_CWD": cwd,
            "COREDUMP_SIGNAL_NAME": "SIGSEGV", "__REALTIME_TIMESTAMP": "1700000000000000", "MESSAGE": message,
            "COREDUMP_ENVIRON": "TOKEN=must-not-be-read", "COREDUMP_CMDLINE": "server --password must-not-be-read"}
message = "Process 10 of user 1000 dumped core.\n\nStack trace of thread 10:\n" \
    "#0  0x00007f0000000001 handle\x1b[2Jrequest (/home/x/project/build/server + 0x10)\n" \
    "#1  0x00007f0000000002 n/a (/usr/lib64/libc.so.6 + 0x20)\n#2  0x00007f0000000003 main (server + 0x30)\n" \
    "#3  0x00007f0000000004 deeper (server + 0x40)\n\nStack trace of thread 11:\n#0  0x1 other (x + 0x1)\n"
with open(f"{root}/journal", "w") as journal:
    for row in (entry(30, "/usr/bin/ls", f"{home}/elsewhere", "another"), entry(20, "/usr/bin/python3", f"{home}/project", message),
                entry(10, f"{home}/project/build/server", "/", message)):
        journal.write(json.dumps(row) + "\n")
PY

card="$("${HELPER}" card 10)"
[[ "$(jq -r '.program + " " + .project + " " + .signal' <<<"${card}")" == "server project SIGSEGV" ]] || fail "card: ${card}"
[[ "$(jq '.frames | length' <<<"${card}")" == 3 ]] || fail "not three frames: ${card}"
jq -r '.frames[0]' <<<"${card}" | grep $'\x1b' >/dev/null && fail "an escape came through"
[[ "$(jq -r '.frames[1]' <<<"${card}")" == libc.so.6 ]] || fail "an unnamed frame: ${card}"
[[ "$("${HELPER}" card 20 | jq -r .project)" == project ]] || fail "a script run in a project is not one of its"
[[ -z "$("${HELPER}" card 30)" ]] || fail "a program that is no project's has a card"
[[ -z "$("${HELPER}" card 99)" ]] || fail "a crash that is not there has a card"
"${HELPER}" card '10;x' >/dev/null 2>&1 && fail "a PID that is no number"
out="$("${HELPER}" last)"
[[ "$(grep -c SIGSEGV <<<"${out}")" == 2 ]] || fail "last: ${out}"
"${HELPER}" trace | grep 'main (server + 0x30)' >/dev/null || fail "the newest trace"
"${HELPER}" trace 10 | grep $'\x1b' >/dev/null && fail "trace let an escape through"
"${HELPER}" debug 20 >/dev/null
grep -qx 'coredumpctl debug 20' "${ROOT}/calls" || fail "the debugger was not opened on the crash"
"${HELPER}" debug 30 >/dev/null 2>&1 && fail "the debugger on a program that is no project's"
grep -E 'ENVIRON|CMDLINE' "${ROOT}/calls" && fail "the environment or the command line was asked for"
{ "${HELPER}" card 10; "${HELPER}" trace 10; "${HELPER}" last; } | grep must-not-be-read >/dev/null && fail "the environment or command line was shown"

# The narrowed projects
"$(dirname "${HELPER}")/amethystora-dev-projects" add "${HOME}/elsewhere" >/dev/null
[[ -z "$("${HELPER}" card 10)" ]] || fail "a project narrowed away still has a card"
rm "${HOME}/.config/amethystora/dev/projects"

"${HELPER}" | grep '^Off' >/dev/null || fail "status before on"
: >"${AMETHYSTORA_DEV_COREDUMP_OFF}"
[[ -n "$("${HELPER}" card 10)" ]] || fail "dumps off now, a crash that has its stack lost its card"
sed -i 's/Stack trace of thread/Nothing of thread/g; s/#[0-9]  0x/x 0x/g' "${ROOT}/journal"
[[ -z "$("${HELPER}" card 10)" ]] || fail "with dumps off and no stack there is a card"
"${HELPER}" on | grep 'no-coredumps off' >/dev/null || fail "on does not say that dumps are off"
grep -q 'set org.gnome.shell.extensions.amethystora-ui.pill crash-card true' "${ROOT}/calls" || fail "on did not set the key"
"${HELPER}" | grep '^On' >/dev/null || fail "status after on"
: >"${ROOT}/journal"
"${HELPER}" last | grep 'no-coredumps off' >/dev/null || fail "with dumps off, last does not say why there is nothing"
"${HELPER}" off >/dev/null || fail "off"
grep -q 'crash-card false' "${ROOT}/calls" || fail "off did not set the key"
"${HELPER}" sometimes >/dev/null 2>&1
[[ $? == 64 ]] || fail "a wrong word is not a usage error"

exit "${failed}"
