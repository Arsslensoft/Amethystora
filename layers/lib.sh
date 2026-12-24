#!/usr/bin/bash
# shellcheck disable=SC2154,SC2034 # the build recipe's variables, and the references it reads back
# The build's layers, sourced by the Justfile's build recipe. Two kinds:
#
# The kernel, the packages, dx's packages and the assets are built and published by a repository of their own,
# https://github.com/Arsslensoft/Amethystora-Layers. image-versions.yml pins the digest of one set of them, a small signed
# image whose org.amethystora.layers label names the digest of each layer, of the base image and the kernel release, all of
# one build (layers_set). Nothing of them is built here: each is pulled by its digest.
#
# The apps, the crates and the agent's model are built from this repository. Each is an image of its own, tagged by a key
# over what it is made of: its Containerfile in this folder, every file its COPY lines name and the values given beside it
# below. It is used from localhost if it is there, else pulled from GHCR by digest once its signature checks out against
# cosign.pub, else built here.
#
# AMETHYSTORA_LAYERS picks what runs:
#   (unset)  every layer the image needs, found or built, then the image
#   apps     the crates and the apps alone, then stop (CI's layers job, and the Unit workflow's Rust job: building the apps
#            layer runs the crates' tests, and a layer found was built, and so tested, from the same files)
#   fetch    find the image's layers and build none, then stop (CI's image jobs, with a login to GHCR)
# Every layer built is added to /tmp/amethystora-layers-built, "NAME TAG" a line, for CI to push and sign.
#
# To try layers built on this machine from a checkout of Amethystora-Layers (its scripts/build.sh), before they are
# published: AMETHYSTORA_LAYERS_PLAN names the plan they were built from, and they are taken from localhost.
#
# Reads the build recipe's variables: image, tag, flavor, fedora_version, base_image_name, base_image_sha,
# LAYER_REGISTRY, REPO_ORGANIZATION, PODMAN, and LAYERS_SET, which it read with layers_set.

LAYERS_BUILT=/tmp/amethystora-layers-built
# The layers this build used ("NAME TAG"), whose older tags are untagged once the image is built
LAYERS_USED=()
# Set by each layers_* function: the local reference of the layer it found or built
LAYER_REF=""

layer_log() {
    echo "layers: $*" >&2
}

# The files a layer's Containerfile copies from the repository (its COPY lines without --from), one per line
layer_files() {
    awk '$1 == "COPY" && $2 !~ /^--from/ { for (i = 2; i < NF; i++) { sub(/^\//, "", $i); print $i } }' "$1"
}

# layer_key FILE VALUE... - the first 16 hex digits of a sha256 over the Containerfile and the files it copies
# (names, modes and contents) and the values, which include the key of the layer under it
layer_key() {
    local file="$1" files tree
    shift
    readarray -t files < <(layer_files "${file}")
    # Every function here fails by its status, never by set -e, which is off in a function called from a list
    # What .containerignore keeps out of the build is kept out of the key (a local cargo build of apps/)
    tree="$(tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner --mode='go-w' \
        --exclude-from=<(grep -v '^#' .containerignore) -cf - "${file}" "${files[@]}" |
        sha256sum)" || return 1
    printf '%s\n' "${tree}" "$@" | sha256sum | cut -c1-16
}

