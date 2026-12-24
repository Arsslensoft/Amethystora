#!/usr/bin/bash
# amethystora-boot-stamp against a stand-in root: each target needs a run on first boot, skips once stamped,
# invalidates when /usr/lib/os-release or its specific inputs change, and re-runs if an expected output is missing.
# Also tests amethystora-system-setup's fast-path skip and re-run on hook change.
# Run by 20-tests.sh and the Integration workflow; HELPER names another copy.

set -euo pipefail

HELPER="${HELPER:-/usr/libexec/amethystora-boot-stamp}"
SETUP="${SETUP:-/usr/bin/amethystora-system-setup}"
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
export AMETHYSTORA_BOOT_STAMP_ROOT="${T}/root"
R="${AMETHYSTORA_BOOT_STAMP_ROOT}"

fail() {
    echo "test-boot-stamp: $*" >&2
    exit 1
}

needs_run() { "${HELPER}" check "$1"; }
stamp() { "${HELPER}" stamp "$1"; }

mkdir -p \
    "${R}/usr/lib/amethystora/setup-services" \
    "${R}/etc/pki/ca-trust/source/anchors" \
    "${R}/etc/pki/ca-trust/extracted/pem" \
    "${R}/etc/crypto-policies/local.d" \
    "${R}/etc/crypto-policies/policies" \
    "${R}/etc/crypto-policies/state" \
    "${R}/etc/dconf/profile" \
    "${R}/etc/dconf/db/distro.d" \
    "${R}/boot" \
    "${R}/usr/share/flatpak/preinstall.d" \
    "${R}/etc/flatpak/preinstall.d" \
    "${R}/usr/share/amethystora/system-setup.hooks.d" \
    "${R}/root/.local/share/amethystora" \
    "${R}/var/lib/amethystora"

printf 'ID=amethystora\nBUILD_ID=20261129.1\n' >"${R}/usr/lib/os-release"
echo "bundle" >"${R}/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem"
echo "DEFAULT" >"${R}/etc/crypto-policies/config"
echo "DEFAULT" >"${R}/etc/crypto-policies/state/current"
echo "user-db:user" >"${R}/etc/dconf/profile/user"
echo "[org/gnome/desktop]" >"${R}/etc/dconf/db/distro.d/01-test"
echo "compiled" >"${R}/etc/dconf/db/distro"
echo '{"version":1}' >"${R}/boot/bootupd-state.json"
printf '[Flatpak Preinstall org.gnome.Calculator]\nBranch=stable\n' >"${R}/usr/share/flatpak/preinstall.d/amethystora.preinstall"
echo '# libsetup' >"${R}/usr/lib/amethystora/setup-services/libsetup.sh"
echo '{}' >"${R}/root/.local/share/amethystora/setup_versioning.json"

# --- Every target runs initially, then skips once stamped ---
for target in ca-trust crypto-policies dconf bootloader flatpak-preinstall libvirt-workaround system-setup; do
    needs_run "${target}" || fail "${target} did not want to run on first boot"
    stamp "${target}"
    needs_run "${target}" && fail "${target} still wanted to run after stamping"
done

# --- ca-trust: adding a custom anchor or deleting extracted bundle invalidates stamp ---
echo "CERT" >"${R}/etc/pki/ca-trust/source/anchors/corp.crt"
needs_run ca-trust || fail "ca-trust did not notice a new anchor certificate"
stamp ca-trust
needs_run ca-trust && fail "ca-trust did not settle after re-stamping"
rm -f "${R}/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem"
needs_run ca-trust || fail "ca-trust did not notice missing extracted bundle"
echo "bundle" >"${R}/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem"
needs_run ca-trust && fail "ca-trust should skip once output is back"

# --- crypto-policies: changing config or missing state invalidates stamp ---
echo "FUTURE" >"${R}/etc/crypto-policies/config"
needs_run crypto-policies || fail "crypto-policies did not notice config change"
stamp crypto-policies
rm -f "${R}/etc/crypto-policies/state/current"
needs_run crypto-policies || fail "crypto-policies did not notice missing state"
echo "FUTURE" >"${R}/etc/crypto-policies/state/current"

# --- dconf: adding a keyfile or deleting compiled db invalidates stamp ---
echo "[org/gnome/shell]" >"${R}/etc/dconf/db/distro.d/02-extra"
needs_run dconf || fail "dconf did not notice new distro.d keyfile"
stamp dconf
rm -f "${R}/etc/dconf/db/distro"
needs_run dconf || fail "dconf did not notice missing compiled db"
echo "compiled" >"${R}/etc/dconf/db/distro"

# --- flatpak-preinstall: modifying a preinstall list invalidates stamp ---
printf '[Flatpak Preinstall org.gnome.Loupe]\nBranch=stable\n' >>"${R}/usr/share/flatpak/preinstall.d/amethystora.preinstall"
needs_run flatpak-preinstall || fail "flatpak-preinstall did not notice changed preinstall list"
stamp flatpak-preinstall
needs_run flatpak-preinstall && fail "flatpak-preinstall did not settle after re-stamping"

