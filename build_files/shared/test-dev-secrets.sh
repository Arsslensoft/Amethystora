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

"${HELPER}" | grep -q '^Off' || fail "it says it is on before it was turned on"
"${HELPER}" on | grep -q '^On' || fail "on did not turn it on"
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

"${HELPER}" off | grep -q '^Off' || fail "off did not turn it off"
git config --global --get-regexp '^hook\.' >/dev/null && fail "off left the hook in the settings"
printf 'k = "%sQ"\n' "${token:0:39}" >after.py
git add after.py
git commit -qm off >/dev/null 2>&1 || fail "off, a commit is still stopped"

"${HELPER}" sometimes 2>/dev/null
[[ $? == 64 ]] || fail "a wrong word is not a usage error"

exit "${failed}"
