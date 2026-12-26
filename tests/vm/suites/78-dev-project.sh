#!/usr/bin/bash
# The developer image's `ame dev share`, `names`, `open`, `ci` and `container` (dev-security D11, D4, D3, D16, D12), in the test
# account's session. On any other image each command answers one line and that is all this checks. On the developer image:
# - a project of the account's opened: its tab's command runs, and close ends its terminals;
# - port 443 taken on the loopback addresses alone by `names on` and given back by off, and no name served without one;
# - hold-port dev-share with the machine's own firewall: the rule for the network, one address with --only, none outside it, and
#   gone when the pipe closes;
# - the CI filter before the account's real podman: a folder of the machine, privilege and the host network refused, a job with a
#   volume of its own allowed, and another container not seen.
# act, gitlab-ci-local and devcontainer are fetched from Homebrew and ask at a terminal: not run here.
# vmlab-paths: @sf/*just/dev.just @sf/usr/libexec/amethystora-hardening system_files/dx/usr/libexec/* system_files/dx/usr/lib/systemd/* apps/dev-names/* apps/dev-project/*
source "$(dirname "$0")/lib.sh"

UID_TEST="$(id -u "${TEST_USER}")"
HOME_DIR="/var/home/${TEST_USER}"
RUNTIME="/run/user/${UID_TEST}"

wait_for 300 has_session || { not_ok "the test account has a session"; finish; }

if [[ ! -x /usr/libexec/amethystora-dev-project ]]; then
    for command in "share 8000" "names" "name a 1" "open" "close a" "container up" "ci"; do
        out="$(in_session ame dev ${command} 2>&1)"
        status=$?
        if [[ ${status} == 69 && "$(grep -c . <<<"${out}")" == 1 ]]; then
            ok "ame dev ${command} names the developer image in one line"
        else
            not_ok "ame dev ${command} names the developer image in one line" "status ${status}" "${out}"
        fi
    done
    finish
fi

# --- A project (D3) -----------------------------------------------------------------------------------------------------
as_user "mkdir -p ${HOME_DIR}/vmproject ${HOME_DIR}/.config/amethystora/dev/open"
printf 'folder = "%s/vmproject"\ninspected = true\n\n[[tab]]\ntitle = "vm"\ncommand = "touch opened"\n' "${HOME_DIR}" |
    as_user "cat >${HOME_DIR}/.config/amethystora/dev/open/vm.toml"
check "ame dev open vm" in_session ame dev open vm
wait_for 60 test -e "${HOME_DIR}/vmproject/opened" && ok "the tab ran its command in the project's folder" ||
    not_ok "the tab ran its command in the project's folder" "$(user_bus journalctl --user -u amethystora-project-vm --no-pager -n 20 2>&1)"
check "ame dev close vm" in_session ame dev close vm
if [[ "$(user_bus systemctl --user is-active amethystora-project-vm)" != active ]]; then ok "its terminals are closed"; else not_ok "its terminals are closed"; fi

# --- Names (D4) ----------------------------------------------------------------------------------------------------------
listening() { ss -ltnH 'sport = :443' | awk '{print $4}' | sort | paste -sd ' '; }
[[ -z "$(listening)" ]] && ok "nothing listens on port 443 before names on" || not_ok "nothing listens on port 443 before names on" "$(listening)"
user_bus systemctl --user enable --now amethystora-dev-names-proxy.socket >/dev/null 2>&1
check "names on for the account" env SUDO_UID="${UID_TEST}" /usr/libexec/amethystora-dev-names-setup on
if [[ "$(listening)" == "127.0.0.1:443 [::1]:443" ]]; then
    ok "port 443 on the loopback addresses alone"
else
    not_ok "port 443 on the loopback addresses alone" "$(listening)"
fi
# No name is registered: the handshake fails, and the vault is not asked
if curl -sk --max-time 20 --resolve shop.localhost:443:127.0.0.1 https://shop.localhost/ >/dev/null 2>&1; then
    not_ok "an unregistered name is not served"
else
    ok "an unregistered name is not served"
fi
[[ -z "$(journalctl -b -u amethystora-dev-names.service -p err --no-pager -q)" ]] && ok "the forwarder logs no error" ||
    not_ok "the forwarder logs no error" "$(journalctl -b -u amethystora-dev-names.service --no-pager -n 20)"
ausearch -m avc -ts boot 2>/dev/null | grep -E 'socket_proxyd|dev-names' && not_ok "SELinux lets the forwarder reach the account's socket" ||
    ok "SELinux lets the forwarder reach the account's socket"
check "names off" env SUDO_UID="${UID_TEST}" /usr/libexec/amethystora-dev-names-setup off
[[ -z "$(listening)" ]] && ok "port 443 given back" || not_ok "port 443 given back" "$(listening)"
user_bus systemctl --user disable --now amethystora-dev-names-proxy.socket >/dev/null 2>&1

