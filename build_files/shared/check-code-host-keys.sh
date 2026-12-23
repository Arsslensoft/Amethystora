#!/usr/bin/bash
# Whether the SSH keys the image ships for the code hosts (usr/share/amethystora/ssh/known_hosts) are still the ones those hosts publish:
# every shipped key, or its fingerprint, must be on its host's page. Run weekly by .github/workflows/check-code-host-keys.yml, never in an
# image build, which must not depend on somebody's page.
#
#   check-code-host-keys.sh [KNOWN_HOSTS]
set -euo pipefail

SHIPPED="${1:-system_files/shared/usr/share/amethystora/ssh/known_hosts}"
declare -A PAGES=(
    [github.com]=https://api.github.com/meta
    [gitlab.com]=https://docs.gitlab.com/user/gitlab_com/
    [bitbucket.org]=https://bitbucket.org/site/ssh
    [ssh.bitbucket.org]=https://bitbucket.org/site/ssh
    [git.sr.ht]=https://man.sr.ht/git.sr.ht/
    [codeberg.org]=https://docs.codeberg.org/security/ssh-fingerprint/
)
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
bad=0 checked=0

for page in $(printf '%s\n' "${PAGES[@]}" | sort -u); do
    file="${T}/$(tr -c 'a-z0-9' _ <<<"${page}")"
    if curl -fsSL --proto '=https' --tlsv1.2 --retry 3 --retry-all-errors --max-time 60 --max-filesize 8388608 -o "${file}.raw" "${page}"; then
        # Its markup and line breaks taken out: either may split a long key
        sed -e 's/<[^>]*>//g' "${file}.raw" | tr -d '\n\r' >"${file}"
    else
        echo "::error::${page} could not be fetched, so its host's keys were not compared"
        bad=1
    fi
done

while read -r hosts type key _; do
    [[ -z "${hosts}" || "${hosts}" == \#* ]] && continue
    host="${hosts%%,*}"
    page="${PAGES[${host}]:-}"
    [[ -n "${page}" ]] || { echo "::error::${host} has keys here and no page to compare them with (check-code-host-keys.sh)"; bad=1; continue; }
    file="${T}/$(tr -c 'a-z0-9' _ <<<"${page}")"
    [[ -s "${file}" ]] || continue
    print="$(ssh-keygen -lf - <<<"${host} ${type} ${key}" | awk '{ print $2 }')"
    print="${print#SHA256:}"
    checked=$((checked + 1))
    if grep -qF -- "${key}" "${file}" || grep -qF -- "${print}" "${file}"; then
        echo "${host} ${type}: published"
    else
        echo "::error::${host}'s ${type} key (SHA256:${print}) is no longer on ${page}: check there, by hand, whether the host replaced it, then change known_hosts and test-known-hosts.sh"
        bad=1
    fi
done <"${SHIPPED}"

# GitHub's list is for programs, so a key it publishes and the image lacks can be told as well
github="${T}/$(tr -c 'a-z0-9' _ <<<"${PAGES[github.com]}").raw"
if [[ -s "${github}" ]]; then
    while read -r type key; do
        grep -qF -- "${type} ${key}" "${SHIPPED}" || { echo "::error::github.com publishes a new ${type} key the image does not have"; bad=1; }
    done < <(jq -r '.ssh_keys[]' "${github}")
fi

echo "${checked} keys compared."
((checked > 0 && bad == 0))