# layer_find NAME TAG - is localhost/NAME:TAG here, or on GHCR with Amethystora's signature (then pulled and tagged).
# The signature names the layer (the annotation org.amethystora.layer=NAME:TAG, which push-layers signs with): a digest
# Amethystora signed for another layer or tag, or one signed before the annotation, is not this layer's, so that a
# tag someone points at an older signed layer is built here instead
layer_find() {
    local name="$1" tag="$2" digest
    if ${PODMAN} image exists "localhost/${name}:${tag}"; then
        layer_log "${name}:${tag} is here"
        return 0
    fi
    digest="$(skopeo inspect --retry-times 2 --no-tags "docker://${LAYER_REGISTRY}/${name}:${tag}" 2>/dev/null | jq -r .Digest)" || true
    if [[ "${digest}" != sha256:* ]]; then
        layer_log "${name}:${tag} is not on ${LAYER_REGISTRY}"
        return 1
    fi
    if ! cosign verify --key cosign.pub -a "org.amethystora.layer=${name}:${tag}" "${LAYER_REGISTRY}/${name}@${digest}" >/dev/null 2>&1; then
        echo "::warning::${LAYER_REGISTRY}/${name}:${tag} does not carry Amethystora's signature for that layer, so it is built here" >&2
        return 1
    fi
    ${PODMAN} pull --retry 3 "${LAYER_REGISTRY}/${name}@${digest}" >&2 || return 1
    ${PODMAN} tag "${LAYER_REGISTRY}/${name}@${digest}" "localhost/${name}:${tag}" || return 1
    layer_log "${name}:${tag} pulled from ${LAYER_REGISTRY} (${digest})"
}

# layer_build NAME TAG CONTAINERFILE TARGET [podman build options...] - build a layer, and list it as built
layer_build() {
    local name="$1" tag="$2" file="$3" target="$4" start="${SECONDS}"
    shift 4
    if [[ "${AMETHYSTORA_LAYERS:-}" == fetch ]]; then
        layer_log "${name}:${tag} is not published: the image's build makes it"
        return 1
    fi
    local options=(--file "${file}" --tag "localhost/${name}:${tag}"
        --build-arg "BASE_IMAGE=ghcr.io/ublue-os/${base_image_name}-main"
        --build-arg "FEDORA_MAJOR_VERSION=${fedora_version}"
        --build-arg "BASE_IMAGE_SHA=${base_image_sha}"
        --label "org.opencontainers.image.source=https://github.com/${REPO_ORGANIZATION}/amethystora"
        --label "org.opencontainers.image.description=A build layer of Amethystora, not an image to run"
        --label "org.amethystora.layer=${name}:${tag}")
    [[ -z "${target}" ]] || options+=(--target "${target}")
    layer_log "building ${name}:${tag}"
    ${PODMAN} build "${options[@]}" "$@" . >&2 || { echo "::error::layer ${name}:${tag} did not build" >&2; return 1; }
    echo "${name} ${tag}" >>"${LAYERS_BUILT}"
    echo "::notice::layer ${name}:${tag} built in $((SECONDS - start)) s" >&2
}

layer_use() {
    LAYERS_USED+=("$1 $2")
    LAYER_REF="localhost/$1:$2"
}

# --- The layers built from this repository, once for all six images ----------------------------------------------------------

# The agent's embedding model, which only the apps layer's build reads. Keyed by model.sh and its Containerfile
# alone, so that it is downloaded from Hugging Face once a revision and found on GHCR after that
MODEL_REF=""
layers_model() {
    local tag
    tag="potion-$(layer_key layers/model.Containerfile)" || return 1
    if ! layer_find amethystora-model "${tag}"; then
        layer_build amethystora-model "${tag}" layers/model.Containerfile model || return 1
        ${PODMAN} image prune -f >&2
    fi
    layer_use amethystora-model "${tag}"
    MODEL_REF="${LAYER_REF}"
}

