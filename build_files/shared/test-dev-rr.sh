#!/usr/bin/bash
# ame dev record and replay (amethystora-dev-rr) against a stand-in for rr and stand-ins for /proc and /sys, for 01-tests-dx.sh:
# it refuses, saying why and without starting rr, where debuggers are refused and on a locked-down AMD processor; elsewhere the
# command reaches rr after --, never as an option of rr's.
#   bash test-dev-rr.sh [HELPER]

set -uo pipefail

RR="$(realpath "${1:-/usr/libexec/amethystora-dev-rr}")"
ROOT="$(mktemp -d)"
trap 'rm -rf "${ROOT:?}"' EXIT
CALLS="${ROOT}/calls"
export CALLS
mkdir -p "${ROOT}/bin"
failed=0
fail() {
    echo "test-dev-rr: $*" >&2
    failed=1
}

printf '#!/usr/bin/bash\necho "rr $*" >>"${CALLS}"\n' >"${ROOT}/bin/rr"
chmod +x "${ROOT}/bin/rr"

# sys SCOPE VENDOR FAMILY LOCKDOWN: the computer the helper sees from here on
sys() {
    export AMETHYSTORA_DEV_SYSFS="${ROOT}/sys-$1-$2-$3"
    mkdir -p "${AMETHYSTORA_DEV_SYSFS}/proc/sys/kernel/yama" "${AMETHYSTORA_DEV_SYSFS}/sys/kernel/security"
    echo "$1" >"${AMETHYSTORA_DEV_SYSFS}/proc/sys/kernel/yama/ptrace_scope"
    printf 'vendor_id\t: %s\ncpu family\t: %s\n' "$2" "$3" >"${AMETHYSTORA_DEV_SYSFS}/proc/cpuinfo"
    echo "$4" >"${AMETHYSTORA_DEV_SYSFS}/sys/kernel/security/lockdown"
}
rr_() { PATH="${ROOT}/bin:${PATH}" "${RR}" "$@" >"${ROOT}/out" 2>&1 </dev/null; }

# refused WHY: neither record nor replay starts rr, and each says why
refused() {
    local verb
    for verb in "record -- true" replay; do
        : >"${CALLS}"
        # shellcheck disable=SC2086
        rr_ ${verb} && fail "${verb} where it cannot work"
        grep -q "$1" "${ROOT}/out" || fail "${verb}: why is not said"
        [[ ! -s "${CALLS}" ]] || fail "${verb} ran rr where it cannot work"
    done
}
sys 2 GenuineIntel 6 "[none] integrity"
refused "ame security kernel standard"
sys 1 AuthenticAMD 25 "none [integrity] confidentiality"
refused "Secure Boot"
sys 1 AuthenticAMD 23 "none integrity [confidentiality]"
refused "Secure Boot"

: >"${CALLS}"
sys 1 AuthenticAMD 25 "[none] integrity confidentiality"
rr_ record -- -dashed "two words" || fail "record with lockdown off"
grep -qx "rr record -- -dashed two words" "${CALLS}" || fail "the command is not given to rr after --"
: >"${CALLS}"
sys 1 GenuineIntel 6 "none [integrity] confidentiality"
rr_ replay || fail "replay on Intel"
grep -qx "rr replay" "${CALLS}" || fail "replay of the last trace"
rr_ replay "${ROOT}/trace" || fail "replay of a named trace"
grep -qx "rr replay ${ROOT}/trace" "${CALLS}" || fail "the trace is not given to rr"

: >"${CALLS}"
rr_ replay -x && fail "replay takes an option"
rr_ record -- && fail "record of nothing"
rr_ other && fail "an unknown verb"
[[ ! -s "${CALLS}" ]] || fail "rr ran for a wrong command line"

exit "${failed}"
