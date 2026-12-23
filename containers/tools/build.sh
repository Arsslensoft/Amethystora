#!/usr/bin/bash
# Builds the tools container and tries every program amethystora-dev-tools runs in it, with no network.
#   build.sh IMAGE:TAG
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
podman build --pull=always -t "${1:?IMAGE:TAG}" "${here}"
podman run --rm --network=none "$1" bash -ec 'for t in shellcheck yara yarac binwalk ssdeep olevba oleid olemeta oletimes olemap mraptor msodde \
    rtfobj qpdf minisign signify python3 forgejo-runner; do command -v "$t" >/dev/null || { echo "missing: $t"; exit 1; }; done
    test -s /usr/share/licenses/amethystora/SOURCES -a -s /usr/share/licenses/amethystora/OFFER'
# Its own name on it, not the base image's
[[ "$(podman image inspect "$1" --format '{{index .Labels "org.opencontainers.image.vendor"}}')" == Arsslensoft ]]