APPS_REF=""
layers_apps() {
    local tag cargo_tag cargo_image=scratch
    tag="${fedora_version}-$(layer_key layers/apps.Containerfile "base=${base_image_sha}")" || return 1
    if ! layer_find amethystora-apps "${tag}"; then
        [[ "${AMETHYSTORA_LAYERS:-}" == fetch ]] && return 1
        # The crates, compiled: they change with the lock and the manifests, and Fedora's Rust moves on (a new
        # compiler rebuilds everything), so the cargo layer starts again each ISO week
        cargo_tag="${fedora_version}-$(
            { find apps -name Cargo.toml -not -path '*/target*' -print0 | sort -z | xargs -0 cat; cat apps/Cargo.lock; } |
                sha256sum | cut -c1-16
        )-$(date -u +%GW%V)" || return 1
        if layer_find amethystora-cargo "${cargo_tag}"; then
            cargo_image="localhost/amethystora-cargo:${cargo_tag}"
            layer_use amethystora-cargo "${cargo_tag}"
        fi
        layers_model || return 1
        # With the layer cache, so that the cargo target below takes the same build stage instead of a second one
        layer_build amethystora-apps "${tag}" layers/apps.Containerfile apps --build-arg "CARGO_IMAGE=${cargo_image}" \
            --build-arg "MODEL_IMAGE=${MODEL_REF}" || return 1
        if [[ "${cargo_image}" == scratch ]]; then
            layer_build amethystora-cargo "${cargo_tag}" layers/apps.Containerfile cargo-out \
                --build-arg "CARGO_IMAGE=${cargo_image}" --build-arg "MODEL_IMAGE=${MODEL_REF}" || return 1
            layer_use amethystora-cargo "${cargo_tag}"
        fi
        # The build stage, which only the cache held
        ${PODMAN} image prune -f >&2
    fi
    layer_use amethystora-apps "${tag}"
    APPS_REF="${LAYER_REF}"
}

# --- The layers Amethystora-Layers publishes --------------------------------------------------------------------

# layers_set TAG - the set the image is built on, as JSON on standard output. Its signature is checked against
# Amethystora-Layers' key, and must be the one made for that very set (the annotation org.amethystora.layer), so that
# nothing else that key ever signed can stand in for it; and every value is held to its shape, since each goes into a
# registry reference or a build argument. Beta, which is only ever built by hand, takes the newest beta set
layers_set() {
    local stream="$1" image=ghcr.io/arsslensoft/amethystora-layers pinned follow set
    if [[ -n "${AMETHYSTORA_LAYERS_PLAN:-}" ]]; then
        set="$(jq -c '. + {local: true}' "${AMETHYSTORA_LAYERS_PLAN}")" || return 1
        layer_log "the layers built on this machine, $(jq -r .version <<<"${set}")"
    else
        pinned="$(yq -r '.images[] | select(.name == "layers") | .digest' image-versions.yml)" || return 1
        follow="$(yq -r '.images[] | select(.name == "layers") | .tag' image-versions.yml)" || return 1
        if ! [[ "${pinned}" =~ ^sha256:[0-9a-f]{64}$ && "${follow}" =~ ^[0-9]{2}$ ]]; then
            echo "image-versions.yml does not pin the layers: a Fedora release as the tag, and a sha256 digest" >&2
            return 1
        fi
        if [[ "${stream}" == beta ]]; then
            follow="beta-${follow}"
            pinned="$(skopeo inspect --retry-times 3 --no-tags "docker://${image}:${follow}" | jq -r .Digest)" || return 1
            [[ "${pinned}" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "No beta layers are published" >&2; return 1; }
        fi
        if ! cosign verify --key keys/amethystora-layers-cosign.pub -a "org.amethystora.layer=amethystora-layers:${follow}" \
            "${image}@${pinned}" >/dev/null; then
            echo "${image}@${pinned} does not carry Amethystora-Layers' signature for amethystora-layers:${follow}" >&2
            return 1
        fi
        set="$(skopeo inspect --retry-times 3 --no-tags "docker://${image}@${pinned}" |
            jq -c '.Labels["org.amethystora.layers"] | fromjson | del(.local)')" || return 1
    fi
    jq -e '
        def digest: type == "string" and test("^sha256:[0-9a-f]{64}$");
        def flavors: [.main, .["nvidia-open"], .["nvidia-lts"]] | all(digest);
        .schema == 1 and (.fedora | test("^[0-9]{2}$")) and (.version | test("^[a-z0-9.-]+$"))
        and (.kernel | test("^[0-9]+\\.[0-9]+\\.[0-9]+-[0-9]+\\.fc[0-9]{2}\\.x86_64$"))
        and (.base.digest | digest) and (.base.created | type == "number") and (.created | type == "number")
        and (.local == true or ((.layers.assets | digest) and (.layers.packages | flavors) and (.layers["packages-dx"] | flavors)))
    ' <<<"${set}" >/dev/null || { echo "The set of layers is not in the shape this build reads (layers/lib.sh)" >&2; return 1; }
    echo "${set}"
}

