#!/usr/bin/bash
# Check this download (ame security verify, /usr/libexec/amethystora-verify), for 01-tests-dx.sh: against real checksums, real SSH
# and GPG signatures made here with throwaway keys, and stand-ins for the fetch helper, cosign, the tools container and gh. Each
# promise is one case, the refusals too: a wrong checksum, a changed file, another key, a signed message that is not about the
# file, a line outside the signed part of a list, a symlink beside the file, and nothing sent without a yes. No word says "safe".
#
#   test-sec-verify.sh [HELPER [SECURITY_TEXT]]

set -euo pipefail

HELPER="${1:-/usr/libexec/amethystora-verify}"
CLEAN="${2:-/usr/libexec/amethystora-security-text}"
T="$(realpath "$(mktemp -d)")"
# gpg's agents are ended with the folder
trap 'for h in "${T}"/gpg*; do gpgconf --homedir "${h}" --kill all >/dev/null 2>&1 || true; done; rm -rf "${T}"' EXIT
export HOME="${T}/home" XDG_RUNTIME_DIR="${T}/run" XDG_CACHE_HOME="${T}/cache" GNUPGHOME="${T}/gpg-mine" LANGUAGE=C LC_ALL=C.UTF-8
unset XDG_CONFIG_HOME
mkdir -p "${HOME}" "${XDG_RUNTIME_DIR}" "${T}/bin" "${T}/d" "${T}/log"
mkdir -m 0700 "${GNUPGHOME}"
export AMETHYSTORA_SECURITY_TEXT="${CLEAN}" AMETHYSTORA_VERIFY_FETCH="${T}/bin/fetch" AMETHYSTORA_VERIFY_TOOLS="${T}/bin/tools"
export PATH="${T}/bin:${PATH}" LOG="${T}/log"

fail() { echo "test-sec-verify: $*" >&2; [[ -f "${T}/out" ]] && sed 's/^/  | /' "${T}/out" >&2; exit 1; }

# run WANTED-CODE ARGS...: the helper, its output in ${T}/out
run() {
    local want="$1" got=0
    shift
    python3 -I "${HELPER}" "$@" >"${T}/out" 2>&1 </dev/null || got=$?
    [[ "${got}" == "${want}" ]] || fail "exit ${got}, not ${want}, for: $*"
    if grep -qiw 'safe' "${T}/out"; then fail "a word says safe: $*"; fi
}
said() { grep -qF -- "$1" "${T}/out" || fail "not said: $1"; }
unsaid() { if grep -qF -- "$1" "${T}/out"; then fail "said: $1"; fi; }

# Stand-ins: a fetch that has cosign already, a tools container that records what it was asked, and no gh until a case adds it
cat >"${T}/bin/fetch" <<EOF
#!/usr/bin/bash
echo "\$*" >>"${T}/log/fetch"
[[ "\$1" == --path ]] && { echo "${T}/bin/cosign"; exit 0; }
exit 1
EOF
cat >"${T}/bin/cosign" <<EOF
#!/usr/bin/bash
printf '%s\n' "\$*" >>"${T}/log/cosign"
exit "\$(cat "${T}/log/cosign-exit" 2>/dev/null || echo 0)"
EOF
cat >"${T}/bin/tools" <<EOF
#!/usr/bin/bash
printf '%s\n' "\$*" >>"${T}/log/tools"
exit "\$(cat "${T}/log/tools-exit" 2>/dev/null || echo 0)"
EOF
chmod +x "${T}/bin/"*

D="${T}/d"
printf 'the download\n' >"${D}/app.tar"
SHA="$(sha256sum <"${D}/app.tar" | cut -d' ' -f1)"

# --- Nothing beside it, and a pasted checksum -----------------------------------------------------------------------------------
run 2 "${D}/app.tar"
said "SHA-256: ${SHA}"
said "Nothing beside the file"
run 0 --sha256 "${SHA}" "${D}/app.tar"
said "matches the one in the checksum you gave"
run 0 --sha256 "sha256:${SHA^^}" "${D}/app.tar"
run 1 --sha256 "$(printf 'x' | sha256sum | cut -d' ' -f1)" "${D}/app.tar"
said "does NOT match"
said "Do not open this file"
run 64 --sha256 abc "${D}/app.tar"
run 64 --repo 'no-slash' "${D}/app.tar"
run 64 --identity someone "${D}/app.tar"
run 2 "${D}/nothing-there"
run 2 "${D}"

