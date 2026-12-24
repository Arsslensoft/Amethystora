# vim: set ft=make :

set default-list

# Rebase assistant: another image or stream, signed images only (IMAGE and STREAM preselect them)
[positional-arguments]
rebase IMAGE="" STREAM="":
    @/usr/bin/amethystora-rollback-helper ${1:+"$1"} ${2:+"$2"}

# What is wrong with this machine outside security, each with the guide that fixes it: failed services, updates, space, memory, crashes, the clock, the driver. Reads only (ID: one check, to see whether a fix worked)
[positional-arguments]
doctor ID="":
    @/usr/libexec/amethystora-doctor ${1:+--only "$1"}

# Put the processor's clocks right before Linux starts, where the firmware leaves them apart and everything is slowed (on, check, off)
[positional-arguments]
clock-sync ACTION="":
    #!/usr/bin/bash
    # shellcheck source=/dev/null
    source gettext.sh
    case "${1:-}" in
        "") exec /usr/libexec/amethystora-clock-sync status ;;
        on | check)
            why="$(/usr/libexec/amethystora-clock-sync status --json | jq -r .why)"
            if [[ -n "${why}" ]]; then
                # Translators: ${why} is a short word in English, such as processor or sealed
                echo "$(eval_gettext "This cannot be used on this computer (\${why}).")" >&2
                exit 1
            fi
            # The TPM hands the disk's key over only while the same keys have signed what starts (PCR 7): one more is used now
            if grep -q 'tpm2-device=' /proc/cmdline; then
                echo "$(gettext 'This computer opens its disk with the TPM. The next start asks for the disk passphrase instead, because one more signed program runs before Linux: have it at hand. To use the TPM again, run `ame security disk-unlock on-pin` after that start.')"
                gum confirm "$(gettext "Go on?")" || exit 0
            fi
            sudo /usr/libexec/amethystora-clock-sync set "$1" || exit $?
            if [[ "$1" == on ]]; then
                echo "$(gettext "From the next start on, the processor's clocks are put right before Linux starts. If that ever hangs, turn the computer off and on once: it is skipped and turned off.")"
            else
                echo "$(gettext 'The next start measures the clocks once and changes nothing. `ame system clock-sync` then shows what it found.')"
            fi
            ;;
        off)
            sudo /usr/libexec/amethystora-clock-sync set off || exit $?
            echo "$(gettext "The processor's clocks are left as the firmware starts them.")"
            ;;
        *) echo "Usage: ame system clock-sync [on|check|off]" >&2; exit 2 ;;
    esac

# Devices whose driver is missing, refused or without its firmware, each with what fixes it: as the last check found
# them, or looked at now with sudo
[positional-arguments]
drivers *ARGS:
    @/usr/libexec/amethystora-driver-status "$@"

# Take an image of your own from REPOSITORY only when KEY, its cosign.pub, checks its signature
[no-cd]
[no-exit-message]
[positional-arguments]
trust-image REPOSITORY KEY:
    @sudo /usr/libexec/amethystora-trust-image "$1" "$2"

# Start another version of the system in a virtual machine, without switching to it (developer image): IMAGE[:TAG], next (the next, testing, stream), or clean. It takes signed images only, asks before it downloads, and makes the disk as root
[no-cd]
[no-exit-message]
[positional-arguments]
try-image *ARGS:
    @[[ -x /usr/libexec/amethystora-try-image ]] || exec /usr/libexec/amethystora-dx-only "ame system try-image"; exec /usr/libexec/amethystora-try-image "$@"

# Turn automatic updates on or off (ACTION: on or off; without it, you are asked)
[positional-arguments]
auto-updates ACTION="prompt":
    #!/usr/bin/bash
    # shellcheck source=/dev/null
    source gettext.sh
    CURRENT_STATE="disabled"
    if systemctl is-enabled -q rpm-ostreed-automatic.timer; then
        CURRENT_STATE="enabled"
    elif systemctl is-enabled -q uupd.timer; then
        CURRENT_STATE="enabled"
    fi

    if [ "${CURRENT_STATE}" == "enabled" ]; then
        echo "$(gettext "Automatic updates are currently enabled")"
    else
        echo "$(gettext "Automatic updates are currently disabled")"
    fi
    # The labels are what gum shows and prints back, so they are computed once and compared as they are
    # Translators: choices of a menu that turns automatic updates on or off
    ENABLE_LABEL="$(gettext "Enable")"
    # Translators: choices of a menu that turns automatic updates on or off
    DISABLE_LABEL="$(gettext "Disable")"
    # Translators: choices of a menu that turns automatic updates on or off
    CANCEL_LABEL="$(gettext "Cancel")"
    case "${1:-}" in
        on | enable) SELECTED_OPTION="${ENABLE_LABEL}" ;;
        off | disable) SELECTED_OPTION="${DISABLE_LABEL}" ;;
        *) SELECTED_OPTION="$(gum choose --header="$(gettext "Toggle automatic updates?")" "${ENABLE_LABEL}" "${DISABLE_LABEL}" "${CANCEL_LABEL}")" ;;
    esac
    [[ "${SELECTED_OPTION}" == "${CANCEL_LABEL}" || "${SELECTED_OPTION}" == "" ]] && exit 0

    if systemctl cat -- uupd.timer &> /dev/null; then
        TIMER="uupd.timer"
    else
        TIMER="rpm-ostreed-automatic.timer"
    fi
    if [ "${SELECTED_OPTION}" == "${ENABLE_LABEL}" ] ; then
        sudo systemctl enable --now "$TIMER"
        echo "$(gettext "Updates have been enabled")"
    elif [ "${SELECTED_OPTION}" == "${DISABLE_LABEL}" ] ; then
        sudo systemctl disable --now "$TIMER"
        echo "$(gettext "Updates have been disabled")"
    fi

