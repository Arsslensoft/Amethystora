#!/usr/bin/bash
#
# The dictionary Look it up (R9-04, Super+Alt+U) answers from, on the machine and nowhere else: WordNet 3.0 from Princeton University,
# English only, made into one file that /usr/libexec/amethystora-dictionary searches by memory map and bisection (build-dictionary.py
# says what is in it). The Fedora package `wordnet` (37.5 MB, a library and programs nobody here uses) is not installed: the data is fetched
# once at the build from the university's own address, checked against the SHA-256 pinned here (a new release is pinned by hand), made
# into the file and thrown away. WordNet's licence (permissive: use, copy, modify and distribute without fee, with the notice kept)
# ships beside it and in the NOTICE; About and the manual credit it.

echo "::group:: ===$(basename "$0")==="

set -euo pipefail

URL="https://wordnetcode.princeton.edu/3.0/WordNet-3.0.tar.gz"
SHA256="640db279c949a88f61f851dd54ebbb22d003f8b90b85267042ef85a3781d3a52"
OUT=/usr/share/amethystora/dictionary
LICENSE_DIR=/usr/share/licenses/wordnet
HERE="$(cd "$(dirname "$0")" && pwd)"

work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
for attempt in 1 2 3; do
    curl -fsSL --retry 3 --connect-timeout 30 --max-time 300 -o "${work}/wordnet.tar.gz" "${URL}" && break
    ((attempt < 3)) || { echo "WordNet could not be fetched from ${URL}" >&2; exit 1; }
    sleep 20
done
echo "${SHA256}  ${work}/wordnet.tar.gz" | sha256sum -c -
tar -xzf "${work}/wordnet.tar.gz" -C "${work}" --no-same-owner --no-same-permissions
install -d -m 0755 "${OUT}" "${LICENSE_DIR}"
python3 -I "${HERE}/build-dictionary.py" "${work}/WordNet-3.0/dict" "${OUT}/wordnet-en.bin"
chmod 0644 "${OUT}/wordnet-en.bin"
install -m 0644 "${work}/WordNet-3.0/LICENSE" "${LICENSE_DIR}/LICENSE"
# The reader answers a word the data has, here, before the image is sealed
echo mice | python3 -IS /usr/libexec/amethystora-dictionary | grep -q '"found": "mouse"'

echo "::endgroup::"
