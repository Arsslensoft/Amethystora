#!/usr/bin/bash
# The checks of proxies (NET_PROXY), added certificate authorities (NET_TRUST) and switched-off certificate and host-key
# checks (NET_CHECKS): their reader modes against a planted home, run as that account as the watcher runs them, their
# machine half against a stand-in tree, and the fix. What they read the account wrote: nothing of it runs, no link is
# followed, and no login in a proxy's address is ever printed. Nothing here writes outside a temporary folder.

set -euo pipefail

READER=/usr/libexec/amethystora-security-reader
CONFIG=/usr/libexec/amethystora-net-config
T="$(realpath "$(mktemp -d)")"
trap 'rm -rf "${T}"' EXIT
chmod 0755 "${T}"
fail() { echo "test-net-config: $*" >&2; exit 1; }
H="${T}/home"
as_account() {
    setpriv --reuid=4600 --regid=4600 --clear-groups -- /usr/bin/env -i HOME="${H}" USER=bob PATH=/usr/bin:/usr/sbin \
        LANG=C.UTF-8 "$@"
}
read_mode() { as_account "${READER}" "$1"; }
has() { grep -qF -- "$2" <<<"$1" || fail "$3 did not find \"$2\": $1"; }
hasnt() { if grep -qF -- "$2" <<<"$1"; then fail "$3 printed \"$2\": $1"; fi; }
valid() { jq -se 'all(.[]; (.id | type == "string") and (.text | type == "string") and (.level | IN("critical", "normal", "quiet"))
    and (.text | test("[\u0000-\u001f]") | not))' <<<"$1" >/dev/null || fail "$2 printed a line of the wrong shape: $1"; }

mkdir -p "${H}/.ssh" "${H}/.config/pip" "${H}/.config/containers" "${H}/.config/go" "${H}/.config/uv" \
    "${H}/.config/composer" "${H}/.kube" "${H}/.m2" "${H}/.local/share/applications" "${H}/.docker" \
    "${H}/.config/mozilla/firefox/abc.default" "${H}/.config/environment.d"

# --- Switched-off checks ------------------------------------------------------------------------------------

printf '[core]\n\tfsmonitor = touch %s/ran\n[http]\n\tsslVerify = false\n[http "https://user:SECRETPASS@host.example/"]\n\tsslVerify = false\n' "${T}" >"${H}/.gitconfig"
printf 'strict-ssl=false\nhttps-proxy=http://bob:SECRETPASS@proxy.example:3128\n' >"${H}/.npmrc"
printf '[global]\ntrusted-host = pypi.example\nproxy = http://bob:SECRETPASS@pip.example:8080\n' >"${H}/.config/pip/pip.conf"
printf -- '-x http://bob:SECRETPASS@curl.example:80\ninsecure\ncacert = %s/own-ca.pem\n' "${H}" >"${H}/.curlrc"
printf 'export NODE_TLS_REJECT_UNAUTHORIZED=0\nexport http_proxy="http://bob:SECRETPASS@env.example:3128/"\nexport GOSUMDB=off\ntouch %s/ran-shell\n# GIT_SSL_NO_VERIFY=1\n' "${T}" >"${H}/.bashrc"
printf 'Host *\n  StrictHostKeyChecking no\nHost one.example\n  UserKnownHostsFile /dev/null\nHost two\n  StrictHostKeyChecking accept-new\n' >"${H}/.ssh/config"
printf '[[registry]]\nlocation = "reg.example:5000"\ninsecure = true\n' >"${H}/.config/containers/registries.conf"
printf 'allow-insecure-host = ["uv.example"]\n' >"${H}/.config/uv/uv.toml"
echo '{"config": {"disable-tls": true, "secure-http": false}}' >"${H}/.config/composer/config.json"
printf 'clusters:\n- cluster:\n    insecure-skip-tls-verify: true\n' >"${H}/.kube/config"
printf '<settings><properties><aether.transport.https.securityMode>insecure</aether.transport.https.securityMode></properties></settings>\n' >"${H}/.m2/settings.xml"
printf 'enableStrictSsl: false\n' >"${H}/.yarnrc.yml"
printf 'ssl_verify: false\n' >"${H}/.condarc"
printf ':ssl_verify_mode: 0\n' >"${H}/.gemrc"
printf '{"insecure-registries": ["docker.example"]}' >"${H}/.config/docker-daemon.unused"
printf 'GOINSECURE=go.example\n' >"${H}/.config/go/env"
chown -R 4600:4600 "${H}"

