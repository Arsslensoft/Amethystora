# vim: set ft=make :

set default-list

# A database or a mail catcher for a project in one line. ACTION: add NAME [AS] (postgres, mariadb, valkey (or redis), mailpit; --port N, --at-login), start AS, stop AS, remove AS (the data goes only if you say so, in a terminal), or list [--json]. It runs in a container of your own and listens on this computer only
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

# Run COMMAND held: its folder writable, your keys and logins hidden, no network unless you say --net list, open or slow:NAME (developer image)
[no-cd]
[positional-arguments]
run-closed *ARGS:
    #!/usr/bin/bash
    [[ -x /usr/libexec/amethystora-dev-run-closed ]] || exec /usr/libexec/amethystora-dx-only "ame dev run-closed"
    exec /usr/libexec/amethystora-dev-run-closed "$@"

# A bad network, on purpose: run COMMAND behind a slow one (train, 3g, lossy or edge); --port N reaches this computer's own port (developer image)
[no-cd]
[positional-arguments]
slow *ARGS:
    #!/usr/bin/bash
    [[ -x /usr/libexec/amethystora-dev-slow ]] || exec /usr/libexec/amethystora-dx-only "ame dev slow"
    exec /usr/libexec/amethystora-dev-slow "$@"

# Try a pull request in a clone thrown away afterwards, held: URL, then run -- COMMAND, shell, list or end (developer image)
[no-cd]
[positional-arguments]
try *ARGS:
    #!/usr/bin/bash
    [[ -x /usr/libexec/amethystora-dev-try ]] || exec /usr/libexec/amethystora-dx-only "ame dev try"
    exec /usr/libexec/amethystora-dev-try "$@"

# Installs that cannot read your keys: while on, npm, pip, cargo and the rest install and build held. ACTION: on, off or status (developer image)
[positional-arguments]
install-guard ACTION="status":
    #!/usr/bin/bash
    [[ -x /usr/libexec/amethystora-dev-install-guard ]] || exec /usr/libexec/amethystora-dx-only "ame dev install-guard"
    exec /usr/libexec/amethystora-dev-install-guard "$@"

# Read your own program's HTTPS for one run: -- COMMAND with a proxy made for it, or --keys with its TLS keys in the capture (developer image)
[no-cd]
[positional-arguments]
https *ARGS:
    #!/usr/bin/bash
    [[ -x /usr/libexec/amethystora-dev-https ]] || exec /usr/libexec/amethystora-dx-only "ame dev https"
    exec /usr/libexec/amethystora-dev-https "$@"
