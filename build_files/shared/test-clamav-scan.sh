#!/usr/bin/bash
# amethystora-clamav-scan against stand-ins for clamdscan and security helpers:
# - clean scan (exit 0) removes stale findings and exits 0 (or 3 when signatures are stale)
# - exit 2 where every counted error is a benign per-file case (sockets, pipes, vanished files,
#   unreadable FUSE mounts, empty files) resolves to 0 when clean or 1 when infected
# - exit 2 with real non-benign errors or an aborted tree walk stays exit 2
# Run by 20-tests.sh and the Integration workflow; HELPER names another copy.

set -euo pipefail

HELPER="${HELPER:-/usr/libexec/amethystora-clamav-scan}"
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
mkdir -p "${T}/bin" "${T}/target"

fail() {
    echo "test-clamav-scan: $*" >&2
    exit 1
}

cat >"${T}/bin/clamdscan" <<'EOF'
#!/usr/bin/bash
cat "${FAKE_CLAMDSCAN_OUT}"
exit "${FAKE_CLAMDSCAN_RC:-0}"
EOF
cat >"${T}/bin/config" <<'EOF'
#!/usr/bin/bash
case "$1" in
    VIRUS_SCAN) echo "${FAKE_VIRUS_SCAN:-weekly}" ;;
    ON_DETECTION) echo "${FAKE_ON_DETECTION:-report}" ;;
esac
EOF
cat >"${T}/bin/sig-age" <<'EOF'
#!/usr/bin/bash
echo "${FAKE_SIG_AGE:-1}"
exit "${FAKE_SIG_RC:-0}"
EOF
cat >"${T}/bin/yara" <<'EOF'
#!/usr/bin/bash
cat
EOF
cat >"${T}/bin/text" <<'EOF'
#!/usr/bin/bash
cat
EOF
chmod +x "${T}/bin/"*

export PATH="${T}/bin:${PATH}"
export AMETHYSTORA_CLAMAV_TARGETS="${T}/target"
export AMETHYSTORA_CLAMAV_FINDINGS="${T}/findings.log"
export AMETHYSTORA_CLAMAV_CONFIG="${T}/bin/config"
export AMETHYSTORA_CLAMAV_SIG_AGE="${T}/bin/sig-age"
export AMETHYSTORA_CLAMAV_YARA="${T}/bin/yara"
export AMETHYSTORA_CLAMAV_TEXT="${T}/bin/text"
export FAKE_CLAMDSCAN_OUT="${T}/out.txt"

run_rc() {
    local rc=0
    "${HELPER}" >"${T}/stdout" 2>&1 || rc=$?
    echo "${rc}"
}

# 1. Clean scan clears stale findings file
echo "old finding" >"${AMETHYSTORA_CLAMAV_FINDINGS}"
cat >"${FAKE_CLAMDSCAN_OUT}" <<'EOF'
----------- SCAN SUMMARY -----------
Infected files: 0
Total errors: 0
EOF
[[ "$(FAKE_CLAMDSCAN_RC=0 run_rc)" == 0 ]] || fail "clean scan did not exit 0"
[[ ! -e "${AMETHYSTORA_CLAMAV_FINDINGS}" ]] || fail "clean scan left stale findings file"

# 2. Clean scan with stale signatures exits 3
[[ "$(FAKE_CLAMDSCAN_RC=0 FAKE_SIG_AGE=14 FAKE_SIG_RC=2 run_rc)" == 3 ]] || fail "stale signature scan did not exit 3"

# 3. Exit 2 with only benign per-file errors and 0 infected -> clean (exit 0)
cat >"${FAKE_CLAMDSCAN_OUT}" <<'EOF'
/tmp/.X11-unix/X0: Not supported file type
/tmp/race-vanished.tmp: No such file or directory
/var/home/u/.config/foo: Can't open file or directory
/var/home/u/.gvfs: Can't access file
/tmp/broken-link: File path check failure: No such file or directory
/tmp/zero: Empty file

----------- SCAN SUMMARY -----------
Infected files: 0
Total errors: 6
EOF
[[ "$(FAKE_CLAMDSCAN_RC=2 run_rc)" == 0 ]] || fail "benign per-file errors falsely failed the scan: $(cat "${T}/stdout")"

# 4. Exit 2 with only benign per-file errors AND 1 infected -> exit 1 + findings log written
cat >"${FAKE_CLAMDSCAN_OUT}" <<'EOF'
/tmp/race-vanished.tmp: No such file or directory
/var/home/u/Downloads/eicar.com: Eicar-Signature FOUND

----------- SCAN SUMMARY -----------
Infected files: 1
Total errors: 1
EOF
[[ "$(FAKE_CLAMDSCAN_RC=2 run_rc)" == 1 ]] || fail "infected scan with benign error did not exit 1: $(cat "${T}/stdout")"
grep -q 'Eicar-Signature FOUND' "${AMETHYSTORA_CLAMAV_FINDINGS}" || fail "findings log missed infected file"
grep -q 'race-vanished.tmp' "${AMETHYSTORA_CLAMAV_FINDINGS}" && fail "findings log kept benign noise"

# 5. Exit 2 with an unaccounted real error stays exit 2
cat >"${FAKE_CLAMDSCAN_OUT}" <<'EOF'
/tmp/.X11-unix/X0: Not supported file type
/var/home/u/secret: Access denied. ERROR

----------- SCAN SUMMARY -----------
Infected files: 0
Total errors: 2
EOF
[[ "$(FAKE_CLAMDSCAN_RC=2 run_rc)" == 2 ]] || fail "scan with real error did not stay exit 2"

# 6. Aborted walk stays exit 2 even if Total errors matches benign count
cat >"${FAKE_CLAMDSCAN_OUT}" <<'EOF'
/tmp/.X11-unix/X0: Not supported file type
LibClamAV Error: File tree walk aborted

----------- SCAN SUMMARY -----------
Infected files: 0
Total errors: 1
EOF
[[ "$(FAKE_CLAMDSCAN_RC=2 run_rc)" == 2 ]] || fail "aborted scan did not stay exit 2"
grep -q 'stopped before it finished' "${T}/stdout" || fail "aborted scan did not report early stop"

echo "test-clamav-scan: ok"