# Tailscale, which joins this machine to your tailnet (ACTION: on or off; without it, says which). Its
# service runs only once it is on, or where the machine had joined a tailnet before; on asks for your
# password, and passes anything after it to `tailscale up`
[positional-arguments]
tailscale ACTION="" *ARGS:
    #!/usr/bin/bash
    # shellcheck source=/dev/null
    source gettext.sh
    case "${1:-}" in
        on | off) sudo /usr/libexec/amethystora-tailscale "$@" ;;
        "")
            state="$(/usr/libexec/amethystora-tailscale status)"
            case "${state}" in
                on) echo "$(gettext "Tailscale is on")" ;;
                off) echo "$(gettext "Tailscale is off")" ;;
                *) echo "Tailscale is ${state}" ;;
            esac
            ;;
        *) echo "Usage: ame system tailscale on|off [options for tailscale up]" >&2; exit 64 ;;
    esac

# Switch between Amethystora and the Developer Experience (ACTION: on or off; without it, it flips)
[positional-arguments]
devmode ACTION="":
    #!/usr/bin/env bash
    # Homebrew's own commands, which a terminal that is not a login shell (one Control opens) does not have
    PATH="${PATH}:/home/linuxbrew/.linuxbrew/bin"
    set -e
    # shellcheck source=/dev/null
    source gettext.sh
    # The image's own file, never one the environment names: the image it rebases to is read from it
    IMAGE_INFO_FILE=/usr/share/amethystora/image-info.json
    IMAGE_NAME="$(jq -rc '."image-name"' "${IMAGE_INFO_FILE}")"
    IMAGE_REF="$(jq -rc '."image-ref"' "${IMAGE_INFO_FILE}" | sed "s/.*ghcr/ghcr/")"
    CURRENT_IMAGE="${IMAGE_REF}:$(jq -rc '."image-tag"' "${IMAGE_INFO_FILE}")"
    IMAGE_BASE_NAME="$(cut -f1 -d\- <<< "${IMAGE_NAME}")"
    set +e

    # amethystora-dx and amethystora-dx-nvidia-open are the developer images
    DX=false
    if grep -q -E -e "-dx(-|$)" <<< "${IMAGE_NAME}" ; then
        DX=true
    fi
    case "${1:-}" in
        on)
            if [[ "${DX}" == true ]]; then
                echo "$(eval_gettext 'Developer mode is already on: this is ${IMAGE_NAME}.')"
                exit 0
            fi
            ;;
        off)
            if [[ "${DX}" != true ]]; then
                echo "$(eval_gettext 'Developer mode is already off: this is ${IMAGE_NAME}.')"
                exit 0
            fi
            ;;
        "") ;;
        *)
            echo "usage: ame system devmode [on|off]"
            exit 64
            ;;
    esac

    # As ame system rebase does: rpm-ostree keeps the packages layered on this machine, which bootc switch
    # would drop, and checks the signature the same way. bootc only where layering is locked, or sealed.
    switch_to() {
        if [[ -e /usr/share/amethystora/sealed ]] || grep -q "^LockLayering=true" /etc/rpm-ostreed.conf; then
            /usr/bin/pkexec /usr/bin/bootc switch --enforce-container-sigpolicy "$1"
        else
            rpm-ostree rebase "ostree-image-signed:docker://$1"
        fi
    }

    if [[ "${DX}" == true ]] ; then
        echo "$(gettext "This switches the system back to the image without the developer tools, at the next restart.")"
        gum confirm "$(gettext "Would you like to disable developer mode?")" || exit 0
        echo "$(gettext "Rebasing to a non developer image")"
        NEW_IMAGE="$(sed "s/\-dx//" <<< $CURRENT_IMAGE)"
        switch_to "${NEW_IMAGE}" || exit 1
        exit 0
    fi

    echo "$(gettext "This switches the system to the developer image, with VSCodium, Docker and Podman, Incus and virtual machines, at the next restart.")"
    gum confirm "$(gettext "Would you like to enable developer mode?")" || exit 0
    echo "$(gettext "Rebasing to a developer image")"
    NEW_IMAGE="$(sed "s/${IMAGE_BASE_NAME}/${IMAGE_BASE_NAME}-dx/" <<< "${CURRENT_IMAGE}")"
    switch_to "${NEW_IMAGE}" || exit 1
    echo "$(gettext "The development apps install by themselves once the development image has started")"
    if gum confirm "$(gettext "Do you want to install extra monospace fonts?")" ; then
        brew bundle install --file=/usr/share/amethystora/homebrew/fonts.Brewfile
    fi
    echo "$(gettext "After the restart, ame system dx-group lets your account use Docker, Incus and virtual machines without sudo, and says what that costs.")"

