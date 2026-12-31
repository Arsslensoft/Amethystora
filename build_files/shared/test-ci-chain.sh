#!/usr/bin/bash
# shellcheck disable=SC2016 # the ${...} in the patterns below is the text of the scripts it reads, not ours
# The release chain's static invariants (audit 2026-11-10, area ci), from the checkout, for the Checks workflow's Lint
# job: the module signing key is not here, the pinned layers are verified, a layer's signature names the layer, a build that publishes
# nothing holds a read-only token, what's new is read from a digest cosign checked, and the signing key is only where nothing
# is built; and (audit 2026-12-23) the pinned
# base images are data, and what approves or merges by itself names its own commit. Run it from the repository root.

set -euo pipefail

fail() {
    echo "test-ci-chain: $*" >&2
    exit 1
}

# The kernel module signing key is Amethystora-Layers' alone, whose own test-chain.sh holds the step that uses it: nothing
# here may ask for it again
! grep -rnE 'AKMODS_PRIVKEY' .github/workflows .github/actions Justfile layers Containerfile ||
    fail "the module signing key belongs to Amethystora-Layers, and nothing here may read it"
# The layers it builds are taken only by the digest a verified set names
grep -q 'cosign verify --key keys/amethystora-layers-cosign.pub -a "org.amethystora.layer=amethystora-layers:\${follow}"' layers/lib.sh ||
    fail "layers/lib.sh does not verify the set of layers against Amethystora-Layers' key and the set's own name"
[[ "$(grep -n 'cosign verify --key keys/amethystora-layers-cosign.pub' layers/lib.sh | cut -d: -f1)" -lt \
    "$(grep -n 'Labels\["org.amethystora.layers"\]' layers/lib.sh | cut -d: -f1)" ]] || fail "layers/lib.sh must verify the set before it reads it"
grep -qF 'LAYER_REF="ghcr.io/arsslensoft/${name}@${digest}"' layers/lib.sh || fail "layers/lib.sh must pull the set's layers by digest"

# The apps the same: by the pinned digest, which Amethystora-Apps' key signed for them, before anything is pulled
verified="$(grep -nF 'cosign verify --key keys/amethystora-apps-cosign.pub -a "org.amethystora.layer=${name}:${follow}"' layers/lib.sh | cut -d: -f1)"
pulled="$(grep -nF 'layer_pull "${name}" "${follow}-${pinned:7:12}" "${pinned}" keys/amethystora-apps-cosign.pub' layers/lib.sh | cut -d: -f1)"
[[ "${verified}" =~ ^[0-9]+$ && "${pulled}" =~ ^[0-9]+$ && "${verified}" -lt "${pulled}" ]] ||
    fail "layers/lib.sh must verify the apps layer against Amethystora-Apps' key and the layer's own name, then pull it by digest"
grep -qF 'layer_pull "$@" keys/amethystora-layers-cosign.pub' layers/lib.sh || fail "layers/lib.sh must pull the set's layers under Amethystora-Layers' key"
[[ "$(grep -c 'PODMAN} pull' layers/lib.sh)" == 1 ]] || fail "layers/lib.sh pulls in one place, layer_pull, by digest"
# Nothing of the apps is built here, and the image tests what the layer brings of them against this repository's files
! git ls-files --error-unmatch apps >/dev/null 2>&1 || fail "the apps' code belongs to Amethystora-Apps"
grep -qx 'HOME="${contract_home}" /apps-stage/contract/run.sh /ctx/system_files/shared' build_files/base/20-tests.sh ||
    fail "20-tests.sh must run the apps' own tests against this repository's files"

# What's new comes from a digest cosign accepted
grep -q 'cosign verify --key' build_files/shared/release-commits.sh ||
    fail "release-commits.sh does not verify the image it reads labels from"

# A run that publishes nothing: no write token anywhere in what it can reach. The reusable workflow asks for none (a
# called workflow may only lower its caller's), each caller has the two jobs, and only the publishing one writes
! grep -nE '^\s*(packages|id-token|attestations|artifact-metadata): write' .github/workflows/reusable-build.yml ||
    fail "reusable-build.yml must not ask for write permissions: its callers grant them"