OUT="$(read_mode net-checks)" || fail "net-checks failed"
[[ ! -e "${T}/ran" && ! -e "${T}/ran-shell" ]] || fail "reading the settings ran one"
valid "${OUT}" net-checks
for want in 'tells git not to check certificates for every address' 'tells git not to check certificates for https://***@host.example/' \
    'tells npm to skip a check' 'tells pip to skip a check' 'tells curl to skip a check' 'sets NODE_TLS_REJECT_UNAUTHORIZED=0' \
    'sets GOSUMDB=off' 'lets SSH connect to a host' "makes SSH forget every host's key" 'reg.example:5000' 'uv.example' \
    'tells Composer not to use TLS' 'for a cluster' 'tells Maven' 'tells Yarn' 'tells conda' 'tells RubyGems' 'tells Go to skip'; do
    has "${OUT}" "${want}" net-checks
done
hasnt "${OUT}" SECRETPASS net-checks
hasnt "${OUT}" GIT_SSL_NO_VERIFY net-checks
jq -se '[.[] | select(.text | test("for https://"))] | .[0].level == "quiet"' <<<"${OUT}" >/dev/null || fail "a scoped git setting is not quiet"
jq -se 'any(.[]; (.text | test("\\.ssh/config lets SSH")) and .level == "normal") and any(.[]; (.text | test("forget every")) and .level == "quiet")' \
    <<<"${OUT}" >/dev/null || fail "Host * is not unscoped, or a host's block not scoped"
[[ "$(jq -r .id <<<"${OUT}")" == "$(read_mode net-checks | jq -r .id)" ]] || fail "net-checks' ids are not stable"
jq -se '(map(.id) | unique | length) == length' <<<"${OUT}" >/dev/null || fail "two findings have one id"

# The fix runs the tool's own unset, and only for a finding that has one
ID="$(jq -r 'select(.text | test("git not to check certificates for every address")) | .id | split(":")[1]' <<<"${OUT}")"
as_account "${CONFIG}" fix "${ID}" >/dev/null || fail "fix did not run"
! as_account git config --file "${H}/.gitconfig" http.sslVerify >/dev/null || fail "fix left http.sslVerify"
as_account git config --file "${H}/.gitconfig" core.fsmonitor >/dev/null || fail "fix removed another setting"
BASHRC="$(sha256sum "${H}/.bashrc")"
ID="$(jq -r 'select(.text | test("NODE_TLS")) | .id | split(":")[1]' <<<"${OUT}")"
FIXED="$(as_account "${CONFIG}" fix "${ID}" || true)"
has "${FIXED}" "remove the line yourself" fix
[[ "$(sha256sum "${H}/.bashrc")" == "${BASHRC}" ]] || fail "fix edited a start-up file"
! as_account "${CONFIG}" fix 'x;touch' >/dev/null 2>&1 || fail "fix took an id that is not one"

# --- Proxies ------------------------------------------------------------------------------------------------

printf 'http_proxy = http://bob:SECRETPASS@wget.example:1\n' >"${H}/.wgetrc"
printf '{"proxies": {"default": {"httpProxy": "http://bob:SECRETPASS@docker.example:2"}}}' >"${H}/.docker/config.json"
printf '[engine]\nenv = ["https_proxy=http://bob:SECRETPASS@podman.example:3"]\n' >"${H}/.config/containers/containers.conf"
printf 'user_pref("network.proxy.type", 1);\nuser_pref("network.proxy.http", "fox.example");\nuser_pref("network.proxy.http_port", 4);\n' \
    >"${H}/.config/mozilla/firefox/abc.default/prefs.js"
