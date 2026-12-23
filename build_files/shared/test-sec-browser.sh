#!/usr/bin/bash
# The test browser (ame security test-browser, /usr/libexec/amethystora-test-browser), for 01-tests-dx.sh, with Firefox standing
# in by a script that looks at the profile it was given: the proxy in its user.js, the authority in its own store and nowhere
# else, the everyday profile never touched, the profile gone after it closes and kept with --keep, a leftover swept, and hostile
# values refused.
#
#   test-sec-browser.sh [HELPER [SECURITY_TEXT]]

set -euo pipefail

# A build is root, which the helper refuses: the rest runs as an account with nothing
if [[ "$(id -u)" == 0 ]]; then
    refused=0
    python3 -I "${1:-/usr/libexec/amethystora-test-browser}" >/dev/null 2>&1 </dev/null || refused=$?
    [[ "${refused}" == 77 ]] || { echo "test-sec-browser: root is not refused (${refused})" >&2; exit 1; }
    exec setpriv --reuid=65534 --regid=65534 --clear-groups --no-new-privs /usr/bin/env -u XDG_RUNTIME_DIR TMPDIR=/tmp bash "$0" "$@"
fi

HELPER="${1:-/usr/libexec/amethystora-test-browser}"
CLEAN="${2:-/usr/libexec/amethystora-security-text}"
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
export HOME="${T}/home" XDG_CACHE_HOME="${T}/home/.cache" LANGUAGE=C LC_ALL=C.UTF-8
export AMETHYSTORA_SECURITY_TEXT="${CLEAN}" AMETHYSTORA_TEST_BROWSER_FIREFOX="${T}/firefox"
mkdir -p "${HOME}/.mozilla/firefox/everyday"
echo untouched >"${HOME}/.mozilla/firefox/everyday/user.js"

fail() { echo "test-sec-browser: $*" >&2; [[ -f "${T}/out" ]] && sed 's/^/  | /' "${T}/out" >&2; exit 1; }

# Records its arguments and what the profile holds
cat >"${T}/firefox" <<EOF
#!/usr/bin/bash
printf '%s\n' "\$@" >"${T}/args"
while [[ \$# -gt 0 ]]; do [[ "\$1" == --profile ]] && { profile="\$2"; shift; }; shift; done
cp "\${profile}/user.js" "${T}/user.js"
stat -c %a "\${profile%/*}" >"${T}/mode"
certutil -L -d "sql:\${profile}" >"${T}/certs" 2>/dev/null || true
echo "\${profile}" >"${T}/profile"
EOF
chmod +x "${T}/firefox"

run() {
    local want="$1" got=0
    shift
    python3 -I "${HELPER}" "$@" >"${T}/out" 2>&1 </dev/null || got=$?
    [[ "${got}" == "${want}" ]] || fail "exit ${got}, not ${want}, for: $*"
}

openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -subj '/CN=Test proxy authority' -days 1 \
    -keyout /dev/null -out "${T}/ca.pem" 2>/dev/null
openssl x509 -in "${T}/ca.pem" -outform DER -out "${T}/ca.der"

run 0 --proxy 127.0.0.1:8080 --ca "${T}/ca.pem" https://example.invalid/
grep -qx -- '--no-remote' "${T}/args" || fail "not --no-remote"
grep -qx 'https://example.invalid/' "${T}/args" || fail "the address was not opened"
grep -qF 'user_pref("network.proxy.type", 1);' "${T}/user.js" || fail "no proxy"
grep -qF 'user_pref("network.proxy.http", "127.0.0.1");' "${T}/user.js" || fail "the proxy's host"
grep -qF 'user_pref("network.proxy.ssl_port", 8080);' "${T}/user.js" || fail "the proxy's port"
grep -qF 'user_pref("network.proxy.allow_hijacking_localhost", true);' "${T}/user.js" || fail "localhost goes round the proxy"
grep -q 'test authority' "${T}/certs" || fail "the authority is not in the profile's store: $(cat "${T}/certs")"
[[ "$(cat "${T}/mode")" == 700 ]] || fail "the folder of the profiles is not 0700"
grep -q 'SHA-256 fingerprint: [0-9A-F]' "${T}/out" || fail "the fingerprint is not shown"
profile="$(cat "${T}/profile")"
[[ "${profile}" == "${XDG_CACHE_HOME}/amethystora/test-browser/run-"* ]] || fail "the profile is at ${profile}"
[[ ! -e "${profile}" ]] || fail "the profile was not deleted"
[[ "$(cat "${HOME}/.mozilla/firefox/everyday/user.js")" == untouched ]] || fail "the everyday profile was touched"
run 0 --ca "${T}/ca.der"
grep -q 'test authority' "${T}/certs" || fail "a DER certificate is not added"
grep -q 'network.proxy' "${T}/user.js" && fail "a proxy without --proxy"

# Kept, and used again
run 0 --keep --proxy '[::1]:3128'
kept="$(cat "${T}/profile")"
[[ "${kept}" == */test-browser/kept && -d "${kept}" ]] || fail "--keep kept nothing"
grep -qF 'user_pref("network.proxy.http", "::1");' "${T}/user.js" || fail "an IPv6 proxy"
run 0 --keep --ca "${T}/ca.pem"
[[ "$(cat "${T}/profile")" == "${kept}" ]] || fail "--keep made another profile"

# A profile a crash left goes at the next start; a link of that name is left alone
mkdir -p "${XDG_CACHE_HOME}/amethystora/test-browser/run-left"
ln -s "${HOME}/.mozilla" "${XDG_CACHE_HOME}/amethystora/test-browser/run-link"
run 0
[[ ! -e "${XDG_CACHE_HOME}/amethystora/test-browser/run-left" ]] || fail "a leftover profile stayed"
[[ -f "${HOME}/.mozilla/firefox/everyday/user.js" ]] || fail "a link was followed"

# What it refuses
rm -f "${T}/args"
run 64 --proxy 'host"); user_pref("x:80'
run 64 --proxy 'host:99999'
run 64 --proxy 'host'
run 64 'file:///etc/passwd'
run 64 'javascript:alert(1)'
echo 'not a certificate' >"${T}/junk"
run 2 --ca "${T}/junk"
head -c 100000 /dev/zero >"${T}/large"
run 2 --ca "${T}/large"
[[ ! -e "${T}/args" ]] || fail "Firefox started after a refusal"

echo "test-sec-browser: the proxy and the authority in a profile of their own, deleted on close, the everyday one untouched"
