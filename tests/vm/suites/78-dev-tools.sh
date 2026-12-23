#!/usr/bin/bash
# The developer image's tools, in the test account's session (the other images only answer that they need it):
# - a commit with a key is stopped by the hook ame dev secrets turns on, and the key is never printed;
# - ame dev doctor finds what a made-up project holds, in the folder it was run in;
# - ame dev clean offers what a build made again and deletes nothing unasked;
# - a program of a project that crashes is described, and its stack has no environment or command line;
# - a cache's data saved, changed and restored (needs Docker Hub; without it, that part is skipped).
# vmlab-paths: @sf/usr/libexec/amethystora-dev-* @dx/usr/libexec/amethystora-dev-* @dx/usr/libexec/amethystora-git-secrets @dx/usr/lib/amethystora/dev/* @sf/*just/dev.just
source "$(dirname "$0")/lib.sh"

same() { if [[ "$2" == "$3" ]]; then ok "$1"; else not_ok "$1" "expected: $3" "found: $2"; fi; }
HOME_DIR="/var/home/${TEST_USER}"
WORK="${HOME_DIR}/devsec-tools"

wait_for 300 has_session || { not_ok "the test account has a session"; finish; }
if [[ ! -x /usr/libexec/amethystora-dev-secrets ]]; then
    if in_session ame dev doctor 2>&1 | grep -q 'developer image'; then
        ok "without the developer image, ame dev doctor says which image has it"
    else
        not_ok "without the developer image, ame dev doctor says which image has it" "$(in_session ame dev doctor 2>&1)"
    fi
    finish
fi

as_user "rm -rf '${WORK}'; git init -q '${WORK}'"
# Made here, so that nothing in the repository looks like a real one
TOKEN="gh""p_$(head -c 30 /dev/urandom | od -An -tx1 | tr -d ' \n' | head -c 36)"

# --- A secret before a commit ---------------------------------------------------------------------------------------------
check "ame dev secrets on" in_session ame dev secrets on
printf 'TOKEN = "%s"\n' "${TOKEN}" >"${WORK}/config.py"
chown "${TEST_USER}:" "${WORK}/config.py"
OUT="$(in_session "cd '${WORK}' && git add config.py && git -c user.name=lab -c user.email=lab@example.org commit -qm secret" 2>&1)"
STATUS=$?
((STATUS != 0)) && ok "a commit with a key is stopped" || not_ok "a commit with a key is stopped" "${OUT}"
grep -q 'config.py:1' <<<"${OUT}" && ok "the file and line are named" || not_ok "the file and line are named" "${OUT}"
grep -q "${TOKEN}" <<<"${OUT}" && not_ok "the key is not printed" || ok "the key is not printed"
check "git commit --no-verify skips it" in_session "cd '${WORK}' && git -c user.name=lab -c user.email=lab@example.org commit -qm secret --no-verify"
check "ame dev secrets off" in_session ame dev secrets off

# --- Why it won't work here -------------------------------------------------------------------------------------------------
printf 'services:\n  web:\n    ports:\n      - "80:8080"\n    volumes:\n      - ./data:/data\n' >"${WORK}/compose.yaml"
chown "${TEST_USER}:" "${WORK}/compose.yaml"
OUT="$(in_session "cd '${WORK}' && ame dev doctor" 2>&1)"
grep -q 'port 80' <<<"${OUT}" && ok "ame dev doctor reads the project it was run in" || not_ok "ame dev doctor reads the project it was run in" "${OUT}"
if ! selinuxenabled; then skip "SELinux is off here: the mount it refuses"; else
grep -q ':Z' <<<"${OUT}" && ok "and names the mount SELinux refuses" || not_ok "and names the mount SELinux refuses" "${OUT}"
fi

# --- Room back from old builds ------------------------------------------------------------------------------------------------
as_user "mkdir -p '${WORK}/node_modules/pkg' && echo '{}' >'${WORK}/package.json' && head -c 100000 /dev/zero >'${WORK}/node_modules/pkg/f'"
OUT="$(in_session "cd '${WORK}' && ame dev clean --json ." 2>&1)"
grep -q 'node_modules' <<<"${OUT}" && ok "ame dev clean lists what a build makes again" || not_ok "ame dev clean lists what a build makes again" "${OUT}"
in_session "ame dev clean '${WORK}'" </dev/null >/dev/null 2>&1
[[ -e "${WORK}/node_modules/pkg/f" ]] && ok "and deletes nothing without a tick" || not_ok "and deletes nothing without a tick"

# --- Why did it crash --------------------------------------------------------------------------------------------------------------
if [[ -e /etc/systemd/coredump.conf.d/60-amethystora-off.conf ]]; then
    skip "crash dumps are off here"
else
    as_user "cp /usr/bin/sleep '${WORK}/server'"
    in_session "cd '${WORK}'; ./server 60 & P=\$!; sleep 1; kill -SEGV \$P; wait \$P" >/dev/null 2>&1
    if wait_for 60 bash -c "runuser -u '${TEST_USER}' -- env XDG_RUNTIME_DIR=/run/user/$(id -u "${TEST_USER}") ame dev crash last | grep -q server"; then
        ok "a crash of a project's program is known"
    else
        not_ok "a crash of a project's program is known" "$(in_session ame dev crash last 2>&1)"
    fi
    OUT="$(in_session ame dev crash trace 2>&1)"
    grep -q 'Stack trace of thread' <<<"${OUT}" && ok "with its stack trace" || not_ok "with its stack trace" "${OUT}"
    grep -qE 'COREDUMP_(ENVIRON|CMDLINE)' <<<"${OUT}" && not_ok "and neither its environment nor its command line" || ok "and neither its environment nor its command line"
fi

# --- A database's data, saved and brought back ------------------------------------------------------------------------------------
in_session ame dev service add valkey toolscache >/dev/null 2>&1
in_session ame dev service start toolscache >/dev/null 2>&1
if ! wait_for 240 bash -c 'exec 3<>/dev/tcp/127.0.0.1/6379'; then
    skip "the lab cannot pull the image from Docker Hub"
else
    put() { in_session "podman exec amethystora-dev-toolscache sh -c 'echo $1 >/data/marker'"; }
    got() { in_session "podman exec amethystora-dev-toolscache cat /data/marker"; }
    put first
    check "ame dev service save toolscache one" in_session ame dev service save toolscache one
    put second
    check "ame dev service restore toolscache one" in_session ame dev service restore toolscache one --yes
    wait_for 60 bash -c 'exec 3<>/dev/tcp/127.0.0.1/6379'
    same "the data is what was saved" "$(got)" first
    check "ame dev service drop toolscache one" in_session ame dev service drop toolscache one --yes
fi

# What the suite made, taken away
in_session ame dev service stop toolscache >/dev/null 2>&1
in_session "ame dev service remove toolscache </dev/null; podman volume rm -f amethystora-dev-toolscache" >/dev/null 2>&1
as_user "rm -rf '${WORK}'"
finish
