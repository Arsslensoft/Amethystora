#!/usr/bin/bash
# The right name on every commit (ame dev identity) with a real git and a stand-in for ssh-add, for 01-tests-dx.sh: the
# identity follows the folder of work, a linked worktree of another repository included; the key comes from the Vault's agent
# only; a folder or a name that would be read as a pattern is refused; remove takes everything back; and the prompt names it.
#   bash test-dev-identity.sh [HELPER [PROMPT-PROFILE]]

set -uo pipefail

HELPER="${1:-/usr/libexec/amethystora-dev-identity}"
PROFILE="${2:-/etc/profile.d/93-amethystora-git-identity.sh}"
ROOT="$(mktemp -d)"
ROOT="$(realpath "${ROOT}")"
trap 'rm -rf "${ROOT:?}"' EXIT
export HOME="${ROOT}/home" GIT_CONFIG_NOSYSTEM=1
unset XDG_CONFIG_HOME
mkdir -p "${HOME}/work" "${HOME}/play" "${ROOT}/bin"
failed=0
fail() {
    echo "test-dev-identity: $*" >&2
    failed=1
}

KEY="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJ1VtW3yZ0o0mXuZkWq8l8k0cWm4n5yZp3q5rXb9a2aa"
cat >"${ROOT}/bin/ssh-add" <<STANDIN
#!/usr/bin/bash
echo "\${SSH_AUTH_SOCK}" >>"${ROOT}/asked"
printf '%s work-key\n%s two words\n' "${KEY}" "${KEY/AAAAIJ1/AAAAIK2}"
STANDIN
chmod +x "${ROOT}/bin/ssh-add"
export PATH="${ROOT}/bin:${PATH}" AMETHYSTORA_VAULT_SSH_SOCKET="${ROOT}/vault-ssh.sock"

git config --global user.name "Test Person"
git config --global user.email me@example.org
git config --global init.defaultBranch main

"${HELPER}" add work --email work@example.org --key work-key --path "${HOME}/work" >"${ROOT}/out" 2>&1 || fail "add failed: $(cat "${ROOT}/out")"
grep -qx "${ROOT}/vault-ssh.sock" "${ROOT}/asked" || fail "the key was not asked of the Vault's agent"
inc="${HOME}/.config/git/identities/work.inc"
[[ "$(git config --file "${inc}" user.signingkey)" == "key::${KEY}" ]] || fail "the signing key is not the Vault's public key"
git config --file "${inc}" core.sshCommand | grep 'IdentitiesOnly=yes' >/dev/null || fail "ssh may offer other keys"
[[ "$(git config --file "${inc}" gpg.format)" == ssh ]] || fail "not signing with ssh"

git init -q "${HOME}/work/project"
git init -q "${HOME}/play/mine"
git -C "${HOME}/play/mine" commit -q --allow-empty -m start
git -C "${HOME}/play/mine" worktree add -q "${HOME}/work/linked" 2>/dev/null
[[ "$(git -C "${HOME}/work/project" config user.email)" == work@example.org ]] || fail "not used in its folder"
[[ "$(git -C "${HOME}/play/mine" config user.email)" == me@example.org ]] || fail "used outside its folder"
if git version | awk '{split($3, v, "."); exit !(v[1] > 2 || v[2] >= 56)}'; then
    [[ "$(git -C "${HOME}/work/linked" config user.email)" == work@example.org ]] || fail "a worktree in the folder keeps the other address"
fi
cd "${HOME}/work/project" && "${HELPER}" >"${ROOT}/out" && grep -q 'work@example.org.*identity work' "${ROOT}/out" &&
    grep -q "${inc}" "${ROOT}/out" || fail "the identity in force and its file are not shown: $(cat "${ROOT}/out")"
"${HELPER}" list | grep 'work@example.org' >/dev/null || fail "list does not show it"
git config --global gpg.ssh.allowedSignersFile | grep allowed_signers >/dev/null || fail "no allowed-signers file"
grep -q "^work@example.org namespaces=\"git\" ${KEY}$" "${HOME}/.config/git/identities/allowed_signers" || fail "not in allowed signers"

# Refusals
for args in "work --email x@example.org --key work-key --path ${HOME}/play" \
    "bad --email nonsense --key work-key --path ${HOME}/play" \
    "nokey --email x@example.org --key missing --path ${HOME}/play" \
    "nowhere --email x@example.org --key work-key" \
    "both --email x@example.org --key work-key --path ${HOME}/play --remote x"; do
    # shellcheck disable=SC2086
    "${HELPER}" add ${args} >/dev/null 2>&1 && fail "add ${args} was taken"
done
mkdir -p "${HOME}/st*r"
"${HELPER}" add star --email x@example.org --key work-key --path "${HOME}/st*r" 2>/dev/null && fail "a folder with a wildcard was taken"
"${HELPER}" add ../up --email x@example.org --key work-key --path "${HOME}/play" 2>/dev/null && fail "a name with a slash was taken"

"${HELPER}" add home --email home@example.org --key "two words" --remote 'git@example.org:me/**' >/dev/null || fail "add with --remote"
git -C "${HOME}/play/mine" remote add origin git@example.org:me/thing
[[ "$(git -C "${HOME}/play/mine" config user.email)" == home@example.org ]] || fail "not used for its remote"

# The prompt: named in the folder, not outside it, and the last command's status kept
if [[ -r "${PROFILE}" ]]; then
    said="$(HOME="${HOME}" bash --norc -i -c '. "$1"; cd "$2"; false; amethystora_git_identity; echo "$?:${AMETHYSTORA_GIT_IDENTITY-none}"; cd "$3"; amethystora_git_identity; echo "${AMETHYSTORA_GIT_IDENTITY-none}"' _ "${PROFILE}" "${HOME}/work/project" "${HOME}/play" 2>/dev/null | paste -sd ' ')"
    [[ "${said}" == "1:work none" ]] || fail "the prompt: ${said}"
fi

"${HELPER}" remove work >/dev/null || fail "remove failed"
"${HELPER}" remove home >/dev/null || fail "remove home failed"
[[ "$(git -C "${HOME}/work/project" config user.email)" == me@example.org ]] || fail "removed, still used"
git config --global --get-regexp '^includeif\.' >/dev/null && fail "the conditional include stays after remove"
[[ ! -e "${inc}" && ! -s "${HOME}/.config/amethystora/dev/identities" ]] || fail "files stay after remove"
"${HELPER}" remove work 2>/dev/null && fail "removed twice"

exit "${failed}"
