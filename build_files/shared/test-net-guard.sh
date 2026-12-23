#!/usr/bin/bash
# The network guard's scripts against stand-ins: what the apply helper refuses, what each verb asks of NetworkManager,
# that a button of a notice acts only through polkit, that the first-start question is asked once, that the watcher's
# network part says what the guard handed over, and only once, and that forgetting a network forgets it. Nothing here
# writes to /etc, /run or /var.
#
#   bash test-net-guard.sh [LIBEXEC [VERBS [WATCH [NET_PART [ALLOW]]]]]

set -euo pipefail

LIBEXEC="${1:-/usr/libexec}"
VERBS="${2:-/usr/lib/amethystora/net-guard/verbs}"
WATCH="${3:-/usr/libexec/amethystora-security-watch}"
NET_PART="${4:-/usr/lib/amethystora/security-watch/net.sh}"
ALLOW="${5:-/usr/libexec/amethystora-security-allow}"
T="$(realpath "$(mktemp -d)")"
trap 'rm -rf "${T}"' EXIT
chmod 0755 "${T}"
fail() { echo "test-net-guard: $*" >&2; exit 1; }
LOG="${T}/log"
: >"${LOG}"
UUID=11111111-2222-3333-4444-555555555555
BIN="${T}/bin"
mkdir -p "${BIN}"
# A stand-in that writes down what it was asked
stand_in() {
    printf '#!/usr/bin/bash\necho "%s $*" >>"%s"\n%s\n' "$1" "${LOG}" "${2:-}" >"${BIN}/$1"
    chmod 0755 "${BIN}/$1"
}
said() { grep -qF -- "$1" "${LOG}"; }

# --- The apply helper -------------------------------------------------------------------------------------------

mkdir -p "${T}/verbs" "${T}/copy"
for verb in disconnect reconnect restore expected pin protect vpn-routes tunnel; do
    printf '#!/usr/bin/bash\necho "%s $*" >>"%s"\n' "${verb}" "${LOG}" >"${T}/verbs/${verb}"
    chmod 0755 "${T}/verbs/${verb}"
done
sed "s#^VERBS=.*#VERBS=${T}/verbs#" "${LIBEXEC}/amethystora-net-guard-apply" >"${T}/copy/apply"
apply() { bash "${T}/copy/apply" "$@" 2>/dev/null; }
refused() {
    local code=0
    apply "$@" || code=$?
    [[ "${code}" == 64 ]] || fail "apply $* was not refused (${code})"
}
refused
refused rm
refused disconnect
refused disconnect -x
refused disconnect 'a/b'
refused disconnect 'a;b'
refused disconnect averylonginterface0
refused disconnect eth0 eth1
refused reconnect eth0
refused expected '1-2;3'
refused protect "${UUID}" on
refused vpn-routes "${UUID}" maybe
refused tunnel start
refused --instance 'disconnect:a b'
if [[ "${EUID}" -eq 0 ]]; then
    apply disconnect wlan0 || fail "disconnect wlan0"
    apply --instance disconnect:enp1s0.5 || fail "an instance name"
    apply protect "${UUID}" off || fail "protect off"
    said "disconnect wlan0" && said "disconnect enp1s0.5" && said "protect ${UUID} off" || fail "a verb was not run with its arguments"
    code=0
    apply hold-release eth0 || code=$?
    [[ "${code}" == 69 ]] || fail "a verb this image does not have answers ${code}, not 69"
fi

# --- What disconnect and reconnect ask of NetworkManager ----------------------------------------------------------

stand_in nmcli "case \"\$*\" in
    *GENERAL.CON-UUID*) echo ${UUID} ;;
    *connection.autoconnect\ connection\ show*) echo yes ;;
esac"
for verb in disconnect restore reconnect; do
    sed -e "s#/run/amethystora-net-guard#${T}/run#g" -e "s#/usr/lib/amethystora/net-guard/verbs#${T}/copy#g" \
        "${VERBS}/${verb}" >"${T}/copy/${verb}"
    chmod 0755 "${T}/copy/${verb}"