printf '[Desktop Entry]\nExec=chromium --proxy-server=http://launch.example:5 %%u\n' >"${H}/.local/share/applications/x.desktop"
printf 'all_proxy=socks5://pac.example:6\n' >"${H}/.config/environment.d/x.conf"
chown -R 4600:4600 "${H}"
OUT="$(read_mode net-proxy)" || fail "net-proxy failed"
valid "${OUT}" net-proxy
for want in env.example npm pip.example curl.example wget.example docker.example podman.example fox.example launch.example pac.example; do
    has "${OUT}" "${want}" net-proxy
done
hasnt "${OUT}" SECRETPASS net-proxy
jq -se 'all(.[]; .tactic == "Command and Control") and all(.[]; .allow | startswith("'"${H}"'/"))' <<<"${OUT}" >/dev/null ||
    fail "net-proxy's tactics or entries: ${OUT}"

# --- A link, a long file, a pipe and garbage are never read through, never block and are said -----------------

H="${T}/home2"
mkdir -p "${H}/.config/pip" "${H}/.ssh" "${H}/.pki/nssdb" "${H}/real"
echo 'strict-ssl=false # LINKTARGET' >"${H}/real/npmrc"
ln -s real/npmrc "${H}/.npmrc"
ln -s /etc/shadow "${H}/.curlrc"
ln -s "${H}/real" "${H}/.config/uv"
mkfifo "${H}/.wgetrc"
head -c 2000000 /dev/zero | tr '\0' '#' >"${H}/.bashrc"
head -c 100000 /dev/urandom >"${H}/.config/pip/pip.conf"
printf '\x1b[31mfoo\nstrict-ssl=false\x1b]0;x\x07\n' >"${H}/.profile"
echo 'not a database' >"${H}/.pki/nssdb/cert9.db"
chown -R 4600:4600 "${H}"
chown -h 4600:4600 "${H}/.npmrc" "${H}/.curlrc" "${H}/.config/uv"
for mode in net-checks net-proxy net-trust; do
    OUT="$(timeout 20 setpriv --reuid=4600 --regid=4600 --clear-groups -- /usr/bin/env -i HOME="${H}" USER=bob \
        PATH=/usr/bin:/usr/sbin LANG=C.UTF-8 "${READER}" "${mode}")" || fail "${mode} failed or hung on a hostile home"
    valid "${OUT}" "${mode}"
    hasnt "${OUT}" LINKTARGET "${mode}"
    hasnt "${OUT}" 'root:' "${mode}"
done
OUT="$(read_mode net-checks)"
has "${OUT}" '.npmrc is a link' net-checks
has "${OUT}" '.curlrc is a link' net-checks
has "${OUT}" 'too long' net-checks
has "${OUT}" 'not a plain file' net-checks
has "$(read_mode net-trust)" 'could not be read as a certificate store' net-trust

# --- Certificate authorities --------------------------------------------------------------------------------

H="${T}/home3"
mkdir -p "${H}/.pki/nssdb" "${H}/.config/mozilla/firefox/p.default" "${T}/ca"
openssl req -x509 -newkey rsa:2048 -nodes -days 2 -keyout "${T}/ca/k" -out "${T}/ca/ca.pem" -subj '/CN=Planted Authority/O=Mallory' \
    -addext basicConstraints=critical,CA:TRUE 2>/dev/null
