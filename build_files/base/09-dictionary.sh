#!/usr/bin/bash

echo "::group:: ===$(basename "$0")==="

set -eoux pipefail

# The dictionary Look it up (R9-04, Super+Alt+U) answers from, on the machine and nowhere else: WordNet 3.0 from Princeton University, English only,
# made into one file that /usr/libexec/amethystora-dictionary searches by memory map and bisection (build-dictionary.py says what is in it). The Fedora
# package `wordnet` (37.5 MB, a library and programs nobody here uses) is not installed. The tarball is fetched over HTTPS only (a redirect to anything
# else is refused), from the university's own address and no other, and checked against the SHA-256 pinned here BEFORE it is unpacked (a new release is
# pinned by hand). WordNet's licence (permissive: use, copy, modify and distribute without fee, with the notice kept) ships in
# /usr/share/licenses/wordnet and in the NOTICE; About and the manual credit it.
#
# In two halves, as 09-emoji.sh is (plans/done/PLAN-build-layers.md): `make` in the assets layer (layers/assets.Containerfile), which writes under
# ${ASSETS}, so that the download is made once per layer and not at every commit, and `install` in the image, whose build copies the layer in
# (build.sh) and checks that the reader answers from it
if [[ "${1:-}" == install ]]; then
    test -s /usr/share/amethystora/dictionary/wordnet-en.bin
    test -s /usr/share/licenses/wordnet/LICENSE
    echo mice | python3 -IS /usr/libexec/amethystora-dictionary | grep -q '"found": "mouse"'
    echo "::endgroup::"
    exit 0
fi
# Without an argument (the lab's delta.sh), the make half into / itself
[[ "${1:-make}" == make ]]
ASSETS="${ASSETS:-}"

URL="https://wordnetcode.princeton.edu/3.0/WordNet-3.0.tar.gz"
SHA256="640db279c949a88f61f851dd54ebbb22d003f8b90b85267042ef85a3781d3a52"

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
curl --proto '=https' --proto-redir '=https' --fail --silent --show-error --location --retry 6 --retry-all-errors --retry-delay 15 --connect-timeout 30 --max-time 300 \
    -o "${WORK}/wordnet.tar.gz" "${URL}"
echo "${SHA256}  ${WORK}/wordnet.tar.gz" | sha256sum -c -
tar -xzf "${WORK}/wordnet.tar.gz" -C "${WORK}" --no-same-owner --no-same-permissions

install -d -m 0755 "${ASSETS}/usr/share/amethystora/dictionary"
python3 -I /ctx/build_files/shared/build-dictionary.py "${WORK}/WordNet-3.0/dict" "${ASSETS}/usr/share/amethystora/dictionary/wordnet-en.bin"
chmod 0644 "${ASSETS}/usr/share/amethystora/dictionary/wordnet-en.bin"
install -Dpm0644 "${WORK}/WordNet-3.0/LICENSE" "${ASSETS}/usr/share/licenses/wordnet/LICENSE"

echo "::endgroup::"