for f in latest-main stable beta; do
    w=.github/workflows/build-image-${f}.yml
    grep -q 'unpublished:' "${w}" || fail "${w} has no -unpublished job"
    awk '/-unpublished:/{u=1} u && /packages: write/{bad=1} /^  [a-z-]+:$/ && !/-unpublished:/{u=0} END{exit bad}' "${w}" ||
        fail "the unpublished job of ${w} must not have write permissions"
done

# The pinned base images (audit 2026-12-23, C-1 and C-2). image-versions.yml has no code owner, so it is data and
# nothing else: only these five kinds of line, each value in its shape, whatever YAML would otherwise allow
pins=image-versions.yml
! grep -nvE '^\s*(#.*)?$|^images:$|^  - name: [a-z0-9][a-z0-9-]*$|^    image: ghcr\.io/(ublue-os/[a-z0-9][a-z0-9._-]*|arsslensoft/amethystora-(layers|layer-apps))$|^    tag: ("[A-Za-z0-9_][A-Za-z0-9._-]*"|[A-Za-z_][A-Za-z0-9._-]*)$|^    digest: sha256:[0-9a-f]{64}$' "${pins}" ||
    fail "${pins} may hold only name, image (of ghcr.io/ublue-os, the layers or the apps), tag and sha256 digest lines"
[[ "$(grep -c '^  - name: ' "${pins}")" == "$(grep -c '^    digest: ' "${pins}")" ]] || fail "${pins}: every entry has one digest"
# Its readers hold each value to its shape before using it, and the recipe that checks an image never has its
# argument written into its script
bump=.github/workflows/bump-base-images.yml
shape="$(grep -n '"${pinned}" =~ ^sha256:\[0-9a-f\]{64}\$' "${bump}" | cut -d: -f1 || true)"
used="$(grep -n 'sed -i "${line}s|${pinned}|${digest}|"' "${bump}" | cut -d: -f1 || true)"
[[ -n "${shape}" && -n "${used}" && "${shape}" -lt "${used}" ]] || fail "${bump} must hold the pinned digest to its shape before the sed that uses it"
grep -qF '"${image}" =~ ^ghcr\.io/(ublue-os/[a-z0-9][a-z0-9._-]*|arsslensoft/amethystora-(layers|layer-apps))$' "${bump}" ||
    fail "${bump} must hold each image to ghcr.io/ublue-os, the layers or the apps"
for own in amethystora-layers:amethystora-layers-cosign.pub amethystora-layer-apps:amethystora-apps-cosign.pub; do
    grep -qF "ghcr.io/arsslensoft/${own%%:*}) key=keys/${own#*:} label=" "${bump}" || fail "${bump} must verify ${own%%:*} against its own key"
done
grep -qF -- '--key "${key}" -a "org.amethystora.layer=${image##*/}:${tag}" "${image}@${digest}"' "${bump}" ||
    fail "${bump} must verify the layers and the apps by their own names"
grep -q '=~ ^sha256:\[0-9a-f\]{64}\$' Justfile || fail "the Justfile must hold brew's pinned digest to its shape"
[[ "$(grep -c '"${pinned}" =~ ^sha256:\[0-9a-f\]{64}\$ && "${follow}" =~' layers/lib.sh)" == 2 ]] ||
    fail "layers/lib.sh must hold the layers' and the apps' pinned digests to their shape"
