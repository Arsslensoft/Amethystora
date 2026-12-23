#!/usr/bin/bash
# `ame dev names on|off`'s root half (D4), against stand-ins: bash build_files/shared/test-dev-names.sh [SETUP] [UNITS]
# Holds: only root runs it; it takes the account's number from sudo and nothing else; the drop-in runs the forwarder as that
# account, to a socket in that account's runtime folder; port 443 is taken on the loopback addresses alone; off takes it all away.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SETUP="${1:-/usr/libexec/amethystora-dev-names-setup}"
[[ -f "${SETUP}" ]] || SETUP="${HERE}/../../system_files/dx/usr/libexec/amethystora-dev-names-setup"
UNITS="${2:-/usr/lib/systemd/system}"
[[ -f "${UNITS}/amethystora-dev-names.socket" ]] || UNITS="${HERE}/../../system_files/dx/usr/lib/systemd/system"
fail() { echo "test-dev-names: $*" >&2; exit 1; }

[[ "${EUID}" -eq 0 ]] || fail "this runs as root (the setup does)"
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
mkdir -p "${T}/stubs" "${T}/root"
cat >"${T}/stubs/systemctl" <<'STUB'
#!/usr/bin/bash
echo "$*" >>"${STUB_LOG}"
[[ "$1 ${2:-}" != "enable --now" || -z "${STUB_TAKEN:-}" ]]
STUB
chmod +x "${T}/stubs/systemctl"
export STUB_LOG="${T}/systemctl.log" AMETHYSTORA_DEV_NAMES_ROOT="${T}/root"
PATH="${T}/stubs:${PATH}"
DROPIN="${T}/root/etc/systemd/system/amethystora-dev-names.service.d/10-account.conf"

SUDO_UID=1000 bash "${SETUP}" on || fail "on failed"
grep -qx 'User=1000' "${DROPIN}" || fail "the drop-in names no account: $(cat "${DROPIN}")"
grep -qx 'ExecStart=/usr/lib/systemd/systemd-socket-proxyd --connections-max=128 --exit-idle-time=5min /run/user/1000/amethystora/dev-names.sock' "${DROPIN}" || fail "the forwarder: $(cat "${DROPIN}")"
grep -qx 'enable --now amethystora-dev-names.socket' "${STUB_LOG}" || fail "the socket was not enabled"
[[ "$(find "${T}/root" -type f | wc -l)" == 1 ]] || fail "a temporary file was left: $(find "${T}/root" -type f)"

bash "${SETUP}" off || fail "off failed"
[[ ! -e "${DROPIN}" ]] || fail "off left the drop-in"
grep -qx 'disable --now amethystora-dev-names.socket' "${STUB_LOG}" || fail "off did not disable the socket"

for uid in "" 0 999 65534 "1000; rm -rf /" '1000
User=0' -1 01000; do
    SUDO_UID="${uid}" bash "${SETUP}" on >/dev/null 2>&1 && fail "on took the account \"${uid}\""
    [[ ! -e "${DROPIN}" ]] || fail "a drop-in for \"${uid}\""
done
SUDO_UID=1000 bash "${SETUP}" maybe >/dev/null 2>&1; [[ $? == 64 ]] || fail "an unknown word was not a usage error"
STUB_TAKEN=1 SUDO_UID=1000 bash "${SETUP}" on >/dev/null 2>"${T}/err" && fail "on succeeded with port 443 taken"
grep -q '443' "${T}/err" || fail "a taken port was not said"

# Loopback and nothing else, and no unit of the pair enabled by the image
[[ "$(grep '^ListenStream=' "${UNITS}/amethystora-dev-names.socket" | tr '\n' ' ')" == "ListenStream=127.0.0.1:443 ListenStream=[::1]:443 " ]] ||
    fail "port 443 is not on the loopback addresses alone"
grep -qx 'PrivateNetwork=yes' "${UNITS}/amethystora-dev-names.service" || fail "the forwarder has a network of its own"
echo "test-dev-names: ok"
