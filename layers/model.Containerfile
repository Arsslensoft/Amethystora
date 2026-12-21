# The AI agent's embedding model (build_files/shared/model.sh), a layer of its own: downloaded from Hugging Face once
# for its revision, then found on GHCR by every build after it, so that the apps layer's builds never reach Hugging
# Face (which rate-limits a burst of them). Its key is model.sh and this file alone: the files are the same bytes
# whatever base downloads them, and clean.yml never prunes it. The apps layer mounts it at /model.
ARG BASE_IMAGE="ghcr.io/ublue-os/silverblue-main"
ARG FEDORA_MAJOR_VERSION="44"
ARG BASE_IMAGE_SHA=""

FROM scratch AS ctx
COPY /build_files/shared/model.sh /build_files/shared/model.sh

FROM ${BASE_IMAGE}:${FEDORA_MAJOR_VERSION}@${BASE_IMAGE_SHA} AS fetch
RUN --mount=type=bind,from=ctx,source=/,target=/ctx \
    bash -c 'set -euo pipefail; source /ctx/build_files/shared/model.sh; model_fetch /model'

FROM scratch AS model
COPY --from=fetch /model /model
