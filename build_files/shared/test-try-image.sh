#!/usr/bin/bash
# `ame system try-image` (/usr/libexec/amethystora-try-image and root's amethystora-try-image-disk) against stand-ins, for 01-tests-dx.sh:
# an unsigned image refused with what rebase says, nothing pulled before a yes or without room, the disk made only from a signed image at
# its digest by the pinned builder, the machine's writes thrown away, clean taking back what it pulled, and the builder's pin the one
# build-iso.yml's script uses.
#   bash test-try-image.sh [DEV_LIBEXEC [LIBEXEC [ISO_SCRIPT]]]

set -uo pipefail

DEV="${1:-/usr/libexec}"
LIBEXEC="${2:-/usr/libexec}"
ROOT="$(mktemp -d)"
trap 'rm -rf "${ROOT}"' EXIT
export HOME="${ROOT}/home" CALLS="${ROOT}/calls" SAYS="${ROOT}/says"
export AMETHYSTORA_LIBEXEC="${ROOT}/libexec" AMETHYSTORA_TRY="${ROOT}/try" AMETHYSTORA_VM_KVM=/dev/null
export AMETHYSTORA_IMAGE_INFO="${ROOT}/image-info.json" AMETHYSTORA_SEALED="${ROOT}/sealed" AMETHYSTORA_POLICY="${ROOT}/policy.json"
mkdir -p "${HOME}" "${ROOT}/bin" "${ROOT}/libexec" "${SAYS}"
: >"${CALLS}"
TRY_IMAGE="${DEV}/amethystora-try-image"
failed=0
fail() {
    echo "test-try-image: $*" >&2
    failed=1
}

echo '{"image-vendor": "arsslensoft", "image-name": "amethystora-dx"}' >"${AMETHYSTORA_IMAGE_INFO}"
cat >"${AMETHYSTORA_POLICY}" <<'EOF'
{"default": [{"type": "reject"}], "transports": {"docker": {"ghcr.io/arsslensoft": [{"type": "sigstoreSigned", "keyPath": "/k"}],
 "": [{"type": "insecureAcceptAnything"}]}}}
EOF
DIGEST="sha256:$(printf 'c%.0s' {1..64})"
B="quay.io/centos-bootc/bootc-image-builder@sha256:$(printf 'd%.0s' {1..64})"

cat >"${ROOT}/bin/stand-in" <<'EOF'
#!/usr/bin/bash
name="$(basename "$0")"
echo "${name} $*" >>"${CALLS}"
case "${name} $*" in
    "skopeo "*) cat "${SAYS}/inspect" ;;
    "gum confirm "*) [[ -e "${SAYS}/yes" ]]; exit ;;
    "sudo -- "*) shift; SUDO_UID="$(id -u)" SUDO_GID="$(id -g)" exec "$@" ;;
    "podman image exists "*) grep -qxF -- "${!#}" "${SAYS}/images" 2>/dev/null; exit ;;
    "podman pull "*) [[ -e "${SAYS}/pull-fails" ]] && exit 125; echo "${!#}" >>"${SAYS}/images"; exit 0 ;;
    "podman rmi "*) sed -i "\|^${!#}\$|d" "${SAYS}/images"; exit 0 ;;
    "podman run "*)
        for a in "$@"; do [[ "${a}" == *:/output ]] && { mkdir -p "${a%:/output}/image"; echo disk >"${a%:/output}/image/disk.raw"; }; done
        exit 0 ;;
esac
exit 0
EOF
chmod +x "${ROOT}/bin/stand-in"
for name in skopeo gum sudo podman; do ln -s stand-in "${ROOT}/bin/${name}"; done
export PATH="${ROOT}/bin:${PATH}"
cp "${LIBEXEC}/amethystora-image-signed" "${ROOT}/libexec/"
cat >"${ROOT}/libexec/amethystora-fetch" <<EOF
#!/usr/bin/bash
echo "fetch \$*" >>"${CALLS}"
[[ "\$1" == --path ]] && echo "${B}"
exit 0
EOF
cat >"${ROOT}/libexec/amethystora-dev-vm" <<EOF
#!/usr/bin/bash
echo "vm \$*" >>"${CALLS}"
exit 0
EOF
# root's part, as a copy with its folders rewritten: the stand-ins' PATH, this folder, and this account in place of root
sed -e "s|^LIBEXEC = \"/usr/libexec\"|LIBEXEC = \"${ROOT}/libexec\"|" -e "s|^TRY = .*|TRY = \"${ROOT}/try\"|" \
    -e "s|^PATH = .*|PATH = \"${ROOT}/bin:/usr/bin\"|" -e "s|^ROOT_UID = 0|ROOT_UID = $(id -u)|" \
    -e 's|    keep = {k: os.environ\[k\] for k in (|    keep = {k: os.environ[k] for k in ("CALLS", "SAYS", "AMETHYSTORA_POLICY", |' \
    "${DEV}/amethystora-try-image-disk" >"${ROOT}/libexec/amethystora-try-image-disk"
