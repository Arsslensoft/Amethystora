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
for timer in amethystora-freshclam.timer amethystora-mandb-update.timer; do
    [[ -f "${UNITS}/${timer}" ]] || fail "missing ${timer}"
    grep -q '^OnBootSec=' "${UNITS}/${timer}" || fail "${timer} missing OnBootSec="
done
[[ -f "${UNITS}/amethystora-nvidia-cdi-refresh.timer" ]] || fail "missing amethystora-nvidia-cdi-refresh.timer"
grep -q '^OnActiveSec=' "${UNITS}/amethystora-nvidia-cdi-refresh.timer" ||
    fail "amethystora-nvidia-cdi-refresh.timer should use OnActiveSec= so LUKS prompts do not expire it at boot"
[[ -f "${UNITS}/amethystora-mandb-update.service" ]] || fail "missing amethystora-mandb-update.service"
[[ -f "${USER_UNITS}/amethystora-security-alert.timer" ]] || fail "missing user amethystora-security-alert.timer"
grep -q '^OnActiveSec=' "${USER_UNITS}/amethystora-security-alert.timer" ||
    fail "amethystora-security-alert.timer missing OnActiveSec="
for line in 'After=graphical.target' 'Nice=19' 'IOSchedulingClass=idle' 'CPUWeight=20'; do
    grep -qxF "${line}" "${UNITS}/amethystora-driver-check.service" ||
        fail "amethystora-driver-check.service missing ${line}"
done
for unit in amethystora-ips amethystora-behaviour amethystora-dns-names amethystora-clamav-onaccess amethystora-security-realtime amethystora-net-guard; do
    grep -qxF 'ConditionFileNotEmpty=/etc/amethystora/security.conf' "${UNITS}/${unit}.service" ||
        fail "${unit}.service missing ConditionFileNotEmpty=/etc/amethystora/security.conf"
done
# ...and the tracker blocker, which is skipped before any process while no stricter switch was ever turned on
for unit in amethystora-dns-block amethystora-anti-fingerprint; do
    grep -qxF 'ConditionPathExists=/etc/amethystora/hardening-on' "${UNITS}/${unit}.service" ||
        fail "${unit}.service starts a process at every boot, also where nothing turned it on"
done
grep -q '/run/amethystora-ips\.active' "${UNITS}/amethystora-ips.service" ||
    fail "amethystora-ips.service missing /run/amethystora-ips.active guard on ExecStopPost"

# --- 4. ClamAV timer drop-in and clamd resource limits ---
grep -q '^ExecCondition=/usr/libexec/amethystora-security-config --is ' \
    "${UNITS}/clamav-freshclam-once.service.d/10-amethystora.conf" ||
    fail "clamav-freshclam-once drop-in missing ExecCondition"
grep -q '^Wants=clamav-freshclam\.service$' "${UNITS}/clamd@.service.d/10-amethystora.conf" &&
    fail "clamd@ drop-in still wants clamav-freshclam.service daemon"
for line in 'Nice=19' 'IOSchedulingClass=idle' 'CPUWeight=100' 'MemoryHigh=2G'; do
    grep -qxF "${line}" "${UNITS}/clamd@.service.d/10-amethystora.conf" ||
        fail "clamd@ drop-in missing ${line}"
done
# A share of the processor, not a cap that keeps `ame install` waiting on half a core (VIRUS_SCAN_SPEED=background
# brings the cap back, through amethystora-security-generator)
grep -q '^CPUQuota=' "${UNITS}/clamd@.service.d/10-amethystora.conf" && fail "clamd@ is capped as the image ships"
# The signatures a quarter of an hour after boot, off the login's way, and not over a metered connection once there are some
grep -qx 'OnBootSec=15min' "${UNITS}/amethystora-freshclam.timer" || fail "amethystora-freshclam.timer is not 15 minutes after boot"
grep -q 'amethystora-metered metered' "${UNITS}/clamav-freshclam-once.service.d/10-amethystora.conf" ||
    fail "the signatures download on a metered connection"
# The idle timer runs only while clamd does, and stops it five minutes after the last scan
for line in 'PartOf=clamd@scan.service' 'WantedBy=clamd@scan.service' 'OnUnitInactiveSec=5min'; do
    grep -qxF "${line}" "${UNITS}/amethystora-clamd-idle.timer" || fail "amethystora-clamd-idle.timer missing ${line}"
done
grep -q 'timers.target' "${UNITS}/amethystora-clamd-idle.timer" && fail "amethystora-clamd-idle.timer runs while clamd does not"