# Choose your account's developer groups (Docker, Incus, libvirt, serial devices); three of them amount to root
[positional-arguments]
dx-group *GROUPS:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    # One list, which Control and the security report read too: group, "root" or "-", what it allows
    list=/usr/share/amethystora/developer-groups
    user="$(id -un)"
    member() { id -nG "${user}" | tr ' ' '\n' | grep -qx "$1"; }
    names=()
    roots=()
    echo "$(eval_gettext 'Developer groups for ${user} (* = in it):')"
    while read -r group root text; do
        # Only the groups this image has: Docker and Incus come with the developer image
        getent group "${group}" >/dev/null || continue
        names+=("${group}")
        [[ "${root}" == root ]] && roots+=("${group}")
        if member "${group}"; then mark="*"; else mark=" "; fi
        echo " ${mark} ${group}: ${text}"
    done < <(grep -v '^#' "${list}" | awk NF)
    if [[ ${#names[@]} -eq 0 ]]; then
        echo "   $(gettext "None: they come with developer mode (ame system devmode on).")"
        exit 0
    fi
    echo
    if [[ ${#roots[@]} -gt 0 ]]; then
        root_groups="${roots[*]}"
        echo "$(eval_gettext 'In ${root_groups}, any program running as you can become root without the sudo password.')"
    fi
    echo "$(gettext "Podman, and virtual machines on your own connection (qemu:///session), need no group at all.")"
    echo
    if [[ $# -gt 0 ]]; then
        wanted=("$@")
        [[ "${wanted[*]}" == none ]] && wanted=()
    else
        selected=""
        for group in "${names[@]}"; do
            if member "${group}"; then selected+="${selected:+,}${group}"; fi
        done
        choice="$(gum choose --no-limit --header "$(eval_gettext 'Which groups should ${user} be in?')" \
            --selected "${selected}" "${names[@]}")" || exit 0
        mapfile -t wanted <<<"${choice}"
    fi
    joins=()
    leaves=()
    for group in "${wanted[@]}"; do
        [[ -n "${group}" ]] || continue
        if [[ " ${names[*]} " != *" ${group} "* ]]; then
            group_list="${names[*]}"
            echo "$(eval_gettext 'Not a developer group here: ${group}. The ones there are: ${group_list}')"
            exit 64
        fi
        member "${group}" || joins+=("${group}")
    done
    for group in "${names[@]}"; do
        member "${group}" && [[ " ${wanted[*]} " != *" ${group} "* ]] && leaves+=("${group}")
    done
    if [[ ${#joins[@]} -eq 0 && ${#leaves[@]} -eq 0 ]]; then
        echo "$(gettext "Nothing to change.")"
        exit 0
    fi
    risky=()
    for group in "${joins[@]}"; do
        [[ " ${roots[*]} " == *" ${group} "* ]] && risky+=("${group}")
    done
    if [[ ${#risky[@]} -gt 0 ]]; then
        risky_groups="${risky[*]}"
        gum confirm "$(eval_gettext 'Join ${risky_groups}, which let any program you run become root without your password?')" || exit 0
    fi
    for group in "${joins[@]}"; do
        # The image's own groups are in /usr/lib/group until something copies them into /etc/group, and a
        # group without its /etc/gshadow line is an error to grpck
        grep -q "^${group}:" /etc/group || grep "^${group}:" /usr/lib/group | sudo tee -a /etc/group >/dev/null
        sudo grep -q "^${group}:" /etc/gshadow || echo "${group}:!::" | sudo tee -a /etc/gshadow >/dev/null
        sudo usermod -aG "${group}" "${user}"
        echo "$(eval_gettext 'Joined ${group}.')"
    done
    for group in "${leaves[@]}"; do
        sudo gpasswd -d "${user}" "${group}" >/dev/null
        echo "$(eval_gettext 'Left ${group}.')"
    done
    echo "$(gettext "Log out and back in for it to apply.")"
    if [[ " ${joins[*]} " == *" docker "* ]] && ! systemctl is-enabled --quiet docker.socket 2>/dev/null; then
        echo "$(gettext "Docker's socket is off: ame dev docker on turns it on.")"
    fi

# One line on the login and lock screens, for whoever finds this computer: off takes it away, a line sets it, and
# without one it explains and asks
[positional-arguments]
if-found *LINE:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    if [[ "${1:-}" == off && $# -eq 1 ]]; then
        sudo /usr/libexec/amethystora-if-found clear
        echo "$(gettext "The line is gone from the login screen, and from the lock screen when each account next logs in.")"
        exit 0
    fi
    line="$*"
    if [[ -z "${line}" ]]; then
        current="$(/usr/libexec/amethystora-if-found status)"
        [[ -z "${current}" ]] || echo "$(eval_gettext "Now: \${current}")"
        echo "$(gettext "This shows your words on the login and lock screens, to anyone holding this computer, so choose what they say: a phone number or an address gives an honest finder a way to return it. It adds no way in. It is not encrypted, and a computer whose disk is encrypted shows it only once the disk is open.")"
        line="$(gum input --char-limit 120 --placeholder "$(gettext "If found, please call...")" --value "${current}")" || exit 0
        [[ -n "${line}" ]] || exit 0
    fi
    printf '%s\n' "${line}" | sudo /usr/libexec/amethystora-if-found set
    echo "$(gettext "The line shows on the login screen, and on the lock screen when each account next logs in. ame system if-found off takes it away.")"

# Settings back as the image ships them, your files, apps and accounts kept: your account's, the machine's or both, each saved first (WHAT: account, machine, both, or undo with account or machine; without it, asks)
[no-exit-message]
[positional-arguments]
reset-settings WHAT="" PART="":
    @/usr/libexec/amethystora-reset-settings ask ${1:+"$1"} ${2:+"$2"}

# Factory reset this device (experimental)
powerwash:
    #!/usr/bin/bash
    # shellcheck source=/dev/null
    source gettext.sh
    # bootc's own test of this skips the composefs backend a sealed machine runs on
    if [[ -e /usr/share/amethystora/sealed ]]; then
        echo "$(gettext "Starting over has not been tried on a sealed machine yet. Install it again from the ISO instead.")"
        exit 1
    fi
    echo "$(gettext "To put only the settings back, and keep the accounts and their files: ame system reset-settings")"
    # The labels are what gum shows and prints back, so they are computed once and compared as they are
    NO_LABEL="$(gettext "No")"
    YES_LABEL="$(gettext "Yes - start over")"
    echo "$(gettext "This makes a new installation of this image beside this one, without your accounts, settings or files. Nothing is erased: the old system stays on the disk, and the boot menu can still start it.")"
    FIRST_CONFIRMATION=$(gum choose --header="$(gettext "Warning: This is an experimental feature.")" "${NO_LABEL}" "${YES_LABEL}")
    if [[ "$FIRST_CONFIRMATION" != "${YES_LABEL}" ]]; then
        echo "$(gettext "Powerwash cancelled.")"
        exit 0
    fi
    SECOND_CONFIRMATION=$(gum choose --header="$(gettext "Are you sure?")" "${NO_LABEL}" "${YES_LABEL}")
    if [[ "$SECOND_CONFIRMATION" != "${YES_LABEL}" ]]; then
        echo "$(gettext "Powerwash cancelled.")"
        exit 0
    fi
    sudo bootc install reset --experimental

# Boot into this device's BIOS/UEFI screen
bios:
    #!/usr/bin/bash
    # shellcheck source=/dev/null
    source gettext.sh
    if [ ! -d /sys/firmware/efi ]; then
      echo "$(gettext "Rebooting to legacy BIOS from OS is not supported.")"
      exit 1
    fi

    if gum confirm "$(gettext "Reboot into BIOS?")" ; then
      systemctl reboot --firmware-setup
    fi

# Show BIOS info
bios-info:
    #!/usr/bin/bash
    sudo bash <<'EOF'
    echo "Manufacturer: $(dmidecode -s baseboard-manufacturer)"
    echo "Product Name: $(dmidecode -s baseboard-product-name)"
    echo "Version: $(dmidecode -s bios-version)"
    echo "Release Date: $(dmidecode -s bios-release-date)"
    EOF

# Sound put right, which the Help window's Something's wrong offers: an output as the default, by its number in `wpctl
# status` (use ID), sound on and audible (unmute), or off (mute, which a routine's undo takes back with unmute), or the
# sound programs started again (restart)
[positional-arguments]
sound *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    case "${1:-}" in
        use)
            [[ "${2:-}" =~ ^[0-9]+$ ]] || { echo "usage: ame system sound use ID"; exit 64; }
            wpctl set-default "$2"
            ;;
        mute)
            wpctl set-mute @DEFAULT_AUDIO_SINK@ 1
            ;;
        unmute)
            wpctl set-mute @DEFAULT_AUDIO_SINK@ 0
            # At zero, unmuted is still silent: half way, which the volume keys take from there
            if wpctl get-volume @DEFAULT_AUDIO_SINK@ | grep -qE 'Volume: 0(\.00)?$'; then
                wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.5
            fi
            ;;
        restart)
            # It stops every sound for a moment, a call's microphone included: said first, and asked in a terminal
            if [[ -t 0 ]]; then
                echo "$(gettext "This stops all sound for a moment, a call included.")"
                read -r -p "$(gettext "Press Enter to go on, or Ctrl+C to stop.") " _
            fi
            systemctl --user restart wireplumber.service pipewire.service pipewire-pulse.service
            ;;
        *) echo "usage: ame system sound use ID|mute|unmute|restart"; exit 64 ;;
    esac
    echo "$(gettext "Done.")"

# The network put right, which Something's wrong offers: networking and Wi-Fi on (on), every connection made again
# (reconnect), or NetworkManager started again, with an administrator's password (restart)
[positional-arguments]
network *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    case "${1:-}" in
        on)
            nmcli networking on
            nmcli radio wifi on
            ;;
        reconnect)
            # It turns every connection off for a moment, a VPN, a remote session and a call included: said first, and asked in a terminal
            if [[ -t 0 ]]; then
                echo "$(gettext "This turns every connection off for a moment: a VPN, a remote session or a call would end.")"
                read -r -p "$(gettext "Press Enter to go on, or Ctrl+C to stop.") " _
            fi
            nmcli networking off
            sleep 1
            nmcli networking on
            ;;
        restart) sudo systemctl restart NetworkManager.service ;;
        *) echo "usage: ame system network on|reconnect|restart"; exit 64 ;;
    esac
    echo "$(gettext "Done.")"

# The printer put right, which Something's wrong offers: a paused printer resumed (resume NAME, which may ask for an
# administrator's password), or Settings' page of printers (settings)
[positional-arguments]
printer *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    case "${1:-}" in
        resume)
            [[ "${2:-}" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$ ]] || { echo "usage: ame system printer resume NAME"; exit 64; }
            cupsenable "$2" || sudo cupsenable "$2"
            cupsaccept "$2" || sudo cupsaccept "$2"
            echo "$(gettext "Done.")"
            ;;
        # Cut loose from the pipes of whatever started this, which would otherwise be held until Settings closes
        settings) gnome-control-center printers </dev/null >/dev/null 2>&1 & disown ;;
        *) echo "usage: ame system printer resume NAME|settings"; exit 64 ;;
    esac

# The power mode, GNOME's own: power-saver, balanced or performance where the machine has it
[positional-arguments]
power-mode MODE:
    #!/usr/bin/bash
    set -euo pipefail
    case "$1" in
        power-saver | balanced | performance) powerprofilesctl set "$1" ;;
        *) echo "usage: ame system power-mode power-saver|balanced|performance"; exit 64 ;;
    esac

# Free disk space: unused container images and volumes, Flatpak runtimes, rpm-ostree's caches, Homebrew's cache
clean:
    #!/usr/bin/bash
    # Homebrew's own commands, which a terminal that is not a login shell (one Control opens) does not have
    PATH="${PATH}:/home/linuxbrew/.linuxbrew/bin"
    # shellcheck source=/dev/null
    source gettext.sh
    # Each thing is shown where its tool can show it, and asked about first
    podman system df
    if gum confirm "$(gettext "Prune all Podman images and volumes?")"; then
        podman image prune -af
        podman volume prune -f
    fi

    if command -v docker >/dev/null 2>&1 && systemctl is-active --quiet docker.socket; then
      docker system df
      if gum confirm "$(gettext "Prune all Docker images and volumes?")"; then
        docker image prune -af
        docker volume prune -f
      fi
    fi

    flatpak uninstall --unused
    # A sealed image has no rpm-ostree, nor its caches to clean
    if command -v rpm-ostree >/dev/null && gum confirm "$(gettext "Clear rpm-ostree's caches of downloaded updates and package lists?")"; then
        rpm-ostree cleanup -bm
    fi
    if [ -x /home/linuxbrew/.linuxbrew/bin/brew ]; then
        brew autoremove --dry-run
        brew cleanup --dry-run
        if gum confirm "$(gettext "Remove what Homebrew lists above?")"; then
            brew autoremove
            brew cleanup
        fi
    fi

# What can be cleared without touching your work, in one total, and clearing it: runtimes no app uses, Homebrew's old versions, unnamed container layers, the caches of apps not running, and what the trash has been told to let go of
free-space:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    found="$(/usr/libexec/amethystora-free-space check --all --json)"
    total="$(jq -r .total <<<"${found}" | numfmt --to=iec)"
    apps="$(jq -r .apps <<<"${found}" | numfmt --to=iec)"
    trash="$(jq -r .trash <<<"${found}" | numfmt --to=iec)"
    echo "$(eval_gettext "Old app versions and caches: \${apps}")"
    if [[ "$(jq -r .dev_clean <<<"${found}")" == true ]]; then echo "$(gettext "ame dev clean lists what your projects can build again.")"; fi
    days="$(jq -r .trash_days <<<"${found}")"
    if [[ "${days}" == null ]]; then
        echo "$(gettext "The trash stays until you empty it, so none of it counts.")"
    else
        echo "$(eval_ngettext "The trash, older than \${days} day: \${trash}" "The trash, older than \${days} days: \${trash}" "${days}")"
    fi
    if [[ "$(jq -r .total <<<"${found}")" == 0 ]]; then
        echo "$(gettext "Nothing can be cleared by itself. ame system clean asks about the rest.")"
        exit 0
    fi
    gum confirm "$(eval_gettext "Clear \${total}?")" || exit 0
    cleared="$(/usr/libexec/amethystora-free-space clear --all --json | jq -r .cleared | numfmt --to=iec)"
    echo "$(eval_gettext "Cleared \${cleared}.")"

# Pools of disks (RAID): how they are, then make one from spare disks, or replace or add a disk
[no-cd]
[no-exit-message]
[positional-arguments]
raid *ARGS:
    @/usr/libexec/amethystora-raid "$@"

# Move to this computer (R7-25): the person's own folders and setup file from an old computer to this one, over a network named
# home, encrypted under a key that lives for this move only, with the same six digits on both screens. `move receive` on the new
# computer, `move send [--to ADDRESS]` on the old one. It adds and never deletes, and passwords and keys never cross
[no-cd]
[no-exit-message]
[positional-arguments]
move *ARGS:
    @/usr/libexec/amethystora-move "$@"

# Bring everything from your old computer (R7-48): the folders and bookmarks of another computer's disk, plugged in, copied to the
# right folders here. The disk is mounted read-only (ext3 and ext4 without loading their journal); a BitLocker disk asks for its recovery key, which is
# never kept; no password is read. `bring-over --from DIR` takes a disk that is already mounted
[no-cd]
[no-exit-message]
[positional-arguments]
bring-over *ARGS:
    @/usr/libexec/amethystora-bring-over "$@"

# Move in from Windows: the Documents, Pictures, Music, Videos and Desktop of a Windows account, from the Windows disk of this computer or
# one plugged in. The disk is only read (mounted read-only, never written); a BitLocker disk asks for its recovery key, which is
# never kept; a file you already have is never replaced (the copy goes beside it); files only in OneDrive are counted and left;
# stop it and run it again to carry on. `find`, `look PART` and `copy PART ACCOUNT` are the same in steps, with --json
[no-cd]
[no-exit-message]
[positional-arguments]
move-in *ARGS:
    @/usr/libexec/amethystora-move-in "$@"

# Set up with your phone (R9-14): the phone's own Wi-Fi share code, held to the camera, joins its network, and a page this computer serves for a few
# minutes on that network takes the phone's language and time zone. Nothing runs until it is opened, and it all ends with the window
[no-cd]
[no-exit-message]
[positional-arguments]
phone-setup *ARGS:
    @/usr/bin/amethystora-phone-setup "$@"

# A warning before the disk dies: the disks the system is on have their health read hourly, and a notice says once when
# one begins to fail, with Back up now. Off, nothing is read (STATE: on, off or status; without it, it says what they said)
[positional-arguments]
disk-warning STATE="status":
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    case "${1:-status}" in
        status)
            if systemctl is-enabled --quiet amethystora-disk-health.timer 2>/dev/null; then
                echo "$(gettext "The disk warning is on.")"
            else
                echo "$(gettext "The disk warning is off.")"
            fi
            /usr/libexec/amethystora-disk-health status
            ;;
        on)
            sudo systemctl enable --now amethystora-disk-health.timer
            echo "$(gettext "The system's disk is read hourly, and a notice says once if it begins to fail. A disk asleep is left asleep.")"
            ;;
        off)
            sudo systemctl disable --now amethystora-disk-health.timer
            echo "$(gettext "The system's disk is no longer read. Nothing will warn you before it fails.")"
            ;;
        *)
            echo "usage: ame system disk-warning on|off|status"
            exit 64
            ;;
    esac

