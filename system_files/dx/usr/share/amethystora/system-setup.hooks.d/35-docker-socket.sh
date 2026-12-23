#!/usr/bin/env bash

source /usr/lib/amethystora/setup-services/libsetup.sh

version-script docker-socket system 1 || exit 0

set -x

# The developer image no longer enables docker.socket for everyone (build-dx.sh): `ame dev docker on` enables it. At the
# update, a machine with a member in the docker group keeps it on, and any other has it switched off, once.
"${AMETHYSTORA_DOCKER_SOCKET:-/usr/libexec/amethystora-docker-socket}" migrate
