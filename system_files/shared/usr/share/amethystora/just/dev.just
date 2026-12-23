# vim: set ft=make :

set default-list

# A database or a mail catcher for a project in one line. ACTION: add NAME [AS] (postgres, mariadb, valkey (or redis), mailpit; --port N, --at-login), start AS, stop AS, remove AS (the data goes only if you say so, in a terminal), or list [--json]. It runs in a container of your own and listens on this computer only
[positional-arguments]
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