done
: >"${LOG}"
PATH="${BIN}:${PATH}" "${T}/copy/disconnect" wlan0
said "nmcli connection modify --temporary uuid ${UUID} connection.autoconnect no" || fail "autoconnect is not set aside"
said "nmcli device disconnect wlan0" || fail "the device is not disconnected"
[[ -f "${T}/run/aside/${UUID}" ]] || fail "what was set aside is not noted"
: >"${LOG}"
PATH="${BIN}:${PATH}" "${T}/copy/restore"
said "nmcli connection modify --temporary uuid ${UUID} connection.autoconnect yes" || fail "autoconnect is not put back"
said "nmcli device set wlan0 autoconnect yes" || fail "the device is not put back"
[[ ! -e "${T}/run/aside/${UUID}" ]] || fail "the note stays after putting back"

# --- The notice's buttons go through polkit, never straight to root -----------------------------------------------

mkdir -p "${T}/notice"
printf '{"id":"5-1","key":"net-router","allow":"%s","uuid":"%s","iface":"wlan0","name":"N","text":"Router replaced","action":"ask"}' \
    "${UUID}" "${UUID}" >"${T}/notice/5-1.json"
stand_in notify 'echo "bob disconnect"; echo "bob expected"; echo "bob nonsense"'
stand_in runuser 'shift 2; while [[ "$1" != -- ]]; do shift; done; shift; exec "$@"'
stand_in systemd-run 'while [[ "$1" != -- ]]; do shift; done; shift; "$@"'
stand_in pkexec ''
stand_in id 'case "$1" in -u) echo 1000 ;; -un | -nu) echo bob ;; -nG) echo "bob wheel" ;; esac'
# The runuser stand-in runs what follows "env ... systemd-run"
cat >"${BIN}/runuser" <<EOF
#!/usr/bin/bash
echo "runuser \$*" >>"${LOG}"
while [[ \$# -gt 0 && "\$1" != systemd-run ]]; do shift; done
exec "\$@"
EOF
: >"${LOG}"
AMETHYSTORA_NET_NOTICES="${T}/notice" AMETHYSTORA_NET_NOTIFY="${BIN}/notify" PATH="${BIN}:${PATH}" \
    bash "${LIBEXEC}/amethystora-net-guard-notice" 5-1
said "pkexec /usr/libexec/amethystora-net-guard-apply disconnect wlan0" || fail "Disconnect does not go through pkexec"
said "pkexec /usr/libexec/amethystora-net-guard-apply expected 5-1" || fail "This is expected does not go through pkexec"
said "amethystora-net-guard-apply nonsense" && fail "an unknown answer was acted on"

# --- The first start's question -----------------------------------------------------------------------------------

stand_in config 'exit 1'
stand_in net ''
ask() {
    AMETHYSTORA_NET_ASKED="${T}/asked/asked" AMETHYSTORA_NET_NOTIFY="${BIN}/notify" \
        AMETHYSTORA_SECURITY_CONFIG="${BIN}/config" AMETHYSTORA_NET="${BIN}/net" PATH="${BIN}:${PATH}" \
        bash "${LIBEXEC}/amethystora-net-guard-ask" 1000
}
stand_in notify 'exit 1'
: >"${LOG}"
ask || true
[[ ! -e "${T}/asked/asked" ]] || fail "nobody could be asked, and it counts as asked"
stand_in notify 'echo "bob "'
ask
[[ "$(cat "${T}/asked/asked")" == no ]] || fail "a closed question is not Not now"
said "net guard on" && fail "a closed question turned the guard on"
rm "${T}/asked/asked"
stand_in notify 'echo "bob on"'
ask
said "net guard on" || fail "Turn on does not turn it on"
[[ "$(cat "${T}/asked/asked")" == on ]] || fail "Turn on is not noted"
: >"${LOG}"
ask
said "notify" && fail "it asked a second time"

# --- What the guard hands over is said by the watcher's network part, once ----------------------------------------

R="${T}/root"
STATE="${R}/var/lib/amethystora/security"
mkdir -p "${STATE}" "${R}/var/log"
printf 'NET_ROUTER=on\nNET_TWIN=record\n' >"${T}/security.conf"
stand_in watch-notify ''
handoff() {
    cat >>"${STATE}/net-guard.jsonl" <<EOF
{"time":1,"key":"net-router","level":"critical","tactic":"Credential Access","text":"The router was replaced","allow":"${UUID}"}
{"time":1,"key":"net-router","level":"normal","tactic":"Credential Access","text":"Already shown","noticed":"yes"}
{"time":1,"key":"net-twin","level":"critical","tactic":"Initial Access","text":"A twin"}
{"time":1,"key":"net-answers","level":"normal","tactic":"Credential Access","text":"Its switch is off"}
{"time":1,"key":"identity","level":"critical","tactic":"Persistence","text":"Not the guard's key"}
not json
EOF
}
part() {
    AMETHYSTORA_WATCH_ROOT="${R}" AMETHYSTORA_WATCH_NOTIFY="${BIN}/watch-notify" AMETHYSTORA_WATCH_NET="${NET_PART}" \
        AMETHYSTORA_SECURITY_CONF="${T}/security.conf" AMETHYSTORA_SECURITY_NOTES="${T}/notes" \
        bash "${WATCH}" --part net >/dev/null
}
: >"${LOG}"
handoff
part
HISTORY="${R}/var/log/amethystora-security-events.jsonl"
jq -es 'map(.text) == ["The router was replaced", "Already shown", "A twin"]' "${HISTORY}" >/dev/null ||
    fail "the history does not hold what the guard saw: $(cat "${HISTORY}")"
jq -es 'map(.level) == ["critical", "normal", "quiet"]' "${HISTORY}" >/dev/null || fail "record is not quiet"
said "The router was replaced" || fail "a critical finding was not told"
said "Already shown" && fail "what the guard's notice showed is told again"
[[ ! -e "${STATE}/net-guard.jsonl" && ! -e "${STATE}/net-guard.jsonl.reading" ]] || fail "the hand-off file is not taken"
[[ ! -e "${STATE}/last-run" && ! -e "${STATE}/run-started" ]] || fail "a part marks itself as a whole run"
# The same again is kept, and not told
: >"${LOG}"
handoff
part
said "The router was replaced" && fail "the same finding is told again at once"
[[ "$(wc -l <"${HISTORY}")" == 6 ]] || fail "the repeat is not kept"

# --- The networks learned can be listed and forgotten --------------------------------------------------------------

N="${T}/net/var/lib/amethystora/net-guard"
mkdir -p "${N}/evidence"
printf '{"networks":{"%s":{"name":"Cafe","joins":4},"u2":{"name":"Home"}}}' "${UUID}" >"${N}/networks.json"
: >"${N}/evidence/100-1.pcapng"
stand_in systemctl '[[ "$1" != is-active ]] || echo active'
net() {
    AMETHYSTORA_NET_ROOT="${T}/net" AMETHYSTORA_NET_SYSTEMCTL="${BIN}/systemctl" bash "${LIBEXEC}/amethystora-network" "$@"
}
if [[ "${EUID}" -eq 0 ]]; then
    : >"${LOG}"
    net forget Cafe >/dev/null
    jq -e '.networks | keys == ["u2"]' "${N}/networks.json" >/dev/null || fail "forget did not forget"
    said "systemctl stop amethystora-net-guard.service" && said "systemctl start amethystora-net-guard.service" ||
        fail "the guard is not stopped while its file changes"
    net evidence list | grep -q '^100-1' || fail "the proof is not listed"
    net evidence cat ../../x >/dev/null 2>&1 && fail "a path is taken for an ID"
    net evidence forget >/dev/null
    [[ ! -e "${N}/evidence/100-1.pcapng" ]] || fail "the proof is not deleted"
    net forget all >/dev/null
    [[ ! -e "${N}/networks.json" ]] || fail "forget all left the file"
fi

# --- The allowlists take the guard's entries and nothing else --------------------------------------------------------

if [[ "${EUID}" -eq 0 ]]; then
    export AMETHYSTORA_ALLOW_ROOT="${T}/allow" AMETHYSTORA_SECURITY_NOTES="${T}/notes"
    "${ALLOW}" add net-twin "${UUID} aa:bb:cc:dd:ee:ff" 2>/dev/null || fail "a twin's entry is not taken"
    "${ALLOW}" add net-routes "${UUID} 10.0.0.0/8" 2>/dev/null || fail "a route's entry is not taken"
    "${ALLOW}" add net-twin 'x' 2>/dev/null && fail "a bad entry is taken"
    "${ALLOW}" add net-deauth "${UUID} extra" 2>/dev/null && fail "a bad entry is taken"
fi

echo "test-net-guard: the guard's helpers, notices, question, watcher part and forgetting hold"
