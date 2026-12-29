#!/usr/bin/bash
# What the tracker blocker is told to block (amethystora-dns-block-link, the shipped list, and allow, block and reset of
# amethystora-anti-fingerprint), against a stand-in /, and what its units say. The link and systemd-resolved are the VM suite's
# (tests/vm/suites/94-tracker-names.sh), and the responder's own tests are in Amethystora-Apps (apps/dns-block).
set -uo pipefail
fail() { echo "FAIL: $*" >&2; exit 1; }

LINK=/usr/libexec/amethystora-dns-block-link
HELPER=/usr/libexec/amethystora-anti-fingerprint
SHIPPED=/usr/share/amethystora/anti-fingerprint/blocklist.txt
UNITS=/usr/lib/systemd/system
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
export AMETHYSTORA_HARDENING_ROOT="${T}" AMETHYSTORA_DNS_BLOCK_ROOT="${T}" AMETHYSTORA_SECURITY_NOTES="${T}/notes"
ETC="${T}/etc/amethystora"
mkdir -p "${ETC}"
ALLOW="${ETC}/anti-fingerprint-allow.txt"
BLOCK="${ETC}/anti-fingerprint-block.txt"
domains() { "${LINK}" effective-domains; }
# Read whole: grep -q would leave the program writing to nobody, which pipefail counts as a failure
holds() { grep -qxF -- "$1" <<<"$(domains)"; }

# --- The shipped list ----------------------------------------------------------------------------------------------

