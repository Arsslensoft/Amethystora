# The security lab, on the developer image: boxes and engagement rooms in Kali Linux containers, and machines with no network
# vim: set ft=make :

set default-list

# Challenge boxes: a Kali Linux container that reaches no network (new, enter, add, list, remove)
[no-cd]
[no-exit-message]
[positional-arguments]
box *ARGS:
    #!/usr/bin/bash
    [[ -x /usr/libexec/amethystora-lab ]] || exec /usr/libexec/amethystora-dx-only "ame lab"
    exec /usr/libexec/amethystora-lab box "$@"

# Engagement rooms: tools that reach only the written scope, until its end date (new, open, enter, add, status, list, close, remove)
[no-cd]
[no-exit-message]
[positional-arguments]
room *ARGS:
    #!/usr/bin/bash
    [[ -x /usr/libexec/amethystora-lab ]] || exec /usr/libexec/amethystora-dx-only "ame lab"
    exec /usr/libexec/amethystora-lab room "$@"

# Open a disk image or ISO in a virtual machine with no network at all
[no-cd]
[no-exit-message]
[positional-arguments]
vm *ARGS:
    #!/usr/bin/bash
    [[ -x /usr/libexec/amethystora-lab ]] || exec /usr/libexec/amethystora-dx-only "ame lab"
    exec /usr/libexec/amethystora-lab vm "$@"

# The network the boxes share, which nothing leaves (remove takes it away)
[no-cd]
[no-exit-message]
[positional-arguments]
network *ARGS:
    #!/usr/bin/bash
    [[ -x /usr/libexec/amethystora-lab ]] || exec /usr/libexec/amethystora-dx-only "ame lab"
    exec /usr/libexec/amethystora-lab network "$@"

# Delete the lab's container images; your folders and records stay
[no-cd]
[no-exit-message]
[positional-arguments]
remove *ARGS:
    #!/usr/bin/bash
    [[ -x /usr/libexec/amethystora-lab ]] || exec /usr/libexec/amethystora-dx-only "ame lab"
    exec /usr/libexec/amethystora-lab remove "$@"
