#!/usr/bin/bash
# The fire drill (`ame security drill`) and its mark, for 01-tests-dx.sh and CI:
#   - the mark (amethystora-drill-mark): a finding is the drill's only when the mark is root's and unwritable by
#     others, not expired, held by a live drill, and describes the finding word for word; a changed file, another
#     account, another key and words added to the sentence are all somebody else's;
#   - a whole drill (amethystora-drill) against a stand-in machine, with the real watcher and account reader: what it
#     plants is heard and labelled, what an account planted beside it is notified as ever, and nothing is left.
# Runs as root, against a stand-in root, account 4500 and a stand-in systemctl.
#
#   test-drill.sh [DX-USR]     the folder holding dx's libexec and share (/usr in the image)

set -euo pipefail

DXUSR="${1:-/usr}"
DRILL="${DXUSR}/libexec/amethystora-drill"
STANDINS="${DXUSR}/share/amethystora/drill"
MARK_LIB=/usr/libexec/amethystora-drill-mark
WATCH=/usr/libexec/amethystora-security-watch
T="$(realpath "$(mktemp -d)")"
trap 'rm -rf "${T:?}"' EXIT
chmod 0755 "${T}"
fail() { echo "test-drill: $*" >&2; exit 1; }

# --- The mark on its own ------------------------------------------------------------------------------------

# shellcheck source=/dev/null
source "${MARK_LIB}"
ROOT="${T}/unit"
mkdir -p "${ROOT}/run/amethystora" "${ROOT}/files"
MARK="${ROOT}/run/amethystora/drill"
planted="${ROOT}/files/planted"
echo harmless >"${planted}"
printf -v now '%(%s)T' -1
write_unit_mark() {
    local end="${1:-$((now + 600))}" pid="${2:-$$}" started="${3:-$(drill_started "$$")}" sum="${4:-$(drill_sum "${planted}")}"
    printf 'token\tabcd1234\naccount\talice\nend\t%s\npid\t%s\t%s\n' "${end}" "${pid}" "${started}" >"${MARK}"
    printf 'file\t%s\t%s\t%s\n' "${planted}" "${sum}" "$(drill_ctime "${planted}")" >>"${MARK}"
    printf 'match\tpersistence\t%s\t%s\n' "${planted}" '^What starts by itself changed: [^/]* /x/drill using /usr/[^ ]+( \([0-9]+ times\))?$' >>"${MARK}"
    printf 'match\tprivilege\t-\t^only root: drill-abcd1234$\n' >>"${MARK}"
    chmod 0600 "${MARK}"
}
sentence="What starts by itself changed: alice successfully opened-file /x/drill using /usr/bin/bash"
is_drill() { drill_labels persistence alice "${1:-${sentence}}"; }
no() { if "$@"; then fail "taken for the drill's: $*"; fi; }

write_unit_mark
is_drill || fail "the drill's own sentence was not recognised"
is_drill "${sentence} (3 times)" || fail "a sentence said three times was not recognised"
drill_labels privilege - "only root: drill-abcd1234" || fail "a match with no file was not recognised"
no is_drill "${sentence}. It now holds what downloads"
no is_drill "What starts by itself changed: alice successfully renamed /x/evil to /x/drill using /usr/bin/mv"
no is_drill "What starts by itself changed: alice successfully opened-file /x/drill using /var/home/alice/evil"
no is_drill "Who may become root changed: alice successfully opened-file /x/drill using /usr/bin/bash"
no drill_labels exec-watch alice "${sentence}"
no drill_labels persistence bob "${sentence}"
# The planted file changed, or its change time alone: somebody else wrote it
write_unit_mark "" "" "" 0123456789abcdef
no is_drill
write_unit_mark
sleep 1.1
touch "${planted}"
no is_drill
# A file the drill removed is its own while it stays gone
write_unit_mark
rm -f "${planted:?}"
no is_drill
write_unit_mark "" "" "" gone
is_drill || fail "a removed file's sentence was not recognised"
echo other >"${planted}"
no is_drill
# Expired, too far ahead, and a drill that is gone
write_unit_mark "$((now - 1))" "" "" gone
rm -f "${planted:?}"
no is_drill
write_unit_mark "$((now + 3600))" "" "" gone
no is_drill
write_unit_mark "" 999999999 1 gone
no is_drill
write_unit_mark "" "$$" 1 gone
no is_drill
write_unit_mark "" "" "" gone
is_drill || fail "the mark should hold again"
# What an account could make is not a mark: writable by others, in a folder writable by others, a link, another's
chmod 0660 "${MARK}"
no is_drill
chmod 0600 "${MARK}"
chmod 0777 "${ROOT}/run/amethystora"
no is_drill
chmod 0755 "${ROOT}/run/amethystora"
mv "${MARK}" "${ROOT}/elsewhere"
ln -s "${ROOT}/elsewhere" "${MARK}"
no is_drill
rm -f "${MARK:?}"
mv "${ROOT}/elsewhere" "${MARK}"
chown 4500:4500 "${MARK}"
no is_drill
rm -f "${MARK:?}"
no is_drill

