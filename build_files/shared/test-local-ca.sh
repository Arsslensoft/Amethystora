#!/usr/bin/bash
# The Vault's Local Services CA and the watcher's authorities check (amethystora-local-ca), with a certificate database of this test's
# own and stand-ins for sudo and the allowlist: what is declared is the fingerprint the check itself would report, it is taken back
# when the trust is, nothing else is ever declared, and a refused administrator prompt is said.
#   bash test-local-ca.sh [LIBEXEC [NETCONF [JUSTFILE]]]
set -uo pipefail

LIBEXEC="${1:-/usr/libexec}"
NETCONF="${2:-/usr/lib/amethystora/netconf}"
JUSTFILE="${3:-/usr/share/amethystora/just/vault.just}"
HELPER="${LIBEXEC}/amethystora-local-ca"
ROOT="$(mktemp -d)"
trap 'rm -rf -- "${ROOT}"' EXIT

fail() {
    echo "test-local-ca: $*" >&2
    exit 1
}

export HOME="${ROOT}/home"
export AMETHYSTORA_LOCAL_CA_ALLOW="${ROOT}/allow"
export AMETHYSTORA_LOCAL_CA_SUDO="${ROOT}/sudo"
export LIST="${ROOT}/net-trust" CALLS="${ROOT}/calls"
mkdir -p "${HOME}/.pki/nssdb"
: >"${LIST}"
: >"${CALLS}"

# The stand-ins' own lines: nothing is expanded here
# shellcheck disable=SC2016
printf '%s\n' '#!/usr/bin/bash' \
    '[[ "$2" == net-trust ]] || exit 64' \
    'case "$1" in' \
    '    list) cat "${LIST}" ;;' \
    '    add) echo "add $3" >>"${CALLS}"; echo "$3" >>"${LIST}" ;;' \
    '    remove) echo "remove $3" >>"${CALLS}"; grep -vxF -- "$3" "${LIST}" >"${LIST}.new"; mv "${LIST}.new" "${LIST}" ;;' \
    '    *) exit 64 ;;' \
    'esac' >"${ROOT}/allow"
# shellcheck disable=SC2016
printf '%s\n' '#!/usr/bin/bash' '[[ ! -e "${CALLS}.refuse" ]] || exit 1' 'exec "$@"' >"${ROOT}/sudo"
chmod +x "${ROOT}/allow" "${ROOT}/sudo"

certificate() { # certificate FILE NAME: a certificate authority of this test's own
    openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj "/CN=$2" -addext "basicConstraints=critical,CA:TRUE" \
        -keyout "$1.key" -outform DER -out "$1" >/dev/null 2>&1 || fail "openssl made no certificate"
}
certificate "${ROOT}/one.der" "test local authority one"
certificate "${ROOT}/two.der" "test local authority two"
certificate "${ROOT}/other.der" "somebody else"
ONE="$(sha256sum "${ROOT}/one.der" | cut -d' ' -f1)"
TWO="$(sha256sum "${ROOT}/two.der" | cut -d' ' -f1)"
DB="sql:${HOME}/.pki/nssdb"
certutil -N --empty-password -d "${DB}" >/dev/null 2>&1 || fail "certutil made no database"
trust() { certutil -A -d "${DB}" -n "$1" -t "C,," -i "$2" >/dev/null 2>&1 || fail "certutil took no certificate"; }
untrust() { certutil -D -d "${DB}" -n "$1" >/dev/null 2>&1 || fail "certutil removed no certificate"; }

trust "Somebody Else CA" "${ROOT}/other.der"
[[ -z "$("${HELPER}" list)" ]] || fail "an authority under another name is listed"