openssl req -x509 -newkey rsa:2048 -nodes -days 2 -keyout "${T}/ca/k2" -out "${T}/ca/peer.pem" -subj '/CN=Just A Peer' 2>/dev/null
for db in "${H}/.pki/nssdb" "${H}/.config/mozilla/firefox/p.default"; do
    certutil -N --empty-password -d "sql:${db}"
    certutil -A -d "sql:${db}" -n planted -t "C,," -a -i "${T}/ca/ca.pem"
    certutil -A -d "sql:${db}" -n peer -t "P,," -a -i "${T}/ca/peer.pem"
done
# One of the image's own roots, trusted again by the account: not an addition
awk '/BEGIN CERTIFICATE/{f=1} f{print} /END CERTIFICATE/{exit}' /usr/share/pki/ca-trust-source/ca-bundle.trust.p11-kit >"${T}/ca/builtin.pem"
certutil -A -d "sql:${H}/.pki/nssdb" -n builtin -t "C,," -a -i "${T}/ca/builtin.pem"
chown -R 4600:4600 "${H}"
BEFORE="$(find "${H}" -type f -exec sha256sum {} + | sort)"
OUT="$(read_mode net-trust)" || fail "net-trust failed"
[[ "$(find "${H}" -type f -exec sha256sum {} + | sort)" == "${BEFORE}" ]] || fail "reading a store changed it"
valid "${OUT}" net-trust
has "${OUT}" 'CN=Planted Authority' net-trust
has "${OUT}" 'O=Mallory' net-trust
hasnt "${OUT}" 'Just A Peer' net-trust
[[ "$(jq -s length <<<"${OUT}")" -eq 2 ]] || fail "net-trust did not find the authority once in each store, or listed a built-in one: ${OUT}"
FINGERPRINT="$(openssl x509 -in "${T}/ca/ca.pem" -outform der | sha256sum | cut -d' ' -f1)"
jq -se 'all(.[]; .allow == "'"${FINGERPRINT}"'" and .tactic == "Defense Impairment")' <<<"${OUT}" >/dev/null || fail "net-trust's entries: ${OUT}"

# --- The machine's half, against a stand-in tree ------------------------------------------------------------

R="${T}/root"
mkdir -p "${R}/etc/pki/ca-trust/source/anchors" "${R}/usr/share/pki/ca-trust-source" "${R}/usr/share/amethystora/trust.d" \
    "${R}/etc/environment.d" "${R}/usr/etc/environment.d" "${R}/etc/dnf" "${R}/etc/yum.repos.d" "${R}/etc/docker" \
    "${R}/var/lib/flatpak/repo" "${R}/etc/ssh/ssh_config.d" "${R}/etc/profile.d" "${R}/etc/firefox/policies"
cp /usr/share/pki/ca-trust-source/ca-bundle.trust.p11-kit "${R}/usr/share/pki/ca-trust-source/"
cp "${T}/ca/ca.pem" "${R}/etc/pki/ca-trust/source/anchors/corp.pem"
cp "${T}/ca/builtin.pem" "${R}/etc/pki/ca-trust/source/anchors/builtin.pem"
printf '[main]\nsslverify=0\nproxy=http://bob:SECRETPASS@dnf.example:7\n' >"${R}/etc/dnf/dnf.conf"
printf '[third]\nbaseurl=https://x.example\nenabled=1\ngpgcheck=0\n[off]\nenabled=0\ngpgcheck=0\n' >"${R}/etc/yum.repos.d/third.repo"
printf '[remote "evil"]\nurl=https://evil.example\ngpg-verify=false\n' >"${R}/var/lib/flatpak/repo/config"
printf '{"insecure-registries": ["dockerd.example"], "proxies": {"http-proxy": "http://dockerd-proxy.example:8"}}' >"${R}/etc/docker/daemon.json"
printf 'Host *\n  StrictHostKeyChecking off\n' >"${R}/etc/ssh/ssh_config.d/99-x.conf"
# The image's own file is expected, and so is the proxy its organisation declared
printf 'http_proxy=http://corp.example:3128\n' >"${R}/usr/etc/environment.d/60-image-proxy.conf"
cp "${R}/usr/etc/environment.d/60-image-proxy.conf" "${R}/etc/environment.d/60-image-proxy.conf"
printf 'export https_proxy=http://corp.example:3128\nexport ftp_proxy=http://other.example:9\n' >"${R}/etc/profile.d/x.sh"
machine() { AMETHYSTORA_NET_ROOT="${R}" "${CONFIG}" machine "$1"; }
OUT="$(machine net-proxy,net-trust,net-checks)" || fail "the machine's half failed"
jq -se 'all(.[]; .mode | IN("net-proxy", "net-trust", "net-checks"))' <<<"${OUT}" >/dev/null || fail "a finding names no mode: ${OUT}"
[[ "$(jq -sc '[.[] | select(.done == "yes") | .mode]' <<<"${OUT}")" == '["net-proxy","net-trust","net-checks"]' ]] || fail "a mode did not say it finished"
for want in 'CN=Planted Authority' 'skips certificate checks in the package settings [main]' 'package settings [third]' \
    'keeps the Flatpak remote evil' 'dockerd.example' 'dockerd-proxy.example' 'dnf.example' 'other.example' 'lets SSH connect'; do
    has "${OUT}" "${want}" machine