# --- Checksum files ------------------------------------------------------------------------------------------------------------------
echo "${SHA}  app.tar" >"${D}/app.tar.sha256"
run 0 "${D}/app.tar"
said "matches the one in app.tar.sha256"
said "says nothing about who made it"
echo "${SHA}" >"${D}/app.tar.sha256"
run 0 "${D}/app.tar"
rm "${D}/app.tar.sha256"
# A list that names another file says nothing about this one
echo "${SHA}  other.tar" >"${D}/SHA256SUMS"
run 2 "${D}/app.tar"
printf '%s *./app.tar\n' "$(printf 'no' | sha256sum | cut -d' ' -f1)" >"${D}/SHA256SUMS"
run 1 "${D}/app.tar"
printf 'SHA256 (app.tar) = %s\n' "${SHA}" >"${D}/SHA256SUMS"
run 0 "${D}/app.tar"
# A symlink beside the file is not followed, and a list too large is not read
rm "${D}/SHA256SUMS"
echo "${SHA}  app.tar" >"${T}/elsewhere"
ln -s "${T}/elsewhere" "${D}/SHA256SUMS"
run 2 "${D}/app.tar"
rm "${D}/SHA256SUMS"
{ echo "${SHA}  app.tar"; head -c 2000000 /dev/zero | tr '\0' x; } >"${D}/SHA256SUMS"
run 2 "${D}/app.tar"
rm "${D}/SHA256SUMS"

# --- SSH signatures ------------------------------------------------------------------------------------------------------------------
ssh-keygen -q -t ed25519 -N '' -C maker -f "${T}/maker"
ssh-keygen -q -t ed25519 -N '' -C other -f "${T}/other"
FPR="$(ssh-keygen -lf "${T}/maker.pub" | awk '{ print $2 }')"
ssh-keygen -q -Y sign -n file -f "${T}/maker" "${D}/app.tar" 2>/dev/null
run 0 "${D}/app.tar"
said "Key fingerprint: ${FPR}"
said "compare the fingerprint with the maker's own page"
run 0 --key "${T}/maker.pub" "${D}/app.tar"
run 1 --key "${T}/other.pub" "${D}/app.tar"
said "another SSH key"
cp "${D}/app.tar" "${D}/changed.tar"
echo tamper >>"${D}/changed.tar"
cp "${D}/app.tar.sig" "${D}/changed.tar.sig"
run 1 "${D}/changed.tar"
said "does NOT match"
printf -- '-----BEGIN SSH SIGNATURE-----\nnot base64 at all\n-----END SSH SIGNATURE-----\n' >"${D}/app.tar.sig"
run 2 "${D}/app.tar"
said "could not be read"
rm "${D}/app.tar.sig" "${D}/changed.tar" "${D}/changed.tar.sig"
# A signed list of checksums, with its SSH signature
echo "${SHA}  app.tar" >"${D}/SHA256SUMS"
ssh-keygen -q -Y sign -n file -f "${T}/maker" "${D}/SHA256SUMS" 2>/dev/null
run 0 "${D}/app.tar"
said "Key fingerprint: ${FPR}"
echo "${SHA}  app.tar " >>"${D}/SHA256SUMS"
run 1 "${D}/app.tar"
rm "${D}/SHA256SUMS" "${D}/SHA256SUMS.sig"