# On: declared, and it is the fingerprint the watcher's own reading of the store gives
trust "Amethystora Local Services CA (${ONE:0:8})" "${ROOT}/one.der"
[[ "$("${HELPER}" list)" == "${ONE}" ]] || fail "the trusted authority is not listed: $("${HELPER}" list)"
"${HELPER}" declare >/dev/null || fail "declare after on"
[[ "$(cat "${LIST}")" == "${ONE}" ]] || fail "what is declared is not the local authority alone"
python3 -I -c 'import sys
sys.path.insert(0, sys.argv[1])
from trust import fingerprint, nss_authorities
found = {fingerprint(der) for der, _ in nss_authorities(open(sys.argv[2], "rb").read())}
sys.exit(0 if sys.argv[3] in found else 1)' "${NETCONF}" "${HOME}/.pki/nssdb/cert9.db" "${ONE}" ||
    fail "the watcher's check reads another fingerprint for it"

# Again changes nothing
: >"${CALLS}"
"${HELPER}" declare "${ONE}" >/dev/null || fail "declare again"
[[ ! -s "${CALLS}" ]] || fail "declaring again changed the list: $(cat "${CALLS}")"

# Another authority in its place (a new root): the old one is taken back
before="$("${HELPER}" list)"
untrust "Amethystora Local Services CA (${ONE:0:8})"
trust "Amethystora Local Services CA (${TWO:0:8})" "${ROOT}/two.der"
# shellcheck disable=SC2086
"${HELPER}" declare ${before} >/dev/null || fail "declare after a new authority"
[[ "$(cat "${LIST}")" == "${TWO}" ]] || fail "the old authority stays declared"

# Off: taken back, and nothing of another's is touched
ELSES="$(printf 'f%.0s' {1..64})"
echo "${ELSES}" >>"${LIST}"
before="$("${HELPER}" list)"
untrust "Amethystora Local Services CA (${TWO:0:8})"
# shellcheck disable=SC2086
"${HELPER}" declare ${before} "not a fingerprint" >/dev/null || fail "declare after off"
[[ "$(cat "${LIST}")" == "${ELSES}" ]] || fail "off does not take back exactly its own: $(cat "${LIST}")"

# No administrator: said, with the command, and nothing changed
trust "Amethystora Local Services CA (${ONE:0:8})" "${ROOT}/one.der"
touch "${CALLS}.refuse"
out="$("${HELPER}" declare)" && fail "a refused prompt is not said"
[[ "${out}" == *"ame security allow net-trust ${ONE}"* ]] || fail "the command to run is not given: ${out}"
grep -qxF "${ONE}" "${LIST}" && fail "something was declared without the prompt"

# The recipe asks for both, around the change
grep -q '/usr/libexec/amethystora-local-ca list' "${JUSTFILE}" || fail "vault.just does not note what was trusted before"
grep -q '/usr/libexec/amethystora-local-ca declare' "${JUSTFILE}" || fail "vault.just does not declare the change"


# ...and only around a change to what browsers trust: any other subcommand asks nobody for a password
recipe="${ROOT}/recipe"
sed -n '/^tls \*ARGS:$/,/^# /{/^    /s/^    //p}' "${JUSTFILE}" >"${recipe}.body"
grep -q 'run tls' "${recipe}.body" || fail "the recipe was not read"
printf '#!/usr/bin/bash\necho "$1" >>"%s"\n' "${CALLS}" >"${ROOT}/local-ca"
chmod +x "${ROOT}/local-ca"
{
    echo 'set -euo pipefail'
    echo 'gettext() { printf %s "$1"; }; run() { :; }'
    sed -e '/{{ words }}/d' -e '/gettext.sh/d' -e "s|/usr/libexec/amethystora-local-ca|${ROOT}/local-ca|g" "${recipe}.body"
} >"${recipe}"
: >"${CALLS}"
bash "${recipe}" status >/dev/null || fail "the recipe fails on another subcommand"
bash "${recipe}" trust browsers status >/dev/null || fail "the recipe fails on a question"
[[ ! -s "${CALLS}" ]] || fail "a question about tls asks for what only a change needs: $(cat "${CALLS}")"
bash "${recipe}" trust browsers on >/dev/null || fail "the recipe fails on trust browsers on"
[[ "$(tr '\n' ' ' <"${CALLS}")" == "list declare " ]] || fail "a change of trust is not told: $(cat "${CALLS}")"

echo "test-local-ca: ok"