# The freeze guard (amethystora-freeze-guard.service, the account's own): what pauses the program that takes all of the memory
# before the desktop stops answering. now does what the rescue key does (Ctrl+Alt+Shift+Esc), for a computer reached over
# SSH, and resume lets everything it paused go on
[positional-arguments]
freeze-guard ACTION="status":
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    UNIT=amethystora-freeze-guard.service
    LIST="${XDG_RUNTIME_DIR:-/run/user/${UID}}/amethystora/freeze-guard"
    running() {
        systemctl --user is-active --quiet "${UNIT}" && return
        echo "$(gettext "The freeze guard is off. To turn it on: ame system freeze-guard on")"
        exit 1
    }
    paused() {
        if [[ -s "${LIST}" ]]; then
            echo "$(gettext "Paused now:")"
            sed 's/^/  /' "${LIST}"
        else
            echo "$(gettext "Nothing is paused.")"
        fi
    }
    case "${1:-status}" in
        status)
            running
            echo "$(gettext "The freeze guard is on.")"
            paused
            ;;
        on)
            systemctl --user unmask --quiet "${UNIT}"
            systemctl --user reset-failed "${UNIT}" 2>/dev/null || true
            systemctl --user start "${UNIT}"
            echo "$(gettext "When a program takes all of the memory, it is paused before the desktop stops answering, and a notification asks what to do with it.")"
            ;;
        off)
            systemctl --user mask --now --quiet "${UNIT}"
            echo "$(gettext "Nothing is paused any more, and Ctrl+Alt+Shift+Esc does nothing.")"
            ;;
        now)
            running
            systemctl --user kill --kill-whom=main --signal=USR1 "${UNIT}"
            # A second or two to look at the programs, and five for a desktop that hangs to answer
            sleep 8
            paused
            echo "$(gettext "Once more within half a minute force quits the paused program that keeps the memory. If the desktop hangs, it ends the session.")"
            ;;
        resume)
            running
            systemctl --user kill --kill-whom=main --signal=USR2 "${UNIT}"
            echo "$(gettext "What was paused goes on.")"
            ;;
        *)
            echo "usage: ame system freeze-guard on|off|status|now|resume"
            exit 64
            ;;
    esac

