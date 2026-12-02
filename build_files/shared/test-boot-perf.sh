#!/usr/bin/bash
# Static and behavioral checks for Amethystora's boot speed and OS performance configuration
# (system_files/shared): no boot unit pulls Wants=network-online.target, stamp drop-ins and timers
# are wired, lean dracut/zram/sysctl/udev configs are valid, and amethystora-signed-updates skips
# network waits on already-signed machines.
# Run by 20-tests.sh and the Integration workflow.

set -euo pipefail

ROOT="${AMETHYSTORA_BOOT_PERF_ROOT:-}"
UNITS="${UNITS:-${ROOT}/usr/lib/systemd/system}"
USER_UNITS="${USER_UNITS:-${ROOT}/usr/lib/systemd/user}"
fail() {
    echo "test-boot-perf: $*" >&2
    exit 1
}

# --- 1. No boot service pulls Wants=network-online.target ---
for unit in amethystora-signed-updates.service flatpak-preinstall.service; do
    [[ -f "${UNITS}/${unit}" ]] || fail "missing ${unit}"
    grep -q '^Wants=network-online\.target$' "${UNITS}/${unit}" &&
        fail "${unit} still pulls Wants=network-online.target into boot"
done
# uupd's timer has it taken out at build time (17-cleanup.sh); its service waits for the network instead
UUPD_NET="${UNITS}/uupd.service.d/54-amethystora-network.conf"
[[ -f "${UUPD_NET}" ]] || fail "missing ${UUPD_NET}"
for line in 'Wants=network-online.target' 'After=network-online.target'; do
    grep -qx "${line}" "${UUPD_NET}" || fail "${UUPD_NET} missing ${line}"
done

# --- 2. Stamp-gated boot drop-ins and units ---
for pair in \
    "bootc-update-ca-trust.service.d/50-amethystora-stamp.conf:ca-trust" \
    "bootc-update-crypto-policies.service.d/50-amethystora-stamp.conf:crypto-policies" \
    "bootloader-update.service.d/50-amethystora-stamp.conf:bootloader"; do
    file="${UNITS}/${pair%%:*}"
    target="${pair#*:}"
    [[ -f "${file}" ]] || fail "missing drop-in ${file}"
    grep -qx "ExecCondition=/usr/libexec/amethystora-boot-stamp check ${target}" "${file}" ||
        fail "${file} missing ExecCondition for ${target}"
    grep -qx "ExecStartPost=-/usr/libexec/amethystora-boot-stamp stamp ${target}" "${file}" ||
        fail "${file} missing ExecStartPost for ${target}"
done
grep -qx 'ExecCondition=/usr/libexec/amethystora-boot-stamp check dconf' "${UNITS}/dconf-update.service" ||
    fail "dconf-update.service missing stamp ExecCondition"
grep -qx 'ExecStartPost=-/usr/libexec/amethystora-boot-stamp stamp dconf' "${UNITS}/dconf-update.service" ||
    fail "dconf-update.service missing stamp ExecStartPost"
grep -qx 'ConditionPathExists=!/var/lib/flatpak/.fedora-initialized' "${UNITS}/amethystora-flatpak-remotes.service" ||
    fail "amethystora-flatpak-remotes.service missing .fedora-initialized condition"
test -x "${ROOT}/usr/libexec/amethystora-boot-stamp" || fail "amethystora-boot-stamp not executable"
test -x "${ROOT}/usr/lib/NetworkManager/dispatcher.d/90-amethystora-flatpak-preinstall" ||
    fail "NetworkManager flatpak-preinstall dispatcher not executable"

# --- 3. Deferred post-boot / login timers ---
for timer in amethystora-freshclam.timer amethystora-mandb-update.timer amethystora-nvidia-cdi-refresh.timer; do
    [[ -f "${UNITS}/${timer}" ]] || fail "missing ${timer}"
    grep -q '^OnBootSec=' "${UNITS}/${timer}" || fail "${timer} missing OnBootSec="