# --- GPG signatures ------------------------------------------------------------------------------------------------------------------
gpg_() { gpg --no-options --batch --quiet --pinentry-mode loopback --passphrase '' "$@"; }
gpg_ --quick-generate-key 'Maker <maker@example.invalid>' ed25519 sign never 2>/dev/null
GFPR="$(gpg_ --with-colons --list-keys | awk -F: '$1 == "fpr" { print $10; exit }')"
gpg_ --armor --export >"${T}/maker.asc"
gpg_ --armor --detach-sign --output "${D}/app.tar.asc" "${D}/app.tar"
run 0 "${D}/app.tar"
said "Key fingerprint: ${GFPR}"
said "checked by nobody"
GNUPGHOME="${T}/gpg-empty" run 2 "${D}/app.tar"
said "which this account does not have"
# The key given: checked in a folder of its own, and nothing joins the account's keys
mkdir -m 0700 "${T}/gpg-fresh"
GNUPGHOME="${T}/gpg-fresh" run 0 --key "${T}/maker.asc" "${D}/app.tar"
[[ -z "$(gpg --no-options --batch --homedir "${T}/gpg-fresh" --list-keys 2>/dev/null)" ]] || fail "the given key joined the account's keys"
# No terminal, so nothing is fetched even when asked to offer it
GNUPGHOME="${T}/gpg-empty" run 2 --fetch-key "${D}/app.tar"
said "Nobody is at a terminal"
cp "${D}/app.tar" "${D}/changed.tar"
echo tamper >>"${D}/changed.tar"
cp "${D}/app.tar.asc" "${D}/changed.tar.asc"
run 1 "${D}/changed.tar"
# A signed message of something else, put where the detached signature goes, proves nothing about the file
echo 'something else' >"${T}/message"
gpg_ --armor --sign --output "${D}/app.tar.asc" --yes "${T}/message"
run 2 "${D}/app.tar"
unsaid "matches"
gpg_ --clearsign --output "${D}/app.tar.asc" --yes "${T}/message"
run 2 "${D}/app.tar"
rm "${D}/app.tar.asc" "${D}/changed.tar" "${D}/changed.tar.asc"

# A list signed inside its own file, as Fedora's CHECKSUM files are: only the signed lines count
echo "${SHA}  app.tar" >"${T}/list"
gpg_ --clearsign --output "${D}/app-CHECKSUM" "${T}/list"
run 0 "${D}/app.tar"
said "matches the one in app-CHECKSUM"
printf '%s  app.tar\n' "$(printf 'no' | sha256sum | cut -d' ' -f1)" >"${T}/list"
rm "${D}/app-CHECKSUM"
gpg_ --clearsign --output "${D}/app-CHECKSUM" "${T}/list"
{ echo "${SHA}  app.tar"; cat "${D}/app-CHECKSUM"; } >"${T}/injected"
cp "${T}/injected" "${D}/app-CHECKSUM"
# The line before the signed part is not signed: only the signed line counts, and it says the file is another
run 1 "${D}/app.tar"
unsaid "matches the one in app-CHECKSUM"
printf '%s\n' "-----BEGIN PGP SIGNED MESSAGE-----" >"${D}/app-CHECKSUM"
echo "${SHA}  app.tar" >>"${D}/app-CHECKSUM"
run 2 "${D}/app.tar"
rm "${D}/app-CHECKSUM"

# --- Sigstore, with cosign standing in ------------------------------------------------------------------------------------------------
echo '{"verificationMaterial":{"publicKey":{"hint":"x"}},"messageSignature":{}}' >"${D}/app.tar.sigstore.json"
run 2 "${D}/app.tar"
said "with --key"
[[ ! -e "${T}/log/cosign" ]] || fail "cosign ran without a key"
printf -- '-----BEGIN PUBLIC KEY-----\nMCowBQYDK2VwAyEAGb9ECWmEzf6FQbrBZ9w7lshQhqowtrbLDFw4rXAxZuE=\n-----END PUBLIC KEY-----\n' >"${T}/cosign.pub"
run 0 --key "${T}/cosign.pub" "${D}/app.tar"
grep -qF -- '--rekor-threshold=0' "${T}/log/cosign" || fail "a key-signed file asks Sigstore"
grep -qF -- 'verify-blob --bundle' "${T}/log/cosign" || fail "cosign was not asked to verify"
grep -q 'certificate' "${T}/log/cosign" && fail "a key-signed file was checked as a keyless one"
echo 1 >"${T}/log/cosign-exit"
run 1 --key "${T}/cosign.pub" "${D}/app.tar"
rm "${T}/log/cosign-exit"
: >"${T}/log/cosign"
# Keyless: without a yes nothing is asked of Sigstore, and cosign does not run
CERT="$(openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -subj /CN=x -days 1 -keyout /dev/null \
    -addext 'subjectAltName=email:someone@example.invalid' -addext '1.3.6.1.4.1.57264.1.1=ASN1:UTF8String:https://issuer.example.invalid' \
    -outform DER 2>/dev/null | base64 -w0)"