chmod +x "${ROOT}"/libexec/*
pulled() { grep -c '^podman pull' "${CALLS}"; }
inspect() { printf '{"Digest": "%s", "LayersData": [{"Size": %s}]}\n' "${DIGEST}" "${1:-1000}" >"${SAYS}/inspect"; }
inspect

# --- The builder's pin is the one the installer ISO is made with -----------------------------------------------------
ISO_SCRIPT="${3:-}"
if [[ -f "${ISO_SCRIPT}" ]]; then
    pin="$(sed -n 's/^BUILDER=//p' "${ISO_SCRIPT}")"
    manifest="$(dirname "${DEV}")/share/amethystora/fetch/bib.json"
    [[ -f "${manifest}" ]] || manifest=/usr/share/amethystora/fetch/bib.json
    [[ "${pin}" == "$(jq -r '"\(.source)@\(.digest)"' "${manifest}")" ]] || fail "bib.json's pin is not build-installer-iso.sh's"
fi

# --- Refusals ---------------------------------------------------------------------------------------------------------
: >"${SAYS}/yes"
"${TRY_IMAGE}" docker.io/someone/unsigned:latest >"${ROOT}/out" 2>&1 && fail "an unsigned image is tried"
grep -q "ame system rebase takes signed images only" "${ROOT}/out" || fail "it is not said as rebase says it"
grep -q "ame system trust-image docker.io/someone/unsigned" "${ROOT}/out" || fail "the way to trust it is not said"
[[ "$(pulled)" == 0 ]] && ! grep -q '^skopeo' "${CALLS}" || fail "an unsigned image reached the network"
for bad in "-x" "noregistry" "ghcr.io/a b/c" 'ghcr.io/x/y:$(id)' "ghcr.io/arsslensoft/amethystora:stable-sealed"; do
    "${TRY_IMAGE}" "${bad}" >/dev/null 2>&1 && fail "${bad} is taken"
done
AMETHYSTORA_VM_KVM="${ROOT}/no-kvm" "${TRY_IMAGE}" next >"${ROOT}/out" 2>&1 && fail "with no virtualization"
grep -q "virtualization" "${ROOT}/out" || fail "why is not said"

# --- next is the next stream only --------------------------------------------------------------------------------------
: >"${CALLS}"
rm -f "${SAYS}/yes"
"${TRY_IMAGE}" next >"${ROOT}/out" 2>&1
[[ $? == 3 && "$(pulled)" == 0 ]] || fail "a no still pulls"
grep -qx "skopeo inspect --no-tags --tls-verify=true docker://ghcr.io/arsslensoft/amethystora-dx:beta" "${CALLS}" || fail "next is not the beta stream"

# Not enough room, said before anything is asked
: >"${CALLS}"
: >"${SAYS}/yes"
inspect 900000000000000
"${TRY_IMAGE}" next >"${ROOT}/out" 2>&1 && fail "no room, and it went on"
[[ "$(pulled)" == 0 ]] && ! grep -q '^sudo' "${CALLS}" || fail "no room, and it pulled"
inspect

# --- A yes ------------------------------------------------------------------------------------------------------------
: >"${CALLS}"
"${TRY_IMAGE}" next >"${ROOT}/out" 2>&1 || fail "try next: $(cat "${ROOT}/out")"
R="ghcr.io/arsslensoft/amethystora-dx@${DIGEST}"
grep -q "^podman pull --tls-verify=true --signature-policy=/etc/containers/policy.json ${R}$" "${CALLS}" || fail "pulled at its digest under the policy"
line="$(grep '^podman run' "${CALLS}")"
[[ "${line}" == *"--pull=never"* && "${line}" == *" ${B} build --output /output --type raw --rootfs btrfs ${R}" ]] || fail "the builder: ${line}"
disk="${ROOT}/try/$(id -u)/cccccccccccc.raw"
[[ -f "${disk}" && "$(stat -c %a "${disk}")" == 600 ]] || fail "the disk is not there, or others may read it"
[[ -z "$(find "${ROOT}/try" -name '.work-*')" ]] || fail "the work folder stays"
grep -q "^vm new try-cccccccc --disk ${disk}$" "${CALLS}" || fail "the machine is not made from the disk"
grep -q "^vm start try-cccccccc$" "${CALLS}" || fail "the machine is not started"
[[ "$(grep -c '^vm remove try-cccccccc' "${CALLS}")" == 2 ]] || fail "what the machine wrote is kept"
grep -q "bootc switch --enforce-container-sigpolicy ghcr.io/arsslensoft/amethystora-dx:beta" "${ROOT}/out" || fail "how to switch is not said"

# The disk is used again without asking or pulling
: >"${CALLS}"
rm -f "${SAYS}/yes"
"${TRY_IMAGE}" next >/dev/null 2>&1 || fail "a second try of the same build"
[[ "$(pulled)" == 0 ]] && ! grep -q '^sudo' "${CALLS}" || fail "a second try made the disk again"

# --- Root's part does not take the caller's word ----------------------------------------------------------------------
: >"${CALLS}"
for bad in "docker.io/x/y@${DIGEST}" "ghcr.io/arsslensoft/x:latest" "--help" "ghcr.io/arsslensoft/x@sha256:short"; do
    SUDO_UID="$(id -u)" "${ROOT}/libexec/amethystora-try-image-disk" make "${bad}" >/dev/null 2>&1 && fail "root takes ${bad}"
done
[[ "$(pulled)" == 0 ]] || fail "root pulled what it refused"
# As root (the image's build) the shipped file is not run: it would act on the build's own /var
if [[ "$(id -u)" != 0 ]]; then
    "${DEV}/amethystora-try-image-disk" clean >/dev/null 2>&1 && fail "root's part runs without root"
fi
grep -qx 'ROOT_UID = 0' "${DEV}/amethystora-try-image-disk" || fail "root's part is not for root"

# --- clean ------------------------------------------------------------------------------------------------------------
: >"${CALLS}"
"${TRY_IMAGE}" clean >/dev/null 2>&1 || fail "clean"
[[ ! -e "${disk}" ]] || fail "clean leaves the disk"
grep -qx "podman rmi ${R}" "${CALLS}" || fail "clean leaves the image it pulled"
grep -qx "fetch remove bib" "${CALLS}" || fail "clean leaves the builder"
[[ -s "${SAYS}/images" ]] && fail "images are left: $(cat "${SAYS}/images")"

exit "${failed}"
