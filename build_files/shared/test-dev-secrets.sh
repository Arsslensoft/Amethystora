#!/usr/bin/bash
# Stop a secret before it is committed (ame dev secrets): the switch, the hook in the account's own git settings, and the
# scanner (amethystora-agent-tools secrets) on real commits, for 01-tests-dx.sh. A commit with a key is stopped and the key is
# never printed; the repository's own hook still runs; the marker, an allowed hash and --no-verify let it through; and a large
# commit is looked at quickly.
#   bash test-dev-secrets.sh [HELPER [AGENT-TOOLS]]
# With AMETHYSTORA_TESTS_MAY_SKIP=1 (CI, inside the last published image) it stops, passing, when that image's agent tools do
# not look for secrets yet.

set -uo pipefail

HELPER="${1:-/usr/libexec/amethystora-dev-secrets}"
TOOLS="${2:-/usr/libexec/amethystora-agent-tools}"
ROOT="$(mktemp -d)"
trap 'rm -rf "${ROOT:?}"' EXIT
export HOME="${ROOT}/home" GIT_CONFIG_NOSYSTEM=1
unset XDG_CONFIG_HOME
mkdir -p "${HOME}" "${ROOT}/bin"
failed=0
fail() {
    echo "test-dev-secrets: $*" >&2
    failed=1
}

# What the scanner answers in a folder that is no repository says whether it knows the word at all
(cd "${ROOT}" && "${TOOLS}" secrets >/dev/null 2>&1)
if [[ $? == 64 && "${AMETHYSTORA_TESTS_MAY_SKIP:-}" == 1 ]]; then
    echo "test-dev-secrets: this image's agent tools do not look for secrets yet: skipped"
    exit 0
fi

export AMETHYSTORA_DEV_HOOK="${ROOT}/bin/hook"
printf '#!/usr/bin/bash\nexec "%s" secrets\n' "${TOOLS}" >"${AMETHYSTORA_DEV_HOOK}"
chmod +x "${AMETHYSTORA_DEV_HOOK}"
# No gitleaks of the machine's
export PATH="/usr/bin:/bin"

git config --global user.email test@example.org
git config --global user.name test
repo="${ROOT}/repo"
git init -q "${repo}"
cd "${repo}" || exit 1
printf '#!/bin/sh\ntouch "%s/own-hook-ran"\n' "${ROOT}" >.git/hooks/pre-commit
chmod +x .git/hooks/pre-commit

"${HELPER}" | grep '^Off' >/dev/null || fail "it says it is on before it was turned on"
"${HELPER}" on | grep '^On' >/dev/null || fail "on did not turn it on"
[[ "$(git config --global --get hook.amethystora-secrets.event)" == pre-commit ]] || fail "no event"
"${HELPER}" on >/dev/null || fail "on twice"
(($(git config --global --get-all hook.amethystora-secrets.command | wc -l) == 1)) || fail "on twice wrote two commands"

echo "nothing here" >a.txt
git add a.txt
git commit -qm clean >"${ROOT}/out" 2>&1 || fail "a clean commit was stopped: $(cat "${ROOT}/out")"
[[ -e "${ROOT}/own-hook-ran" ]] || fail "the repository's own hook did not run"

# Made here, so that the repository holds nothing that looks like a real one
token="gh""p_$(head -c 27 /dev/urandom | od -An -tx1 | tr -d ' \n' | head -c 36)"
printf 'x = 1\nTOKEN = "%s"\n' "${token}" >config.py
git add config.py
git commit -qm secret >"${ROOT}/out" 2>&1 && fail "a commit with a key went through"
grep -q 'config.py:2  GitHub token' "${ROOT}/out" || fail "the file and line are not named: $(cat "${ROOT}/out")"
grep -q "${token}" "${ROOT}/out" && fail "the key was printed"
grep -q 'ame vault password add' "${ROOT}/out" || fail "the way into the Vault is not named"

hash="$(sed -n 's/.*ame dev secrets allow \([0-9a-f]\{64\}\)$/\1/p' "${ROOT}/out")"
"${HELPER}" allow nonsense 2>/dev/null && fail "a word that is no hash was allowed"
"${HELPER}" allow "${hash}" >/dev/null || fail "allow failed"
[[ "$(stat -c %a "${HOME}/.config/amethystora/dev/secrets-allowed")" == 600 ]] || fail "the allow list is readable by others"
git commit -qm allowed >"${ROOT}/out" 2>&1 || fail "an allowed value was still stopped: $(cat "${ROOT}/out")"

printf 'k = "%s9" # amethystora-allow-secret\n' "${token}" >marked.py
git add marked.py
git commit -qm marked >"${ROOT}/out" 2>&1 || fail "a marked line was stopped: $(cat "${ROOT}/out")"

printf 'k = "%sZ"\n' "${token:0:39}" >other.py
git add other.py
git commit -qm skip >/dev/null 2>&1 && fail "the second key went through"
git commit -qm skip --no-verify >/dev/null 2>&1 || fail "--no-verify did not skip it"

# A large commit: 500 files, 200,000 lines
mkdir big
for i in $(seq 500); do
    printf 'const value_%d = compute(1, "a fairly ordinary line of source code with words");\n' $(seq 400) >"big/f${i}.js"
done
git add big
start="$(date +%s%N)"
git commit -qm big >"${ROOT}/out" 2>&1 || fail "the large commit was stopped: $(cat "${ROOT}/out")"
took=$((($(date +%s%N) - start) / 1000000))
echo "test-dev-secrets: a commit of $(git show --stat --format= HEAD | tail -1 | tr -s ' ') took ${took} ms"
((took < 5000)) || fail "a large commit took ${took} ms"