# layer_pull NAME TAG DIGEST - the layer of the set with that digest, or the one of that tag built on this machine.
# The set's signature covers the digest, and the digest what is pulled
layer_pull() {
    local name="$1" tag="$2" digest="$3"
    if [[ "$(jq -r '.local // false' <<<"${LAYERS_SET}")" == true ]]; then
        LAYER_REF="localhost/${name}:${tag}"
        ${PODMAN} image exists "${LAYER_REF}" || { echo "${LAYER_REF} is not here: build it in Amethystora-Layers" >&2; return 1; }
        return 0
    fi
    LAYER_REF="ghcr.io/arsslensoft/${name}@${digest}"
    ${PODMAN} image exists "${LAYER_REF}" || ${PODMAN} pull --retry 3 "${LAYER_REF}" >&2 || return 1
    # A name a person can read, by which layers_untag_old finds the older ones
    ${PODMAN} tag "${LAYER_REF}" "localhost/${name}:${tag}" || return 1
    layer_use "${name}" "${tag}"
    LAYER_REF="ghcr.io/arsslensoft/${name}@${digest}"
}

ASSETS_REF=""
layers_assets() {
    layer_pull amethystora-layer-assets "$(jq -r .version <<<"${LAYERS_SET}")" \
        "$(jq -r '.layers.assets // ""' <<<"${LAYERS_SET}")" || return 1
    ASSETS_REF="${LAYER_REF}"
}

# The packages layer of the flavor for a base image, packages-dx for a dx one
PACKAGES_REF=""
layers_packages() {
    local layer=packages
    [[ "${image}" =~ dx ]] && layer=packages-dx
    layer_pull "amethystora-layer-${layer}" "${flavor}-$(jq -r .version <<<"${LAYERS_SET}")" \
        "$(jq -r --arg layer "${layer}" --arg flavor "${flavor}" '.layers[$layer][$flavor] // ""' <<<"${LAYERS_SET}")" || return 1
    PACKAGES_REF="${LAYER_REF}"
}

# Every layer AMETHYSTORA_LAYERS asks for. Sets APPS_REF, ASSETS_REF and PACKAGES_REF
layers_run() {
    : >>"${LAYERS_BUILT}"
    case "${AMETHYSTORA_LAYERS:-}" in
        apps)
            layers_apps || return 1
            ;;
        fetch)
            # Whatever is published is pulled; the image's build makes the rest
            layers_apps || true
            layers_assets || true
            layers_packages || true
            ;;
        "")
            layers_apps || return 1
            layers_assets || return 1
            layers_packages || return 1
            ;;
        *)
            echo "AMETHYSTORA_LAYERS is apps, fetch or empty, not ${AMETHYSTORA_LAYERS}" >&2
            return 1
            ;;
    esac
}

# Untag the older tags of the layers this build used (the same layer, flavor, stream and Fedora), so that a prune
# reclaims them
layers_untag_old() {
    local entry name used prefix old
    for entry in "${LAYERS_USED[@]}"; do
        read -r name used <<<"${entry}"
        prefix="${used%-*}"
        [[ "${name}" == amethystora-cargo ]] && prefix="${fedora_version}"
        # The set's layers: FLAVOR-FEDORA-DATE-RUN, and FEDORA-DATE-RUN for the assets
        [[ "${name}" == amethystora-layer-packages* ]] && prefix="${flavor}"
        [[ "${name}" == amethystora-layer-assets ]] && prefix="${fedora_version}"
        while read -r old; do
            [[ "${old}" == "${used}" || "${old}" != "${prefix}-"* ]] && continue
            # With no name after it, untag takes every name off the image: the digest one of the set's layer was pulled by too
            ${PODMAN} untag "localhost/${name}:${old}" >&2 || true
        done < <(${PODMAN} images --format '{{.Tag}}' "localhost/${name}" 2>/dev/null)
    done
}
