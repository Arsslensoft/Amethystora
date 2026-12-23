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
# yes_run WANTED-CODE ARGS...: the same at a terminal, where every question is answered yes
yes_run() {
    local want="$1" got=0
    shift
    python3 - "${HELPER}" "$@" >"${T}/out" 2>&1 <<'PY' || got=$?
import os, pty, sys
pid, terminal = pty.fork()
if pid == 0:
    os.execvp("python3", ["python3", "-I", *sys.argv[1:]])
seen, answered = b"", 0
while True:
    try:
        chunk = os.read(terminal, 4096)
    except OSError:
        break
    if not chunk:
        break
    seen += chunk
    while seen.count(b"[y/N]") > answered:
        os.write(terminal, b"y\n")
        answered += 1
sys.stdout.write(seen.decode("utf-8", "replace"))
sys.exit(os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1]))
PY
    [[ "${got}" == "${want}" ]] || fail "exit ${got}, not ${want}, at a terminal for: $*"
}

# Stand-ins: a fetch that has cosign already, and the tools container unless log/no-tools is there; a tools container that records
# what it was asked and, as the real one does, ends with 3 where it was never fetched; and no gh until a case adds it. Each prints
# the words in its -err file, so that a case can say what the real program says
cat >"${T}/bin/fetch" <<EOF
#!/usr/bin/bash
echo "\$*" >>"${T}/log/fetch"
case "\$*" in
    "--path cosign") echo "${T}/bin/cosign" ;;
    "--path tools") [[ ! -e "${T}/log/no-tools" ]] && echo "registry.example.invalid/tools@sha256:\$(printf '0%.0s' {1..64})" ;;
    "container tools")
        code="\$(cat "${T}/log/fetch-exit" 2>/dev/null || echo 1)"
        [[ "\${code}" == 0 ]] && rm -f "${T}/log/no-tools"
        exit "\${code}" ;;
    *) exit 1 ;;
esac
EOF
cat >"${T}/bin/cosign" <<EOF
#!/usr/bin/bash
printf '%s\n' "\$*" >>"${T}/log/cosign"
cat "${T}/log/cosign-err" >&2 2>/dev/null
exit "\$(cat "${T}/log/cosign-exit" 2>/dev/null || echo 0)"
EOF
cat >"${T}/bin/tools" <<EOF
#!/usr/bin/bash
[[ -e "${T}/log/no-tools" ]] && exit 3
printf '%s\n' "\$*" >>"${T}/log/tools"
cat "${T}/log/tools-err" >&2 2>/dev/null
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
rm "${D}/changed.tar.sig"
# ssh-keygen that stops for another reason has checked nothing
ssh-keygen -q -Y sign -n file -f "${T}/maker" "${D}/changed.tar" 2>/dev/null
printf '#!/usr/bin/bash\necho "Could not read the signature" >&2\nexit 255\n' >"${T}/bin/ssh-keygen"
chmod +x "${T}/bin/ssh-keygen"
run 2 "${D}/changed.tar"
said "could not be checked"
unsaid "does NOT match"
rm "${T}/bin/ssh-keygen" "${D}/app.tar.sig" "${D}/changed.tar" "${D}/changed.tar.sig"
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
for said_by_cosign in "failed to verify signature: could not verify message: invalid signature when validating ASN.1 encoded signature" \
    "failed to verify signature: could not verify message: crypto/rsa: verification error" "failed to verify signature" \
    "invalid signature when validating ASN.1 encoded signature"; do
    echo "Error: ${said_by_cosign}" >"${T}/log/cosign-err"
    run 1 --key "${T}/cosign.pub" "${D}/app.tar"
    said "does NOT match"
done
# Any other way cosign stops has checked nothing
for said_by_cosign in "loading verifier from key opts: loading public key: PEM decoding failed" \
    "ecdsa: Invalid IEEE_P1363 encoded bytes" "failed to verify signature: could not verify message: context deadline exceeded" ""; do
    echo "Error: ${said_by_cosign}" >"${T}/log/cosign-err"
    run 2 --key "${T}/cosign.pub" "${D}/app.tar"
    said "could not be checked"
    unsaid "does NOT match"
