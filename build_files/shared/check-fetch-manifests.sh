#!/usr/bin/bash
# Whether what amethystora-fetch downloads on first use is still there, and is about as large as its manifest says: the size is what a
# person is told before they say yes, and a download half as large again is stopped. Renovate moves versions and checksums, and cannot write
# a size. Run by .github/workflows/check-fetch-manifests.yml, weekly and on a change of a manifest, never in an image build.
# Only sizes and digests are asked for; nothing is downloaded. Needs curl, jq and skopeo.
#
#   check-fetch-manifests.sh [MANIFEST...]
set -euo pipefail

[[ $# -gt 0 ]] || set -- system_files/{shared,dx}/usr/share/amethystora/fetch/*.json
bad=0
wrong() { echo "::error file=$1::$2"; bad=1; }

for file; do
    IFS=$'\x1f' read -r name kind size url source digest formula version < <(jq -r \
        '[.name, .kind, .size, (.url // ""), (.source // ""), (.digest // ""), (.formula // ""), .version] | map(tostring) | join("\u001f")' "${file}")
    found=
    case "${kind}" in
        binary)
            found="$(curl -fsSIL --proto '=https' --retry 3 --retry-all-errors --max-time 60 -o /dev/null -w '%header{content-length}' "${url}")" ||
                { wrong "${file}" "${name}: ${url} does not answer: choose the newest one by hand"; continue; }
            ;;
        container)
            [[ -n "${digest}" ]] || { echo "${name}: no digest yet, so nothing is fetched"; continue; }
            found="$(skopeo inspect --override-os linux --override-arch amd64 --retry-times 3 "docker://${source}@${digest}" |
                jq '[.LayersData[].Size] | add')" ||
                { wrong "${file}" "${name}: ${source}@${digest} is not in its registry"; continue; }
            ;;
        brew)
            rc=0
            answer="$(curl -fsS --proto '=https' --retry 2 --connect-timeout 15 --max-time 60 "https://formulae.brew.sh/api/formula/${formula}.json")" || rc=$?
            # 22: Homebrew answered, and has none (404); anything else is no answer, which says nothing about the formula
            ((rc != 22)) || { wrong "${file}" "${name}: Homebrew has no formula ${formula}"; continue; }
            ((rc == 0)) || { wrong "${file}" "${name}: Homebrew did not answer (curl ${rc}): run this again"; continue; }
            now="$(jq -r .versions.stable <<<"${answer}")"
            [[ "${now}" == "${version}" ]] || echo "::notice file=${file}::${name}: Homebrew has ${now}, and the manifest says ${version}"
            echo "${name}: in Homebrew"
            continue
            ;;
        flatpak) continue ;;
        *) wrong "${file}" "${name}: a kind this check does not know (${kind})"; continue ;;
    esac
    [[ "${found}" =~ ^[0-9]+$ ]] || { wrong "${file}" "${name}: no size was given for it"; continue; }
    away=$(((found > size ? found - size : size - found) * 100 / size))
    if ((away > 40)); then
        wrong "${file}" "${name} is ${found} bytes, and its manifest says ${size}: write the new size"
    elif ((away > 10)); then
        echo "::notice file=${file}::${name} is ${found} bytes, and its manifest says ${size}"
    else
        echo "${name}: ${found} bytes, as its manifest says"
    fi
done
((bad == 0))
