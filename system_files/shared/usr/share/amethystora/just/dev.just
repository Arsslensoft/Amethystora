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

# See the site you are building on your phone while this runs: a port of this computer (PORT, the one your server listens on) is shown to the paired phone, or with --network to any device of this network, over plain HTTP. An administrator opens the firewall, and it closes when you press Enter
[positional-arguments]
share *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    [[ -x /usr/libexec/amethystora-dev-names ]] || exec /usr/libexec/amethystora-dx-only "ame dev share"
    exec /usr/libexec/amethystora-dev-names share "$@"

# Names instead of ports: https://NAME.localhost for the servers you register with `ame dev name`. ACTION: on or off (an administrator, once: port 443 of this computer only), or nothing to list them
[positional-arguments]
names ACTION="list":
    #!/usr/bin/bash
    set -euo pipefail
    [[ -x /usr/libexec/amethystora-dev-names ]] || exec /usr/libexec/amethystora-dx-only "ame dev names"
    # shellcheck source=/dev/null
    source gettext.sh
    case "$1" in
        list) exec /usr/libexec/amethystora-dev-names list ;;
        on)
            systemctl --user enable --now amethystora-dev-names-proxy.socket
            if ! sudo /usr/libexec/amethystora-dev-names-setup on; then
                systemctl --user disable --now amethystora-dev-names-proxy.socket
                exit 1
            fi
            gettext "Names are on. Register one with: ame dev name shop 5174"; echo
            ;;
        off)
            sudo /usr/libexec/amethystora-dev-names-setup off
            systemctl --user disable --now amethystora-dev-names-proxy.socket
            systemctl --user stop amethystora-dev-names-proxy.service
            gettext "Names are off."; echo
            ;;
        *) echo "usage: ame dev names [on|off]"; exit 64 ;;
    esac

# A name for a server you run: ame dev name shop 5174 makes https://shop.localhost lead to port 5174; ame dev name remove shop takes it away
[positional-arguments]
name *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    [[ -x /usr/libexec/amethystora-dev-names ]] || exec /usr/libexec/amethystora-dx-only "ame dev name"
    case "${1:-}:$#" in
        remove:2) exec /usr/libexec/amethystora-dev-names remove "$2" ;;
        *:2) exec /usr/libexec/amethystora-dev-names add "$1" "$2" ;;
        *) echo "usage: ame dev name NAME PORT | ame dev name remove NAME"; exit 64 ;;
    esac

# A project of yours in one command: its dev services, terminals with their folders and commands, the agent's profile and local names, from your own record (never from the repository). NAME, or --suggest to propose lines from this folder's files, or nothing to list them
[no-cd]
[positional-arguments]
open *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    [[ -x /usr/libexec/amethystora-dev-project ]] || exec /usr/libexec/amethystora-dx-only "ame dev open"
    exec /usr/libexec/amethystora-dev-project open "$@"

# Close a project's terminals and stop the services `ame dev open` started for it
[positional-arguments]
close NAME:
    #!/usr/bin/bash
    set -euo pipefail
    [[ -x /usr/libexec/amethystora-dev-project ]] || exec /usr/libexec/amethystora-dx-only "ame dev close"
    exec /usr/libexec/amethystora-dev-project close "$1"

# Work in a repository's devcontainer (VERB: up, shell, editor; FOLDER, this one without it). What the files would run or reach on this computer is shown and asked before anything starts
[no-cd]
[positional-arguments]
container *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    [[ -x /usr/libexec/amethystora-dev-project ]] || exec /usr/libexec/amethystora-dx-only "ame dev container"
    exec /usr/libexec/amethystora-dev-project container "$@"

# Run this repository's CI here, in containers: its GitHub workflow or GitLab pipeline. [WORKFLOW] [JOB], --secret NAME to give it a password of the vault for this run, --gitlab for the GitLab one
[no-cd]
[positional-arguments]
ci *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    [[ -x /usr/libexec/amethystora-dev-project ]] || exec /usr/libexec/amethystora-dx-only "ame dev ci"
    exec /usr/libexec/amethystora-dev-project ci "$@"