echo "{\"verificationMaterial\":{\"certificate\":{\"rawBytes\":\"${CERT}\"}}}" >"${D}/app.tar.sigstore.json"
run 2 "${D}/app.tar"
said "someone@example.invalid"
said "tuf-repo-cdn.sigstore.dev"
[[ ! -s "${T}/log/cosign" ]] || fail "keyless checked without a yes"
echo 'not json' >"${D}/app.tar.sigstore.json"
run 2 "${D}/app.tar"
echo '[1]' >"${D}/app.tar.sigstore.json"
run 2 "${D}/app.tar"
rm "${D}/app.tar.sigstore.json"

# --- minisign and signify, from the tools container ----------------------------------------------------------------------------------
# A signature and a key that agree on their key number, made of bytes: what is checked here is what the container is asked
python3 -I - "${T}" <<'PY'
import base64, sys
t = sys.argv[1]
number = bytes(range(8))
sig = base64.b64encode(b"ED" + number + bytes(64)).decode()
key = base64.b64encode(b"Ed" + number + bytes(32)).decode()
open(t + "/d/app.tar.minisig", "w").write(f"untrusted comment: signature\n{sig}\ntrusted comment: t\n{base64.b64encode(bytes(64)).decode()}\n")
open(t + "/mini.pub", "w").write(f"untrusted comment: key\n{key}\n")
PY
run 2 "${D}/app.tar"
said "--key"
run 0 --key "${T}/mini.pub" "${D}/app.tar"
grep -qF -- "run --ro ${D}/app.tar --ro " "${T}/log/tools" || fail "the file is not given read-only: $(cat "${T}/log/tools")"
grep -qF -- '-- minisign -V -m /in/app.tar -x /in/signature -p /in/key.pub' "${T}/log/tools" || fail "minisign's arguments: $(cat "${T}/log/tools")"
echo 1 >"${T}/log/tools-exit"
run 1 --key "${T}/mini.pub" "${D}/app.tar"
echo 125 >"${T}/log/tools-exit"
run 2 --key "${T}/mini.pub" "${D}/app.tar"
rm "${T}/log/tools-exit"
AMETHYSTORA_VERIFY_TOOLS="${T}/none" run 2 --key "${T}/mini.pub" "${D}/app.tar"
said "tools container"
sed 's/^RWQ.*/RWQBBBBBBBBAAAA/' "${T}/mini.pub" >"${T}/wrong.pub"
printf 'untrusted comment: key\n%s\n' "$(python3 -c 'import base64;print(base64.b64encode(b"Ed"+bytes(8)+bytes(32)).decode())')" >"${T}/wrong.pub"
run 1 --key "${T}/wrong.pub" "${D}/app.tar"
rm "${D}/app.tar.minisig"

# --- GitHub --------------------------------------------------------------------------------------------------------------------------
cat >"${T}/bin/gh" <<EOF
#!/usr/bin/bash
echo "\$*" >>"${T}/log/gh"
EOF
chmod +x "${T}/bin/gh"
run 2 --repo maker/app "${D}/app.tar"
said "Ask GitHub"
[[ ! -e "${T}/log/gh" ]] || fail "GitHub was asked without a yes"

# A failed check wins over a passed one
echo "${SHA}  app.tar" >"${D}/app.tar.sha256"
run 1 --sha256 "$(printf 'x' | sha256sum | cut -d' ' -f1)" "${D}/app.tar"
rm "${D}/app.tar.sha256"
# A name with control characters is printed without them
cp "${D}/app.tar" "${D}/$(printf 'bad\x1b[31m.tar')"
run 2 "${D}/$(printf 'bad\x1b[31m.tar')"
if grep -q $'\x1b' "${T}/out"; then fail "an escape reached the terminal"; fi

echo "test-sec-verify: checksums, SSH and GPG signatures, the signed lists, Sigstore and minisign by stand-in, and nothing sent unasked"
