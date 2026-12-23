#!/usr/bin/bash
# The security lab (ame lab, amethystora-lab), in the test account's session:
# - on the base image: it says it belongs to the developer image, with 69;
# - on dx: a box is made from Kali Linux's pinned image with the core tools, reaches no network and keeps its folder; the
#   engagement room's proof (security-lab-room.sh: scope, dates, nothing inside can change them) runs against containers of
#   its own; no lab container holds a capability over the network, and nothing of the lab stays when removed.
# The image comes from Docker Hub and the tools from Kali Linux's mirrors: where the lab cannot reach them, the suite says
# so and ends there.
# vmlab-paths: system_files/dx/usr/libexec/amethystora-lab system_files/dx/usr/libexec/amethystora-verify system_files/dx/usr/share/amethystora/user-setup.hooks.d/25-verify-download.sh system_files/dx/usr/share/amethystora/pkg/templates/* system_files/dx/usr/share/amethystora/fetch/kali-linux.json @sf/*just/lab.just tests/vm/suites/security-lab-room.sh
source "$(dirname "$0")/lib.sh"

same() { if [[ "$2" == "$3" ]]; then ok "$1"; else not_ok "$1" "expected: $3" "found: $2"; fi; }

wait_for 300 has_session || { not_ok "the test account has a session"; finish; }

if [[ ! -x /usr/libexec/amethystora-lab ]]; then
    out="$(in_session ame lab box list 2>&1)"
    code=$?
    [[ "${code}" == 69 && "${out}" == *"developer image"* ]] && ok "ame lab says it belongs to the developer image" ||
        not_ok "ame lab says it belongs to the developer image" "${code}: ${out}"
    finish
fi

# The phases: 1 plugs the VM's serial adapter (an FTDI, /dev/ttyUSB0) in; 2 makes a box, tries it and the adapter in it,
# and unplugs; 3 is the rooms
NO_BOX=/var/lib/vmlab-tests/security-lab-no-box
if [[ "${SUITE_PHASE}" == 1 ]]; then
    rm -f "${NO_BOX}"
    # Check this download (ame security verify) and its Files entry, on the developer image
    check "Files offers Check this download" in_session 'test -x ~/.local/share/nautilus/scripts/"Check this download"'
    in_session 'mkdir -p ~/verify && cd ~/verify && echo payload >app.tar && sha256sum app.tar >SHA256SUMS' >/dev/null
    check "a download that matches its checksum passes" in_session "ame security verify ~/verify/app.tar"
    in_session 'echo changed >>~/verify/app.tar' >/dev/null
    same "a changed one fails" "$(in_session "ame security verify ~/verify/app.tar" >/dev/null 2>&1; echo $?)" 1
    in_session 'rm -rf ~/verify' >/dev/null
    usb_next '{"plug": ["serial"]}'
    continue_phase
fi

if [[ "${SUITE_PHASE}" == 2 ]]; then
    same "no room and no box to start with" "$(in_session ame lab room list)$(in_session ame lab box list)" ""
    out="$(in_session /usr/libexec/amethystora-lab box new suite --yes 2>&1)"
    code=$?
    if [[ "${code}" != 0 ]]; then
        # The image is fetched after a yes at a terminal: asked there
        out="$(in_terminal 1800 '?Download it now\?' y '?Install the lab' y -- runuser -l "${TEST_USER}" -c 'XDG_RUNTIME_DIR=/run/user/$(id -u) /usr/libexec/amethystora-lab box new suite' 2>&1)"
        code=$?
    fi
    if [[ "${code}" != 0 ]]; then
        if grep -qiE 'resolve|network|registry|not fetched|apt-get|download' <<<"${out}"; then
            skip "the lab cannot reach Docker Hub or Kali Linux's mirrors: $(tail -n 2 <<<"${out}" | tr '\n' ' ')"
        else
            not_ok "ame lab box new (exit ${code})" "$(tail -n 20 <<<"${out}")"
        fi
        touch "${NO_BOX}"
    else
        ok "a box is made from the pinned image"
        same "a debugger works in it" \
            "$(in_session "ame lab box enter suite -- gdb -batch -ex run -ex 'info inferiors' /bin/true 2>&1 | grep -c 'exited normally'")" 1
        same "the box reaches no network" \
            "$(in_session "ame lab box enter suite -- timeout 5 bash -c 'exec 3<>/dev/tcp/1.1.1.1/443' >/dev/null 2>&1 && echo reached || echo blocked")" blocked
        same "the box sees its folder and not the home" \
            "$(in_session "ame lab box enter suite -- sh -c 'test -d /box && ! test -e /var/home/${TEST_USER} && echo yes'")" yes
        if wait_for 30 test -c /dev/ttyUSB0; then
            # What `ame system lab-devices on` grants, granted here by hand
            setfacl -m "u:${TEST_USER}:rw" /dev/ttyUSB0
            same "a serial port passed into a box can be opened there" \
                "$(in_session "ame lab box enter suite --device /dev/ttyUSB0 -- sh -c 'exec 3<>/dev/ttyUSB0 && echo open'" 2>&1 | tail -n1)" open
        else
            skip "no /dev/ttyUSB0 in this machine"
        fi
    fi
    usb_next '{"unplug": ["serial"]}'
    continue_phase