done
rm "${T}/log/cosign-exit" "${T}/log/cosign-err"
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
# With a yes: no network is not a bad signature, another signer is a failure
echo 1 >"${T}/log/cosign-exit"
echo 'Error: getting trusted root: Get "https://tuf-repo-cdn.sigstore.dev": dial tcp: no route to host' >"${T}/log/cosign-err"
yes_run 2 "${D}/app.tar"
said "could not be checked"
unsaid "does NOT check out"
echo 'Error: failed to verify certificate identity: no matching CertificateIdentity found' >"${T}/log/cosign-err"
yes_run 1 "${D}/app.tar"
said "does NOT check out"
rm "${T}/log/cosign-exit" "${T}/log/cosign-err"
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
echo 'Signature verification failed' >"${T}/log/tools-err"
run 1 --key "${T}/mini.pub" "${D}/app.tar"
said "does NOT match"
echo 'Comment signature verification failed' >"${T}/log/tools-err"
run 1 --key "${T}/mini.pub" "${D}/app.tar"
# The tools container that stops for another reason has checked nothing
for code in 1 2 3 125 127; do
    echo "${code}" >"${T}/log/tools-exit"
    echo 'Error: something else went wrong' >"${T}/log/tools-err"
    run 2 --key "${T}/mini.pub" "${D}/app.tar"
    said "could not be checked"
    unsaid "does NOT match"
done
rm "${T}/log/tools-exit" "${T}/log/tools-err"
# No container yet: it is fetched before the check, on the terminal; refused or failed, nothing is checked and nothing runs
: >"${T}/log/no-tools"
: >"${T}/log/tools"
echo 3 >"${T}/log/fetch-exit"
run 2 --key "${T}/mini.pub" "${D}/app.tar"
said "was not fetched"
unsaid "does NOT match"
echo 1 >"${T}/log/fetch-exit"
run 2 --key "${T}/mini.pub" "${D}/app.tar"
said "could not be fetched"
unsaid "does NOT match"
[[ ! -s "${T}/log/tools" ]] || fail "the tools container was run although it was not fetched"
echo 0 >"${T}/log/fetch-exit"
run 0 --key "${T}/mini.pub" "${D}/app.tar"
grep -qx 'container tools' "${T}/log/fetch" || fail "the tools container was not fetched first"
rm "${T}/log/fetch-exit"
AMETHYSTORA_VERIFY_TOOLS="${T}/none" run 2 --key "${T}/mini.pub" "${D}/app.tar"
said "tools container"
sed 's/^RWQ.*/RWQBBBBBBBBAAAA/' "${T}/mini.pub" >"${T}/wrong.pub"
printf 'untrusted comment: key\n%s\n' "$(python3 -c 'import base64;print(base64.b64encode(b"Ed"+bytes(8)+bytes(32)).decode())')" >"${T}/wrong.pub"
run 1 --key "${T}/wrong.pub" "${D}/app.tar"
# The same key only lying in the folder judges nothing, and a key or a signature that cannot be read neither
cp "${T}/wrong.pub" "${D}/minisign.pub"
run 2 "${D}/app.tar"
unsaid "another key than the one given"
rm "${D}/minisign.pub"
echo 'not a key' >"${T}/junk.pub"
run 2 --key "${T}/junk.pub" "${D}/app.tar"
printf 'untrusted comment: signature\n!!\ntrusted comment: t\nx\n' >"${D}/app.tar.minisig"
run 2 --key "${T}/mini.pub" "${D}/app.tar"
said "could not be read"
rm "${D}/app.tar.minisig"
# signify's words, for its two-line signature
python3 -I - "${T}" <<'PY'
import base64, sys
t = sys.argv[1]
open(t + "/d/app.tar.sig", "w").write("untrusted comment: signature\n" + base64.b64encode(b"Ed" + bytes(range(8)) + bytes(64)).decode() + "\n")
PY
echo 1 >"${T}/log/tools-exit"
echo 'signify: signature verification failed' >"${T}/log/tools-err"
run 1 --key "${T}/mini.pub" "${D}/app.tar"
echo "signify: can't open /in/key.pub for reading" >"${T}/log/tools-err"
run 2 --key "${T}/mini.pub" "${D}/app.tar"
rm "${D}/app.tar.sig" "${T}/log/tools-exit" "${T}/log/tools-err"

