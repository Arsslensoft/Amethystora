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
            if ($1 == "-" && ($5 != "-" || $6 == "")) { print "line " NR ": not covered says what is missed"; bad = 1 }
            if ($1 != "-" && ($5 == "-" || $5 == "" || $6 == "")) { print "line " NR ": caught and not caught"; bad = 1 } }
    END { exit bad }' "${TABLE}" || fail "the table is malformed"
grep -q "Copyright\|(c) 2015" "${TABLE}" || fail "the table has lost MITRE's copyright"
grep -q "Defense Evasion$(printf '\t')" "${TABLE}" && fail "a row still names Defense Evasion, which ATT&CK replaced"

# Every switch the table names is one the image knows. The network guard's switches arrive with it
known="$("${CONFIG}" --all | cut -d= -f1)"
while IFS=$'\t' read -r key needs; do
    for wanted in "${key}" ${needs}; do
        [[ "${wanted}" == - || "${wanted}" == NET_* || "${wanted}" == CLOCK_JUMP ]] && continue
        grep -qxF "${wanted}" <<<"${known}" || fail "the table names a switch the image lacks: ${wanted}"
    done
done < <(awk -F'\t' '!/^#/ { print $1 "\t" $4 }' "${TABLE}")
# ...and every switch that looks for something has a row
for key in IDENTITY PRIVILEGE PERSISTENCE HARDENING MODULES INPUT_CAPTURE USER_PATHS JOURNAL SETUID_SWEEP LISTENERS \
    APP_PERMISSIONS DEV_HOOKS PROCESSES BPF_PROGRAMS AGENT_CONFIG EXEC_WATCH AGENT_CLIS CREDENTIALS DECOY INJECTION \
    SNAPSHOT_WATCH DNS_NAMES BEHAVIOUR; do
    grep -q "^${key}$(printf '\t')" "${TABLE}" || fail "no row for ${key}"
done

# --- The lists ------------------------------------------------------------------------------------------------

export AMETHYSTORA_COVERAGE_TABLE="${TABLE}" AMETHYSTORA_SECURITY_CONF="${T}/security.conf"
printf 'WATCHER=on\nAUDIT_LOG=off\nPERSISTENCE=on\nDEV_HOOKS=record\nPROCESSES=off\nBPF_PROGRAMS=on\n' \
    >"${AMETHYSTORA_SECURITY_CONF}"
out="$(bash "${COVERAGE}")" || fail "coverage failed"
section() { awk -v from="$1" -v to="$2" 'index($0, from) == 1 { on = 1; next } index($0, to) == 1 { on = 0 } on' <<<"${out}"; }
covered="$(section "Covered and on:" "Covered but off:")"
off="$(section "Covered but off:" "Not covered:")"
none="$(section "Not covered:" "A technique listed")"
grep -q "T1014 " <<<"${covered}" || fail "a switch that is on is not listed as on"
grep -A3 "T1546.018 " <<<"${covered}" | grep -q "Recorded only" || fail "a switch set to record is not said to record only"
# PERSISTENCE is on but the audit log it reads is off: not on, and the command names the audit log
grep -A3 "T1547.013 " <<<"${off}" | grep -q "ame security settings audit-log on" || fail "a switch without its audit log: ${off}"
grep -A3 "T1620 " <<<"${off}" | grep -q "ame security settings processes on" || fail "a switch that is off names no command"
grep -q "T1041 " <<<"${none}" || fail "what nothing covers is not listed"
grep -q "T1014 " <<<"${none}${off}" && fail "a technique is in two lists"

# --- The layer ------------------------------------------------------------------------------------------------

bash "${COVERAGE}" --layer "${T}/layer.json" >/dev/null || fail "--layer failed"
jq -e '.domain == "enterprise-attack" and .versions.layer == "4.5" and (.versions.navigator | type == "string")
    and (.techniques | length > 40 and all(.[]; (.techniqueID | test("^T[0-9]{4}")) and (.score | type == "number")
        and (.comment | type == "string")) and (map(.techniqueID) | length == (unique | length)))
    and (.techniques[] | select(.techniqueID == "T1014") | .score == 100)
    and (.techniques[] | select(.techniqueID == "T1041") | .score == 0)' "${T}/layer.json" >/dev/null ||
    fail "the layer's shape: $(head -c 600 "${T}/layer.json")"
if bash "${COVERAGE}" --layer "${T}/layer.json" >/dev/null 2>&1; then fail "a layer was written over a file"; fi
echo keep >"${T}/target"
ln -s "${T}/target" "${T}/link.json"
if bash "${COVERAGE}" --layer "${T}/link.json" >/dev/null 2>&1; then fail "a layer was written through a link"; fi
[[ "$(cat "${T}/target")" == keep ]] || fail "the link's target changed"
[[ -z "$(find "${T}" -name '*.json.*')" ]] || fail "a temporary file was left"
if bash "${COVERAGE}" --nonsense >/dev/null 2>&1; then fail "an unknown argument was taken"; fi

echo "test-coverage: ok"
