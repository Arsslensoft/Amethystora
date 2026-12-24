#!/usr/bin/bash
# shellcheck disable=SC2154,SC2034 # the build recipe's variables, and the references it reads back
# The layers the image is built on, sourced by the Justfile's build recipe. Nothing of them is built here: two repositories
# publish them, signed each with a key of its own (keys/), and image-versions.yml pins them by digest.
#
#   https://github.com/Arsslensoft/Amethystora-Layers  the kernel, the packages, dx's packages and the assets. What is pinned
#       is one set of them, a small signed image whose org.amethystora.layers label names the digest of each layer, of the
#       base image and the kernel release, all of one build (layers_set).
#   https://github.com/Arsslensoft/Amethystora-Apps  the apps (layers_apps): the programs, the Node of the image's tests, the
#       sources they were built from, which the tests read, and the tests that compare them with this repository's files.
#
# AMETHYSTORA_LAYERS=fetch pulls the image's layers and stops (CI's image jobs, with a login to GHCR); unset, the build goes
# on with them.
#
# To try layers built on this machine before they are published, they are taken from localhost: AMETHYSTORA_LAYERS_PLAN
# names the plan a checkout of Amethystora-Layers built them from (its scripts/build.sh), and AMETHYSTORA_APPS_LAYER the
# image a checkout of Amethystora-Apps made (its scripts/layer.sh), localhost/amethystora-layer-apps:VERSION.
#
# Reads the build recipe's variables: image, tag, flavor, fedora_version, PODMAN, and LAYERS_SET, which it read with
# layers_set.

# The layers this build used ("NAME TAG"), whose older tags are untagged once the image is built
LAYERS_USED=()
# Set by layer_pull: the reference of the layer
LAYER_REF=""

layer_log() {
    echo "layers: $*" >&2
}

layer_use() {
    LAYERS_USED+=("$1 $2")
}

# layer_pull NAME TAG DIGEST KEY - a layer by its digest, which a signature checked before this covers, with TAG as a name a
# person can read, by which layers_untag_old finds the older ones. Amethystora's own policy takes nothing from
# ghcr.io/arsslensoft but what the image's key signed, and the layers have their repositories' keys: on a machine with that
# policy the pull is held to KEY by one of its own, as strict and for this layer alone
layer_pull() {
    local name="$1" tag="$2" digest="$3" key="$4" policy="" pulled=0
    local -a with=()
    LAYER_REF="ghcr.io/arsslensoft/${name}@${digest}"
    if ! ${PODMAN} image exists "${LAYER_REF}"; then
        if jq -e '.transports.docker["ghcr.io/arsslensoft"]' "${LAYERS_POLICY:-/etc/containers/policy.json}" >/dev/null 2>&1; then
            policy="$(mktemp)" || return 1
            jq -n --arg image "ghcr.io/arsslensoft/${name}" --arg key "$(realpath "${key}")" '{default: [{type: "reject"}],
                transports: {docker: {($image): [{type: "sigstoreSigned", keyPath: $key,
                    signedIdentity: {type: "matchRepository"}}]}}}' >"${policy}"
            with=(--signature-policy "${policy}")
        fi
        ${PODMAN} pull "${with[@]}" --retry 3 "${LAYER_REF}" >&2 || pulled=1
        [[ -z "${policy}" ]] || rm -f "${policy}"
        ((pulled == 0)) || return 1
    fi
    ${PODMAN} tag "${LAYER_REF}" "localhost/${name}:${tag}" || return 1
    layer_use "${name}" "${tag}"
}

# --- The apps ---------------------------------------------------------------------------------------------------

