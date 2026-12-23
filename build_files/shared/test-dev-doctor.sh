#!/usr/bin/bash
# Why won't it work here? (ame dev doctor): the developer checks of amethystora-doctor on a made-up project and a made-up
# /proc and /sys, for 01-tests-dx.sh. Each cause is found once with its playbook; a project with none is left alone; a
# link in the project is not followed; and the plain doctor runs none of them.
#   bash test-dev-doctor.sh [DOCTOR [CHECKS-FOLDER]]

set -uo pipefail

DOCTOR="$(realpath "${1:-/usr/libexec/amethystora-doctor}")"
AMETHYSTORA_DEV_LIB="$(realpath "${2:-/usr/lib/amethystora/dev}")"
export AMETHYSTORA_DEV_LIB
ROOT="$(mktemp -d)"
ROOT="$(realpath "${ROOT}")"
trap 'rm -rf "${ROOT:?}"' EXIT
export HOME="${ROOT}/home" AMETHYSTORA_DOCTOR_ROOT="${ROOT}/sys"
unset DOCKER_HOST
project="${HOME}/project"
sys="${ROOT}/sys"
mkdir -p "${project}/.git" "${project}/.devcontainer" "${HOME}/clean/.git" "${ROOT}/bin" \
    "${sys}/tmp" "${sys}/usr/include" "${sys}/sys/fs/selinux" "${sys}/proc/sys/fs/inotify" "${sys}/proc/sys/net/ipv4" \
    "${sys}/proc/sys/kernel/yama" "${sys}/proc/100/fd" "${sys}/proc/100/fdinfo" \
    "${sys}/sys/fs/cgroup/user.slice/user-${UID}.slice/user@${UID}.service"
failed=0
fail() {
    echo "test-dev-doctor: $*" >&2
    failed=1
}

printf '#!/bin/sh\necho "LISTEN 0 128 127.0.0.1:5432 0.0.0.0:*"\necho "LISTEN 0 128 [::]:631 [::]:*"\n' >"${ROOT}/bin/ss"
printf '#!/bin/sh\nprintf "Use%%%%\\n 91%%%%\\n"\n' >"${ROOT}/bin/df"
chmod +x "${ROOT}/bin/ss" "${ROOT}/bin/df"
export PATH="${ROOT}/bin:${PATH}"

echo 1 >"${sys}/sys/fs/selinux/enforce"
echo 10 >"${sys}/proc/sys/fs/inotify/max_user_watches"
echo 1024 >"${sys}/proc/sys/net/ipv4/ip_unprivileged_port_start"
echo 1 >"${sys}/proc/sys/kernel/yama/ptrace_scope"
echo 2 >"${sys}/proc/sys/kernel/perf_event_paranoid"
echo "cpu memory pids" >"${sys}/sys/fs/cgroup/user.slice/user-${UID}.slice/user@${UID}.service/cgroup.controllers"
ln -s anon_inode:inotify "${sys}/proc/100/fd/3"
for i in $(seq 9); do echo "inotify wd:${i} ino:1" >>"${sys}/proc/100/fdinfo/3"; done

cat >"${project}/compose.yaml" <<'YAML'
services:
  db:
    image: postgres
    ports:
      - "5432:5432"
      - 127.0.0.1:80:8080
      - 9999:9999
    volumes:
      - ./data:/var/lib/postgresql/data
      - ./conf:/etc/conf:Z
      - cache:/cache
      - /var/run/docker.sock:/var/run/docker.sock
    cpuset: "0,1"
YAML
printf 'DB_PORT=5432\nPORT=631\n' >"${project}/.env"
printf '[[package]]\nname = "openssl-sys"\nversion = "1"\n' >"${project}/Cargo.lock"
echo '[package]' >"${project}/Cargo.toml"
printf 'flask\npsycopg2==2.9\n' >"${project}/requirements.txt"

run() { (cd "$1" && bash -c 'ulimit -Sn 1024; exec bash "$0" "$@"' "${DOCTOR}" "${@:2}"); }
out="$(run "${project}" --dev --json)" || fail "the checks failed"
ids="$(jq -r '.findings[].id' <<<"${out}" | sort | uniq -c | awk '{ printf "%s:%s ", $2, $1 }')"
expected="dev-bind-label:1 dev-cpuset:1 dev-docker-socket:1 dev-files:1 dev-headers:1 dev-low-port:2 dev-perf:1 dev-ports:2 dev-ptrace:1 dev-tmp:1 dev-watchers:1 "
[[ "${ids}" == "${expected}" ]] || fail "found ${ids}
${out}"
jq -e 'all(.findings[]; .playbook == "playbook/wont-work-here")' <<<"${out}" >/dev/null || fail "a finding names no playbook"
jq -r '.findings[] | select(.id == "dev-bind-label").evidence' <<<"${out}" | grep ' 1 folder' >/dev/null || fail "the labelled, named or socket mount was counted"
jq -r '.findings[] | select(.id == "dev-headers").evidence' <<<"${out}" | grep 'openssl/ssl.h.*libpq-fe.h' >/dev/null || fail "the headers are not named"
run "${project}" --only dev-tmp >/dev/null && fail "--only says nothing is wrong while something is"

clean="$(run "${HOME}/clean" --dev --json)"
jq -r '.findings[].id' <<<"${clean}" | grep -E 'dev-(ports|low-port|bind-label|docker-socket|headers|cpuset)' >/dev/null &&
    fail "a project with nothing wrong was blamed: ${clean}"

# A link in the project is not read
mkdir -p "${HOME}/linked/.git"
ln -s "${project}/compose.yaml" "${HOME}/linked/compose.yaml"
run "${HOME}/linked" --dev --json | jq -r '.findings[].id' | grep -E 'dev-(low-port|bind-label)' >/dev/null && fail "a linked file was read"

run "${project}" --only dev-nothing --json | jq -e '.findings == []' >/dev/null || fail "an unknown check found something"
run "${project}" --json | jq -e '[.findings[] | select(.id | startswith("dev-"))] == []' >/dev/null ||
    fail "the plain doctor ran the developer checks"

exit "${failed}"
