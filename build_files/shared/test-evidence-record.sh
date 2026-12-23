#!/usr/bin/bash
# ame security record (amethystora-evidence-record), for 01-tests-dx.sh and tests/ci: a recording of a real terminal, stopped
# from inside, its chain and signature checked, then a changed line, a changed file and a cut chain noticed; the report's fence
# that nothing inside ends; the time-stamp question holding only a hash; names and server addresses refused. In a temporary home.
#   bash test-evidence-record.sh [HELPER]

set -euo pipefail

HELPER="${1:-/usr/libexec/amethystora-evidence-record}"
# `ame` runs a recipe in the folder of the recipes unless it says no-cd: the files a person names are in theirs
RECIPES="$(dirname "$0")/../../system_files/shared/usr/share/amethystora/just/security.just"
[ -r "${RECIPES}" ] || RECIPES=/usr/share/amethystora/just/security.just
for recipe in record; do
    awk -v recipe="${recipe}" '/^\[no-cd\]$/ { found = 1 } $1 == recipe { exit !found } /^$/ { found = 0 }' "${RECIPES}" ||
        { echo "test-evidence-record: the recipe ${recipe} does not start in the folder of the person" >&2; exit 1; }
done
T="$(realpath "$(mktemp -d)")"
AGENT=""
trap '[[ -z "${AGENT}" ]] || kill "${AGENT}" 2>/dev/null || true; rm -rf "${T}"' EXIT
fail() { echo "test-evidence-record: $*" >&2; exit 1; }
export HOME="${T}" XDG_DATA_HOME="${T}/data" XDG_CONFIG_HOME="${T}/config"
unset AMETHYSTORA_RECORD AMETHYSTORA_GREETED
RECORDS="${XDG_DATA_HOME}/amethystora/records"

eval "$(ssh-agent -s -a "${T}/agent.sock")" >/dev/null
AGENT="${SSH_AGENT_PID}"
ssh-keygen -q -t ed25519 -N '' -C test -f "${T}/key"
ssh-add -q "${T}/key"
export AMETHYSTORA_VAULT_SSH_SOCKET="${T}/agent.sock"

[[ "$("${HELPER}" start '../x' >/dev/null 2>&1; echo $?)" != 0 && ! -e "${XDG_DATA_HOME}/amethystora/x" ]] || fail "a name with a path"
[[ "$("${HELPER}" stop >/dev/null 2>&1; echo $?)" != 0 ]] || fail "stop outside a recording"
[[ "$("${HELPER}" timestamp 'file:///etc/shadow' >/dev/null 2>&1; echo $?)" == 64 ]] || fail "a server address that is a file"
[[ -n "$("${HELPER}" timestamp)" ]] || fail "the time-stamp server"
[[ ! -e "${XDG_CONFIG_HOME}/amethystora/record/timestamp-server" ]] || fail "a server chosen as shipped"

# script comes with the developer image (util-linux-script); elsewhere there is nothing to record with
if ! command -v script >/dev/null; then
    echo "test-evidence-record: ok (recording itself not tried: no script here)"
    exit 0
fi

# A recording of a real terminal, ended from inside it
STARTED="${SECONDS}"
printf 'echo words-of-the-test\necho greeted=$AMETHYSTORA_GREETED\nsh -c "%q stop; sleep 1; echo after-stop-$((1+1))"\nsleep 20\n' "${HELPER}" |
    SHELL=/usr/bin/bash timeout 60 script -qc "${HELPER} start case-1" /dev/null >"${T}/out" 2>&1 || fail "the recording: $(cat "${T}/out")"
((SECONDS - STARTED < 15)) || fail "stop did not end the recording"
[[ "$(stat -c %a "${RECORDS}/case-1")" == 700 ]] || fail "the record is not private"
grep -q words-of-the-test "${RECORDS}/case-1/sessions/1.log" || fail "the output was not recorded"
grep -q greeted=1 "${RECORDS}/case-1/sessions/1.log" || fail "the recorded shell greets, which swallows what is typed early"
grep -q after-stop-2 "${RECORDS}/case-1/sessions/1.log" || fail "the command that stopped the recording was killed by it"
[[ ! -e "${RECORDS}/case-1/recording" ]] || fail "still marked as recording"
[[ "$("${HELPER}" verify case-1)" == *Signed* ]] || fail "a fresh record does not check out: $("${HELPER}" verify case-1)"
ssh-keygen -Y check-novalidate -n amethystora-record -s "${RECORDS}/case-1/head.sig" <"${RECORDS}/case-1/head" >/dev/null || fail "the signature"

"${HELPER}" export case-1 "${T}/report" >/dev/null
grep -q words-of-the-test "${T}/report/report.md" || fail "the report"
grep -q "ssh-keygen -Y verify" "${T}/report/report.md" || fail "the report does not say how to check"

# Anything changed shows
cp -a "${RECORDS}/case-1" "${T}/kept"
restore() { rm -rf "${RECORDS}/case-1"; cp -a "${T}/kept" "${RECORDS}/case-1"; }
echo more >>"${RECORDS}/case-1/sessions/1.log"
"${HELPER}" verify case-1 >/dev/null && fail "a changed file passed"
restore
sed -i '1s/"kind": "start"/"kind": "other"/' "${RECORDS}/case-1/chain.jsonl"
"${HELPER}" verify case-1 >/dev/null && fail "a changed line passed"
restore
sed -i '$d' "${RECORDS}/case-1/chain.jsonl"
"${HELPER}" verify case-1 >/dev/null && fail "a cut chain passed"
restore
"${HELPER}" verify case-1 >/dev/null || fail "the restored record"

# A server chosen: only the hash is in the question, and a server that does not answer is said
"${HELPER}" timestamp http://127.0.0.1:9/tsr >/dev/null
printf 'exit\n' | SHELL=/usr/bin/bash timeout 90 script -qc "${HELPER} start case-2" /dev/null >"${T}/out" 2>&1 || true
grep -q "no time stamp" "${T}/out" || fail "a silent server was not said: $(cat "${T}/out")"
grep -qi sha256 <<<"$(openssl ts -query -in "${RECORDS}/case-2/head.tsq" -text 2>/dev/null)" || fail "the question"
(($(stat -c %s "${RECORDS}/case-2/head.tsq") < 100)) || fail "the question carries more than a hash"

# Nothing inside a block of the report ends it
PYTHONDONTWRITEBYTECODE=1 python3 - "${HELPER}" <<'PY'
import importlib.machinery, importlib.util, sys

loader = importlib.machinery.SourceFileLoader("record", sys.argv[1])
m = importlib.util.module_from_spec(importlib.util.spec_from_loader("record", loader))
loader.exec_module(m)
block = m.fenced("a\n````\nb")
if not block.startswith("`````\n") or not block.endswith("`````\n"):
    sys.exit("test-evidence-record: the fence")
if m.clean("\x1b]0;title\x07\x1b[31mred\x1b[0m\x00\x08\n") != "red\n":
    sys.exit("test-evidence-record: control sequences")
PY
echo "test-evidence-record: ok"
