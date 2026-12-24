#!/usr/bin/bash

echo "::group:: ===$(basename "$0")==="

set -eoux pipefail

# Revert back to upstream defaults
dnf config-manager setopt keepcache=0
dnf versionlock clear

# This comes last because we can't *ever* afford to ship fedora flatpaks on the image
systemctl disable flatpak-add-fedora-repos.service
systemctl mask flatpak-add-fedora-repos.service
rm -f /usr/lib/systemd/system/flatpak-add-fedora-repos.service

rm -rf /.gitkeep
# What the packages layers left for the image's build (Amethystora-Layers' packages.sh): the build tools' list, the
# debranding stamp, and the commit they were built from, which SOURCES names and the image keeps
if [[ -s /usr/lib/amethystora-build/revision ]]; then
    install -Dpm0644 /usr/lib/amethystora-build/revision /usr/share/licenses/amethystora/LAYERS-REVISION
fi
rm -rf /usr/lib/amethystora-build
find /var/* -maxdepth 0 -type d \! -name cache -exec rm -fr {} \;
find /var/cache/* -maxdepth 0 -type d \! -name libdnf5 \! -name rpm-ostree -exec rm -fr {} \;
rm -rf /tmp && mkdir -p -m 1777 /tmp
rm -rf /boot && mkdir -p /boot

echo "::endgroup::"