# --- GitHub --------------------------------------------------------------------------------------------------------------------------
cat >"${T}/bin/gh" <<EOF
#!/usr/bin/bash
echo "\$*" >>"${T}/log/gh"
EOF
chmod +x "${T}/bin/gh"
run 2 --repo maker/app "${D}/app.tar"
said "Ask GitHub"
[[ ! -e "${T}/log/gh" ]] || fail "GitHub was asked without a yes"
# With a yes: an attestation GitHub finds bad fails; none found, or no way to ask, says nothing about the file
printf '#!/usr/bin/bash\ncat "%s" >&2\nexit 1\n' "${T}/log/gh-err" >"${T}/bin/gh"
for said_by_gh in "Sigstore verification failed" "Policy verification failed" 'Error: verifying with issuer "sigstore.dev": failed to verify signature: x'; do
    echo "${said_by_gh}" >"${T}/log/gh-err"
    yes_run 1 --repo maker/app "${D}/app.tar"
    said "did not confirm"
done
for said_by_gh in "no attestations found for subject" "To get started with GitHub CLI, please run: gh auth login" "error connecting to api.github.com"; do
    echo "${said_by_gh}" >"${T}/log/gh-err"
    yes_run 2 --repo maker/app "${D}/app.tar"
    said "it may publish no attestation"
done

# A failed check wins over a passed one
echo "${SHA}  app.tar" >"${D}/app.tar.sha256"
run 1 --sha256 "$(printf 'x' | sha256sum | cut -d' ' -f1)" "${D}/app.tar"
rm "${D}/app.tar.sha256"
# --- What is beside a download may be packed far larger than it is ----------------------------------------------------------------
gpg_ --detach-sign --output "${T}/one.sig" "${D}/app.tar"
python3 -I - "${T}" <<'PY'
import sys, zlib
t = sys.argv[1]
# A compressed packet of a literal message of 16 MiB of zeros, and one of one signature twenty thousand times over
body = b"b\x00\x00\x00\x00\x00"
size = 16 << 20
packet = bytes([0xCB, 0xFF]) + (size + len(body)).to_bytes(4, "big") + body + bytes(size)
open(t + "/bomb.pgp", "wb").write(bytes([0xA3, 2]) + zlib.compress(packet, 9))
open(t + "/many.sig", "wb").write(bytes([0xA3, 2]) + zlib.compress(open(t + "/one.sig", "rb").read() * 20000, 9))
PY
# A list that names the file, carries the words of a signed message where gpg does not read them, and holds the packed message
{
    echo "${SHA}  app.tar"
    echo 'x -----BEGIN PGP SIGNED MESSAGE-----'
    gpg_ --enarmor <"${T}/bomb.pgp" | sed 's/ARMORED FILE/MESSAGE/'
} >"${D}/SHA256SUMS"
# gpg as it is, keeping the size of what it was told to write
cat >"${T}/bin/gpg" <<EOF
#!/usr/bin/bash
"$(command -v gpg)" "\$@"
code=\$?
previous=""
for argument in "\$@"; do
    [[ "\${previous}" == --output && -e "\${argument}" ]] && stat -c %s "\${argument}" >>"${T}/log/written"
    previous="\${argument}"
done
exit "\${code}"
EOF
chmod +x "${T}/bin/gpg"
: >"${T}/log/written"
run 2 "${D}/app.tar"
said "could not be read"
[[ -s "${T}/log/written" ]] || fail "gpg did not unpack the list: the case tests nothing"
while read -r size; do
    ((size <= 1048576)) || fail "gpg wrote ${size} bytes of a packed list"
done <"${T}/log/written"
rm "${T}/bin/gpg" "${D}/SHA256SUMS"
cp "${T}/many.sig" "${D}/app.tar.gpg"
run 2 "${D}/app.tar"
unsaid "matches"
said "could not be checked"
rm "${D}/app.tar.gpg"

# A name with control characters is printed without them
cp "${D}/app.tar" "${D}/$(printf 'bad\x1b[31m.tar')"
run 2 "${D}/$(printf 'bad\x1b[31m.tar')"
if grep -q $'\x1b' "${T}/out"; then fail "an escape reached the terminal"; fi

echo "test-sec-verify: checksums, SSH and GPG signatures, the signed lists, Sigstore and minisign by stand-in, and nothing sent unasked"