# --- 5. Lean dracut config & no plugdev warnings in ZSA udev rules ---
LEAN="${ROOT}/usr/lib/dracut/dracut.conf.d/55-amethystora-lean.conf"
[[ -f "${LEAN}" ]] || fail "missing ${LEAN}"
grep -q '/usr/lib/passwd /usr/lib/group' "${LEAN}" || fail "${LEAN} missing passwd/group install_items"
grep -q '/etc/nsswitch.conf' "${LEAN}" || fail "${LEAN} missing /etc/nsswitch.conf"
grep -q 'libnss_altfiles.so.2' "${LEAN}" || fail "${LEAN} missing libnss_altfiles.so.2"
grep -q 'omit_dracutmodules+=' "${LEAN}" || fail "${LEAN} missing omit_dracutmodules"
grep -qx 'compress_level_zstd=19' "${LEAN}" || fail "${LEAN} missing compress_level_zstd=19"
grep -q 'GROUP="plugdev"' "${ROOT}/usr/lib/udev/rules.d/50-zsa.rules" &&
    fail "50-zsa.rules still references non-existent plugdev group"

# --- 6. Zram cap, journal size cap, TuneD desktop performance profile, Tracker exclusions & network/writeback sysctls ---
grep -qx 'compression-algorithm = lzo-rle zstd' "${ROOT}/usr/lib/systemd/zram-generator.conf.d/10-amethystora.conf" ||
    fail "zram compression-algorithm changed unexpectedly"
grep -qx 'zram-size = min(ram, 16384)' "${ROOT}/usr/lib/systemd/zram-generator.conf.d/10-amethystora.conf" ||
    fail "zram-size cap missing in 10-amethystora.conf"
JOURNAL_CONF="${ROOT}/usr/lib/systemd/journald.conf.d/50-amethystora-size.conf"
[[ -f "${JOURNAL_CONF}" ]] || fail "missing ${JOURNAL_CONF}"
for line in 'SystemMaxUse=256M' 'MaxRetentionSec=1month'; do
    grep -qxF "${line}" "${JOURNAL_CONF}" || fail "${JOURNAL_CONF} missing ${line}"
done
TUNED_PERF="${ROOT}/usr/lib/tuned/profiles/amethystora-performance/tuned.conf"
[[ -f "${TUNED_PERF}" ]] || fail "missing ${TUNED_PERF}"
for line in 'dirty_bytes=268435456' 'dirty_background_bytes=67108864' 'vm.swappiness=60'; do
    grep -qxF "${line}" "${TUNED_PERF}" || fail "${TUNED_PERF} missing ${line}"
done
GSCHEMA="${ROOT}/usr/share/glib-2.0/schemas/zz1-amethystora-modifications.gschema.override"
grep -q "'node_modules'" "${GSCHEMA}" || fail "localsearch schema missing node_modules exclusion"
grep -q "'target'" "${GSCHEMA}" || fail "localsearch schema missing target exclusion"
grep -qxF 'index-on-battery=false' "${GSCHEMA}" || fail "localsearch schema missing index-on-battery=false"
NET_SYSCTL="${ROOT}/usr/lib/sysctl.d/60-amethystora-network.conf"
[[ -f "${NET_SYSCTL}" ]] || fail "missing ${NET_SYSCTL}"
for line in \
    'net.core.default_qdisc = fq' \
    'net.ipv4.tcp_congestion_control = bbr' \
    'vm.dirty_background_bytes = 67108864' \
    'vm.dirty_bytes = 268435456'; do
    grep -qxF "${line}" "${NET_SYSCTL}" || fail "${NET_SYSCTL} missing ${line}"
done

# --- 7. amethystora-signed-updates exits immediately without calling rpm-ostree or nm-online when already signed ---
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
mkdir -p "${T}/bin"
cat >"${T}/bin/bootc" <<'EOF'
#!/usr/bin/bash
echo '{"status":{"booted":{"incompatible":false,"image":{"image":{"image":"ghcr.io/arsslensoft/amethystora:stable","signature":"containerPolicy"}}},"staged":null}}'
EOF
cat >"${T}/bin/rpm-ostree" <<EOF
#!/usr/bin/bash
touch "${T}/called-rpm-ostree"
echo '{"deployments":[{"booted":true,"packages":[]}]}'
EOF
cat >"${T}/bin/nm-online" <<EOF
#!/usr/bin/bash
touch "${T}/waited"
EOF
chmod +x "${T}/bin/"*
PATH="${T}/bin:${PATH}" "${ROOT}/usr/libexec/amethystora-signed-updates" >/dev/null || fail "signed-updates failed on signed image"
[[ ! -e "${T}/waited" ]] || fail "signed-updates called nm-online on an already-signed image"
[[ ! -e "${T}/called-rpm-ostree" ]] || fail "signed-updates called rpm-ostree on an already-signed image"

echo "test-boot-perf: ok"