# --- A whole drill on a stand-in machine --------------------------------------------------------------------

R="${T}/root"
HOME_DIR="${R}/var/home/alice"
mkdir -p "${R}/etc" "${HOME_DIR}"
echo "alice:x:4500:4500::${HOME_DIR}:/bin/bash" >"${R}/etc/passwd"
chown -R 4500:4500 "${HOME_DIR}"
export AMETHYSTORA_SECURITY_CONF="${T}/security.conf" AMETHYSTORA_SECURITY_NOTES="${T}/notes"
cat >"${AMETHYSTORA_SECURITY_CONF}" <<'EOF'
WATCHER=on
AUDIT_LOG=off
HARDENING=off
JOURNAL=off
LISTENERS=off
IMAGE_DRIFT=off
SETUID_SWEEP=off
REPORT_ALERTS=off
NETWORK=off
USER_PATHS=off
DEV_HOOKS=on
AGENT_CONFIG=on
EOF
cat >"${T}/notify" <<EOF
#!/usr/bin/bash
printf '%s\n' "\$@" >>"${T}/notified"
EOF
# systemctl: a start runs the watcher against the stand-in machine; on the second start, the account has planted a
# hook of its own beside the drill's, which must be heard
cat >"${T}/systemctl" <<EOF
#!/usr/bin/bash
[[ "\$1" == start ]] || { echo inactive; exit 0; }
n=\$((\$(cat "${T}/runs" 2>/dev/null || echo 0) + 1))
echo "\${n}" >"${T}/runs"
if [[ \${n} -eq 2 ]]; then
    dir="\$(dirname "\$(find "${HOME_DIR}/.local/lib" -name 'amethystora_drill_*.pth' | head -n1)")"
    echo 'import sys # not the drill' >"\${dir}/evil.pth"
    chown 4500:4500 "\${dir}/evil.pth"
fi
AMETHYSTORA_WATCH_ROOT="${R}" AMETHYSTORA_WATCH_NOTIFY="${T}/notify" AMETHYSTORA_WATCH_PACE=0 \
    AMETHYSTORA_WATCH_ACCOUNTS=4500 AMETHYSTORA_WATCH_SYSTEMCTL=true timeout 120 "${WATCH}" >/dev/null
EOF
chmod 0755 "${T}/notify" "${T}/systemctl"
# The stand-ins' account is 4500, which no /etc/passwd of this machine holds
as_account_stdin() {
    local script="$1"
    shift
    setpriv --reuid=4500 --regid=4500 --clear-groups -- env -i HOME="${DRILL_HOME}" PATH=/usr/bin:/usr/sbin \
        /usr/bin/bash --norc --noprofile -c "${script}" drill "$@"
}
export -f as_account_stdin
# Only the two stand-ins the watcher can hear without an audit log
mkdir "${T}/standins"
cp "${STANDINS}/lib.sh" "${STANDINS}/dev-hooks.sh" "${STANDINS}/agent-config.sh" "${STANDINS}/persistence.sh" "${T}/standins/"
chmod 0755 "${T}/standins"