rebuild=.github/workflows/security-rebuild.yml
shape="$(grep -n '"${set_digest}" =~ ^sha256:\[0-9a-f\]{64}\$' "${rebuild}" | cut -d: -f1 || true)"
used="$(grep -n 'amethystora-layers@${set_digest}' "${rebuild}" | cut -d: -f1 || true)"
[[ -n "${shape}" && -n "${used}" && "${shape}" -lt "${used}" ]] || fail "${rebuild} must hold the pinned digest to its shape before it asks the registry for it"
# No other workflow reads the file's values
others="$(grep -lE 'image-versions\.yml' .github/workflows/*.yml | grep -vxE "${bump}|${rebuild}|\.github/workflows/(checks|validate-renovate)\.yml" || true)"
[[ -z "${others}" ]] || fail "a workflow reads image-versions.yml that this test does not know (${others//$'\n'/ }): hold its values to their shape, then name it here"
recipe="$(awk '/^verify-container /{r=1} r && /^$/ && seen++ > 3 {exit} r' Justfile)"
grep -q '^verify-container \$container=.* \$registry=.* \$key=' <<<"${recipe}" || fail "verify-container must take its arguments from the environment"
! grep -nE '\{\{ *(container|registry|key) *\}\}' Justfile || fail "verify-container's arguments must not be written into its script"
# What the bump approves and merges is its own branch's pull request at the commit it pushed
grep -q 'select(.isCrossRepository == false)' "${bump}" || fail "${bump} must leave out pull requests from forks"
! grep -n 'gh pr review --approve' "${bump}" || fail "${bump} must approve a named commit (commit_id), not whatever the pull request holds"
grep -q -- '-f commit_id="${HEAD_SHA}"' "${bump}" || fail "${bump} must approve the commit it pushed"
grep -q -- '--match-head-commit "${HEAD_SHA}"' "${bump}" || fail "${bump} must merge only the commit it pushed"
grep -qF 'url="$(ours)"' "${bump}" || fail "${bump} must take the pull request's address from the list without forks"
grep -qF 'echo "sha=$(git rev-parse HEAD)" >> "$GITHUB_OUTPUT"' "${bump}" || fail "${bump} must name the commit it made itself, not the pull request's head"
grep -qF 'HEAD_SHA: ${{ steps.pr.outputs.sha }}' "${bump}" || fail "${bump} must approve and merge the commit its own step named"