# Which devices may wake the computer: list (the ones kept from it, by ID), off ID, on ID. An ID is what the notice about
# a night's battery acts on, usb:VVVV:PPPP or pci:VVVV:DDDD: lsusb and lspci print the two numbers
[positional-arguments]
wake-device *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    helper=/usr/libexec/amethystora-sleep-report
    case "${1:-list}:${2:-}" in
        list:) "${helper}" list --names | awk -F'\t' '{ print ($2 != "" && $2 != $1) ? $1 "  " $2 : $1 }' ;;
        off:?*) /usr/bin/pkexec "${helper}" stop "$2" && echo "$(gettext "It will not wake the computer now.")" ;;
        on:?*) /usr/bin/pkexec "${helper}" allow "$2" && echo "$(gettext "It may wake the computer again.")" ;;
        *)
            echo "usage: ame system wake-device list | off ID | on ID"
            exit 64
            ;;
    esac

# Seat access to the devices an engineer's tools open: debug probes, USB serial adapters, logic analysers. ACTION is on, off
# or list (which of the devices it covers are plugged in now); without one, it asks
[positional-arguments]
lab-devices ACTION="":
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    helper=/usr/libexec/amethystora-lab-devices
    action="${1:-}"
    state="$("${helper}" status)"
    cancel="$(gettext "Cancel")"
    if [[ -z "${action}" ]]; then
        if [[ "${state}" == off ]]; then
            echo "$(gettext "Lab devices are off: debug probes, USB serial adapters and logic analysers are root's.")"
        else
            echo "$(gettext "Lab devices are on.")"
        fi
        action="$(gum choose --header "$(gettext "Lab devices")" on off list "${cancel}")" || exit 0
    fi
    case "${action}" in
        list)
            found=false
            while IFS=$'\t' read -r id name label; do
                [[ -n "${id}" ]] || continue
                found=true
                echo "${name}  (${id}): ${label}"
            done < <("${helper}" list)
            if [[ "${found}" == false ]]; then
                echo "$(gettext "No device the lab devices rules cover is plugged in.")"
            elif [[ "${state}" == off ]]; then
                echo
                echo "$(gettext "They are root's until you turn them on: ame system lab-devices on.")"
            fi
            ;;
        on)
            echo "$(gettext "This gives you, the person at the machine, and the apps that may reach devices, the following when they are plugged in. Other accounts and SSH get none of it.")"
            echo
            while IFS=$'\t' read -r label _; do
                echo "  ${label}"
            done < <("${helper}" what | awk -F'\t' '!seen[$1]++')
            echo
            echo "$(gettext "A debug probe reads and writes the memory of the board it is connected to, firmware included, and a program that opens a serial adapter can talk to whatever is on its other end: it is a modem's too. Software-defined radios and many analysers need nothing of this: the system gives them already.")"
            gum confirm "$(gettext "Give them to the person at the machine?")" || exit 0
            sudo "${helper}" on
            echo "$(gettext "On. A device plugged in now may need to be plugged in again.")"
            ;;
        off)
            sudo "${helper}" off
            echo "$(gettext "Off. The devices are root's again, once they are plugged in again.")"
            ;;
        "" | "${cancel}" | Cancel) exit 0 ;;
        *)
            echo "usage: ame system lab-devices on|off|list"
            exit 64
            ;;
    esac

