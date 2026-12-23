# shellcheck shell=bash
# Why won't it work here? (`ame dev doctor`): the checks amethystora-doctor adds on the developer image, sourced by it
# with --dev or --only dev-*. They use its found and wanted, read only, and look at the project the command was run in
# (the nearest folder with a .git, under the home). Files are read in part, never through a symlink, and nothing from
# them is quoted but ports and file names.
#
# AMETHYSTORA_DOCTOR_ROOT is a folder standing in for / (proc, sys, tmp, usr/include, var/run), for
# build_files/shared/test-dev-doctor.sh.

R="${AMETHYSTORA_DOCTOR_ROOT:-}"
DEV_PLAYBOOK=playbook/wont-work-here
DEV_PROJECT=""

dev_project() {
    local folder="${PWD}" home
    home="$(realpath -- "${HOME}" 2>/dev/null)" || return 0
    folder="$(realpath -- "${folder}" 2>/dev/null)" || return 0
    [[ "${folder}" == "${home}"/* ]] || return 0
    while [[ "${folder}" != "${home}" ]]; do
        if [[ -e "${folder}/.git" ]]; then
            DEV_PROJECT="${folder}"
            return 0
        fi
        folder="${folder%/*}"
    done
}
dev_project

# The start of a project file, when it is a file and neither it nor its folder is a link
dev_read() {
    local file="${DEV_PROJECT}/$1"
    [[ -n "${DEV_PROJECT}" && -f "${file}" && ! -L "${file}" && ! -L "${file%/*}" ]] || return 0
    head -c 262144 -- "${file}" 2>/dev/null | tr -d '\000'
    echo
}

# Whether a project file has a line that matches (read whole first: under pipefail an early match would end the writer)
dev_has() { grep -qE -- "$2" <<<"$(dev_read "$1")"; }

# The compose files and dev container files there are
DEV_COMPOSE=()
DEV_CONTAINER=()
if [[ -n "${DEV_PROJECT}" ]]; then
    for name in compose.yaml compose.yml docker-compose.yaml docker-compose.yml .devcontainer/compose.yaml \
        .devcontainer/docker-compose.yml .devcontainer/docker-compose.yaml; do
        [[ -f "${DEV_PROJECT}/${name}" ]] && DEV_COMPOSE+=("${name}")
    done
    for name in .devcontainer/devcontainer.json .devcontainer.json; do
        [[ -f "${DEV_PROJECT}/${name}" ]] && DEV_CONTAINER+=("${name}")
    done
fi

# "PORT FILE" for every port of this computer the project's files ask for
dev_ports() {
    local name
    for name in "${DEV_COMPOSE[@]}"; do
        dev_read "${name}" | grep -E "^[[:space:]]*-[[:space:]]*[\"']?([0-9.]+:)?[0-9]{1,5}:[0-9]{1,5}(/(tcp|udp))?[\"']?[[:space:]]*(#.*)?\$" |
            sed -E "s/^[[:space:]]*-[[:space:]]*[\"']?([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:)?([0-9]+):.*/\2/" | sed "s|\$| ${name}|"
    done
    for name in .env .env.local; do
        dev_read "${name}" | sed -nE "s/^(PORT|APP_PORT|HTTP_PORT|SERVER_PORT|VITE_PORT)=[\"']?([0-9]{1,5})[\"']?[[:space:]]*\$/\2/p" | sed "s|\$| ${name}|"
    done
}

if wanted dev-watchers; then
    used="$(t find "${R}"/proc/[0-9]*/fd -maxdepth 1 -lname 'anon_inode:inotify' -printf '%h/../fdinfo/%f\n' |
        head -n 4000 | xargs -r -d '\n' grep -h '^inotify wd:' 2>/dev/null | wc -l)"
    most="$(cat "${R}/proc/sys/fs/inotify/max_user_watches" 2>/dev/null)"
    if [[ "${most}" =~ ^[0-9]+$ ]] && ((most > 0 && used * 100 / most >= 80)); then
        found dev-watchers warning "${DEV_PLAYBOOK}" "Your programs watch ${used} files and folders of the ${most} allowed: a dev server or editor may stop noticing changes"
    fi
fi

if wanted dev-ports || wanted dev-low-port; then
    DEV_PORTS="$(dev_ports | sort -un -k1,1 | head -n 40)"
fi
if wanted dev-ports && [[ -n "${DEV_PORTS:-}" ]]; then
    listening=" $(t ss -tlnH | awk '{ n = split($4, a, ":"); print a[n] }' | sort -u | tr '\n' ' ')"
    while read -r port file; do
        [[ "${listening}" == *" ${port} "* ]] &&
            found dev-ports warning "${DEV_PLAYBOOK}" "Port ${port}, which ${file} asks for, is taken (ame dev ports says by what)"
    done <<<"${DEV_PORTS}"
fi
if wanted dev-low-port && [[ -n "${DEV_PORTS:-}" ]]; then
    first="$(cat "${R}/proc/sys/net/ipv4/ip_unprivileged_port_start" 2>/dev/null)"
    [[ "${first}" =~ ^[0-9]+$ ]] || first=1024
    while read -r port file; do
        ((10#${port} < first)) &&
            found dev-low-port problem "${DEV_PLAYBOOK}" "${file} asks for port ${port}: below ${first}, a container of your own cannot take it"
    done <<<"${DEV_PORTS}"
fi

if wanted dev-bind-label && [[ "$(cat "${R}/sys/fs/selinux/enforce" 2>/dev/null)" == 1 ]]; then
    for name in "${DEV_COMPOSE[@]}"; do
        unlabelled="$(dev_read "${name}" |
            grep -E "^[[:space:]]*-[[:space:]]*[\"']?(\.|\.\.|\.{1,2}/[^:\"']*|/[^:\"']*|~[^:\"']*|\\\$\{?PWD\}?[^:\"']*):/[^:\"']*(:[a-yA-Y,]*)?[\"']?[[:space:]]*(#.*)?\$" |
            grep -vcE 'docker\.sock|podman\.sock|:/etc/localtime')"
        ((unlabelled > 0)) &&
            found dev-bind-label problem "${DEV_PLAYBOOK}" "${name} mounts ${unlabelled} folder(s) of this computer without :Z or :z: SELinux refuses the container what is in them"
    done
fi

if wanted dev-docker-socket && [[ -n "${DEV_PROJECT}" && -z "${DOCKER_HOST:-}" && ! -S "${R}/var/run/docker.sock" ]]; then
    for name in "${DEV_COMPOSE[@]}" "${DEV_CONTAINER[@]}" package.json pom.xml build.gradle build.gradle.kts go.mod requirements.txt; do
        if dev_has "${name}" 'docker\.sock|testcontainers'; then
            found dev-docker-socket problem "${DEV_PLAYBOOK}" "${name} wants Docker's socket, which is off here and DOCKER_HOST is not set: ame dev docker on"
            break
        fi
    done
fi

if wanted dev-headers && [[ -n "${DEV_PROJECT}" ]]; then
    missing=()
    lock="$(dev_read Cargo.lock)"
    while read -r crate header; do
        grep -qxF "name = \"${crate}\"" <<<"${lock}" && [[ ! -e "${R}/usr/include/${header}" ]] && missing+=("${header} (${crate})")
    done <<'HEADERS'
openssl-sys openssl/ssl.h
libsqlite3-sys sqlite3.h
pq-sys libpq-fe.h
alsa-sys alsa/asoundlib.h
libdbus-sys dbus-1.0/dbus/dbus.h
libudev-sys libudev.h
HEADERS
    python="$(dev_read requirements.txt; dev_read pyproject.toml)"
    if grep -qE '(^|["'\''[:space:]])psycopg2([^-a-z]|$)' <<<"${python}" && [[ ! -e "${R}/usr/include/libpq-fe.h" ]]; then
        missing+=("libpq-fe.h (psycopg2)")
    fi
    ((${#missing[@]})) &&
        found dev-headers problem "${DEV_PLAYBOOK}" "Headers missing for a native build: $(printf '%s, ' "${missing[@]}" | sed 's/, $//'). Build in a container (ame pkg, or a dev container)"
fi

if wanted dev-tmp; then
    used="$(t df --output=pcent "${R}/tmp" | tail -n 1 | tr -dc '0-9')"
    [[ "${used}" =~ ^[0-9]+$ ]] && ((used >= 85)) &&
        found dev-tmp warning "${DEV_PLAYBOOK}" "/tmp, which lives in memory, is ${used}% full: a large build there fails (TMPDIR=/var/tmp builds on disk)"
fi

if wanted dev-cpuset; then
    for name in "${DEV_COMPOSE[@]}" "${DEV_CONTAINER[@]}"; do
        if dev_has "${name}" 'cpuset'; then
            controllers="$(cat "${R}/sys/fs/cgroup/user.slice/user-${UID}.slice/user@${UID}.service/cgroup.controllers" 2>/dev/null)"
            [[ " ${controllers} " == *" cpuset "* ]] ||
                found dev-cpuset problem "${DEV_PLAYBOOK}" "${name} pins processors (cpuset), which a container of your own cannot do here: remove that line"
            break
        fi
    done
fi

# A project with code a debugger or a profiler is used on
dev_native=false
for name in Cargo.toml CMakeLists.txt Makefile meson.build go.mod; do
    [[ -n "${DEV_PROJECT}" && -f "${DEV_PROJECT}/${name}" ]] && dev_native=true
done

if wanted dev-ptrace && [[ "${dev_native}" == true || -n "${ONLY}" ]]; then
    scope="$(cat "${R}/proc/sys/kernel/yama/ptrace_scope" 2>/dev/null)"
    [[ "${scope}" =~ ^[1-3]$ ]] &&
        found dev-ptrace info "${DEV_PLAYBOOK}" "A debugger cannot attach to a program already running (ptrace_scope ${scope}): start the program from the debugger"
fi
if wanted dev-perf && [[ "${dev_native}" == true || -n "${ONLY}" ]]; then
    paranoid="$(cat "${R}/proc/sys/kernel/perf_event_paranoid" 2>/dev/null)"
    [[ "${paranoid}" =~ ^[0-9]+$ ]] && ((paranoid >= 2)) &&
        found dev-perf info "${DEV_PLAYBOOK}" "perf record -g is refused (perf_event_paranoid ${paranoid}): ame dev profile -- COMMAND samples your own program without it"
fi

if wanted dev-files; then
    limit="$(ulimit -Sn)"
    [[ "${limit}" =~ ^[0-9]+$ ]] && ((limit <= 1024)) &&
        found dev-files info "${DEV_PLAYBOOK}" "This shell allows ${limit} open files: a large build or test run may fail with Too many open files (ulimit -n 65536)"
fi