# A token that approves or pushes as the maintainer is read only in a job of the main-only automation environment
# (C-3); the one exception is Dependabot's own run, which reads Dependabot secrets and no others
for w in .github/workflows/*.yml; do
    grep -qE "secrets(\.|\[[\"' ]*)(BASE_BUMP_TOKEN|DEPENDABOT_APPROVE_TOKEN)" "${w}" || continue
    [[ "${w}" == .github/workflows/dependabot-auto-merge.yml ]] && continue
    grep -qE '^    environment: automation$' "${w}" || fail "${w} reads a maintainer's token outside the automation environment"
    [[ "$(grep -cE '^  [a-z][a-z0-9_-]*:$' <(sed -n '/^jobs:/,$p' "${w}"))" == 1 ]] || fail "${w} must have one job, the one in the automation environment"
done
# Renovate's approval asks who pushed the commit, which the commit cannot say for itself (C-4)
approve=.github/workflows/renovate-approve.yml
grep -q '^  pull_request_target:' "${approve}" || fail "${approve} must run as main's own workflow"
grep -q 'repos/${GITHUB_REPOSITORY}/activity' "${approve}" || fail "${approve} must ask the repository's activity who pushed"
grep -q "!= \"\${HEAD_SHA}\"\$'\\\\t''renovate\[bot\]'" "${approve}" || fail "${approve} must refuse a last commit Renovate did not push"
! grep -nE 'actions/checkout|uses: \./' "${approve}" || fail "${approve} must check out and run nothing"
# ...and Dependabot's the same, at the commit that was checked
dependabot=.github/workflows/dependabot-auto-merge.yml
! grep -n 'gh pr review --approve' "${dependabot}" || fail "${dependabot} must approve a named commit (commit_id), not whatever the pull request holds"
grep -q -- '-f commit_id="${HEAD_SHA}"' "${dependabot}" || fail "${dependabot} must approve the commit it checked"
grep -q -- '--match-head-commit "$HEAD_SHA"' "${dependabot}" || fail "${dependabot} must merge only the commit it checked"
! grep -nE 'actions/checkout|uses: \./' "${dependabot}" || fail "${dependabot} must check out and run nothing"

# The two workflows that approve as the code owner, held as a whole (C-4). Their checks cannot be switched off or moved
# after the approval, they are asked about the pull request's own branch and commit, the approval names that commit,
# and each check's own text is run below against a stand-in gh
for asked in "${approve}|Renovate|renovate[bot]" "${dependabot}|Dependabot|dependabot[bot]"; do
    IFS='|' read -r file who bot <<<"${asked}"
    ! grep -nE '^ +(- )?(if|continue-on-error):' <(grep -vE '^    if: >-$' "${file}") || fail "${file}: no step may be skipped or allowed to fail"
    grep -qF "github.event.pull_request.user.login == '${bot}' &&" "${file}" || fail "${file} must run only for the bot's own pull requests"
    grep -qF 'github.event.pull_request.head.repo.full_name == github.repository' "${file}" || fail "${file} must run only for this repository's branches"
    for value in 'HEAD_REF: ${{ github.event.pull_request.head.ref }}' 'HEAD_SHA: ${{ github.event.pull_request.head.sha }}'; do
        grep -qE "^ +${value%%:*}: " "${file}" || fail "${file} must take ${value%%:*} from the pull request"
        ! grep -E "^ +${value%%:*}: " "${file}" | grep -vxF -e "      ${value}" -e "          ${value}" | grep . ||
            fail "${file}: ${value%%:*} may only be the pull request's own"
    done
    lines=()
    for name in "Check that every commit is ${who}'s own" "Check that ${who} pushed the last commit" "Approve as the code owner"; do
        lines+=("$(grep -nxF "      - name: ${name}" "${file}" | cut -d: -f1 || true)")
        [[ "${lines[-1]}" =~ ^[0-9]+$ ]] || fail "${file} must have one step named ${name}"
    done
    [[ "${lines[0]}" -lt "${lines[1]}" && "${lines[1]}" -lt "${lines[2]}" ]] || fail "${file} must check the commits, then who pushed, then approve"
    [[ "$(grep -cE '\$\{\{ *secrets' "${file}")" == "$(sed -n "${lines[2]},\$p" "${file}" | grep -cE '\$\{\{ *secrets')" ]] || fail "${file} may read a secret only from the approval on"
done
grep -q -- '-f commit_id="${HEAD_SHA}"' "${approve}" || fail "${approve} must approve the commit it checked"
# ...and what holds a pinned digest to its shape stops the run when it does not fit
for held in "${bump}|\"\${pinned}\" =~" "${rebuild}|\"\${set_digest}\" =~" "Justfile|\"\${brew_image_sha}\" =~"; do
    grep -F -A3 -- "${held#*|}" "${held%%|*}" | grep -qE '^ +exit 1$' || fail "${held%%|*} must stop when ${held#*|} does not hold"
done
grep -qF '"${tag}" =~ ^[A-Za-z0-9_][A-Za-z0-9._-]{0,127}$' "${bump}" || fail "${bump} must hold each tag to its shape"

# Each check's own text, run against a stand-in gh that answers from JSON through the filter the step gives it, as gh
# does: only the bot's own commits and the bot's own push of the commit in hand pass, a record that is not there yet is
# waited for, and a call that fails is tried again and never taken for a yes
step() {
    awk -v name="      - name: $2" '
        /^      - name: / { on = ($0 == name); run = 0; next }
        on && /^        run: \|$/ { run = 1; next }
        on && run { sub(/^          /, ""); print }
    ' "$1"
}
SHA=1111111111111111111111111111111111111111
OLD=2222222222222222222222222222222222222222
# answers FILE STEP ANSWER...: the step's exit status when gh gives each ANSWER (JSON, or FAIL) in turn, the last one
# again after it
answers() {
    local file="$1" name="$2" dir n=0 answer status=0
    shift 2
    dir="$(mktemp -d)"
    mkdir "${dir}/answers"
    for answer in "$@"; do
        n=$((n + 1))
        printf '%s' "${answer}" >"${dir}/answers/${n}"
    done
    cat >"${dir}/gh" <<'EOF'
#!/usr/bin/bash
case "$*" in
    *"repos/owner/repository/activity"*"ref=refs/heads/the-branch"*) ;;
    *"repos/owner/repository/pulls/7/commits"*) ;;
    *) echo "gh: not a call this step should make: $*" >&2; exit 2 ;;
esac
filter=.
while (($#)); do
    [[ "$1" != --jq ]] || filter="$2"
    shift
done
n="$(($(cat "${STUB}/calls" 2>/dev/null || echo 0) + 1))"
echo "${n}" >"${STUB}/calls"
[[ -e "${STUB}/answers/${n}" ]] || n="$(ls "${STUB}/answers" | sort -n | tail -n 1)"
[[ "$(cat "${STUB}/answers/${n}")" != FAIL ]] || exit 1
jq -r "${filter}" "${STUB}/answers/${n}"
EOF
    printf '#!/usr/bin/bash\n' >"${dir}/sleep"
    chmod +x "${dir}/gh" "${dir}/sleep"
    step "${file}" "${name}" >"${dir}/step.sh"
    [[ -s "${dir}/step.sh" ]] || fail "${file} has no step named ${name}"
    STUB="${dir}" PATH="${dir}:${PATH}" GITHUB_REPOSITORY=owner/repository HEAD_REF=the-branch HEAD_SHA="${SHA}" GH_TOKEN=none \
        PULL=repos/owner/repository/pulls/7 COMMITS_URL=repos/owner/repository/pulls/7/commits \
        bash "${dir}/step.sh" >/dev/null 2>&1 || status=$?
    rm -rf "${dir}"
    return "${status}"
}
push() { printf '[{"after":"%s","actor":%s}]' "$1" "$2"; }
by() { printf '{"login":"%s"}' "$1"; }
# commit SHA AUTHOR COMMITTER VERIFIED
commit() { printf '{"sha":"%s","author":{"login":"%s"},"committer":{"login":"%s"},"commit":{"verification":{"verified":%s}}}' "$@"; }
command -v jq >/dev/null || fail "jq is needed to stand in for gh"
for asked in "${approve}|Renovate|renovate[bot]" "${dependabot}|Dependabot|dependabot[bot]"; do
    IFS='|' read -r file who bot <<<"${asked}"
    name="Check that ${who} pushed the last commit"
    answers "${file}" "${name}" "$(push "${SHA}" "$(by "${bot}")")" || fail "${file}: the bot's own push of the commit is refused"
    answers "${file}" "${name}" "$(push "${OLD}" "$(by "${bot}")")" "$(push "${OLD}" "$(by "${bot}")")" "$(push "${SHA}" "$(by "${bot}")")" ||
        fail "${file}: a record that comes late is not waited for"
    answers "${file}" "${name}" FAIL "$(push "${SHA}" "$(by "${bot}")")" || fail "${file}: one failed call ends the wait"
    ! answers "${file}" "${name}" "$(push "${SHA}" "$(by someone)")" || fail "${file}: a commit someone else pushed passes"
    ! answers "${file}" "${name}" "$(push "${OLD}" "$(by "${bot}")")" "$(push "${SHA}" "$(by someone)")" || fail "${file}: a commit someone else pushed after the bot passes"
    ! answers "${file}" "${name}" "$(push "${OLD}" "$(by "${bot}")")" || fail "${file}: a push that is never recorded passes"
    ! answers "${file}" "${name}" FAIL || fail "${file}: calls that all fail pass"
    ! answers "${file}" "${name}" '[]' || fail "${file}: a branch with no activity passes"
    ! answers "${file}" "${name}" "$(push "${SHA}" null)" || fail "${file}: a push by nobody passes"
    ! answers "${file}" "${name}" "$(push "${SHA}" "$(by "${bot}x")")" || fail "${file}: a name that only starts like the bot's passes"
    name="Check that every commit is ${who}'s own"
    answers "${file}" "${name}" "[$(commit "${OLD}" "${bot}" web-flow true),$(commit "${SHA}" "${bot}" web-flow true)]" || fail "${file}: the bot's own commits are refused"
    ! answers "${file}" "${name}" "[$(commit "${OLD}" someone web-flow true),$(commit "${SHA}" "${bot}" web-flow true)]" || fail "${file}: a commit of someone else's passes"
    ! answers "${file}" "${name}" "[$(commit "${SHA}" "${bot}" someone true)]" || fail "${file}: a commit not made on GitHub passes"
    ! answers "${file}" "${name}" "[$(commit "${SHA}" "${bot}" web-flow false)]" || fail "${file}: a commit without GitHub's signature passes"
    ! answers "${file}" "${name}" FAIL || fail "${file}: commits that cannot be listed pass"
done
! answers "${approve}" "Check that every commit is Renovate's own" "[$(commit "${OLD}" 'renovate[bot]' web-flow true)]" ||
    fail "${approve}: a pull request whose last commit is another passes"

# The key that signs what is published is only on a machine that builds nothing: a build runs third-party packages' scripts,
# actions and tools, which could read it (2026-12-31). One step of one job in each workflow has it, and that job runs
# nothing of a build
reusable=.github/workflows/reusable-build.yml
job() { awk -v job="  $2:" '$0 == job {on = 1; next} on && /^  [a-z]/ {exit} on' "$1" | grep -vE '^ *#'; }
for w in "${reusable}" .github/workflows/tools-image.yml; do
    [[ "$(grep -c 'secrets\.SIGNING_SECRET' "${w}")" == 1 && "$(grep -c 'secrets\.SIGNING_SECRET' <<<"$(job "${w}" sign)")" == 1 ]] ||
        fail "${w}: one step alone, of the sign job, reads the signing key"
    grep -qx '    environment: release' <<<"$(job "${w}" sign)" || fail "${w}: the sign job must be in the release environment"
    ! job "${w}" sign | grep -nE 'just |podman|docker |buildah|build\.sh|uses: \./|pull_request\.' || fail "${w}: the job with the signing key may build and run nothing"
    grep -q 'build_files/shared/sign-images.sh' <<<"$(job "${w}" sign)" || fail "${w}: the sign job must sign with sign-images.sh"
done
! grep -rnE 'cosign sign( |$)' .github/workflows Justfile build_files --include=*.yml --include=Justfile --include=*.sh | grep -vE '^[^:]+/(sign-images|test-ci-chain)\.sh:|:[0-9]+: *#' ||
    fail "images are signed by sign-images.sh alone"
# A build is in the release environment only for the stable stream's Secure Boot key, and pushes to a tag nothing follows
grep -qF "inputs.stream_name == 'stable' && github.event_name != 'pull_request' && github.ref == 'refs/heads/main' &&" <<<"$(job "${reusable}" build_container)" ||
    fail "${reusable}: a build asks for the release environment on main's stable stream alone"
[[ "$(job "${reusable}" build_container | grep -cE '^ +dest=.*:unsigned-')" == 2 && "$(job "${reusable}" build_container | grep -cE '^ +dest=')" == 2 ]] ||
    fail "${reusable}: a build pushes only to the unsigned tags"

# sign-images.sh against stand-ins: signed first, tags after; one bad image stops none of the others; and what a build says
# is held to our images, the stream's own tags and digests
signing() {
    local status=0
    : >"${stubs}/log"
    STUB="${stubs}" PATH="${stubs}:${PATH}" GITHUB_TOKEN=none GITHUB_ACTOR=none COSIGN_PRIVATE_KEY="${KEY-key}" SIGN_IMAGES_WAIT=0 \
        bash build_files/shared/sign-images.sh "${stubs}/records" "$1" >/dev/null 2>&1 || status=$?
    return "${status}"
}
record() { printf '{"image":"%s","digest":"%s","tags":[%s],"sbom":%s}' "$2" "$3" "$4" "${5:-null}" >"${stubs}/records/$1.json"; }
stubs="$(mktemp -d)"
trap 'rm -rf "${stubs}"' EXIT
mkdir "${stubs}/records"
D="sha256:$(printf 'a%.0s' {1..64})"
B="sha256:$(printf 'b%.0s' {1..64})"
cat >"${stubs}/cosign" <<'EOF'
#!/usr/bin/bash
echo "cosign $*" >>"${STUB}/log"
[[ "$1" != login ]] || cat >/dev/null
[[ "$1" != sign || "$*" != *"@${FAIL_DIGEST:-none}" ]]
EOF
cat >"${stubs}/skopeo" <<'EOF'
#!/usr/bin/bash
echo "skopeo $*" >>"${STUB}/log"
[[ "$1" != login ]] || cat >/dev/null
[[ "$1" == inspect ]] || exit 0
printf '{"Digest":"%s"}' "$(grep -F "skopeo copy" "${STUB}/log" | tail -n 1 | grep -oE 'sha256:[0-9a-f]{64}')"
EOF
chmod +x "${stubs}/cosign" "${stubs}/skopeo"
record a amethystora "${D}" '"latest","latest-45.20261231","latest-20261231","45","45-45.20261231.1"' "\"${B}\""
signing latest || fail "sign-images.sh refuses a build of latest"
[[ "$(grep -c '^cosign sign ' "${stubs}/log")" == 2 && "$(grep -c '^skopeo copy ' "${stubs}/log")" == 5 ]] || fail "sign-images.sh must sign the image and its SBOM, and move every tag"
[[ "$(grep -n '^cosign verify .*@'"${D}" "${stubs}/log" | head -n 1 | cut -d: -f1)" -lt "$(grep -n '^skopeo copy ' "${stubs}/log" | head -n 1 | cut -d: -f1)" ]] ||
    fail "sign-images.sh must sign and check an image before it moves a tag to it"
record b amethystora-dx "${B}" '"latest"'
! FAIL_DIGEST="${D}" signing latest || fail "sign-images.sh passes though an image was not signed"
! grep -q "^skopeo copy .*${D}" "${stubs}/log" || fail "sign-images.sh moves a tag to an image that was not signed"
grep -q "^skopeo copy .*${B}" "${stubs}/log" || fail "one image that fails must not stop the others"
rm "${stubs}"/records/*
! signing latest || fail "sign-images.sh passes with nothing to sign"
record a.sealed amethystora "${D}" '"stable-sealed","stable-sealed-45.20261231","stable-sealed-20261231"'
signing stable || fail "sign-images.sh refuses a sealed image"
grep -q '^skopeo copy ' "${stubs}/log" || fail "sign-images.sh does not move a sealed image's tags"
FAIL_DIGEST="${D}" signing stable || fail "a sealed image that fails must only warn"
! grep -q '^skopeo copy ' "${stubs}/log" || fail "sign-images.sh moves a tag to a sealed image that was not signed"
rm "${stubs}"/records/*
record a amethystora "${D}" '"stable","stable-daily","45.20261231","stable-daily-20261231","gts-45.20261231"'
signing stable || fail "sign-images.sh refuses a build of stable"
! KEY="" signing stable || fail "sign-images.sh runs without its key"
for bad in "amethystora|${D}|\"stable\"" "amethystora|${D}|\"latest\",\"beta\"" "amethystora-tools|${D}|\"latest\"" "amethystora-layers|${D}|\"45\"" \
    "../other|${D}|\"latest\"" "amethystora|sha256:abc|\"latest\"" "amethystora|${D}|" "amethystora|${D}|\"latest\\nstable\"" "amethystora|${D}|\"stable-sealed\""; do
    IFS='|' read -r image digest tags <<<"${bad}"
    record a "${image}" "${digest}" "${tags}"
    ! signing latest || fail "sign-images.sh takes ${bad} from a build of latest"
    ! grep -qE '^(cosign sign|skopeo copy) ' "${stubs}/log" || fail "sign-images.sh signs or tags before it refuses ${bad}"
done

echo "test-ci-chain: ok"
