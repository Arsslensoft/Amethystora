#!/usr/bin/bash
# apps-sources.sh: the apps' sources into apps/, which git ignores, for the checks that read them outside an image build
# (the translations, the tests of tests/ci): the commit of Amethystora-Apps that the pinned layer was built from
# (image-versions.yml), which the layer's own label names. The digest is what says that the label is the layer's. An image
# build takes them from the layer itself (the Containerfile).
#
# To work on both repositories at once, make apps/ a link to a checkout's instead, which this leaves alone:
#   ln -s ../Amethystora-Apps/apps apps
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ -L apps ]]; then
    echo "apps-sources: apps/ is a link to $(readlink -f apps), left as it is"
    exit 0
fi
# Without yq, which a developer's machine may not have
pinned="$(awk '$2 == "name:" {name = $3} name == "apps" && $1 == "digest:" {print $2}' image-versions.yml)"
[[ "${pinned}" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "apps-sources: image-versions.yml does not pin the apps by a sha256 digest" >&2; exit 1; }
revision="$(skopeo inspect --retry-times 3 --no-tags "docker://ghcr.io/arsslensoft/amethystora-layer-apps@${pinned}" |
    jq -er '.Labels["org.amethystora.apps"] | fromjson | .revision')"
[[ "${revision}" =~ ^[0-9a-f]{40}$ ]] || { echo "apps-sources: the layer names no commit it was built from" >&2; exit 1; }
if [[ -e apps ]]; then
    [[ -f apps/.revision ]] || { echo "apps-sources: apps/ is not one this made: move it away first" >&2; exit 1; }
    [[ "$(cat apps/.revision)" != "${revision}" ]] || { echo "apps-sources: apps/ is ${revision} already"; exit 0; }
fi
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
git -C "${work}" init -q
git -C "${work}" remote add origin https://github.com/Arsslensoft/Amethystora-Apps
git -C "${work}" sparse-checkout set --no-cone /apps/
for attempt in 1 2 3; do
    git -C "${work}" fetch -q --depth 1 --filter=blob:none origin "${revision}" && break
    [[ ${attempt} == 3 ]] && exit 1
    sleep 10
done
git -C "${work}" checkout -q FETCH_HEAD
echo "${revision}" >"${work}/apps/.revision"
rm -rf apps
mv "${work}/apps" apps
echo "apps-sources: apps/ is Amethystora-Apps ${revision}"