fi
[[ -e "${NO_BOX}" ]] && finish

IMAGE="$(in_session "podman images --filter label=amethystora.lab.image=1 --format '{{.Repository}}:{{.Tag}}' | head -n1")"
ROOM="$(dirname "$0")/security-lab-room.sh"
out="$(timeout 900 runuser -l "${TEST_USER}" -c "XDG_RUNTIME_DIR=/run/user/\$(id -u) bash '${ROOM}' '${IMAGE}'" 2>&1)"
code=$?
while IFS= read -r line; do
    case "${line}" in
        "ok   "*) ok "room: ${line#ok   }" ;;
        "FAIL "*) not_ok "room: ${line#FAIL }" ;;
    esac
done <<<"${out}"
same "the engagement room's proof passes" "${code}" 0
[[ "${code}" == 0 ]] || not_ok "what the room's proof said" "$(tail -n 20 <<<"${out}")"

# Through pasta to another machine: the lab's VM has QEMU's name server at 10.0.2.3, outside the VM
today="$(date +%F)"
HOME_DIR="/var/home/${TEST_USER}"
if ip route show default | grep -q 'via 10\.0\.2\.2 '; then
    printf '10.0.2.3\n' >"${HOME_DIR}/lab-targets"
    chown "${TEST_USER}:" "${HOME_DIR}/lab-targets"
    in_session "/usr/libexec/amethystora-lab room new forward --client Suite --from ${today} --until ${today} --targets ~/lab-targets" >/dev/null
    check "a room with a target outside this computer opens" in_session /usr/libexec/amethystora-lab room open forward --yes
    same "the target in the scope answers, through pasta" \
        "$(in_session "/usr/libexec/amethystora-lab room enter forward -- dig +time=3 +tries=2 @10.0.2.3 localhost >/dev/null 2>&1 && echo answered || echo silent")" answered
    in_session /usr/libexec/amethystora-lab room remove forward >/dev/null
    rm -rf "${HOME_DIR}/Engagements" "${HOME_DIR}/lab-targets"
else
    skip "this machine is not on QEMU's user network"
fi

# The computer's own services are not reachable from a room that goes out by pasta: its own address is local to the gate
address="$(ip -4 -o route get 192.0.2.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p')"
if [[ -n "${address}" ]]; then
    python3 -m http.server 8765 --bind 0.0.0.0 >/dev/null 2>&1 &
    server=$!
    printf '%s\n' "${address}" >"${HOME_DIR}/lab-targets"
    chown "${TEST_USER}:" "${HOME_DIR}/lab-targets"
    in_session "/usr/libexec/amethystora-lab room new suite --client Suite --from ${today} --until ${today} --targets ~/lab-targets" >/dev/null
    check "a room opens through pasta" in_session /usr/libexec/amethystora-lab room open suite --yes
    same "the computer itself is not reached, even when the scope names its address" \
        "$(in_session "/usr/libexec/amethystora-lab room enter suite -- timeout 5 bash -c 'exec 3<>/dev/tcp/${address}/8765' >/dev/null 2>&1 && echo reached || echo blocked")" blocked
    same "no lab container can administer a network" \
        "$(in_session "podman ps --filter label=amethystora.lab -q | xargs -r podman inspect --format '{{.EffectiveCaps}}' | grep -ciE 'net_admin|sys_admin'")" 0
    kill "${server}"
    in_session /usr/libexec/amethystora-lab room remove suite >/dev/null
    rm -rf "${HOME_DIR}/Engagements" "${HOME_DIR}/lab-targets"
else
    skip "this machine has no address to try from a room"
fi

check "the box is removed, its folder too" in_session /usr/libexec/amethystora-lab box remove suite --yes
check "the images are removed" in_session /usr/libexec/amethystora-lab remove --yes
in_session /usr/libexec/amethystora-lab network remove >/dev/null 2>&1
same "no lab container stays" "$(in_session "podman ps -aq --filter label=amethystora.lab | wc -l")" 0
finish