# --- flatpak-preinstall's program: done once the apps are in, not as their download starts, and never while offline ---
PREINSTALL="${PREINSTALL:-$(dirname "${HELPER}")/amethystora-flatpak-preinstall}"
cat >"${T}/flatpak" <<'EOF'
#!/usr/bin/bash
echo "$1" >>"${T}/flatpak-calls"
case "$1" in
    remotes) [[ -e "${T}/no-flathub" ]] || printf 'fedora\nflathub\n' ;;
    remote-ls) [[ ! -e "${T}/offline" ]] ;;
    # As flatpak does: with no network there is nothing to do, and that is no failure
    preinstall)
        [[ ! -e "${T}/offline" ]] || { echo "Nothing to do."; exit 0; }
        [[ ! -e "${AMETHYSTORA_BOOT_STAMP_ROOT}/var/lib/amethystora/boot-stamps/flatpak-preinstall.stamp" ]] || echo early >>"${T}/flatpak-calls"
        [[ ! -e "${T}/cut-off" ]]
        ;;
esac
EOF
printf '#!/usr/bin/bash\necho reload >>"%s"\n' "${T}/flatpak-calls" >"${T}/reload"
chmod +x "${T}/flatpak" "${T}/reload"
preinstall() {
    : >"${T}/flatpak-calls"
    T="${T}" AMETHYSTORA_BOOT_STAMP="${HELPER}" AMETHYSTORA_FLATPAK="${T}/flatpak" AMETHYSTORA_RELOAD_BUSES="${T}/reload" \
        bash "${PREINSTALL}" >/dev/null 2>&1
}
calls() { paste -sd' ' "${T}/flatpak-calls"; }
rm -f "${R}/var/lib/amethystora/boot-stamps/flatpak-preinstall.stamp"
touch "${T}/offline"
preinstall && fail "the default apps count as installed with no network"
needs_run flatpak-preinstall || fail "the default apps are not tried again after a start with no network"
rm "${T}/offline"
touch "${T}/cut-off"
preinstall && fail "the default apps count as installed with their download cut off"
needs_run flatpak-preinstall || fail "the default apps are not tried again after their download was cut off"
rm "${T}/cut-off"
preinstall || fail "the default apps' installation failed: $(calls)"
[[ "$(calls)" == "remotes remote-ls preinstall reload" ]] || fail "the default apps' installation: $(calls)"
needs_run flatpak-preinstall && fail "the default apps are installed again at every start"
preinstall && [[ -z "$(calls)" ]] || fail "flatpak runs with the default apps in: $(calls)"
# A record made as the download started, as until 2026-12-24, counts for nothing: those machines may lack every app
{ for f in "${R}"/usr/share/flatpak/preinstall.d/*.preinstall; do printf 'FILE:%s\n' "${f#"${R}"}"; cat "${f}"; printf '\n'; done; } |
    sha256sum | cut -d' ' -f1 >"${R}/var/lib/amethystora/boot-stamps/flatpak-preinstall.stamp"
needs_run flatpak-preinstall || fail "a record of a download that only started still counts"
# Where the owner took Flathub away, nothing is waited for
touch "${T}/offline" "${T}/no-flathub"
preinstall || fail "without Flathub the default apps are tried for ever"
rm "${T}/offline" "${T}/no-flathub"

# --- OS deployment update invalidates all OS-keyed targets ---
printf 'ID=amethystora\nBUILD_ID=20261130.1\n' >"${R}/usr/lib/os-release"
for target in ca-trust crypto-policies dconf bootloader libvirt-workaround system-setup; do
    needs_run "${target}" || fail "${target} did not invalidate after os-release update"
    stamp "${target}"
done

# --- system-setup: new-installation marker forces run, and runner skips hooks when stamped ---
touch "${R}/var/lib/amethystora/new-installation"
needs_run system-setup || fail "system-setup did not notice new-installation marker"
rm -f "${R}/var/lib/amethystora/new-installation"

HOOKS="${T}/hooks"
mkdir -p "${HOOKS}"
cat >"${HOOKS}/10-count.sh" <<EOF
#!/usr/bin/bash
echo ran >>"${T}/runs"
EOF
chmod +x "${HOOKS}/10-count.sh"
cat >"${T}/setup.json" <<EOF
{"system-hooks-directory": "${HOOKS}", "verbose": "false"}
EOF

SETUP_CONFIG_FILE="${T}/setup.json" AMETHYSTORA_BOOT_STAMP="${HELPER}" bash "${SETUP}"
[[ "$(wc -l <"${T}/runs")" == 1 ]] || fail "system-setup did not run hook on first run"
SETUP_CONFIG_FILE="${T}/setup.json" AMETHYSTORA_BOOT_STAMP="${HELPER}" bash "${SETUP}"
[[ "$(wc -l <"${T}/runs")" == 1 ]] || fail "system-setup did not skip hooks on unchanged second run"
cat >"${HOOKS}/20-second.sh" <<EOF
#!/usr/bin/bash
echo two >>"${T}/runs"
EOF
chmod +x "${HOOKS}/20-second.sh"
SETUP_CONFIG_FILE="${T}/setup.json" AMETHYSTORA_BOOT_STAMP="${HELPER}" bash "${SETUP}"
[[ "$(wc -l <"${T}/runs")" == 3 ]] || fail "system-setup did not re-run after a new hook was added"

# --- Unknown actions and targets exit 64 ---
if "${HELPER}" bogus ca-trust 2>/dev/null; then fail "unknown action succeeded"; fi
if "${HELPER}" check no-such-target 2>/dev/null; then fail "unknown target succeeded"; fi

echo "test-boot-stamp: ok"