status=0
report="$(AMETHYSTORA_DRILL_ROOT="${R}" AMETHYSTORA_DRILL_CONFIG=/usr/libexec/amethystora-security-config \
    AMETHYSTORA_DRILL_MARK_LIB="${MARK_LIB}" AMETHYSTORA_DRILL_STANDINS="${T}/standins" \
    AMETHYSTORA_DRILL_SYSTEMCTL="${T}/systemctl" AMETHYSTORA_DRILL_UID=4500 AMETHYSTORA_DRILL_HOME="${HOME_DIR}" \
    AMETHYSTORA_DRILL_ACCOUNT=alice bash "${DRILL}" run 2>&1)" || status=$?
HISTORY="${R}/var/log/amethystora-security-events.jsonl"
[[ "${status}" -eq 0 ]] || fail "the drill ended with ${status}: ${report}"
grep -qE 'DEV_HOOKS +T1546\.018 +spoke after' <<<"${report}" || fail "DEV_HOOKS did not speak: ${report}"
grep -qE 'AGENT_CONFIG +T1546 +spoke after' <<<"${report}" || fail "AGENT_CONFIG did not speak: ${report}"
grep -qE 'PERSISTENCE +T1547\.013 +off; turn it on with: ame security settings audit-log on' <<<"${report}" ||
    fail "a stand-in whose switch is off was not listed as not tested: ${report}"
jq -se '[.[] | select(.drill != null)] | length >= 2 and all(.[]; .level == "quiet" and (.text | startswith("Drill: ")))' \
    "${HISTORY}" >/dev/null || fail "the drill's findings are not labelled and quiet: $(cat "${HISTORY}")"
jq -se '[.[] | select(.text | contains("evil.pth"))] | length == 1 and .[0].drill == null and .[0].level == "normal"' \
    "${HISTORY}" >/dev/null || fail "what was planted beside the drill was not said as ever: $(cat "${HISTORY}")"
grep -qF evil.pth "${T}/notified" || fail "the account's own hook was not notified"
grep -qF amethystora_drill "${T}/notified" && fail "the drill's findings were notified"
grep -qF amethystora_drill "${R}/var/log/amethystora-security-events.new" && fail "the drill's findings are unread"
left="$(find "${HOME_DIR}" "${R}/var/tmp" "${R}/run/amethystora" -name '*amethystora*drill*' -o -name 'drill' -o -name 'drill.d' 2>/dev/null)"
[[ -z "${left}" ]] || fail "the drill left behind: ${left}"
[[ ! -e "${HOME_DIR}/.gemini" ]] || fail "the folders the drill made are still there"

# With hash reputation on, the drill's own programs are not looked up: only a folder root made is passed over, so a
# folder of the same name that an account made is looked up as any other
QUEUE="${T}/reputation-queue"
mkdir -p "/var/tmp/amethystora-drill-${T##*.}root" "/var/tmp/amethystora-drill-${T##*.}theirs"
chown 4500 "/var/tmp/amethystora-drill-${T##*.}theirs"
(
    declare -A SETTING=([REPUTATION]=on)
    REPUTATION_QUEUE="${QUEUE}"
    eval "$(sed -n '/^queue_hash() {$/,/^}$/p' "${WATCH}")"
    for folder in root theirs; do
        queue_hash "$(printf '%064d' 0)" "/var/tmp/amethystora-drill-${T##*.}${folder}/drill-sleep"
    done
)
rmdir "/var/tmp/amethystora-drill-${T##*.}root" "/var/tmp/amethystora-drill-${T##*.}theirs"
[[ "$(cut -f2 "${QUEUE}" 2>/dev/null)" == "/var/tmp/amethystora-drill-${T##*.}theirs/drill-sleep" ]] ||
    fail "hash reputation: the drill's programs are looked up, or an account's are not: $(cat "${QUEUE}" 2>/dev/null)"

echo "test-drill: ok"