# Show all messages from this boot
logs-this-boot:
    sudo journalctl --no-hostname -b 0

# Show all messages from last boot
logs-last-boot:
    sudo journalctl --no-hostname -b -1

# Check for local overrides
local-overrides:
    #!/usr/bin/bash
    RESET="\x1b[0m"
    if [ "${NO_COLOR}" == 1 ]; then
        BLUE_COLOR=""
        GREEN_COLOR=""
        YELLOW_COLOR=""
    else
        BLUE_COLOR="${BLUE_COLOR:-\x1b[38;5;117m}"
        GREEN_COLOR="${GREEN_COLOR:-\x1b[38;5;85m}"
        YELLOW_COLOR="${YELLOW_COLOR:-\x1b[93m}"
    fi

    diff -qr \
      --suppress-common-lines \
      --color="always" \
      --exclude "passwd*" \
      --exclude "group*" \
      --exclude="subgid*" \
      --exclude="subuid*" \
      --exclude="machine-id" \
      --exclude="adjtime" \
      --exclude="fstab" \
      --exclude="system-connections" \
      --exclude="shadow*" \
      --exclude="gshadow*" \
      --exclude="ssh_host*" \
      --exclude="cmdline" \
      --exclude="crypttab" \
      --exclude="hostname" \
      --exclude="localtime" \
      --exclude="locale*" \
      --exclude="*lock" \
      --exclude=".updated" \
      --exclude="*LOCK" \
      --exclude="vconsole*" \
      --exclude="00-keyboard.conf" \
      --exclude="grub" \
      --exclude="system.control*" \
      --exclude="cdi" \
      --exclude="default.target" \
      /usr/etc /etc 2>/dev/null | sed \
          -e '/Binary\ files\ /d ; /Common subdirectories/d' \
          -e "/Files/ s/^/${BLUE_COLOR}&/g" \
          -e "/Files/ s/\$/&${RESET}/g" \
          -e "/Only in/ s/^/${GREEN_COLOR}&/g" \
          -e "/Only in/ s/\$/&${RESET}/g" \
          -e "s/\:.*/${RESET}${YELLOW_COLOR}&${RESET}/g"