# --- The firewall for a share (D11) ---------------------------------------------------------------------------------------
IFACE="$(ip -o route show default | awk '{for (i = 1; i < NF; i++) if ($i == "dev") { print $(i + 1); exit }}')"
ADDRESS="$(ip -o -4 addr show dev "${IFACE}" scope global | awk '{split($4, a, "/"); print a[1]; exit}')"
rules() { firewall-cmd --zone="$(firewall-cmd --get-zone-of-interface="${IFACE}" 2>/dev/null || firewall-cmd --get-default-zone)" --list-rich-rules; }
FIFO="$(mktemp -u)"
mkfifo "${FIFO}"
hold() { # hold ARGS...: held while descriptor 9 is open
    : >/tmp/dev-share.out
    /usr/libexec/amethystora-hardening hold-port dev-share "$@" <"${FIFO}" >/tmp/dev-share.out 2>&1 &
    HELD=$!
    exec 9>"${FIFO}"
    wait_for 30 test -s /tmp/dev-share.out
}
release() { exec 9>&-; wait "${HELD}" 2>/dev/null; }
hold
rules | grep -q 'port="44597"' && ok "the firewall is open for the share's port" || not_ok "the firewall is open for the share's port" "$(cat /tmp/dev-share.out)" "$(rules)"
release
rules | grep -q 'port="44597"' && not_ok "and closed when the command ends" "$(rules)" || ok "and closed when the command ends"
hold --only "${ADDRESS%.*}.1"
[[ "$(rules | grep -c 'port="44597"')" == 1 ]] && rules | grep -q "${ADDRESS%.*}.1/32" && ok "--only opens to that address alone" ||
    not_ok "--only opens to that address alone" "$(cat /tmp/dev-share.out)" "$(rules)"
release
hold --only 203.0.113.9
rules | grep -q 'port="44597"' && not_ok "an address off the network opens nothing" "$(rules)" || ok "an address off the network opens nothing"
release
rm -f "${FIFO}" /tmp/dev-share.out

# --- The CI filter before the account's real engine (D16) -------------------------------------------------------------------
IMAGE=registry.fedoraproject.org/fedora:45
if ! in_session "podman image exists ${IMAGE} || podman pull -q ${IMAGE}" >/dev/null 2>&1; then
    skip "the lab cannot pull ${IMAGE} for the CI filter's checks"
    finish
fi
check "the account's podman socket" user_bus systemctl --user start podman.socket
rm -f "${RUNTIME}/vm-ci.sock"
user_bus systemd-run --user --collect --unit=vm-ci-filter /usr/libexec/amethystora-dev-project ci-filter "${RUNTIME}/vm-ci.sock" "${RUNTIME}/podman/podman.sock" >/dev/null 2>&1
wait_for 30 test -S "${RUNTIME}/vm-ci.sock"
through() { in_session "DOCKER_HOST=unix://${RUNTIME}/vm-ci.sock docker $*"; }
in_session "podman run -d --name vm-mine ${IMAGE} sleep 600" >/dev/null 2>&1
for refused in "-v /etc:/x" "--privileged" "--network host" "--pid host" "--cap-add SYS_ADMIN" "--security-opt label=disable" "--device /dev/null"; do
    out="$(through "run --rm --name act-no ${refused} ${IMAGE} true" 2>&1)" && not_ok "refused: ${refused}" "${out}" ||
        { grep -q 'ame dev ci refuses' <<<"${out}" && ok "refused: ${refused}" || not_ok "refused: ${refused}" "${out}"; }
done
out="$(through "run --rm --name act-yes -v act-vm:/w ${IMAGE} sh -c 'echo ran >/w/f && cat /w/f'" 2>&1)"
[[ "${out}" == *ran* ]] && ok "a job with a volume of its own runs, and its output comes back" || not_ok "a job with a volume of its own runs" "${out}"
# A list that comes back, so that a filter which answers nothing does not pass
seen="$(through "ps -a" 2>&1)" && [[ "${seen}" == *"CONTAINER ID"* && "${seen}" != *vm-mine* ]] && ok "another container is not seen" ||
    not_ok "another container is not seen" "${seen}"
through "inspect vm-mine" >/dev/null 2>&1 && not_ok "another container cannot be read" || ok "another container cannot be read"
through "rm -f vm-mine" >/dev/null 2>&1 && not_ok "another container cannot be removed" || ok "another container cannot be removed"
user_bus systemctl --user stop vm-ci-filter >/dev/null 2>&1
in_session "podman rm -f vm-mine; podman volume ls -q | grep '^act-vm\\.' | xargs -r podman volume rm" >/dev/null 2>&1
finish
