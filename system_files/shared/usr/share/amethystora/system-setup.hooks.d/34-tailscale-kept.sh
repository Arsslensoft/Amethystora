#!/usr/bin/env bash

source /usr/lib/amethystora/setup-services/libsetup.sh

version-script tailscale-kept system 1 || exit 0

set -x

# The image no longer enables tailscaled for everyone (17-cleanup.sh): `ame system tailscale on` enables it. A
# machine that had Tailscale turned on, or had joined a tailnet, before that update loses the image's enablement
# with the update: given back once, where amethystora-tailscale says it is wanted, so that it goes on running.
AMETHYSTORA_TAILSCALE="${AMETHYSTORA_TAILSCALE:-/usr/libexec/amethystora-tailscale}"
"${AMETHYSTORA_TAILSCALE}" wanted || exit 0
systemctl enable tailscaled.service
systemctl start --no-block tailscaled.service
