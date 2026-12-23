# vim: set ft=make :

set default-list

# A database or a mail catcher for a project in one line. ACTION: add NAME [AS] (postgres, mariadb, valkey (or redis), mailpit; --port N, --at-login), start AS, stop AS, remove AS (the data goes only if you say so, in a terminal), or list [--json]; on the developer image also save AS NAME, restore AS NAME, states AS, drop AS NAME, and branch AS on|off (one set of data per branch of the project you are in). It runs in a container of your own and listens on this computer only
[no-cd]
[positional-arguments]
service ACTION="" *ARGS:
    @/usr/libexec/amethystora-dev-services "$@"

# Docker's socket, off until this turns it on, as whoever reaches it is as good as root (developer image). ACTION: on, off, or nothing to see which
[positional-arguments]
docker ACTION="":
    #!/usr/bin/bash
    [[ -x /usr/libexec/amethystora-docker-socket ]] || exec /usr/libexec/amethystora-dx-only docker
    exec /usr/libexec/amethystora-docker-socket ask "$@"

# Which program or container listens on which port, in which project folder; your own only, the rest is "another account" (--json for a program)
[positional-arguments]
ports *ARGS:
    @/usr/libexec/amethystora-dev-services ports "$@"

# Whether a graphics card can be used by a container here (CUDA, ROCm, the render node), step by step, changing nothing. --pull fetches the small image the container step runs, after saying its size; --deep runs a short computation in it (NVIDIA only); --json for a program
[positional-arguments]
gpu *ARGS:
    @/usr/libexec/amethystora-gpu-compute "$@"

# Another system in a virtual machine of your own, without libvirt (developer image). ACTION: new fedora|debian|ubuntu [--share DIR], new windows --iso FILE, open NAME, stop NAME, remove NAME, or list. A shared folder is read-only inside, and closing the window ends the machine
[no-cd]
[positional-arguments]
vm ACTION="list" *ARGS:
    #!/usr/bin/bash
    [[ -x /usr/libexec/amethystora-dev-vm ]] || exec /usr/libexec/amethystora-dx-only "ame dev vm"
    # new makes the machine and opens it: one line
    if [[ "${1:-}" == new && -n "${2:-}" ]]; then
        /usr/libexec/amethystora-dev-vm "$@" || exit $?
        exec /usr/libexec/amethystora-dev-vm start "$2"
    fi
    exec /usr/libexec/amethystora-dev-vm "${1:-list}" "${@:2}"

# Record one run of a program, to step through it forwards and backwards later (developer image; rr). ame dev record -- ./a.out. The recording holds the program's memory, secrets included
[no-cd]
[positional-arguments]
record *ARGS:
    @[[ -x /usr/libexec/amethystora-dev-rr ]] || exec /usr/libexec/amethystora-dx-only "ame dev record"; exec /usr/libexec/amethystora-dev-rr record "$@"

# Replay a recording of ame dev record in gdb, forwards and backwards (developer image): the last one, or TRACE
[no-cd]
[positional-arguments]
replay *ARGS:
    @[[ -x /usr/libexec/amethystora-dev-rr ]] || exec /usr/libexec/amethystora-dx-only "ame dev replay"; exec /usr/libexec/amethystora-dev-rr replay "$@"

# The programs a developer feature fetches on first use (developer image): list, fetch NAME (asks first), or remove NAME
[positional-arguments]
tools ACTION="list" *ARGS:
    @[[ -x /usr/libexec/amethystora-dev-tools ]] || exec /usr/libexec/amethystora-dx-only "ame dev tools"; exec /usr/libexec/amethystora-dev-tools "${1:-list}" "${@:2}"
# A project's dependencies with known holes (developer image): reads the lock files under DIR (here by default) against OSV's lists, downloaded whole, with nothing about the project sent. refresh [now|weekly|off] renews the lists; --json for a program
[positional-arguments]
audit *ARGS:
    #!/usr/bin/bash
    [[ -x /usr/libexec/amethystora-dev-audit ]] || exec /usr/libexec/amethystora-dx-only "ame dev audit"
    exec /usr/libexec/amethystora-dev-audit "$@"

# Which folders count as your projects, for ame dev clean, doctor and the crash card: every folder under your home with a .git, or only those you add. ACTION: list, add PATH or remove PATH (developer image)
[no-cd]
[no-exit-message]
[positional-arguments]
projects *ARGS:
    @[[ -x /usr/libexec/amethystora-dev-projects ]] || exec /usr/libexec/amethystora-dx-only "ame dev projects"
    @/usr/libexec/amethystora-dev-projects "$@"

# Room back from old builds: the folders in your projects that a build makes again (node_modules, target, .venv and the like), oldest project first; only the ones you tick are deleted, and each tool's own cache on a yes. PATH: one folder instead of all (--json to list for a program) (developer image)
[no-cd]
[no-exit-message]
[positional-arguments]
clean *ARGS:
    @[[ -x /usr/libexec/amethystora-dev-clean ]] || exec /usr/libexec/amethystora-dx-only "ame dev clean"
    @/usr/libexec/amethystora-dev-clean "$@"

# Where does the time go? Runs COMMAND under perf, sampling your own program only, and opens a flame graph of it in your browser: ame dev profile -- COMMAND... (--keep keeps perf's data, --no-open only writes the page). For Python add -X perf (developer image)
[no-cd]
[no-exit-message]
[positional-arguments]
profile *ARGS:
    @[[ -x /usr/libexec/amethystora-dev-profile ]] || exec /usr/libexec/amethystora-dx-only "ame dev profile"
    @/usr/libexec/amethystora-dev-profile "$@"

# Stop a secret before it is committed: every commit, in every repository, is looked at for keys and private keys before git makes it. ACTION: on, off, status, or allow HASH for a value that is no secret (developer image)
[no-exit-message]
[positional-arguments]
secrets *ARGS:
    @[[ -x /usr/libexec/amethystora-dev-secrets ]] || exec /usr/libexec/amethystora-dx-only "ame dev secrets"
    @/usr/libexec/amethystora-dev-secrets "$@"

# The right name on every commit: a name, address and Vault key for each folder of work. ACTION: nothing (which one git takes here), list, add NAME --email ADDRESS --key VAULT-KEY (--path DIR | --remote PATTERN) [--user-name "Full Name"], or remove NAME (developer image)
[no-cd]
[no-exit-message]
[positional-arguments]
identity *ARGS:
    @[[ -x /usr/libexec/amethystora-dev-identity ]] || exec /usr/libexec/amethystora-dx-only "ame dev identity"
    @/usr/libexec/amethystora-dev-identity "$@"

# Why won't this project build or run here? File watchers, ports, container mounts, Docker's socket, headers, limits, each with what fixes it; run it in the project. Reads only (developer image)
[no-cd]
[no-exit-message]
doctor:
    @[[ -r /usr/lib/amethystora/dev/doctor.sh ]] || exec /usr/libexec/amethystora-dx-only "ame dev doctor"
    @/usr/libexec/amethystora-doctor --dev

# Why did it crash? A program of your projects that dies with a dump is named in the pill, with its stack trace and a debugger. ACTION: nothing (on or off), on, off, last, trace [PID] or debug [PID] (developer image)
[no-exit-message]
[positional-arguments]
crash *ARGS:
    @[[ -x /usr/libexec/amethystora-dev-crash ]] || exec /usr/libexec/amethystora-dx-only "ame dev crash"
    @/usr/libexec/amethystora-dev-crash "$@"
