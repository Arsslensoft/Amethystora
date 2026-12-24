#!/usr/bin/bash
# Docker's socket in the developer image, for 01-tests-dx.sh and CI: off until asked, on at the update only where the
# docker group has a member, and the root verbs refused to others. systemctl and getent are stand-ins.
#
#   test-docker-socket.sh [amethystora-docker-socket]
set -euo pipefail

HELPER="${1:-/usr/libexec/amethystora-docker-socket}"
T="$(realpath "$(mktemp -d)")"
trap 'rm -rf "${T}"' EXIT
chmod 0755 "${T}"
fail() { echo "test-docker-socket: $*" >&2; exit 1; }

mkdir -p "${T}/bin"
# STATE holds "UNIT STATE" lines; CALLS every change asked for
cat >"${T}/bin/systemctl" <<'STUB'
#!/usr/bin/bash
state() { sed -n "s/^$1 //p" "${STATE}"; }
case "$1" in
    is-enabled) shift; [[ "$1" == --quiet ]] && { quiet=1; shift; }; s="$(state "$1")"; [[ -n "${quiet:-}" ]] || echo "${s:-disabled}"; [[ "${s}" == enabled ]] ;;
    *) echo "$*" >>"${CALLS}" ;;
esac
STUB
cat >"${T}/bin/getent" <<'STUB'
#!/usr/bin/bash
case "$1 ${2:-}" in
    "group docker") [[ -s "${GROUP_LINE}" ]] && cat "${GROUP_LINE}" || exit 2 ;;
    "passwd ") cat "${PASSWD}" ;;
    *) exit 2 ;;
esac
STUB
chmod 0755 "${T}/bin/systemctl" "${T}/bin/getent"
export PATH="${T}/bin:${PATH}" STATE="${T}/state" CALLS="${T}/calls" GROUP_LINE="${T}/group" PASSWD="${T}/passwd"
: >"${STATE}"
printf 'ana:x:1000:1000::/var/home/ana:/bin/bash\n' >"${PASSWD}"

migrate() { : >"${CALLS}"; "${HELPER}" migrate || fail "migrate failed"; }

# Nobody in the group: switched off, nothing started
echo 'docker:x:970:' >"${GROUP_LINE}"
migrate
grep -qx 'disable docker.socket' "${CALLS}" && ! grep -q 'enable\|start' <(grep -v '^disable' "${CALLS}") ||
    fail "a machine with nobody in the group: $(cat "${CALLS}")"
# No group at all (never made) is nobody
: >"${GROUP_LINE}"
migrate
grep -qx 'disable docker.socket' "${CALLS}" || fail "a machine with no docker group: $(cat "${CALLS}")"
# A member by name, and one whose first group it is: kept on, without waiting for the boot it runs in
for member in 'docker:x:970:ana' 'docker:x:970:'; do
    echo "${member}" >"${GROUP_LINE}"
    [[ "${member}" == *: ]] && printf 'bo:x:1001:970::/var/home/bo:/bin/bash\n' >>"${PASSWD}"
    migrate
    grep -qx 'enable docker.socket' "${CALLS}" && grep -qx 'start --no-block docker.socket' "${CALLS}" ||
        fail "a member ${member}: $(cat "${CALLS}")"
done
# A socket masked by its owner, or a Docker enabled to start by itself, is left as it is
for held in 'docker.socket masked' 'docker.service enabled'; do
    echo "${held}" >"${STATE}"
    echo 'docker:x:970:' >"${GROUP_LINE}"
    printf 'ana:x:1000:1000::/var/home/ana:/bin/bash\n' >"${PASSWD}"
    migrate
    [[ ! -s "${CALLS}" ]] || fail "${held} was changed: $(cat "${CALLS}")"
done
# Off stops the socket and Docker, on starts the socket, and status says which
: >"${STATE}" && : >"${CALLS}"
"${HELPER}" off || fail "off failed"
grep -qx 'disable --now docker.socket' "${CALLS}" && grep -qx 'stop docker.service' "${CALLS}" || fail "off: $(cat "${CALLS}")"
: >"${CALLS}"
"${HELPER}" on || fail "on failed"
grep -qx 'enable --now docker.socket' "${CALLS}" || fail "on: $(cat "${CALLS}")"
[[ "$("${HELPER}" status || true)" == off ]] || fail "status off"
"${HELPER}" status >/dev/null && fail "status says off with exit 0"
echo 'docker.socket enabled' >"${STATE}"
[[ "$("${HELPER}" status)" == on ]] || fail "status on"
# Only root changes it, and nothing else is taken
chmod 0755 "${PASSWD}" "${GROUP_LINE}" "${STATE}"
for verb in on off migrate; do
    : >"${CALLS}"
    chmod 0666 "${CALLS}"
    setpriv --reuid=65534 --regid=65534 --clear-groups -- env PATH="${PATH}" STATE="${STATE}" CALLS="${CALLS}" "${HELPER}" "${verb}" 2>/dev/null &&
        fail "${verb} without root"
    [[ ! -s "${CALLS}" ]] || fail "${verb} without root changed something"
done
"${HELPER}" enable >/dev/null 2>&1 && fail "an unknown verb was taken"
"${HELPER}" on extra >/dev/null 2>&1 && fail "an extra argument was taken"

echo "test-docker-socket: ok"