done
hasnt "${OUT}" corp.example machine
hasnt "${OUT}" '[off]' machine
hasnt "${OUT}" SECRETPASS machine
[[ "$(jq -sr '[.[] | select(.mode == "net-trust" and .id)] | length' <<<"${OUT}")" -eq 1 ]] || fail "a built-in root was listed as added: ${OUT}"
# An authority the image's organisation declares is expected
echo "${FINGERPRINT}" >"${R}/usr/share/amethystora/trust.d/policy"
[[ -z "$(machine net-trust | jq -c 'select(.id)')" ]] || fail "a declared authority was listed"

# The lists, for a person, with the system's half
OUT="$(AMETHYSTORA_NET_ROOT="${R}" as_account "${CONFIG}" list net-checks)" || true
has "$("${CONFIG}" list net-trust)" 'certificate authorities' list
! "${CONFIG}" machine nothing >/dev/null 2>&1 || fail "machine took a mode that is not one"

# A link into the image or to nothing is how systemd ships settings and how one is masked: nothing to say. One that
# leads elsewhere, through the image's /usr/tmp too, is said
LINKS="${T}/links"
install -d -o 4600 "${LINKS}" "${LINKS}/.config" "${LINKS}/.config/pip"
ln -s /usr/lib/os-release "${LINKS}/.npmrc"
ln -s /dev/null "${LINKS}/.curlrc"
ln -s /usr/tmp/evil "${LINKS}/.wgetrc"
OUT="$(setpriv --reuid=4600 --regid=4600 --clear-groups env -i HOME="${LINKS}" /usr/libexec/amethystora-security-reader net-proxy)"
hasnt "${OUT}" '.npmrc' "a link into the image"
hasnt "${OUT}" '.curlrc' "a link to /dev/null"
has "${OUT}" '.wgetrc is a link' "a link out through /usr/tmp"

