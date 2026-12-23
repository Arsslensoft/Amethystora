#!/usr/bin/bash
# `ame dev vm` (/usr/libexec/amethystora-dev-vm) against stand-ins for QEMU, passt, virtiofsd and the disk tools, for 01-tests-dx.sh: the
# guest never reaches this computer's own services, a shared folder is read-only and never the home or a hidden folder, a disk that points
# at another file is refused, and everything started for a machine ends with it.
#   bash test-dev-vm.sh [DEV_LIBEXEC]

set -uo pipefail

DEV="${1:-/usr/libexec}"
VM="${DEV}/amethystora-dev-vm"
ROOT="$(mktemp -d)"
trap 'rm -rf "${ROOT}"' EXIT
export HOME="${ROOT}/home" XDG_DATA_HOME="${ROOT}/home/.local/share" XDG_RUNTIME_DIR="${ROOT}/run"
export AMETHYSTORA_VM_BIN="${ROOT}/bin" AMETHYSTORA_VM_FIRMWARE="${ROOT}/fw" AMETHYSTORA_VM_KVM=/dev/null AMETHYSTORA_LIBEXEC="${ROOT}/libexec"
export CALLS="${ROOT}/calls" SAYS="${ROOT}/says"
mkdir -p "${HOME}/project" "${HOME}/.ssh" "${XDG_RUNTIME_DIR}" "${ROOT}/bin" "${ROOT}/fw" "${ROOT}/libexec" "${SAYS}"
chmod 700 "${XDG_RUNTIME_DIR}"
touch "${ROOT}"/fw/OVMF_{CODE,VARS,CODE.secboot,VARS.secboot}.fd
printf 'QFI\xfbdisk' >"${ROOT}/base.qcow2"
: >"${CALLS}"
failed=0
fail() {
    echo "test-dev-vm: $*" >&2
    failed=1
}

