#!/usr/bin/bash
# shellcheck disable=SC2016 # the ${...} in the patterns below is the text of the scripts it reads, not ours
# The release chain's static invariants (audit 2026-11-10, area ci), from the checkout, for the Checks workflow's Lint
# job: the module signing key reaches only the signing step, a layer's signature names the layer, a build that publishes
# nothing holds a read-only token, and what's new is read from a digest cosign checked; and (audit 2026-12-23) the pinned
# base images are data, and what approves or merges by itself names its own commit. Run it from the repository root.

set -euo pipefail

fail() {
    echo "test-ci-chain: $*" >&2
    exit 1
}

kernel=layers/kernel.Containerfile
# The key is mounted in one RUN, which has no network, runs only the signing step, and is in a stage of Fedora's own
# image pinned by digest that takes nothing from the kernel stage but evdi's module as a file: nothing of the third-party
# filesystem may execute while the key is mounted
[[ "$(grep -c 'AKMODS_PRIVKEY' "${kernel}")" == 1 ]] || fail "${kernel} must mention AKMODS_PRIVKEY exactly once"
run="$(awk '/^RUN /{blk=""; inrun=1} inrun{blk=blk $0 "\n"; if ($0 !~ /\\$/) {inrun=0; if (blk ~ /AKMODS_PRIVKEY/) printf "%s", blk}}' "${kernel}")"
grep -q -- '--network=none' <<<"${run}" || fail "the RUN that mounts AKMODS_PRIVKEY must have --network=none"
grep -q '03-sign-evdi.sh sign ' <<<"${run}" || fail "the RUN that mounts AKMODS_PRIVKEY must run only the signing step of 03-sign-evdi.sh"
! grep -q 'from=kernel' <<<"${run}" || fail "the RUN that mounts AKMODS_PRIVKEY must not mount the kernel stage"
stage="$(awk '/^FROM /{from=$0} /AKMODS_PRIVKEY/{print from}' "${kernel}")"
grep -qE '^FROM registry\.fedoraproject\.org/fedora:[0-9]+@sha256:[0-9a-f]{64} AS signer$' <<<"${stage}" ||
    fail "the stage that mounts AKMODS_PRIVKEY must be Fedora's own image pinned by digest, as the sealed signer is"
[[ "$(grep -c -- '--from=kernel' "${kernel}")" == 1 ]] || fail "the signer stage may take one thing from the kernel stage"
grep -q 'COPY --from=kernel .*/evdi.ko.xz ' "${kernel}" || fail "the one thing the signer stage takes from the kernel stage is evdi's module"
! grep -nE 'AKMODS_PRIVKEY|private_key|/run/secrets' build_files/base/03-install-kernel-akmods.sh ||
    fail "03-install-kernel-akmods.sh runs third-party code with the network on and must not see the key"
# The clock program is built from a commit and a release checked by sum, in a stage of Fedora's own image without the key, and
# compiled with no network
stage="$(grep -E ' AS clock-sync$' "${kernel}")"
grep -qE '^FROM registry\.fedoraproject\.org/fedora:[0-9]+@sha256:[0-9a-f]{64} AS clock-sync$' <<<"${stage}" ||
    fail "the stage that builds the clock program must be Fedora's own image pinned by digest"
grep -qF 'COPY --from=clock-sync /out/usr/lib/amethystora/clock-sync/tscsync.efi /in/tscsync.efi' "${kernel}" ||
    fail "the signer stage may take only the clock program from the stage that builds it"
grep -q -- '--network=none' <<<"$(grep -B2 -F '03-build-clock-sync.sh build' "${kernel}")" ||
    fail "the clock program must be compiled with no network"
[[ "$(grep -c 'sha256sum -c -' build_files/base/03-build-clock-sync.sh)" == 2 ]] ||
    fail "03-build-clock-sync.sh must check the sum of both things it downloads"
unpack="$(awk '/^unpack\)/{u=1; next} /^sign\)/{u=0} u' build_files/base/03-sign-evdi.sh)"
grep -qF 'TscSyncResult' <<<"${unpack}" || fail "the unpack step of 03-sign-evdi.sh must check that it is the clock program"
grep -q '03-sign-evdi.sh' "${kernel}" || fail "${kernel} does not copy 03-sign-evdi.sh"
# What the key signs is evdi's module for the image's kernel, which the unpack step (no key) checks before the signing step
unpack="$(awk '/^unpack\)/{u=1; next} /^sign\)/{u=0} u' build_files/base/03-sign-evdi.sh)"
grep -qF 'modinfo -F name' <<<"${unpack}" || fail "the unpack step of 03-sign-evdi.sh must check the module's name"
grep -qF 'modinfo -F vermagic' <<<"${unpack}" || fail "the unpack step of 03-sign-evdi.sh must check the module's version magic"

# A layer's signature carries its name and tag, and is verified with them
grep -q 'sign .*-a "org.amethystora.layer=\${name}:\${tag}"' .github/actions/push-layers/action.yml ||
    fail "push-layers does not sign with the layer's annotation"
grep -q 'verify .*-a "org.amethystora.layer=\${name}:\${tag}"' layers/lib.sh ||
    fail "layer_find does not verify the layer's annotation"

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
! grep -nvE '^\s*(#.*)?$|^images:$|^  - name: [a-z0-9][a-z0-9-]*$|^    image: ghcr\.io/ublue-os/[a-z0-9][a-z0-9._-]*$|^    tag: ("[A-Za-z0-9_][A-Za-z0-9._-]*"|[A-Za-z_][A-Za-z0-9._-]*)$|^    digest: sha256:[0-9a-f]{64}$' "${pins}" ||
    fail "${pins} may hold only name, image (of ghcr.io/ublue-os), tag and sha256 digest lines"
[[ "$(grep -c '^  - name: ' "${pins}")" == "$(grep -c '^    digest: ' "${pins}")" ]] || fail "${pins}: every entry has one digest"
# Its readers hold each value to its shape before using it, and the recipe that checks an image never has its
# argument written into its script
bump=.github/workflows/bump-base-images.yml
shape="$(grep -n '"${pinned}" =~ ^sha256:\[0-9a-f\]{64}\$' "${bump}" | cut -d: -f1 || true)"
used="$(grep -n 'sed -i "${line}s|${pinned}|${digest}|"' "${bump}" | cut -d: -f1 || true)"
[[ -n "${shape}" && -n "${used}" && "${shape}" -lt "${used}" ]] || fail "${bump} must hold the pinned digest to its shape before the sed that uses it"
grep -q '"${image}" =~ ^ghcr\\.io/ublue-os/' "${bump}" || fail "${bump} must hold each image to ghcr.io/ublue-os"
[[ "$(grep -c '=~ ^sha256:\[0-9a-f\]{64}\$' Justfile)" -ge 2 ]] || fail "the Justfile must hold both pinned digests to their shape"
rebuild=.github/workflows/security-rebuild.yml
shape="$(grep -n '"${base_digest}" =~ ^sha256:\[0-9a-f\]{64}\$' "${rebuild}" | cut -d: -f1 || true)"
used="$(grep -n 'silverblue-main@${base_digest}' "${rebuild}" | cut -d: -f1 || true)"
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
for held in "${bump}|\"\${pinned}\" =~" "${rebuild}|\"\${base_digest}\" =~" "Justfile|\"\${brew_image_sha}\" =~" "Justfile|\"\${base_image_sha}\" =~"; do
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

echo "test-ci-chain: ok"