done
[[ -f "${UNITS}/amethystora-mandb-update.service" ]] || fail "missing amethystora-mandb-update.service"
[[ -f "${USER_UNITS}/amethystora-security-alert.timer" ]] || fail "missing user amethystora-security-alert.timer"
grep -q '^OnActiveSec=' "${USER_UNITS}/amethystora-security-alert.timer" ||
    fail "amethystora-security-alert.timer missing OnActiveSec="

# --- 4. ClamAV timer drop-in and clamd resource limits ---
grep -q '^ExecCondition=/usr/libexec/amethystora-security-config --is ' \
    "${UNITS}/clamav-freshclam-once.service.d/10-amethystora.conf" ||
    fail "clamav-freshclam-once drop-in missing ExecCondition"
grep -q '^Wants=clamav-freshclam\.service$' "${UNITS}/clamd@.service.d/10-amethystora.conf" &&
    fail "clamd@ drop-in still wants clamav-freshclam.service daemon"
for line in 'Nice=19' 'IOSchedulingClass=idle' 'CPUQuota=50%' 'MemoryHigh=2G'; do
    grep -qxF "${line}" "${UNITS}/clamd@.service.d/10-amethystora.conf" ||
        fail "clamd@ drop-in missing ${line}"
done

# --- 5. Lean dracut config & no plugdev warnings in ZSA udev rules ---
LEAN="${ROOT}/usr/lib/dracut/dracut.conf.d/55-amethystora-lean.conf"
[[ -f "${LEAN}" ]] || fail "missing ${LEAN}"
grep -q '/usr/lib/passwd /usr/lib/group' "${LEAN}" || fail "${LEAN} missing passwd/group install_items"
grep -q 'omit_dracutmodules+=' "${LEAN}" || fail "${LEAN} missing omit_dracutmodules"
grep -qx 'compress_level_zstd=19' "${LEAN}" || fail "${LEAN} missing compress_level_zstd=19"
grep -q 'GROUP="plugdev"' "${ROOT}/usr/lib/udev/rules.d/50-zsa.rules" &&
    fail "50-zsa.rules still references non-existent plugdev group"

# --- 6. Zram cap & network/writeback sysctls ---
grep -qx 'compression-algorithm = lzo-rle zstd' "${ROOT}/usr/lib/systemd/zram-generator.conf.d/10-amethystora.conf" ||
    fail "zram compression-algorithm changed unexpectedly"
grep -qx 'zram-size = min(ram, 16384)' "${ROOT}/usr/lib/systemd/zram-generator.conf.d/10-amethystora.conf" ||
    fail "zram-size cap missing in 10-amethystora.conf"
NET_SYSCTL="${ROOT}/usr/lib/sysctl.d/60-amethystora-network.conf"
[[ -f "${NET_SYSCTL}" ]] || fail "missing ${NET_SYSCTL}"
for line in \
    'net.core.default_qdisc = fq' \
    'net.ipv4.tcp_congestion_control = bbr' \
    'vm.dirty_background_bytes = 67108864' \
    'vm.dirty_bytes = 268435456'; do
    grep -qxF "${line}" "${NET_SYSCTL}" || fail "${NET_SYSCTL} missing ${line}"
done

# --- 7. amethystora-signed-updates exits immediately without calling nm-online when already signed ---
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
mkdir -p "${T}/bin"
cat >"${T}/bin/bootc" <<'EOF'
#!/usr/bin/bash
echo '{"status":{"booted":{"incompatible":false,"image":{"image":{"image":"ghcr.io/arsslensoft/amethystora:stable","signature":"containerPolicy"}}},"staged":null}}'
EOF
cat >"${T}/bin/rpm-ostree" <<'EOF'
#!/usr/bin/bash
echo '{"deployments":[{"booted":true,"packages":[]}]}'
EOF
cat >"${T}/bin/nm-online" <<EOF
#!/usr/bin/bash
touch "${T}/waited"
EOF
chmod +x "${T}/bin/"*
PATH="${T}/bin:${PATH}" "${ROOT}/usr/libexec/amethystora-signed-updates" >/dev/null || fail "signed-updates failed on signed image"
[[ ! -e "${T}/waited" ]] || fail "signed-updates called nm-online on an already-signed image"

echo "test-boot-perf: ok"