cat >"${ROOT}/bin/stand-in" <<'EOF'
#!/usr/bin/bash
name="$(basename "$0")"
echo "${name} $*" >>"${CALLS}"
case "${name}" in
    qemu-img)
        if [[ "$1" == info ]]; then
            if [[ -e "${SAYS}/backing" ]]; then
                echo '{"virtual-size": 1000, "backing-filename": "/etc/shadow"}'
            else
                echo '{"virtual-size": 3221225472}'
            fi
        else
            for a in "$@"; do [[ "${a}" == *.qcow2 ]] && last="${a}"; done
            : >"${last}"
        fi ;;
    genisoimage)
        while [[ $# -gt 0 ]]; do [[ "$1" == -output ]] && out="$2"; [[ "$1" == */user-data ]] && cp "$1" "${SAYS}/user-data"; shift; done
        echo iso >"${out}" ;;
    passt | virtiofsd)
        while [[ $# -gt 0 ]]; do [[ "$1" == --socket || "$1" == --socket-path ]] && sock="$2"; shift; done
        echo $$ >"${SAYS}/${name}.pid"
        : >"${sock}"
        exec sleep 60 ;;
    qemu-system-x86_64)
        sleep "$(cat "${SAYS}/qemu-sleep" 2>/dev/null || echo 0.2)" ;;
esac
exit 0
EOF
chmod +x "${ROOT}/bin/stand-in"
for name in qemu-img genisoimage passt virtiofsd qemu-system-x86_64; do ln -s stand-in "${ROOT}/bin/${name}"; done
cat >"${ROOT}/libexec/amethystora-fetch" <<EOF
#!/usr/bin/bash
echo "fetch \$*" >>"\${CALLS}"
[[ -e "\${SAYS}/declined" ]] && exit 3
[[ "\$1" == --path ]] && echo "${ROOT}/base.qcow2"
exit 0
EOF
chmod +x "${ROOT}/libexec/amethystora-fetch"
state() { echo "${XDG_DATA_HOME}/amethystora/vm/$1"; }
gone() { ! kill -0 "$(cat "${SAYS}/$1.pid" 2>/dev/null || echo 999999)" 2>/dev/null; }
qemu_line() { grep '^qemu-system-x86_64 ' "${CALLS}" | tail -n1; }

# --- new ------------------------------------------------------------------------------------------------------------
for bad in "" "../x" "A" "-x" "a b"; do "${VM}" new "${bad}" --from fedora >/dev/null 2>&1 && fail "a name '${bad}' is taken"; done
"${VM}" new box >/dev/null 2>&1 && fail "a machine with nothing to start from"
touch "${SAYS}/declined"
"${VM}" new fedora >/dev/null 2>&1
[[ $? == 3 && ! -e "$(state fedora)" ]] || fail "a declined download leaves a machine"
rm "${SAYS}/declined"

"${VM}" new fedora --share "${HOME}/project" >/dev/null || fail "new fedora with a shared folder"
S="$(state fedora)"
[[ "$(stat -c %a "${S}")" == 700 && "$(stat -c %a "${S}/config.json")" == 600 && -f "${S}/base.qcow2" ]] || fail "the machine's folder"
grep -q "fetch binary vm-fedora" "${CALLS}" || fail "the base is fetched through amethystora-fetch"
jq -e . <(tail -n +2 "${SAYS}/user-data") >/dev/null || fail "the first-boot settings are not the JSON they should be"
grep -q '"ssh_pwauth": false' "${SAYS}/user-data" || fail "the guest takes passwords over SSH"
grep -q '"/mnt/share", "virtiofs", "ro,nofail"' "${SAYS}/user-data" || fail "the share is not mounted read-only inside"
grep -q "^qemu-img create -q -f qcow2 -F qcow2 -b ${S}/base.qcow2 ${S}/disk.qcow2" "${CALLS}" || fail "the overlay names its base's format"
"${VM}" new fedora >/dev/null 2>&1 && fail "a second machine of the same name"

# --- What may be shared ---------------------------------------------------------------------------------------------
for bad in "${HOME}" "${HOME}/.ssh" /etc / "${ROOT}/nowhere" "$(dirname "${HOME}")"; do
    "${VM}" new sh --from fedora --share-ro "${bad}" >/dev/null 2>&1 && fail "${bad} is shared"
done
[[ ! -e "$(state sh)" ]] || fail "a refused share leaves a machine"
ln -s "${HOME}/.ssh" "${HOME}/project/sneaky"
"${VM}" new sh --from fedora --share-ro "${HOME}/project/sneaky" >/dev/null 2>&1 && fail "a link to a hidden folder is shared"

# --- A disk that points at another file -----------------------------------------------------------------------------
touch "${SAYS}/backing"
"${VM}" new evil --disk "${ROOT}/base.qcow2" >/dev/null 2>&1 && fail "a disk with a backing file is taken"
[[ ! -e "$(state evil)" ]] || fail "a refused disk leaves a machine"
rm "${SAYS}/backing"
echo raw >"${ROOT}/disk.raw"
"${VM}" new raw --disk "${ROOT}/disk.raw" >/dev/null || fail "a raw disk"
grep -q -- "-F raw -b ${ROOT}/disk.raw" "${CALLS}" || fail "a raw disk is not read as raw: QEMU would guess its format"

# --- start ----------------------------------------------------------------------------------------------------------
: >"${CALLS}"
out="$("${VM}" start fedora)" || fail "start"
line="$(qemu_line)"
[[ "${out}" == *"password"* ]] || fail "the login is not said"
grep -q "^passt --foreground --one-off .*--map-host-loopback none --map-guest-addr none .*-t none -u none$" "${CALLS}" || fail "the guest can reach this computer"
grep -q "^virtiofsd .*--shared-dir ${HOME}/project --readonly " "${CALLS}" || fail "the shared folder is writable"
[[ "${line}" == *"-nodefaults"* && "${line}" == *"accel=kvm"* && "${line}" == *"-sandbox on,"* && "${line}" == *"stream,id=net0"* && "${line}" == *"vhost-user-fs-pci"* ]] || fail "qemu's arguments: ${line}"
[[ "${line}" != *"hostfwd"* && "${line}" != *"-nic user"* ]] || fail "slirp, which reaches this computer"
gone passt || fail "passt outlives the machine"
gone virtiofsd || fail "virtiofsd outlives the machine"
[[ -z "$(ls "${XDG_RUNTIME_DIR}/amethystora-vm")" ]] || fail "sockets are left behind"

: >"${CALLS}"
"${VM}" start fedora --no-network >/dev/null || fail "start with no network"
grep -q '^passt' "${CALLS}" && fail "passt with --no-network"
[[ "$(qemu_line)" != *"netdev"* && "$(qemu_line)" != *"virtio-net"* ]] || fail "a network card with --no-network"

# A shared folder that has since become a link to somewhere else is not followed
mv "${HOME}/project" "${HOME}/project.old"
ln -s "${HOME}/.ssh" "${HOME}/project"
: >"${CALLS}"
"${VM}" start fedora >/dev/null 2>&1 && fail "a shared folder turned into a link is shared"
grep -q '^qemu-system\|^virtiofsd' "${CALLS}" && fail "and something was started for it"
rm "${HOME}/project"
mv "${HOME}/project.old" "${HOME}/project"

# While it runs it cannot be started again or removed, and stop says so when it does not answer
echo 4 >"${SAYS}/qemu-sleep"
"${VM}" start raw >/dev/null 2>&1 &
pid=$!
sleep 1.5
"${VM}" start raw >/dev/null 2>&1 && fail "started twice"
"${VM}" remove raw >/dev/null 2>&1 && fail "removed while running"
"${VM}" list --json | jq -e 'any(.[]; .name == "raw" and .running)' >/dev/null || fail "list does not say it runs"
wait "${pid}"
rm "${SAYS}/qemu-sleep"
"${VM}" stop raw >/dev/null || fail "stopping what is not running is not an error"

# --- remove and list ------------------------------------------------------------------------------------------------
"${VM}" remove raw >/dev/null || fail "remove"
[[ ! -e "$(state raw)" && -f "${ROOT}/disk.raw" ]] || fail "remove takes the overlay and leaves the base"
"${VM}" remove raw >/dev/null 2>&1 && fail "removing what is not there"
"${VM}" list --json | jq -e 'length == 1 and .[0].name == "fedora" and .[0].network' >/dev/null || fail "list"

# --- ame dev record and replay (amethystora-dev-rr) -------------------------------------------------------------------
RR="${DEV}/amethystora-dev-rr"
if [[ -x "${RR}" ]]; then
    printf '#!/usr/bin/bash\necho "rr $*" >>"${CALLS}"\n' >"${ROOT}/bin/rr"
    chmod +x "${ROOT}/bin/rr"
    sys() { # sys SCOPE VENDOR FAMILY LOCKDOWN
        export AMETHYSTORA_DEV_SYSFS="${ROOT}/sys-$1-$2-$3"
        mkdir -p "${AMETHYSTORA_DEV_SYSFS}/proc/sys/kernel/yama" "${AMETHYSTORA_DEV_SYSFS}/sys/kernel/security"
        echo "$1" >"${AMETHYSTORA_DEV_SYSFS}/proc/sys/kernel/yama/ptrace_scope"
        printf 'vendor_id\t: %s\ncpu family\t: %s\n' "$2" "$3" >"${AMETHYSTORA_DEV_SYSFS}/proc/cpuinfo"
        echo "$4" >"${AMETHYSTORA_DEV_SYSFS}/sys/kernel/security/lockdown"
    }
    : >"${CALLS}"
    sys 2 GenuineIntel 6 "[none] integrity"
    PATH="${ROOT}/bin:${PATH}" "${RR}" record -- true 2>"${ROOT}/err" && fail "rr with debuggers refused"
    grep -q "ame security kernel standard" "${ROOT}/err" || fail "the switch is not named"
    sys 1 AuthenticAMD 25 "none [integrity] confidentiality"
    PATH="${ROOT}/bin:${PATH}" "${RR}" record -- true 2>"${ROOT}/err" && fail "rr on a locked-down AMD processor"
    grep -q "Secure Boot" "${ROOT}/err" || fail "why it cannot work is not said"
    grep -q '^rr ' "${CALLS}" && fail "rr ran where it cannot work"
    sys 1 AuthenticAMD 25 "[none] integrity confidentiality"
    PATH="${ROOT}/bin:${PATH}" "${RR}" record -- -dashed arg >/dev/null || fail "record with lockdown off"
    grep -qx "rr record -- -dashed arg" "${CALLS}" || fail "the command is not given to rr after --"
    sys 1 GenuineIntel 6 "none [integrity] confidentiality"
    PATH="${ROOT}/bin:${PATH}" "${RR}" replay >/dev/null || fail "replay on Intel"
    grep -qx "rr replay " "${CALLS}" || grep -qx "rr replay" "${CALLS}" || fail "replay of the last trace"
    PATH="${ROOT}/bin:${PATH}" "${RR}" replay -x >/dev/null 2>&1 && fail "replay takes an option"
    PATH="${ROOT}/bin:${PATH}" "${RR}" record -- >/dev/null 2>&1 && fail "record of nothing"
fi

exit "${failed}"
