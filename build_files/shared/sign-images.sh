#!/usr/bin/bash
# sign-images.sh RECORDS STREAM: signs the images a build pushed, then moves their tags to them. RECORDS is a folder with
# a file for each image, *.json: {"image": NAME, "digest": sha256:..., "tags": [...], "sbom": sha256:... or null}.
#
# It runs in a job of its own (reusable-build.yml, tools-image.yml), the only ones with the signing key: a build runs
# third-party packages' scripts, actions and tools, which could read a key on their machine. So nothing of the build runs
# here, and what it says is only data: each image is one of ours, each digest a digest, and each tag one that STREAM gives
# (a build of latest never moves stable).
#
# The build pushes to a tag nothing follows (unsigned-STREAM). The tags computers follow move here, once the image they get
# is signed and the signature checked: until then, and when anything fails, they stay on the last signed image.
#
# Each image is on its own: one that fails stops none of the others, and the script fails at the end. A sealed image
# (*.sealed.json), which is experimental, only warns.
#
# Reads GITHUB_TOKEN (packages write) and COSIGN_PRIVATE_KEY from the environment.
set -euo pipefail

records="${1:?a folder of records}"
stream="${2:?a stream}"
REGISTRY="${SIGN_IMAGES_REGISTRY:-ghcr.io/arsslensoft}"

refuse() {
    echo "::error::sign-images: $*" >&2
    exit 1
}

# One image, in a shell of its own, so that a failure anywhere in it ends it and only it
one() {
    local record="$1" stream="$2" name digest sbom tags tag repo version='[0-9]{2}\.[0-9]{8}(\.[0-9]+)?' day='[0-9]{8}(\.[0-9]+)?' names shape
    names='amethystora(-dx)?(-nvidia-(open|lts))?'
    case "${stream}" in
        latest) shape="latest(-${version}|-${day})?|[0-9]{2}(-${version}|-${day})?" ;;
        beta) shape="beta(-${version}|-${day})?" ;;
        stable) shape="${version}|(stable|stable-daily|gts)(-${version}|-${day})?" ;;
        tools) names='amethystora-tools' shape='[0-9]{2}' ;;
        *) refuse "no stream is called ${stream}" ;;
    esac
    [[ "${record}" != *.sealed.json ]] || shape="stable-sealed(-${version}|-${day})?"

    name="$(jq -er '.image | strings' "${record}")"
    digest="$(jq -er '.digest | strings' "${record}")"
    sbom="$(jq -r '.sbom // ""' "${record}")"
    tags="$(jq -er '.tags | arrays | .[] | strings' "${record}")"
    [[ "${name}" =~ ^(${names})$ ]] || refuse "${name@Q} is not one of our images"
    [[ "${digest}" =~ ^sha256:[0-9a-f]{64}$ ]] || refuse "${name}: ${digest@Q} is no digest"
    [[ -z "${sbom}" || "${sbom}" =~ ^sha256:[0-9a-f]{64}$ ]] || refuse "${name}: the SBOM's ${sbom@Q} is no digest"
    while read -r tag; do
        [[ "${tag}" =~ ^(${shape})$ ]] || refuse "${name}: ${stream} has no tag ${tag@Q}"
    done <<<"${tags}"

    repo="${REGISTRY}/${name}"
    sign "${repo}@${digest}"
    [[ -z "${sbom}" ]] || sign "${repo}@${sbom}"
    # The tags after the signature, never before, and each checked as a computer checks it
    while read -r -u 3 tag; do
        skopeo copy --retry-times 3 --all --preserve-digests "docker://${repo}@${digest}" "docker://${repo}:${tag}"
        [[ "$(skopeo inspect --retry-times 3 --no-tags "docker://${repo}:${tag}" | jq -r .Digest)" == "${digest}" ]] ||
            refuse "${repo}:${tag} is not ${digest}"
        cosign verify --key cosign.pub "${repo}:${tag}" >/dev/null
        echo "${repo}:${tag} is ${digest}, signed"
    done 3<<<"${tags}"
}

# The key has no password, which has to be said: cosign takes /dev/null for a terminal and would ask for it there
sign() {
    local attempt
    for attempt in 1 2 3; do
        COSIGN_PASSWORD="" cosign sign -y --key env://COSIGN_PRIVATE_KEY "$1" && break
        [[ ${attempt} == 3 ]] && refuse "$1 could not be signed"
        sleep "${SIGN_IMAGES_WAIT:-15}"
    done
    cosign verify --key cosign.pub "$1" >/dev/null
}

if [[ "${records}" == --one ]]; then
    one "${3:?a record}" "${stream}"
    exit 0
fi

[[ -n "${COSIGN_PRIVATE_KEY:-}" ]] || refuse "the signing key is not here: nothing is published unsigned"
shopt -s nullglob
files=("${records}"/*.json)
((${#files[@]})) || refuse "no build left an image to sign"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
export REGISTRY_AUTH_FILE="${work}/auth.json"
printenv GITHUB_TOKEN | skopeo login "${REGISTRY%%/*}" -u "${GITHUB_ACTOR}" --password-stdin
printenv GITHUB_TOKEN | cosign login "${REGISTRY%%/*}" -u "${GITHUB_ACTOR}" --password-stdin

failed=0
for file in "${files[@]}"; do
    bash "$0" --one "${stream}" "${file}" && continue
    if [[ "${file}" == *.sealed.json ]]; then
        echo "::warning::${file##*/} was not published: its tags stay on the last signed image"
    else
        echo "::error::${file##*/} was not published: its tags stay on the last signed image"
        failed=1
    fi
done
exit "${failed}"
