# vim: set ft=make :

set default-list

# A database or a mail catcher for a project in one line. ACTION: add NAME [AS] (postgres, mariadb, valkey (or redis), mailpit; --port N, --at-login), start AS, stop AS, remove AS (the data goes only if you say so, in a terminal), or list [--json]; on the developer image also save AS NAME, restore AS NAME, states AS, drop AS NAME, and branch AS on|off (one set of data per branch of the project you are in). It runs in a container of your own and listens on this computer only
[positional-arguments]
[no-cd]
service ACTION="" *ARGS:
    @/usr/libexec/amethystora-dev-services "$@"

# Which program or container listens on which port, in which project folder; your own only, the rest is "another account" (--json for a program)
[positional-arguments]
ports *ARGS:
    @/usr/libexec/amethystora-dev-services ports "$@"

# Whether a graphics card can be used by a container here (CUDA, ROCm, the render node), step by step, changing nothing. --pull fetches the small image the container step runs, after saying its size; --deep runs a short computation in it (NVIDIA only); --json for a program
[positional-arguments]
gpu *ARGS:
    @/usr/libexec/amethystora-gpu-compute "$@"

# Which folders count as your projects, for ame dev clean, doctor and the crash card: every folder under your home with a .git, or only those you add. ACTION: list, add PATH or remove PATH (developer image)
[no-exit-message]
[positional-arguments]
[no-cd]
projects *ARGS:
    @[[ -x /usr/libexec/amethystora-dev-projects ]] || exec /usr/libexec/amethystora-dx-only "ame dev projects"
    @/usr/libexec/amethystora-dev-projects "$@"

# Room back from old builds: the folders in your projects that a build makes again (node_modules, target, .venv and the like), oldest project first; only the ones you tick are deleted, and each tool's own cache on a yes. PATH: one folder instead of all (--json to list for a program) (developer image)
[no-exit-message]
[positional-arguments]
[no-cd]
clean *ARGS:
    @[[ -x /usr/libexec/amethystora-dev-clean ]] || exec /usr/libexec/amethystora-dx-only "ame dev clean"
    @/usr/libexec/amethystora-dev-clean "$@"

# Where does the time go? Runs COMMAND under perf, sampling your own program only, and opens a flame graph of it in your browser: ame dev profile -- COMMAND... (--keep keeps perf's data, --no-open only writes the page). For Python add -X perf (developer image)
[no-exit-message]
[positional-arguments]
[no-cd]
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
[no-exit-message]
[positional-arguments]
[no-cd]
identity *ARGS:
    @[[ -x /usr/libexec/amethystora-dev-identity ]] || exec /usr/libexec/amethystora-dx-only "ame dev identity"
    @/usr/libexec/amethystora-dev-identity "$@"

# Why won't this project build or run here? File watchers, ports, container mounts, Docker's socket, headers, limits, each with what fixes it; run it in the project. Reads only (developer image)
[no-exit-message]
[no-cd]
doctor:
    @[[ -r /usr/lib/amethystora/dev/doctor.sh ]] || exec /usr/libexec/amethystora-dx-only "ame dev doctor"
    @/usr/libexec/amethystora-doctor --dev

# Why did it crash? A program of your projects that dies with a dump is named in the pill, with its stack trace and a debugger. ACTION: nothing (on or off), on, off, last, trace [PID] or debug [PID] (developer image)
[no-exit-message]
[positional-arguments]
crash *ARGS:
    @[[ -x /usr/libexec/amethystora-dev-crash ]] || exec /usr/libexec/amethystora-dx-only "ame dev crash"
    @/usr/libexec/amethystora-dev-crash "$@"
