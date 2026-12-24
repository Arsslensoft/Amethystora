#!/usr/bin/bash
# What `ame security coverage` says (amethystora-coverage), for 01-tests-dx.sh and CI: the table is well formed, names
# each technique once with one tactic and no switch the image lacks; a switch and what it needs decide which of the
# three lists a technique is in; and the Navigator layer is JSON of the shape its format asks, never written over a
# file or through a link. Runs against a stand-in security.conf.
#
#   test-coverage.sh [DX-USR]     the folder holding dx's libexec and share (/usr in the image)

set -euo pipefail

DXUSR="${1:-/usr}"
COVERAGE="${DXUSR}/libexec/amethystora-coverage"
TABLE="${DXUSR}/share/amethystora/attack/coverage.tsv"
CONFIG=/usr/libexec/amethystora-security-config
T="$(mktemp -d)"
trap 'rm -rf "${T:?}"' EXIT
fail() { echo "test-coverage: $*" >&2; exit 1; }

# --- The table ----------------------------------------------------------------------------------------------

awk -F'\t' '!/^#/ && NF != 7 { print "line " NR ": " NF " fields"; bad = 1 }
    !/^#/ && $2 !~ /^T[0-9]{4}(\.[0-9]{3})?$/ { print "line " NR ": technique " $2; bad = 1 }
    !/^#/ { if (($2 in tactic) && tactic[$2] != $3) { print "line " NR ": " $2 " with two tactics"; bad = 1 } tactic[$2] = $3
            if (($1 "/" $2) in seen) { print "line " NR ": twice " $1 " " $2; bad = 1 } seen[$1 "/" $2] = 1
            if ($1 == "-") { print "line " NR ": a row with no switch (what nothing covers is not published)"; bad = 1 }
            if (($5 == "-" || $5 == "" || $6 == "")) { print "line " NR ": caught and not caught"; bad = 1 } }
    END { exit bad }' "${TABLE}" || fail "the table is malformed"
grep -q "Copyright\|(c) 2015" "${TABLE}" || fail "the table has lost MITRE's copyright"
grep -q "Defense Evasion$(printf '\t')" "${TABLE}" && fail "a row still names Defense Evasion, which ATT&CK replaced"

# Every switch the table names is one the image knows.
known="$("${CONFIG}" --all | cut -d= -f1)"
while IFS=$'\t' read -r key needs; do
    for wanted in "${key}" ${needs}; do
        [[ "${wanted}" == - ]] && continue
        grep -qxF "${wanted}" <<<"${known}" || fail "the table names a switch the image lacks: ${wanted}"
    done
done < <(awk -F'\t' '!/^#/ { print $1 "\t" $4 }' "${TABLE}")
# ...and every switch that looks for something has a row
# These say how, when or what follows, add rules to a switch that has a row, or are a choice and no alarm. A new key goes here
# or gets a row
NO_ALARM=" WATCHER ON_BATTERY WATCH_EVERY NOTIFY ON_DETECTION AUDIT_LOG CHAINS SETTINGS_AUDIT ADVISORIES REALTIME REALTIME_SCAN
    REALTIME_WATCH VIRUS_SCAN_SPEED NETWORK_FEEDS YARA_ELASTIC YARA_FORGE YARA_SIGNATURE_BASE OSPREY TRIAGE NET_EVIDENCE NET_RESPONSE
    WALK_AWAY PULL_KEY WHILE_AWAY CONNECT_ASK "
while read -r key; do
    [[ "${NO_ALARM}" == *[[:space:]]"${key}"[[:space:]]* ]] && continue
    grep -q "^${key}$(printf '\t')" "${TABLE}" || fail "no row for ${key}: add one, or name it in NO_ALARM"
done <<<"${known}"

# --- The lists ------------------------------------------------------------------------------------------------

export AMETHYSTORA_COVERAGE_TABLE="${TABLE}" AMETHYSTORA_SECURITY_CONF="${T}/security.conf"
printf 'WATCHER=on\nAUDIT_LOG=off\nPERSISTENCE=on\nDEV_HOOKS=record\nPROCESSES=off\nBPF_PROGRAMS=on\n' \
    >"${AMETHYSTORA_SECURITY_CONF}"
out="$(bash "${COVERAGE}")" || fail "coverage failed"
section() { awk -v from="$1" -v to="$2" 'index($0, from) == 1 { on = 1; next } index($0, to) == 1 { on = 0 } on' <<<"${out}"; }
covered="$(section "Covered and on:" "Covered but off:")"
off="$(section "Covered but off:" "A technique listed")"
grep -q "T1014 " <<<"${covered}" || fail "a switch that is on is not listed as on"
grep -A3 "T1546.018 " <<<"${covered}" | grep "Recorded only" >/dev/null || fail "a switch set to record is not said to record only"
# PERSISTENCE is on but the audit log it reads is off: not on, and the command names the audit log
grep -A3 "T1547.013 " <<<"${off}" | grep "ame security settings audit-log on" >/dev/null || fail "a switch without its audit log: ${off}"
grep -A3 "T1620 " <<<"${off}" | grep "ame security settings processes on" >/dev/null || fail "a switch that is off names no command"
grep -q "Not covered" <<<"${out}" && fail "what nothing covers is listed"
grep -q "T1014 " <<<"${off}" && fail "a technique is in two lists"

# --- The layer ------------------------------------------------------------------------------------------------

bash "${COVERAGE}" --layer "${T}/layer.json" >/dev/null || fail "--layer failed"
jq -e '.domain == "enterprise-attack" and .versions.layer == "4.5" and (.versions.navigator | type == "string")
    and (.techniques | length > 30 and all(.[]; (.techniqueID | test("^T[0-9]{4}")) and (.score | type == "number")
        and (.comment | type == "string")) and (map(.techniqueID) | length == (unique | length)))
    and (.techniques[] | select(.techniqueID == "T1014") | .score == 100)' "${T}/layer.json" >/dev/null ||
    fail "the layer's shape: $(head -c 600 "${T}/layer.json")"
if bash "${COVERAGE}" --layer "${T}/layer.json" >/dev/null 2>&1; then fail "a layer was written over a file"; fi
echo keep >"${T}/target"
ln -s "${T}/target" "${T}/link.json"
if bash "${COVERAGE}" --layer "${T}/link.json" >/dev/null 2>&1; then fail "a layer was written through a link"; fi
[[ "$(cat "${T}/target")" == keep ]] || fail "the link's target changed"
[[ -z "$(find "${T}" -name '*.json.*')" ]] || fail "a temporary file was left"
if bash "${COVERAGE}" --nonsense >/dev/null 2>&1; then fail "an unknown argument was taken"; fi

echo "test-coverage: ok"
