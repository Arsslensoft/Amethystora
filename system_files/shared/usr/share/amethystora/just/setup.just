# vim: set ft=make :

set default-list

# Write this machine's setup to ~/.config/amethystora/setup.json, or to FILE ("-" prints it)
[no-cd]
[no-exit-message]
[positional-arguments]
save *FILE:
    @/usr/libexec/amethystora-setup save "$@"

# What this machine and the setup file disagree on, changing nothing (--json for scripts)
[no-cd]
[no-exit-message]
[positional-arguments]
diff *ARGS:
    @/usr/libexec/amethystora-setup diff "$@"

# Add and set what the setup file names, after showing it (--remove also takes away what it does not)
[no-cd]
[no-exit-message]
[positional-arguments]
apply *ARGS:
    @/usr/libexec/amethystora-setup apply "$@"

# Bring your old window manager's setup (R9-09): read its configuration file, show what each part becomes here, ask only where a key clashes,
# and change nothing until you say Apply. What it writes is a setup file (ame setup diff shows it), and a second file puts back what it replaced
[no-cd]
[no-exit-message]
[positional-arguments]
dotfiles *ARGS:
    @/usr/libexec/amethystora-dotfiles "$@"