# $HOME and ~ are put in, nothing else is: what only a shell could work out is said as such, never left out or run
VARS="${T}/variables"
install -d -o 4600 "${VARS}"
cat >"${VARS}/.profile" <<EOF
export NODE_EXTRA_CA_CERTS="\$HOME/.x/ca.pem"
export SSL_CERT_FILE=~/y.pem
export REQUESTS_CA_BUNDLE="\${HOME}/own.pem"
export CURL_CA_BUNDLE="\$(touch ${VARS}/ran)/ca.pem"
export GIT_SSL_CAINFO="/etc/pki/../..${VARS}/z.pem"
export https_proxy="\$CORP_PROXY"
export NODE_TLS_REJECT_UNAUTHORIZED=\$INSECURE
export MAVEN_OPTS="\$MAVEN_OPTS -Xmx1g"
EOF
vars_of() { setpriv --reuid=4600 --regid=4600 --clear-groups env -i HOME="${VARS}" /usr/libexec/amethystora-security-reader "$1"; }
OUT="$(vars_of net-trust)"
has "${OUT}" 'trust the authorities in ~/.x/ca.pem (NODE_EXTRA_CA_CERTS' '$HOME in a CA variable'
has "${OUT}" 'trust the authorities in ~/y.pem (SSL_CERT_FILE' '~ in a CA variable'
has "${OUT}" 'trust the authorities in ~/own.pem (REQUESTS_CA_BUNDLE' '${HOME} in a CA variable'
has "${OUT}" 'which cannot be worked out without running it (CURL_CA_BUNDLE' 'a CA variable only a shell knows'
has "${OUT}" 'z.pem (GIT_SSL_CAINFO' 'a path that only begins like the system'
has "$(vars_of net-proxy)" 'sets https_proxy to $CORP_PROXY, which cannot be worked out' 'a proxy from a variable'
OUT="$(vars_of net-checks)"
has "${OUT}" 'NODE_TLS_REJECT_UNAUTHORIZED=$INSECURE, which cannot be worked out' 'a check switched by a variable'
hasnt "${OUT}" 'MAVEN_OPTS' 'options that only add to themselves'
[[ ! -e "${VARS}/ran" ]] || fail "a variable's command ran"

# --- The saved networks and the network check ---------------------------------------------------------------

openssl req -x509 -newkey rsa:2048 -nodes -days 2 -keyout "${T}/ca/ca.key" -out "${T}/ca/root.pem" -subj '/CN=Test root' \
    -addext basicConstraints=critical,CA:TRUE 2>/dev/null
openssl req -newkey rsa:2048 -nodes -keyout "${T}/ca/server.key" -out "${T}/ca/server.csr" -subj '/CN=localhost' 2>/dev/null
openssl x509 -req -in "${T}/ca/server.csr" -CA "${T}/ca/root.pem" -CAkey "${T}/ca/ca.key" -CAcreateserial -days 2 \
    -extfile <(printf 'subjectAltName=DNS:localhost\nextendedKeyUsage=serverAuth\n') -out "${T}/ca/server.pem" 2>/dev/null
cp "${T}/ca/root.pem" "${T}/ca/ca.pem"
python3 -I "$(dirname "${BASH_SOURCE[0]}")/test-net-check.py" "${T}/ca" || fail "the network check's tests failed"

# The report: each group of saved networks by what `amethystora-wifi report` says, names to the person only
cp -a /usr/libexec/amethystora-wifi "${T}/wifi.saved"
trap 'cp -a "${T}/wifi.saved" /usr/libexec/amethystora-wifi; rm -rf "${T}"' EXIT
printf '#!/usr/bin/bash\necho '\''{"available": true, "open": ["CANARY-CAFE"], "unchecked": [], "wep": [], "hidden": ["h"]}'\''\n' \
    >/usr/libexec/amethystora-wifi
REPORT="$(as_account /usr/libexec/amethystora-security-status --json)"
jq -e 'any(.checks[]; .id == "wifi-profiles" and .state == "check" and (.details | index("CANARY-CAFE")))' <<<"${REPORT}" >/dev/null ||
    fail "the report does not name an open network to the person"
REPORT="$(/usr/libexec/amethystora-security-status --json)"
jq -e 'any(.checks[]; .id == "wifi-profiles" and .state == "check")' <<<"${REPORT}" >/dev/null || fail "root's report misses it"
hasnt "$(jq -c '.checks[] | select(.id == "wifi-profiles")' <<<"${REPORT}")" CANARY-CAFE "root's report"
cp -a "${T}/wifi.saved" /usr/libexec/amethystora-wifi

echo "test-net-config: proxies, authorities and switched-off checks are found, and nothing of what is read runs"