mapfile -t names < <(grep -v -e '^#' -e '^$' "${SHIPPED}")
((${#names[@]} >= 20)) || fail "the list has ${#names[@]} names"
[[ "$(printf '%s\n' "${names[@]}" | LC_ALL=C sort -u)" == "$(domains)" ]] ||
    fail "with nothing allowed, what is blocked is not the shipped list: $(diff <(printf '%s\n' "${names[@]}" | LC_ALL=C sort) <(domains))"
# Each name has, above it, whose it is and the page that says so
awk '/^$/ { source = 0 } /^# [^:]+: https:\/\// { source = 1 } /^[^#]/ && !source { print; bad = 1 } END { exit bad }' "${SHIPPED}" ||
    fail "a name has no owner and page above it"
# None is, or is above, a site or service people use on purpose, and none is under another
printf '%s\n' sentry.io us.sentry.io docs.sentry.io datadoghq.com app.datadoghq.com api.datadoghq.com datadoghq.eu segment.com \
    app.segment.com cdn.segment.com amplitude.com app.amplitude.com launchdarkly.com app.launchdarkly.com clientstream.launchdarkly.com \
    sdk.launchdarkly.com bugsnag.com app.bugsnag.com api.bugsnag.com smartbear.com google-analytics.com www.google-analytics.com \
    analytics.google.com google.com newrelic.com one.newrelic.com api.newrelic.com js-agent.newrelic.com nr-data.net microsoft.com \
    login.microsoftonline.com update.code.visualstudio.com marketplace.visualstudio.com visualstudio.com api.applicationinsights.io \
    mozilla.org addons.mozilla.org telemetry.mozilla.org heap-api.com heapanalytics.com github.com api.github.com githubusercontent.com \
    raw.githubusercontent.com objects.githubusercontent.com copilot-proxy.githubusercontent.com nextjs.org vercel.com api.vercel.com \
    nuxt.com astro.build fedoraproject.org flathub.org ghcr.io quay.io fwupd.org api.anthropic.com claude.ai >"${T}/used"
while read -r used; do
    name="${used}"
    while [[ "${name}" == *.* ]]; do
        holds "${name}" && fail "${name} is blocked, and so is ${used}, which people use"
        name="${name#*.}"
    done
done <"${T}/used"
for name in "${names[@]}"; do
    rest="${name#*.}"
    while [[ "${rest}" == *.* ]]; do
        holds "${rest}" && fail "${name} is under ${rest}, which is blocked already"
        rest="${rest#*.}"
    done
done

# --- This machine's own --------------------------------------------------------------------------------------------

ONE="${names[0]}"
# An empty file of allowed names allows nothing: awk's NR == FNR would take the list itself for it
: >"${ALLOW}"
[[ "$(domains | wc -l)" == "${#names[@]}" ]] || fail "an empty file of allowed names changed what is blocked"
printf '%s\n' "${ONE^^}." >"${ALLOW}"
holds "${ONE}" && fail "an allowed name is still blocked"
# A name above a blocked one lets it through too, and one that only ends like it does not
printf '%s\n' "${ONE#*.}" >"${ALLOW}"
holds "${ONE}" && fail "a name under an allowed one is still blocked"
printf 'x%s\n' "${ONE#*.}" >"${ALLOW}"
holds "${ONE}" || fail "a name that only ends the same allowed another"
rm "${ALLOW}"
# What a person wrote by hand: comments, blanks and other systems' line ends are taken, and what is no name is left out,
# above all what resolvectl or a shell would read as something else
printf '%s\n' '# mine' '' '  Events.Example.COM.  ' $'crlf.example\r' 'trailing.example # why' com 192.0.2.1 '-x.example' '~.' '.' '*.example' \
    '$(id).example' 'a b.example' '../x.example' "$(printf 'a%.0s' {1..64}).example" >"${BLOCK}"
[[ "$(comm -13 <(printf '%s\n' "${names[@]}" | LC_ALL=C sort) <(domains))" == $'crlf.example\nevents.example.com\ntrailing.example' ]] ||
    fail "a file written by hand is read wrong: $(domains | tail -n 8)"
rm "${BLOCK}"

# --- allow, block and reset ------------------------------------------------------------------------------------------

said="$("${HELPER}" allow "${ONE^^}")" || fail "allow"
grep -q "${ONE} resolves again" <<<"${said}" || fail "allow says: ${said}"
[[ "$(cat "${ALLOW}")" == "${ONE}" ]] || fail "allow wrote $(cat "${ALLOW}")"
"${HELPER}" allow "${ONE}" >/dev/null
[[ "$(cat "${ALLOW}")" == "${ONE}" ]] || fail "allowing twice wrote it twice"
[[ "$(stat -c %a "${ALLOW}")" == 644 ]] || fail "the allowed names cannot be read by everyone"
said="$("${HELPER}" block "x.${ONE}" 2>&1)" && fail "a name under an allowed one was said to be blocked"
grep -qF "reset ${ONE}" <<<"${said}" || fail "blocking under an allowed name says: ${said}"
"${HELPER}" block "${ONE}" >/dev/null || fail "blocking an allowed name"
[[ ! -e "${ALLOW}" ]] || fail "blocking a name left it allowed"
"${HELPER}" reset "${ONE}" >/dev/null || fail "reset"
[[ ! -e "${ALLOW}" && ! -e "${BLOCK}" ]] || fail "reset left a file"
# Letting through one name under a blocked one cannot be done, and it says which one can
said="$("${HELPER}" allow "deep.x.${ONE}" 2>&1)" && fail "a name under a blocked one was said to be allowed"
grep -qF "${ONE} is what is blocked" <<<"${said}" || fail "allowing under a blocked name says: ${said}"
[[ ! -e "${ALLOW}" ]] || fail "an allow that was refused wrote a file"
"${HELPER}" block events.example.com >/dev/null || fail "block"
holds events.example.com || fail "a name a person blocked is not"
"${HELPER}" list 2>/dev/null | cmp -s - <(domains) || fail "list is not what is blocked"
grep -qF 'events.example.com  (added here)' <<<"$("${HELPER}" list 2>&1 >/dev/null)" || fail "list does not say what was added here"
"${HELPER}" allow events.example.com >/dev/null || fail "allowing what was blocked here"
holds events.example.com && fail "a name blocked here and then allowed is blocked"
"${HELPER}" reset events.example.com >/dev/null
for bad in com localhost '' '*.example.com' 'a b.example' '-x.example' '../etc/passwd' 192.0.2.1 $'a.example\nb.example' '$(id).example' "x.example;id"; do
    for verb in allow block reset; do
        "${HELPER}" "${verb}" "${bad}" >/dev/null 2>&1 && fail "${verb} took '${bad}'"
    done
done
[[ ! -e "${ALLOW}" && ! -e "${BLOCK}" ]] || fail "a name that was refused wrote a file"

# --- The list the responder reads ------------------------------------------------------------------------------------

"${LINK}" write-domains || fail "write-domains"
RUN="${T}/run/amethystora-dns-block"
cmp -s "${RUN}/domains" <(domains) || fail "the responder is given another list"
[[ "$(stat -c '%a %U' "${RUN}/domains")" == "644 root" ]] || fail "the responder, which is not root, cannot read its list"
[[ "$(stat -c %a "${RUN}")" == 755 ]] || fail "the responder cannot reach its list"
before="$(stat -c %i "${RUN}/domains")"
"${LINK}" write-domains
[[ "$(stat -c %i "${RUN}/domains")" != "${before}" ]] || fail "the list is written in place, where the responder could read half of it"
[[ "$(find "${RUN}" -type f | wc -l)" == 1 ]] || fail "something is left beside the list"

# What systemd-resolved is told, by stand-ins of ip and resolvectl: the server and no TLS and no DNSSEC, which the responder does not
# speak, never the way for other names, and the names last, each for routing alone
mkdir -p "${T}/stubs"
for command in ip resolvectl; do
    printf '#!/usr/bin/bash\necho "%s $*" >>"%s/said"\n' "${command}" "${T}" >"${T}/stubs/${command}"
    chmod 0755 "${T}/stubs/${command}"
done
PATH="${T}/stubs:${PATH}" "${LINK}" up || fail "up"
grep -qxF 'ip address add 169.254.254.55/32 dev amethyst-af0 scope global' "${T}/said" || fail "the address is not global in scope: $(cat "${T}/said")"
: >"${T}/said"
PATH="${T}/stubs:${PATH}" "${LINK}" apply-domains || fail "apply-domains"
for line in 'dns amethyst-af0 169.254.254.55' 'default-route amethyst-af0 no' 'dnsovertls amethyst-af0 no' 'dnssec amethyst-af0 no' \
    'llmnr amethyst-af0 no' 'mdns amethyst-af0 no'; do
    grep -qxF "resolvectl ${line}" "${T}/said" || fail "systemd-resolved is not told: ${line}"
done
[[ "$(tail -n 1 "${T}/said")" == "resolvectl domain amethyst-af0 $(domains | sed 's/^/~/' | paste -sd' ')" ]] || fail "the names: $(tail -n 1 "${T}/said")"
: >"${RUN}/domains"
PATH="${T}/stubs:${PATH}" "${LINK}" apply-domains || fail "apply-domains with no name"
[[ "$(tail -n 1 "${T}/said")" == "resolvectl domain amethyst-af0 " ]] || fail "with no name, the last ones stay"

# --- The units --------------------------------------------------------------------------------------------------------

for unit in amethystora-dns-block.service amethystora-dns-block-resume.service amethystora-dns-block-resume.timer; do
    [[ -f "${UNITS}/${unit}" ]] || fail "no ${unit}"
done
# systemd reads them without a complaint about them. The responder may not be in the image yet, so a stand-in is what it looks for
sed "s#^ExecStart=/usr/libexec/amethystora-dns-block #ExecStart=/usr/bin/true #" "${UNITS}/amethystora-dns-block.service" >"${T}/amethystora-dns-block.service"
cp "${UNITS}"/amethystora-dns-block-resume.* "${T}/"
said="$(systemd-analyze verify --man=no "${UNITS}/amethystora-anti-fingerprint.service" 2>&1 | grep -F anti-fingerprint)"
[[ -z "${said}" ]] || fail "systemd says of amethystora-anti-fingerprint.service: ${said}"
said="$(systemd-analyze verify --man=no "${T}/amethystora-dns-block.service" "${T}/amethystora-dns-block-resume.timer" 2>&1 | grep -F dns-block)"
[[ -z "${said}" ]] || fail "systemd says of the units: ${said}"
unit() { grep -qxF -- "$1" "${UNITS}/amethystora-dns-block.service" || fail "amethystora-dns-block.service has no $1"; }
# Off, no process is started; paused, neither; and it goes with systemd-resolved, which forgets the link's settings as it restarts
unit 'ConditionPathExists=/etc/amethystora/hardening-on'
unit 'ExecCondition=/usr/libexec/amethystora-hardening is-on anti-fingerprint'
unit 'ConditionPathExists=!/run/amethystora-dns-block/paused'
unit 'PartOf=systemd-resolved.service'
unit 'ExecStopPost=+/usr/libexec/amethystora-dns-block-link down'
unit 'DynamicUser=yes'
unit 'IPAddressDeny=any'
[[ "$(systemctl is-enabled amethystora-dns-block-resume.timer)" != enabled ]] || fail "the end of a pause is enabled at every start"
grep -qx managed=0 <<<"$(NetworkManager --print-config 2>/dev/null | grep -A3 '^\[device-amethystora-dns-block\]')" || fail "NetworkManager would manage the link"

echo "test-dns-block: ok"
