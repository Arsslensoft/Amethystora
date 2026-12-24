#!/usr/bin/bash
set -euo pipefail

# Disable every repository but Fedora's own (validate-repos.sh checks it): COPRs, RPM Fusion, Tailscale,
# Cisco's openh264 and fedora-multimedia, negativo17's, which left on outranks Fedora's repositories for
# anything installed after this, here or by the user. The base image turns that one on in
# /etc/dnf/repos.override.d, which dnf5 and rpm-ostree read after the repository files, wherever those are
# (Fedora's own are in /usr/share/dnf5/repos.d from 45), so they are turned off there too, by setopt.
# 17-cleanup.sh runs it. The packages are installed in Amethystora-Layers, whose copr-helpers.sh has the rest: the
# repositories' pinned keys, and the installs from a Copr or RPM Fusion
disable_third_party_repos() {
    local own=(fedora updates updates-archive) ids repo enabled
    [[ "${UBLUE_IMAGE_TAG:-}" == beta ]] && own+=(updates-testing)
    ids="$(dnf5 repo list --enabled --json | jq -r '.[].id')"
    readarray -t enabled < <(grep -vxF -f <(printf '%s\n' "${own[@]}") <<<"${ids}")
    for repo in "${enabled[@]}"; do
        dnf5 config-manager setopt "${repo}.enabled=0"
    done
    # Off in their own files too, the ones an override turned off already included, for what reads no
    # overrides: bootc-image-builder depsolves the installer ISO with every repository a file calls enabled,
    # and cannot open the keys pinned in the image
    ids="$(dnf5 repo list --all --json | jq -r '.[].id')"
    readarray -t enabled < <(grep -vxF -f <(printf '%s\n' "${own[@]}") <<<"${ids}")
    for repo in "${enabled[@]}"; do
        { grep -lxF "[${repo}]" /etc/yum.repos.d/*.repo 2>/dev/null || true; } |
            xargs -r sed -i "/^\[${repo}\]\$/,/^\[/ s/^enabled[[:space:]]*=.*/enabled=0/"
    done
}

# The fingerprint of each primary key in an OpenPGP key file, one per line. 17-cleanup.sh checks Flathub's with it
key_fingerprints() {
    gpg --homedir "$(mktemp -d)" --show-keys --with-colons "$1" |
        awk -F: '$1 == "pub" { pub = 1; next } pub && $1 == "fpr" { print $10; pub = 0 }'
}
