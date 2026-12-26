#!/usr/bin/bash
# The shipped keys of the code hosts and ssh's KnownHostsCommand (ame security known-hosts), for 20-tests.sh and CI:
# the keys are the published ones, the helper costs a connection nothing and never fails it, and a real ssh against a
# server of its own here refuses a key that is not a published one, through a jump host too, while a key the account
# saved itself wins. Nothing outside this machine is contacted.
#
#   test-known-hosts.sh [ROOT]     ROOT holds usr/share/amethystora/ssh and usr/libexec, the image's by default
set -euo pipefail

ROOT="${1:-}"
SHIPPED="${ROOT}/usr/share/amethystora/ssh/known_hosts"
HELPER="${ROOT}/usr/libexec/amethystora-known-hosts"
T="$(realpath "$(mktemp -d)")"
SSHD_PID=""
# shellcheck disable=SC2329
cleanup() {
    [[ -z "${SSHD_PID}" ]] || kill "${SSHD_PID}" 2>/dev/null || true
    rm -rf "${T}"
}
trap cleanup EXIT
fail() { echo "test-known-hosts: $*" >&2; exit 1; }

# --- The keys -----------------------------------------------------------------------------------------------
# As published on the pages each line names (GitHub: api.github.com/meta; GitLab and Codeberg: their documentation;
# Bitbucket and SourceHut publish the keys themselves). A key that is not one of these fails the build
declare -A PUBLISHED=(
    [github.com]="+DiY3wvvV6TuJJhbpZisF/zLDA0zPMSvHdkr4UvCOqU p2QAMXNIC1TJYWeIOttrVc98/R1BUFWu3/LiyKgUfQM uNiVztksCsDhcc0u9e8BujQXVUpKZIDTMczCvj3tD2s"
    [gitlab.com]="eUXGGm1YGsMAS7vkcx6JOJdOGHPem5gQp4taiCfCLB8 ROQFvPThGrW4RuWLoL9tq9I9zJ42fK4XywyRtbOz/EQ HbW3g8zUjNSksFbqTiUWPWg2Bq1x8xdGUrliXFzSnUw"
    [bitbucket.org]="46OSHA1Rmj8E8ERTC6xkNcmGOw9oFxYr0WF6zWW8l1E FC73VB6C4OQLSCrjEayhMp9UMxS97caD/Yyi2bhW/J0 ybgmFkzwOSotHTHLJgHO0QN8L0xErw6vd0VhFA9m3SM"
    [git.sr.ht]="rvz/I0S1T/9If9+/CU0HDTF8AV4MPu5Gkkxsb7vUTH4 1nUUjsHH0qwfjI3dYFWlXTjPUP/Un1oo6wfu9YL8tCQ WXXNZu0YyoE3KBl5qh4GsnF1vR0NeEPYJAiPME+P09g"
    [codeberg.org]="6QQmYi4ppFS4/+zSZ5S4IU+4sa6rwvQ4PbhCtPEBekQ T9FYDEHELhVkulEKKwge5aVhVTbqCW0MIRwAfpARs/E mIlxA9k46MmM6qdJOdMnAQpzGxF4WIVVL+fj+wZbw0g"
)
[[ -r "${SHIPPED}" ]] || fail "no shipped keys at ${SHIPPED}"
declare -A SEEN=()
while read -r hosts type key rest; do
    [[ -z "${hosts}" || "${hosts}" == \#* ]] && continue
    [[ "${rest}" == "# source: "* ]] || fail "a line with no source: ${hosts} ${type}"
    name="${hosts%%,*}"
    name="${name/ssh.bitbucket.org/bitbucket.org}"
    print="$(ssh-keygen -lf - <<<"${name} ${type} ${key}" | awk '{ print $2 }')"
    [[ -n "${PUBLISHED[${name}]:-}" && " ${PUBLISHED[${name}]} " == *" ${print#SHA256:} "* ]] ||
        fail "${name} ${type} (${print}) is not a published key"
    SEEN["${name}"]+="${type} "
done <"${SHIPPED}"
for name in "${!PUBLISHED[@]}"; do
    for type in ssh-ed25519 ssh-rsa ecdsa-sha2-nistp256; do
        [[ " ${SEEN[${name}]:-} " == *" ${type} "* ]] || fail "${name} has no ${type} key"
    done
done

# --- The helper, on its own ---------------------------------------------------------------------------------
export AMETHYSTORA_KNOWN_HOSTS="${SHIPPED}"
export HOME="${T}/home"
unset DBUS_SESSION_BUS_ADDRESS
mkdir -p "${HOME}/.ssh"
chmod 0700 "${HOME}" "${HOME}/.ssh"
for host in github.com ssh.bitbucket.org gitlab.com git.sr.ht codeberg.org; do
    out="$("${HELPER}" "${host}" NONE NONE ORDER 2>"${T}/err")" || fail "${host} ORDER failed"
    [[ "$(wc -l <<<"${out}")" -ge 3 ]] || fail "${host}: ${out}"
    grep -qv "^${host} " <<<"${out}" && fail "${host}: a line for another host"
    [[ ! -s "${T}/err" ]] || fail "${host} ORDER spoke: $(cat "${T}/err")"
done
[[ -n "$("${HELPER}" '[ssh.github.com]:443' NONE NONE ORDER)" ]] || fail "GitHub's port 443 has no keys"
[[ -n "$("${HELPER}" GitHub.Com NONE NONE ORDER)" ]] || fail "a host named in capitals"
# Any host that is not shipped, and whatever ssh or a repository's address may hand it: nothing printed, exit 0
for host in example.org evil-github.com github.com.evil.example '*' '?ithub.com' 'github.com ' $'a\nb' "$(printf 'x%.0s' {1..5000})" ""; do
    out="$("${HELPER}" "${host}" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAfuCHKVTjquxvt6CM6tdG4SLp1Btn/nOeHHE5UOzRdf HOSTNAME 2>/dev/null)" ||
        fail "the helper failed for $(printf '%q' "${host:0:40}")"
    [[ -z "${out}" ]] || fail "keys were printed for $(printf '%q' "${host:0:40}")"
done
"${HELPER}" || fail "no argument"
"${HELPER}" github.com ssh-ed25519 || fail "too few arguments"
AMETHYSTORA_KNOWN_HOSTS="${T}/none" "${HELPER}" github.com NONE NONE ORDER || fail "a missing file"
printf '\0\1garbage\n%s\n' "github.com" >"${T}/garbage"
AMETHYSTORA_KNOWN_HOSTS="${T}/garbage" "${HELPER}" github.com NONE NONE ORDER >/dev/null || fail "a garbage file"
( unset HOME; "${HELPER}" github.com ssh-ed25519 AAAA HOSTNAME >/dev/null 2>&1 ) || fail "no HOME"

# A shipped host offering another key is said, and a key saved for it is not
OTHER=AAAAC3NzaC1lZDI1NTE5AAAAIAfuCHKVTjquxvt6CM6tdG4SLp1Btn/nOeHHE5UOzRdf
"${HELPER}" github.com ssh-ed25519 "${OTHER}" HOSTNAME 2>"${T}/err" >/dev/null
grep -q 'not one it publishes' "${T}/err" || fail "a key GitHub does not publish was not said: $(cat "${T}/err")"
"${HELPER}" github.com ssh-mldsa44-ed25519 "${OTHER}" HOSTNAME 2>"${T}/err" >/dev/null
[[ ! -s "${T}/err" ]] || fail "a key of a type GitHub has none of was said"
"${HELPER}" github.com ssh-ed25519 "${OTHER}" ADDRESS 2>"${T}/err" >/dev/null
[[ ! -s "${T}/err" ]] || fail "said at ssh's ADDRESS call"
echo "github.com ssh-ed25519 ${OTHER}" >"${HOME}/.ssh/known_hosts"
"${HELPER}" github.com ssh-ed25519 "${OTHER}" HOSTNAME 2>"${T}/err" >/dev/null
[[ ! -s "${T}/err" ]] || fail "a key the account saved for the host was said"
ssh-keygen -H -f "${HOME}/.ssh/known_hosts" >/dev/null 2>&1
"${HELPER}" github.com ssh-ed25519 "${OTHER}" HOSTNAME 2>"${T}/err" >/dev/null
[[ ! -s "${T}/err" ]] || fail "a key saved under a hashed name was said"
rm -f "${HOME}/.ssh/known_hosts" "${HOME}/.ssh/known_hosts.old"
# Any host whose saved key changed
echo "host.example ssh-ed25519 ${OTHER}" >"${HOME}/.ssh/known_hosts"
CHANGED="$(awk '$1 == "codeberg.org" && $2 == "ssh-ed25519" { print $3 }' "${SHIPPED}")"
"${HELPER}" host.example ssh-ed25519 "${CHANGED}" HOSTNAME 2>"${T}/err" >/dev/null
grep -q 'not the one you saved' "${T}/err" || fail "a changed key of one's own host was not said: $(cat "${T}/err")"
"${HELPER}" new.example ssh-ed25519 "${CHANGED}" HOSTNAME 2>"${T}/err" >/dev/null
[[ ! -s "${T}/err" ]] || fail "a first connection to a host was said"
# The same from a file too long for the shell, which grep and ssh-keygen read, with plain names and hashed ones
said() { "${HELPER}" "$1" ssh-ed25519 "$2" HOSTNAME 2>&1 >/dev/null; }
for hashed in no yes; do
    for i in {1..300}; do echo "h${i}.example ssh-ed25519 ${OTHER}"; done >"${HOME}/.ssh/known_hosts"
    [[ "${hashed}" == no ]] || ssh-keygen -H -f "${HOME}/.ssh/known_hosts" >/dev/null 2>&1
    rm -f "${HOME}/.ssh/known_hosts.old"
    [[ -z "$(said h7.example "${OTHER}")" ]] || fail "long file (hashed: ${hashed}): a saved key was said"
    [[ "$(said h7.example "${CHANGED}")" == *'not the one you saved'* ]] || fail "long file (hashed: ${hashed}): a changed key"
    [[ -z "$(said new.example "${CHANGED}")" ]] || fail "long file (hashed: ${hashed}): a first connection was said"
    [[ "$(said github.com "${OTHER}")" == *'not one it publishes'* ]] || fail "long file (hashed: ${hashed}): a shipped host"
    echo "github.com ssh-ed25519 ${OTHER}" >>"${HOME}/.ssh/known_hosts"
    [[ -z "$(said github.com "${OTHER}")" ]] || fail "long file (hashed: ${hashed}): a shipped host's saved key was said"
done
# A file with Windows line endings, which ssh reads as any other: a saved key is not said, a changed one still is
for lines in 3 300; do
    { for ((i = 1; i <= lines; i++)); do echo "h${i}.example ssh-ed25519 ${OTHER}"; done
      echo "github.com ssh-ed25519 ${OTHER}"; } | sed 's/$/\r/' >"${HOME}/.ssh/known_hosts"
    [[ -z "$(said h2.example "${OTHER}")" ]] || fail "Windows line endings, ${lines} lines: a saved key was said"
    [[ -z "$(said github.com "${OTHER}")" ]] || fail "Windows line endings, ${lines} lines: a shipped host's saved key was said"
    [[ "$(said h2.example "${CHANGED}")" == *'not the one you saved'* ]] || fail "Windows line endings, ${lines} lines: a changed key"
done

# --- `ame security known-hosts check`, with stand-ins for the host and the page it publishes on --------------
CHECK="${ROOT}/usr/libexec/amethystora-known-hosts-check"
mkdir -p "${T}/stub"
cat >"${T}/stub/curl" <<'STUB'
#!/usr/bin/sh
while [ $# -gt 0 ]; do [ "$1" = -o ] && { cp "${T_PAGE}" "$2"; exit 0; }; shift; done
exit 1
STUB
cat >"${T}/stub/ssh-keyscan" <<'STUB'
#!/usr/bin/sh
cat "${T_SCAN}"
STUB
chmod +x "${T}/stub/"*
check() { PATH="${T}/stub:${PATH}" T_PAGE="${T}/page" T_SCAN="${T}/scan" AMETHYSTORA_YES=1 "${CHECK}" "$@"; }
awk '$1 == "git.sr.ht" { print $1, $2, $3 }' "${SHIPPED}" >"${T}/scan"
{ echo '<pre>'; cat "${T}/scan"; echo '</pre>'; } >"${T}/page"
printf 'git.sr.ht ssh-ed25519 %s\nother.example ssh-ed25519 %s\n' "${OTHER}" "${OTHER}" >"${HOME}/.ssh/known_hosts"
check git.sr.ht >"${T}/out" 2>&1 || fail "check of published keys: $(cat "${T}/out")"
grep -q "other.example" "${HOME}/.ssh/known_hosts" && ! grep -q "git.sr.ht ssh-ed25519 ${OTHER}" "${HOME}/.ssh/known_hosts" &&
    [[ "$(grep -c '^git.sr.ht ' "${HOME}/.ssh/known_hosts")" == 3 ]] || fail "the keys were not saved in place of the old one"
# A key the page does not publish: refused, nothing saved
echo "git.sr.ht ssh-ed25519 ${OTHER}" >>"${T}/scan"
cp "${HOME}/.ssh/known_hosts" "${T}/before"
status=0
check git.sr.ht >"${T}/out" 2>&1 || status=$?
[[ "${status}" == 2 ]] && cmp -s "${T}/before" "${HOME}/.ssh/known_hosts" && grep -q 'NOT published' "${T}/out" ||
    fail "an unpublished key: ${status} $(cat "${T}/out")"
for host in evil.example '-oProxyCommand=x' 'github.com; x' ''; do
    check "${host}" >/dev/null 2>&1 && fail "check took ${host@Q}"
done
rm -f "${HOME}/.ssh/known_hosts" "${HOME}/.ssh/known_hosts.old"

# The plan's limit, 5 ms a call, in processor time, so that a busy machine's waiting is not counted, the best of five
# rounds of twenty; where the shell alone takes more than a third of it, the limit is three times the shell. Your own
# host with its key saved costs the same whatever the length of your file, plain names or hashed ones
best() {
    local i low=999999999 took
    for i in 1 2 3 4 5; do
        # `times`' second line is what the children of this subshell have used
        took="$({
            for i in {1..20}; do "$@" >/dev/null 2>&1; done
            times
        } | awk 'function s(t, a) { split(t, a, /[ms]/); return a[1] * 60 + a[2] }
            NR == 2 { printf "%d", (s($1) + s($2)) * 1000000 / 20 }')"
        ((took < low)) && low="${took}"
    done
    echo "${low}"
}
shell="$(best /usr/bin/bash -p -c :)"
limit=$(( shell * 3 > 5000 ? shell * 3 : 5000 ))
within() { # WHAT CALL...
    local what="$1" took
    shift
    took="$(best "${HELPER}" "$@")"
    echo "test-known-hosts: ${what} took ${took} us (the shell alone ${shell} us)"
    (( took <= limit )) || fail "${what}: ${took} us a call, over ${limit}"
}
for lines in 150 5000; do
    for ((i = 1; i <= lines; i++)); do echo "h${i}.example ssh-ed25519 ${OTHER}"; done >"${HOME}/.ssh/known_hosts"
    within "github.com, ${lines} lines" github.com ssh-ed25519 "$(awk '/^github.com.*ssh-ed25519/ { print $3 }' "${SHIPPED}")" HOSTNAME
    within "github.com's order, ${lines} lines" github.com NONE NONE ORDER
    within "a saved host, ${lines} lines" h7.example ssh-ed25519 "${OTHER}" HOSTNAME
done
for ((i = 1; i <= 150; i++)); do echo "h${i}.example ssh-ed25519 ${OTHER}"; done >"${HOME}/.ssh/known_hosts"
within "a new host, 150 lines" new.example ssh-ed25519 "${CHANGED}" HOSTNAME

# --- A real ssh ---------------------------------------------------------------------------------------------
# A server of this test's own on a port of the loopback, and a config that has ssh ask the helper about a host
# "githost.test" whose shipped key is the one of the server, then one that is not
if ! command -v sshd >/dev/null; then
    echo "test-known-hosts: skipped the ssh runs: no sshd" >&2
    echo "test-known-hosts: ok"
    exit 0
fi
rm -f "${HOME}/.ssh/known_hosts"
ssh-keygen -q -t ed25519 -N '' -f "${T}/hostkey"
ssh-keygen -q -t ed25519 -N '' -f "${T}/other"
PORT=$((20000 + RANDOM % 20000))
cat >"${T}/sshd_config" <<EOF
Port ${PORT}
ListenAddress 127.0.0.1
HostKey ${T}/hostkey
PidFile ${T}/sshd.pid
AuthorizedKeysFile ${T}/authorized
PasswordAuthentication no
KbdInteractiveAuthentication no
UsePAM no
StrictModes no
Subsystem sftp internal-sftp
EOF
ssh-keygen -q -t ed25519 -N '' -f "${T}/id"
cp "${T}/id.pub" "${T}/authorized"
"$(command -v sshd)" -D -e -f "${T}/sshd_config" 2>"${T}/sshd.log" &
SSHD_PID=$!
for i in {1..50}; do
    { exec 3<>"/dev/tcp/127.0.0.1/${PORT}"; } 2>/dev/null && { exec 3>&-; break; }
    sleep 0.1
done

# The config ssh is given: the image's own drop-in's command (the installed helper), for hosts that stand in for the code hosts
config() {
    cat >"${T}/ssh_config" <<EOF
Host target.test
    HostKeyAlias target.test
Host *
    IdentityFile ${T}/id
    IdentitiesOnly yes
    KnownHostsCommand ${HELPER} %H %t %K %I
    UserKnownHostsFile ${HOME}/.ssh/known_hosts
    GlobalKnownHostsFile /dev/null
    StrictHostKeyChecking yes
    BatchMode yes
    ConnectTimeout 5
    Port ${PORT}
    HostName 127.0.0.1
    HostKeyAlias githost.test
EOF
}
shipped() { echo "${2:-githost.test} $(cut -d' ' -f1,2 "$1") # source: test" >"${T}/shipped"; }
export AMETHYSTORA_KNOWN_HOSTS="${T}/shipped"
connect() { ssh -F "${T}/ssh_config" "$@" true 2>"${T}/err"; }
config
# The published key is the server's: the host key passes. Whether the login then works depends on the account the
# test runs as (sshd refuses a locked one): what is asked here is the host key
shipped "${T}/hostkey.pub"
logins=0
if connect githost.test; then
    logins=1
else
    grep -q 'Permission denied' "${T}/err" || fail "the published key was not accepted: $(cat "${T}/err")"
fi
# The published key is another one: ssh refuses, and the helper said why before ssh's own words
shipped "${T}/other.pub"
connect githost.test && fail "a connection with a wrong key"
grep -q 'Host key verification failed' "${T}/err" && grep -q 'not one it publishes' "${T}/err" ||
    fail "a server with a key the host does not publish: $(cat "${T}/err")"
# Through a jump host, which asks the helper for itself and for the target
connect -J githost.test githost.test && fail "a jump with a wrong key"
grep -q 'not one it publishes' "${T}/err" || fail "a jump host's wrong key was not said: $(cat "${T}/err")"
if [[ "${logins}" == 1 ]]; then
    # The jump's key passes and the target's does not: the target is refused and named
    { shipped "${T}/hostkey.pub"; echo "target.test $(cut -d' ' -f1,2 "${T}/other.pub") # source: test" >>"${T}/shipped"; }
    connect -J githost.test target.test && fail "a target with a wrong key, through a jump"
    grep -q 'target.test offers is not one it publishes' "${T}/err" || fail "the target behind a jump: $(cat "${T}/err")"
    # Both published: the connection goes through, and scp and git with it
    echo "target.test $(cut -d' ' -f1,2 "${T}/hostkey.pub") # source: test" >>"${T}/shipped"
    sed -i "/^target.test $(cut -d' ' -f1,2 "${T}/other.pub" | sed 's/[\/&]/\\&/g') /d" "${T}/shipped"
    connect -J githost.test target.test || fail "through a jump with published keys: $(cat "${T}/err")"
    echo content >"${T}/file"
    scp -q -F "${T}/ssh_config" "githost.test:${T}/file" "${T}/copied" 2>"${T}/err" || fail "scp: $(cat "${T}/err")"
    if command -v git >/dev/null; then
        git init -q --bare "${T}/repo.git"
        GIT_SSH_COMMAND="ssh -F ${T}/ssh_config" git ls-remote "ssh://githost.test${T}/repo.git" 2>"${T}/err" ||
            fail "git over SSH: $(cat "${T}/err")"
    fi
    grep -q 'amethystora:' "${T}/err" && fail "a word over published keys: $(cat "${T}/err")"
else
    echo "test-known-hosts: skipped the jump-target, scp and git runs: no login for this account" >&2
fi
# A key the account saved itself wins over a stale shipped one, and nothing is said
shipped "${T}/other.pub"
echo "githost.test $(cut -d' ' -f1,2 "${T}/hostkey.pub")" >"${HOME}/.ssh/known_hosts"
connect githost.test || grep -q 'Permission denied' "${T}/err" || fail "the account's own key did not win: $(cat "${T}/err")"
grep -q 'amethystora:' "${T}/err" && fail "a warning over the account's own key: $(cat "${T}/err")"
# No shipped key for the host: ssh is as it was
rm -f "${HOME}/.ssh/known_hosts"
: >"${T}/shipped"
connect githost.test && fail "an unknown host was accepted"
grep -q 'Host key verification failed' "${T}/err" && ! grep -q 'amethystora:' "${T}/err" ||
    fail "a host the image ships nothing for: $(cat "${T}/err")"

echo "test-known-hosts: ok"
