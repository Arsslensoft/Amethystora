#!/usr/bin/bash

set -xeou pipefail

echo "::group:: Copy Files"

# Copy Files to Image
rsync -rvK /ctx/system_files/dx/ /
# The developer image's own defaults of the desktop (zz2-amethystora-dx: the crash card, answers in search)
/ctx/build_files/shared/compile-extension-schemas.sh

mkdir -p /tmp/scripts/helpers
install -Dm0755 /ctx/build_files/shared/utils/ghcurl /tmp/scripts/helpers/ghcurl
export PATH="/tmp/scripts/helpers:$PATH"

echo "::endgroup::"

# The developer commands' programs, built in the apps layer and installed in this image alone
install -Dpm0755 /apps-stage/out/amethystora-dev-names /usr/libexec/amethystora-dev-names
install -Dpm0755 /apps-stage/out/amethystora-dev-project /usr/libexec/amethystora-dev-project
# ...and what one of them listens on, for the watcher: the image's list names no program the image does not have
cat >>/usr/share/amethystora/allow.d/listeners <<'EOF'

# See it on your phone (`ame dev share PORT`, developer image): a forwarder on one port, bound to the connected network's address, only while
# the command runs. The firewall opens it for that network, or one phone of it, and only until then (amethystora-hardening hold-port dev-share)
/usr/libexec/amethystora-dev-names 44597
EOF

# Load iptable_nat module for docker-in-docker.
# See https://github.com/devcontainers/features/issues/1235
mkdir -p /etc/modules-load.d
tee /etc/modules-load.d/ip_tables.conf <<EOF
iptable_nat
EOF

# dx's packages are the packages-dx layer's (layers/packages-dx.sh, 00-dx.sh); what they need of system_files/dx is
# enabled here, now that it is in place
# Docker's socket is off until `ame dev docker on`: whoever reaches it is as good as root (amethystora-docker-socket)
systemctl enable podman.socket
systemctl enable libvirt-workaround.service
# Records each start while the While you were away switch is on (WHILE_AWAY, off as shipped): its service is skipped otherwise
systemctl enable amethystora-boot-measure.timer
# Keep modular libvirt daemons socket-activated instead of launching them alongside GDM on every boot (their .socket
# units stay enabled by Fedora's preset, and libvirt-workaround runs before virtqemud on demand). Only the services'
# own links at boot are removed: `systemctl disable` would also disable the sockets their [Install] names with Also=,
# leaving nothing to start libvirt, and fails on the ones Fedora does not ship (virtvboxd, virtxend)
for unit in virtqemud.service virtlxcd.service virtvboxd.service virtxend.service; do
    rm -f "/etc/systemd/system/multi-user.target.wants/${unit}"
done

# Validate all repos are disabled before committing
/ctx/build_files/shared/validate-repos.sh

# Clean Up
echo "::group:: Cleanup"
/ctx/build_files/shared/clean-stage.sh

echo "::endgroup::"

# dx specific tests
/ctx/build_files/dx/01-tests-dx.sh