# The apps layer image-versions.yml pins. Its signature is checked against Amethystora-Apps' key, and must be the one made
# for the apps of that Fedora release (the annotation org.amethystora.layer), so that nothing else that key ever signed can
# stand in for it
APPS_REF=""
# The commit it was built from, off its label, which the image's list of sources names
APPS_REVISION=""
layers_apps() {
    layers_apps_ref || return 1
    APPS_REVISION="$(${PODMAN} image inspect "${APPS_REF}" | jq -er '.[0].Labels["org.opencontainers.image.revision"]')" || return 1
    [[ "${APPS_REVISION}" =~ ^[0-9a-f]{40}$ ]] || { echo "${APPS_REF} names no commit it was built from" >&2; return 1; }
}
layers_apps_ref() {
    local name=amethystora-layer-apps pinned follow
    if [[ -n "${AMETHYSTORA_APPS_LAYER:-}" ]]; then
        APPS_REF="${AMETHYSTORA_APPS_LAYER}"
        ${PODMAN} image exists "${APPS_REF}" || { echo "${APPS_REF} is not here: make it in Amethystora-Apps" >&2; return 1; }
        layer_log "the apps built on this machine, ${APPS_REF}"
        return 0
    fi
    pinned="$(yq -r '.images[] | select(.name == "apps") | .digest' image-versions.yml)" || return 1
    follow="$(yq -r '.images[] | select(.name == "apps") | .tag' image-versions.yml)" || return 1
    if ! [[ "${pinned}" =~ ^sha256:[0-9a-f]{64}$ && "${follow}" =~ ^[0-9]{2}$ ]]; then
        echo "image-versions.yml does not pin the apps: a Fedora release as the tag, and a sha256 digest" >&2
        return 1
    fi
    if [[ "${follow}" != "${fedora_version}" ]]; then
        echo "image-versions.yml pins apps built for Fedora ${follow}, and layers of Fedora ${fedora_version}" >&2
        return 1
    fi
    if ! cosign verify --key keys/amethystora-apps-cosign.pub -a "org.amethystora.layer=${name}:${follow}" \
        "ghcr.io/arsslensoft/${name}@${pinned}" >/dev/null; then
        echo "ghcr.io/arsslensoft/${name}@${pinned} does not carry Amethystora-Apps' signature for ${name}:${follow}" >&2
        return 1
    fi
    layer_pull "${name}" "${follow}-${pinned:7:12}" "${pinned}" keys/amethystora-apps-cosign.pub || return 1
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

# set_layer NAME TAG DIGEST - the layer of the set with that digest, or the one of that tag built on this machine
set_layer() {
    if [[ "$(jq -r '.local // false' <<<"${LAYERS_SET}")" == true ]]; then
        LAYER_REF="localhost/$1:$2"
        ${PODMAN} image exists "${LAYER_REF}" || { echo "${LAYER_REF} is not here: build it in Amethystora-Layers" >&2; return 1; }
        return 0
    fi
    layer_pull "$@" keys/amethystora-layers-cosign.pub
}

ASSETS_REF=""
layers_assets() {
    set_layer amethystora-layer-assets "$(jq -r .version <<<"${LAYERS_SET}")" \
        "$(jq -r '.layers.assets // ""' <<<"${LAYERS_SET}")" || return 1
    ASSETS_REF="${LAYER_REF}"
}

# The packages layer of the flavor for a base image, packages-dx for a dx one
PACKAGES_REF=""
layers_packages() {
    local layer=packages
    [[ "${image}" =~ dx ]] && layer=packages-dx
    set_layer "amethystora-layer-${layer}" "${flavor}-$(jq -r .version <<<"${LAYERS_SET}")" \
        "$(jq -r --arg layer "${layer}" --arg flavor "${flavor}" '.layers[$layer][$flavor] // ""' <<<"${LAYERS_SET}")" || return 1
    PACKAGES_REF="${LAYER_REF}"
}

# Every layer the image needs. Sets APPS_REF, ASSETS_REF and PACKAGES_REF
layers_run() {
    if [[ -n "${AMETHYSTORA_LAYERS:-}" && "${AMETHYSTORA_LAYERS}" != fetch ]]; then
        echo "AMETHYSTORA_LAYERS is fetch or empty, not ${AMETHYSTORA_LAYERS}" >&2
        return 1
    fi
    layers_apps || return 1
    layers_assets || return 1
    layers_packages || return 1
}

# Untag the older tags of the layers this build used (the same layer, flavor and Fedora), so that a prune reclaims them
layers_untag_old() {
    local entry name used prefix old
    for entry in "${LAYERS_USED[@]}"; do
        read -r name used <<<"${entry}"
        # The packages: FLAVOR-FEDORA-DATE-RUN; the assets: FEDORA-DATE-RUN; the apps: FEDORA-DIGEST
        prefix="${fedora_version}"
        [[ "${name}" == amethystora-layer-packages* ]] && prefix="${flavor}"
        while read -r old; do
            [[ "${old}" == "${used}" || "${old}" != "${prefix}-"* ]] && continue
            # With no name after it, untag takes every name off the image: the digest one of the set's layer was pulled by too
            ${PODMAN} untag "localhost/${name}:${old}" >&2 || true
        done < <(${PODMAN} images --format '{{.Tag}}' "localhost/${name}" 2>/dev/null)
    done
}