# --- What a repository's own settings and content could hide -------------------------------------------------------------
# Each case in a repository of its own: the key has to stop the commit, and be named by its file
key="gh""p_$(printf 'a1B2c3D4e5F6%.0s' 1 2 3)"
pem_header="-----BEGIN ""OPENSSH PRIVATE KEY-----"
new_repo() {
    cd "${ROOT}" && rm -rf "${ROOT:?}/case" && git init -q "${ROOT}/case" && cd "${ROOT}/case" || exit 1
}
stopped() { # what, the file expected
    git add -A >/dev/null 2>&1
    if git commit -qm case >"${ROOT}/out" 2>&1; then
        fail "$1: the key went through: $(cat "${ROOT}/out")"
    elif ! grep -qF "  $2:" "${ROOT}/out"; then
        fail "$1: stopped, but $2 is not named: $(cat "${ROOT}/out")"
    fi
}
told() { # what, the words expected: the commit goes through and says what was not read
    git add -A >/dev/null 2>&1
    git commit -qm case >"${ROOT}/out" 2>&1 || fail "$1: stopped: $(cat "${ROOT}/out")"
    grep -qF "$2" "${ROOT}/out" || fail "$1: not said: $(cat "${ROOT}/out")"
}

for attribute in binary -diff diff=hide; do
    new_repo
    printf '*.pem %s\n' "${attribute}" >.gitattributes
    printf '%s\n%s\n' "${pem_header}" "$(printf 'b3BlbnNzaC1rZXktdjEAAAAA%.0s' 1 2 3)" >id.pem
    stopped ".gitattributes ${attribute}" id.pem
done
for setting in textconv=true command=true binary=true; do
    new_repo
    printf 'k* diff=hide\n' >.gitattributes
    git config "diff.hide.${setting%%=*}" "${setting#*=}"
    echo "${key}" >k.txt
    stopped "diff.hide.${setting}" k.txt
done
for setting in diff.external=true diff.noprefix=true diff.mnemonicPrefix=true diff.renames=copies diff.submodule=diff \
    diff.orderFile=/nowhere core.bigFileThreshold=1 diff.ignoreSubmodules=all color.ui=always diff.relative=true; do
    new_repo
    git config "${setting%%=*}" "${setting#*=}"
    mkdir sub && echo "${key}" >sub/k.txt
    stopped "${setting}" sub/k.txt
done

# An empty context line, which these settings make, used to end the hunk early
new_repo
printf 'a\n\nb\n' >f.txt && git add f.txt && git commit -qm base
git config diff.interHunkContext 5
git config diff.suppressBlankEmpty true
printf 'a2\n\n%s\n' "${key}" >f.txt
stopped "diff.suppressBlankEmpty" f.txt

# A renamed file with a key added to it
new_repo
printf 'line %s\n' $(seq 40) >old.txt && git add old.txt && git commit -qm base
git mv old.txt new.txt && echo "${key}" >>new.txt
stopped "a renamed file" new.txt

# A blob replaced by a harmless one: the commit still records the one with the key
new_repo
echo "${key}" >k.txt && git add k.txt
git replace "$(git rev-parse :k.txt)" "$(echo harmless | git hash-object -w --stdin)"
git commit -qm case >"${ROOT}/out" 2>&1 && fail "git replace: the key went through"

new_repo
printf '\0\1\2 %s \0\377\n' "${key}" >data.bin
stopped "a key among NUL bytes" data.bin
new_repo
echo "token ${key}" | iconv -f UTF-8 -t UTF-16LE >wide.txt
stopped "UTF-16" wide.txt
new_repo
{ head -c 9000000 /dev/zero | tr '\0' a; printf ' %s\n' "${key}"; } >min.js
stopped "a line of 9 MB" min.js
new_repo
printf '[submodule "x"]\n\tpath = x\n\turl = https://%s@example.org/x.git\n' "${key}" >.gitmodules
stopped "a token in a submodule's address" .gitmodules

# What cannot be read is named, and a file past the limit does not stop the rest from being read
new_repo
head -c 105000000 /dev/zero >huge.img
told "a file of 105 MB" "huge.img: larger than 100 MiB"
new_repo
head -c 105000000 /dev/zero >huge.img && echo "${key}" >k.txt
stopped "a key beside a file of 105 MB" k.txt
new_repo
printf 'version https://git-lfs.github.com/spec/v1\noid sha256:%064d\nsize 9\n' 0 >big.psd
told "Git LFS" "big.psd: kept by Git LFS"
new_repo
echo hello | gzip -n >a.gz
told "a compressed file" "a.gz: compressed"

# A repository that switches the hook off is named by the status, run in it
for setting in amethystora-secrets.enabled=false amethystora-secrets.command=true pre-commit.enabled=false; do
    new_repo
    git config "hook.${setting%%=*}" "${setting#*=}"
    "${HELPER}" | grep "turn the check off here" >/dev/null || fail "status does not say hook ${setting} switches it off here"
done
new_repo
"${HELPER}" | grep '^On: ' >/dev/null || fail "status says more than On in an ordinary repository: $("${HELPER}")"
cd "${repo}" || exit 1

"${HELPER}" off | grep '^Off' >/dev/null || fail "off did not turn it off"
git config --global --get-regexp '^hook\.' >/dev/null && fail "off left the hook in the settings"
printf 'k = "%sQ"\n' "${token:0:39}" >after.py
git add after.py
git commit -qm off >/dev/null 2>&1 || fail "off, a commit is still stopped"

"${HELPER}" sometimes 2>/dev/null
[[ $? == 64 ]] || fail "a wrong word is not a usage error"

exit "${failed}"