# Gathering what a bug report needs is `ame report`, which keeps it on this machine until you choose otherwise
[private]
device-info:
    @ame report

# Measure Idle Power Draw
power-draw:
    #!/usr/bin/bash
    # shellcheck source=/dev/null
    source gettext.sh
    if ! command -v powerstat ; then
        echo "$(gettext "Powerstat is not available")"
        exit 1
    fi
    sudo powerstat -a -r

# Run a one minute system benchmark
benchmark:
    #!/usr/bin/env bash
    # Homebrew's own commands, which a terminal that is not a login shell (one Control opens) does not have
    PATH="${PATH}:/home/linuxbrew/.linuxbrew/bin"
    # shellcheck source=/dev/null
    source gettext.sh
    if ! command -v "stress-ng" ; then
        if gum confirm "$(gettext "Stress does not seem to be on your path, do you wish to install it?")" ; then
            set -eu
            brew install stress-ng
            brew link stress-ng
            set +eu
        else
            exit 0
        fi
    fi

    echo "$(gettext "Running a 1 minute benchmark ...")"
    # stress-ng writes its files where it runs: a folder of its own, gone afterwards
    work="$(mktemp -d)"
    trap 'rm -rf "${work}"' EXIT
    cd "${work}"
    stress-ng --matrix 0 -t 1m --times

