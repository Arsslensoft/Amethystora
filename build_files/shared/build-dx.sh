#!/usr/bin/bash

set -xeou pipefail

echo "::group:: Copy Files"

# Copy Files to Image
rsync -rvK /ctx/system_files/dx/ /

mkdir -p /tmp/scripts/helpers
install -Dm0755 /ctx/build_files/shared/utils/ghcurl /tmp/scripts/helpers/ghcurl
export PATH="/tmp/scripts/helpers:$PATH"

echo "::endgroup::"

# Load iptable_nat module for docker-in-docker.
# See https://github.com/devcontainers/features/issues/1235
mkdir -p /etc/modules-load.d
tee /etc/modules-load.d/ip_tables.conf <<EOF
iptable_nat
EOF

# dx's packages are the packages-dx layer's (layers/packages-dx.sh, 00-dx.sh); what they need of system_files/dx is
# enabled here, now that it is in place
systemctl enable docker.socket
systemctl enable podman.socket
systemctl enable libvirt-workaround.service
# Keep modular libvirt daemons socket-activated instead of launching four daemons alongside GDM on every boot
# (their .socket units remain enabled via Fedora preset, and libvirt-workaround runs before virtqemud on demand).
systemctl disable virtqemud.service virtlxcd.service virtvboxd.service virtxend.service || true

# Validate all repos are disabled before committing
/ctx/build_files/shared/validate-repos.sh

# Clean Up
echo "::group:: Cleanup"
/ctx/build_files/shared/clean-stage.sh

echo "::endgroup::"

# dx specific tests
/ctx/build_files/dx/01-tests-dx.sh
