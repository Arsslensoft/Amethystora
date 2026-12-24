#!/usr/bin/bash
# What a network is trusted with, on a booted machine (N2, N12 to N14, N16): the account's proxies, authorities and
# switched-off checks are listed and nothing of them runs; the watcher says a new one; a saved open network is in the
# report and fixed; the network check's probe answers the person at the screen and refuses an argument. Nothing is sent
# to a third party: the check's site tests are test-net-check.py's, against its own servers. Everything planted is taken
# back.
# vmlab-paths: @sf/usr/lib/amethystora/netconf/* @sf/usr/libexec/amethystora-net-config @sf/usr/libexec/amethystora-wifi @sf/usr/libexec/amethystora-network-* @sf/usr/libexec/amethystora-security-reader* @sf/usr/libexec/amethystora-security-watch
source "$(dirname "$0")/lib.sh"

HOME_DIR="/var/home/${TEST_USER}"
UID_TEST="$(id -u "${TEST_USER}")"
T="$(mktemp -d)"
PROFILE=vmlab-open
PIP="${HOME_DIR}/.config/pip/pip.conf"
NPMRC="${HOME_DIR}/.npmrc"
cp -a "${NPMRC}" "${T}/npmrc" 2>/dev/null
cleanup() {
    nmcli connection delete "${PROFILE}" >/dev/null 2>&1
    rm -f "${PIP}"
    if [[ -e "${T}/npmrc" ]]; then cp -a "${T}/npmrc" "${NPMRC}"; else rm -f "${NPMRC}"; fi
    rm -rf "${T}"
}
trap cleanup EXIT
as_tester() { runuser -u "${TEST_USER}" -- env HOME="${HOME_DIR}" XDG_RUNTIME_DIR="/run/user/${UID_TEST}" "$@"; }

as_tester mkdir -p "${PIP%/*}"
printf '[global]\ntrusted-host = vmlab.invalid\n' | as_tester tee "${PIP}" >/dev/null
printf 'proxy=http://alice:VMLABSECRET@proxy.invalid:8080\n' | as_tester tee "${NPMRC}" >/dev/null

OUT="$(as_tester /usr/libexec/amethystora-net-config list net-checks 2>&1; as_tester /usr/libexec/amethystora-net-config list net-proxy 2>&1)"
grep -q 'pip.conf' <<<"${OUT}" && ok "a switched-off check is listed" || not_ok "pip's trusted-host is not listed" "${OUT}"
grep -q 'proxy.invalid' <<<"${OUT}" && ok "a proxy is listed" || not_ok "npm's proxy is not listed" "${OUT}"
grep -q VMLABSECRET <<<"${OUT}" && not_ok "a proxy's password is printed" || ok "a proxy's password is not printed"
# As the watcher runs it
for mode in net-proxy net-trust net-checks; do
    TIME="$({ /usr/bin/time -f %e timeout 60 setpriv --reuid="${UID_TEST}" --regid="${UID_TEST}" --init-groups --no-new-privs \
        env -i HOME="${HOME_DIR}" /usr/libexec/amethystora-security-reader "${mode}" >"${T}/${mode}"; } 2>&1)" &&
        ok "the reader's ${mode} ran in ${TIME}s" || not_ok "the reader's ${mode} failed" "${TIME}"
done
grep -q VMLABSECRET "${T}"/net-* && not_ok "a password is in what the watcher is given" || ok "the watcher is given no password"
OUT="$(/usr/libexec/amethystora-net-config machine net-proxy,net-trust,net-checks 2>&1)"
[[ "$(grep -c '"done":"yes"' <<<"${OUT}")" -eq 3 ]] && ok "the system's settings are read" || not_ok "the machine half did not finish" "${OUT}"
FOUND="$(jq -c 'select(.id and .level != "quiet")' <<<"${OUT}" 2>/dev/null)"
[[ -z "${FOUND}" ]] && ok "the image as shipped names no proxy, authority or switched-off check" ||
    not_ok "the image as shipped has findings (a false alarm on every machine)" "${FOUND}"

nmcli connection add type wifi ifname '*' con-name "${PROFILE}" ssid "${PROFILE}" >/dev/null 2>&1 &&
    REPORT="$(as_tester /usr/libexec/amethystora-security-status --json)" &&
    jq -e --arg name "${PROFILE}" 'any(.checks[]; .id == "wifi-profiles" and .state == "check" and (.details | index($name)))' \
        <<<"${REPORT}" >/dev/null && ok "a saved open network is in the report" || not_ok "a saved open network is not in the report"
printf 'y\n' | /usr/libexec/amethystora-wifi fix "${PROFILE}" >"${T}/fix" 2>&1
[[ "$(nmcli -g connection.autoconnect connection show "${PROFILE}" 2>/dev/null)" == no ]] &&
    ok "the fix stops joining it by itself" || not_ok "the fix left autoconnect on" "$(cat "${T}/fix")"

/usr/libexec/amethystora-network-probe eth0 >/dev/null 2>&1
[[ $? -eq 64 ]] && ok "the probe takes no argument" || not_ok "the probe took an argument"
OUT="$(timeout 60 /usr/libexec/amethystora-network-probe 2>&1)"
jq -e '.router and (.router_macs | length) >= 1' <<<"${OUT}" >/dev/null 2>&1 &&
    ok "the probe asked the VM's network: ${OUT}" || not_ok "the probe gave no answer" "${OUT}"
pkaction --verbose --action-id org.amethystora.netcheck.probe 2>/dev/null | grep -q 'implicit active:.*yes' &&
    ok "the person at the screen may run the probe" || not_ok "the probe's action is missing or asks a password"

finish
