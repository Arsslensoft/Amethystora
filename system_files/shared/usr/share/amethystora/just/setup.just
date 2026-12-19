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

# What Control, ame, the AI agent and the setup file changed in your settings, each with its value before (R8-17):
# list, put-back ID, forget, or on and off (on: kept from the next change; off: nothing more is kept)
[positional-arguments]
history ACTION="list" ID="":
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    schema=org.gnome.shell.extensions.amethystora-ui.setup
    case "${1:-list}" in
        list) exec /usr/libexec/amethystora-settings-history list ;;
        put-back) exec /usr/libexec/amethystora-settings-history put-back "${2:-}" ;;
        forget) exec /usr/libexec/amethystora-settings-history forget ;;
        on)
            gsettings set "${schema}" history true
            echo "$(gettext "The history of your settings: on.")"
            ;;
        off)
            gsettings set "${schema}" history false
            echo "$(gettext "The history of your settings: off. What it kept stays until you forget it (ame setup history forget).")"
            ;;
        *)
            echo "usage: ame setup history [list|put-back ID|forget|on|off]"
            exit 64
            ;;
    esac

# Saving the setup file applies it at once (R9-11; off until turned on): its settings only, and a mistake said in a
# notification with nothing changed; apps it adds wait for `ame setup apply`
[positional-arguments]
live ACTION="":
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    schema=org.gnome.shell.extensions.amethystora-ui.setup
    action="${1:-}"
    # The file as it was last applied, which a save is compared with, starts afresh whenever this is turned on or off
    rm -f "${XDG_STATE_HOME:-${HOME}/.local/state}/amethystora/setup-live.json"
    if [[ -z "${action}" ]]; then
        if [[ "$(gsettings get "${schema}" live)" == true ]]; then action=off; else action=on; fi
    fi
    case "${action}" in
        on)
            gsettings set "${schema}" live true
            # What the file names of software now is the base of the first save, which then says only what it adds
            /usr/libexec/amethystora-setup live-base || true
            echo "$(gettext "The setup file is applied as you save it.")"
            ;;
        off)
            gsettings set "${schema}" live false
            echo "$(gettext "The setup file is applied only by ame setup apply.")"
            ;;
        *)
            echo "usage: ame setup live [on|off]"
            exit 64
            ;;
    esac

# Bring your old window manager's setup (R9-09): read its configuration file, show what each part becomes here, ask only where a key clashes,
# and change nothing until you say Apply. What it writes is a setup file (ame setup diff shows it), and a second file puts back what it replaced
[no-cd]
[no-exit-message]
[positional-arguments]
dotfiles *ARGS:
    @/usr/libexec/amethystora-dotfiles "$@"