# How long this computer takes to start, by date, kept here and never sent: on or off to go on measuring, nothing to see it, why for what changed once it got slower
[positional-arguments]
start-times CHOICE="":
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    case "${1:-}" in
        "") /usr/libexec/amethystora-start-times status ;;
        why) /usr/libexec/amethystora-start-times status && /usr/libexec/amethystora-start-times why ;;
        on)
            sudo systemctl enable amethystora-start-times.service
            echo "$(gettext "Each start is measured, from the next one on.")"
            ;;
        off)
            sudo systemctl disable --now amethystora-start-times.service
            echo "$(gettext "Starts are no longer measured. What was measured is kept.")"
            ;;
        *) echo "usage: ame system start-times [why|on|off]" >&2; exit 64 ;;
    esac

# Pick the CPU scheduler: the kernel's own, or a sched-ext one for games (lavd), a busy desktop (bpfland) or audio work (flash)
[positional-arguments]
scheduler NAME="":
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    # scx_loader starts default_sched at boot while it is enabled (17-cleanup.sh ships it disabled)
    config=/etc/scx_loader/config.toml
    # What the kernel itself says runs: "enabled" with the scheduler's name while a sched-ext one does
    running() {
        [[ "$(cat /sys/kernel/sched_ext/state 2>/dev/null)" == enabled ]] && cat /sys/kernel/sched_ext/root/ops 2>/dev/null
    }
    current="$(running || true)"
    if [[ -n "${current}" ]]; then
        echo "$(eval_gettext 'Scheduling the CPU now: ${current}')"
    else
        echo "$(gettext "Scheduling the CPU now: the kernel's own (EEVDF)")"
    fi
    name="${1:-}"
    if [[ -z "${name}" ]]; then
        echo
        echo "kernel   $(gettext "The kernel's own, which suits nearly everything (the default)")"
        echo "lavd     $(gettext "Keeps games smooth while other work runs, made for gaming handhelds and laptops")"
        echo "bpfland  $(gettext "Keeps the desktop responsive while something heavy builds or renders")"
        echo "flash    $(gettext "Steady timing, for audio and music work")"
        name="$(gum choose --header "$(gettext "CPU scheduler")" kernel lavd bpfland flash)" || exit 0
    fi
    case "${name}" in
        kernel | off)
            sudo systemctl disable --now scx_loader.service
            sudo rm -f "${config}"
            echo "$(gettext "The kernel's own scheduler, now and after every restart.")"
            ;;
        lavd | bpfland | flash)
            echo "$(gettext "A sched-ext scheduler is a program the kernel hands its scheduling to. If it stops, the kernel takes over again by itself, so the worst it can do is make things slower.")"
            sudo mkdir -p "${config%/*}"
            printf 'default_sched = "scx_%s"\ndefault_mode = "Auto"\n' "${name}" | sudo tee "${config}" >/dev/null
            sudo systemctl enable scx_loader.service
            sudo systemctl restart scx_loader.service
            # The loader answers before the scheduler is in: give the kernel a moment to say so
            for _ in 1 2 3 4 5 6 7 8 9 10; do
                [[ "$(running || true)" == "${name}"* ]] && break
                sleep 1
            done
            if [[ "$(running || true)" != "${name}"* ]]; then
                echo
                echo "$(eval_gettext 'The kernel did not take scx_${name}. What the loader said:')"
                journalctl -u scx_loader.service -n 15 --no-pager -q || true
                echo
                echo "$(gettext "Back to the kernel's own scheduler.")"
                sudo systemctl disable --now scx_loader.service
                sudo rm -f "${config}"
                exit 1
            fi
            echo "$(eval_gettext "scx_\${name}, now and after every restart. ame system scheduler kernel puts the kernel's own back.")"
            ;;
        *) exit 0 ;;
    esac

# How swapped-out memory is compressed (MODE: default, fast or compact; without it, explains and asks), from the next restart
[positional-arguments]
zram MODE="":
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    # The image's own is zram-generator.conf.d/10-amethystora.conf; a choice goes after it, in /etc
    choice=/etc/systemd/zram-generator.conf.d/90-amethystora-choice.conf
    current="$(sed -n 's/^# mode: //p' "${choice}" 2>/dev/null || true)"
    current="${current:-default}"
    echo "$(eval_gettext 'Swapped-out memory is compressed: ${current}')"
    mode="${1:-}"
    if [[ -z "${mode}" ]]; then
        echo
        echo "$(gettext "When RAM runs short, what programs are not using moves into compressed memory, and comes back when a program needs it. Measured on a 4 GB machine holding 3 GB of program data:")"
        echo
        echo "default  $(gettext "Compressed quickly as it leaves RAM, and what stays unused repacked smaller every hour on mains power: about 420 MB of RAM for each GB moved out, back at about 310 MB/s.")"
        echo "fast     $(gettext "Compressed quickly and left so (Fedora's own): nothing runs in the background, but about 540 MB of RAM for each GB, back at about 250 MB/s.")"
        echo "compact  $(gettext "Compressed small from the start: about 430 MB of RAM for each GB, but moving out and back is about half as quick, at about 130 MB/s.")"
        echo
        mode="$(gum choose --header "$(gettext "Swapped-out memory")" default fast compact)" || exit 0
    fi
    case "${mode}" in
        default) sudo rm -f "${choice}" ;;
        fast | compact)
            algorithm=lzo-rle
            [[ "${mode}" == compact ]] && algorithm=zstd
            sudo mkdir -p "${choice%/*}"
            printf '# mode: %s\n[zram0]\ncompression-algorithm = %s\n' "${mode}" "${algorithm}" | sudo tee "${choice}" >/dev/null
            ;;
        *) exit 0 ;;
    esac
    echo "$(eval_gettext '${mode}, from the next restart.')"
