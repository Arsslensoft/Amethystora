# vim: set ft=make :

set default-list

# Install JetBrains Toolbox into your home, from JetBrains, checked against the checksum JetBrains publishes
jetbrains-toolbox:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
    # A folder of its own, which it updates itself in
    DEST="${DATA}/jetbrains-toolbox"
    if [[ -x "${DEST}/bin/jetbrains-toolbox" ]]; then
        echo "$(eval_gettext "JetBrains Toolbox is installed in \${DEST}, and keeps itself up to date.")"
        gum confirm --default=false "$(gettext "Install it again?")" || exit 0
    else
        echo "$(eval_gettext "JetBrains Toolbox installs and updates JetBrains' IDEs. This downloads it from JetBrains into \${DEST}, and opens it.")"
        gum confirm "$(gettext "Install JetBrains Toolbox?")" || exit 0
    fi
    case "$(uname -m)" in
        x86_64) platform=linux ;;
        aarch64) platform=linuxARM64 ;;
        *) architecture="$(uname -m)"; echo "$(eval_gettext "JetBrains makes no Toolbox for \${architecture}.")"; exit 1 ;;
    esac
    # JetBrains' release feed, the one its download page reads
    release="$(curl -fsSL "https://data.services.jetbrains.com/products/releases?code=TBA&latest=true&type=release")"
    link="$(jq -er --arg p "${platform}" '.TBA[0].downloads[$p].link' <<<"${release}")"
    checksum="$(curl -fsSL "$(jq -er --arg p "${platform}" '.TBA[0].downloads[$p].checksumLink' <<<"${release}")")"
    TMP="$(mktemp -d)"
    trap 'rm -rf "${TMP}"' EXIT
    version="$(jq -r '.TBA[0].version' <<<"${release}")"
    echo "$(eval_gettext "Downloading JetBrains Toolbox \${version} from JetBrains")"
    curl -fL --progress-bar -o "${TMP}/toolbox.tar.gz" "${link}"
    if [[ "$(sha256sum "${TMP}/toolbox.tar.gz" | cut -d" " -f1)" != "${checksum%% *}" ]]; then
        echo "$(gettext "The download does not match the checksum JetBrains publishes for it. Nothing was installed.")"
        exit 1
    fi
    mkdir -p "${TMP}/toolbox"
    tar -xzf "${TMP}/toolbox.tar.gz" --strip-components=1 -C "${TMP}/toolbox"
    rm -rf "${DEST}"
    mv "${TMP}/toolbox" "${DEST}"
    mkdir -p "${HOME}/.local/bin" "${DATA}/applications"
    ln -sf "${DEST}/bin/jetbrains-toolbox" "${HOME}/.local/bin/jetbrains-toolbox"
    # Toolbox writes a launcher of its own when it first runs; this one shows it in the app grid until then
    if [[ -f "${DEST}/bin/jetbrains-toolbox.desktop" ]]; then
        sed -e "s|^Exec=.*|Exec=${DEST}/bin/jetbrains-toolbox %u|" -e "s|^Icon=.*|Icon=${DEST}/bin/toolbox-tray-color.png|" \
            "${DEST}/bin/jetbrains-toolbox.desktop" >"${DATA}/applications/jetbrains-toolbox.desktop"
    fi
    setsid -f "${DEST}/bin/jetbrains-toolbox" >/dev/null 2>&1
    echo "$(eval_gettext "Installed in \${DEST}. It opens now, and is in the app grid as JetBrains Toolbox.")"

# Games: Steam from Flathub with ProtonPlus, the MangoHud overlay and gamescope, and X11 granted back to Steam alone
[positional-arguments]
gaming ACTION="":
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    STEAM=com.valvesoftware.Steam
    # Launchers for other stores, offered beside Steam. Each draws through X11 too. The names are what gum shows
    # and what it prints back, so they are looked up by the words shown
    declare -A LAUNCHERS=(
        ["$(gettext "Heroic (Epic, GOG and Amazon games)")"]=com.heroicgameslauncher.hgl
        ["$(gettext "Lutris (games from anywhere else)")"]=net.lutris.Lutris
    )
    # The choices are shown in the session's language, and what gum prints back is matched against the same words
    # Translators: a choice in a menu: to set gaming up
    set_up="$(gettext "Set up")"

    add_launcher="$(gettext "Add another launcher")"
    take_away="$(gettext "Take it all away")"
    action="${1:-}"
    if flatpak info "${STEAM}" >/dev/null 2>&1; then
        echo "$(gettext "Gaming is set up: Steam is installed.")"
        [[ -n "${action}" ]] || action="$(gum choose --header "$(gettext "Games")" "${add_launcher}" "${take_away}" "$(gettext "Cancel")")"
    else
        [[ -n "${action}" ]] || action="$(gum choose --header "$(gettext "Games")" "${set_up}" "$(gettext "Cancel")")"
    fi
    case "${action}" in
        "${set_up}" | "Set up" | on)
            echo "$(gettext "This installs from Flathub Steam, ProtonPlus, which adds other versions of Proton, and the MangoHud overlay and gamescope compositor that Steam's games can use.")"
            echo
            echo "$(gettext "The image takes X11 from every app, because an app on X11 can read what you type into other X11 apps. Steam and the Windows games it runs through Proton draw on nothing else, so X11 is granted back to Steam alone, for your account. The Security app's Apps page lists it, and \`ame apps gaming off\` takes it back with the rest.")"
            echo
            echo "$(gettext "Steam Input, which lets every controller work in every game, makes a virtual controller through /dev/uinput, which the image keeps from apps: a virtual keyboard can type into any window. This gives it back to whoever sits at the machine (ame security virtual-input), and so to every app that may reach all of /dev, the Chromium browsers among them.")"
            gum confirm "$(gettext "Set up gaming?")" || exit 0
            sudo /usr/libexec/amethystora-hardening set virtual-input off
            flatpak install --system -y flathub "${STEAM}" com.vysp3r.ProtonPlus
            # The overlay and the compositor are Vulkan layers of Steam's runtime, so of its branch
            branch="$(flatpak info --show-runtime "${STEAM}" | cut -d/ -f3)"
            flatpak install --system -y flathub "org.freedesktop.Platform.VulkanLayer.MangoHud//${branch}" \
                "org.freedesktop.Platform.VulkanLayer.gamescope//${branch}"
            flatpak override --user --socket=x11 "${STEAM}"
            mapfile -t chosen < <(printf '%s\n' "${!LAUNCHERS[@]}" | sort |
                gum choose --no-limit --header "$(gettext "Also install? (space to pick, enter when done)")" || true)
            for name in "${chosen[@]}"; do
                [[ -n "${name}" ]] || continue
                flatpak install --system -y flathub "${LAUNCHERS[${name}]}"
                flatpak override --user --socket=x11 "${LAUNCHERS[${name}]}"
            done
            echo
            echo "$(gettext "Ready. Open Steam from the app grid. In a game's Properties, under Launch Options:")"
            echo "  mangohud %command%                $(gettext "the overlay with frame rate and temperatures")"
            echo "  gamemoderun %command%             $(gettext "the CPU's performance mode while the game runs")"
            echo "  gamescope -f -- %command%         $(gettext "the game in gamescope, full screen")"
            # Offered once, and only while it is off: what waits while a game runs (ame desktop while-playing)
            offered="${XDG_STATE_HOME:-${HOME}/.local/state}/amethystora/while-playing-offered"
            if [[ ! -e "${offered}" && "$(gsettings get org.gnome.shell.extensions.amethystora-ui.power while-playing 2>/dev/null || true)" == false ]]; then
                mkdir -p -- "$(dirname -- "${offered}")"
                : >"${offered}"
                echo
                echo "$(gettext "While a game runs with gamemoderun, banners can wait, the power mode can be performance when you are plugged in, and your timed backup and the containers' upgrade can wait, six hours at most. All of it goes back when the game ends. Calls, alarms and urgent banners still come through.")"
                if gum confirm "$(gettext "Turn on While you play?")"; then
                    gsettings set org.gnome.shell.extensions.amethystora-ui.power while-playing true
                    echo "$(gettext "Turned on. ame desktop while-playing off turns it off.")"
                fi
            fi
            ;;
        "${add_launcher}" | "Add another launcher" | launchers)
            mapfile -t chosen < <(printf '%s\n' "${!LAUNCHERS[@]}" | sort | gum choose --no-limit --header "$(gettext "Install which?")" || true)
            for name in "${chosen[@]}"; do
                [[ -n "${name}" ]] || continue
                flatpak install --system -y flathub "${LAUNCHERS[${name}]}"
                flatpak override --user --socket=x11 "${LAUNCHERS[${name}]}"
            done
            ;;
        "${take_away}" | "Take it all away" | off)
            gum confirm --default=false "$(gettext "Uninstall Steam, ProtonPlus and the launchers added with them, with their games?")" || exit 0
            for app in "${STEAM}" com.vysp3r.ProtonPlus "${LAUNCHERS[@]}"; do
                flatpak override --user --reset "${app}" 2>/dev/null || true
                if flatpak info "${app}" >/dev/null 2>&1; then
                    flatpak uninstall --system -y --delete-data "${app}"
                fi
            done
            # The Vulkan layers are left to flatpak's own clean-up of what nothing uses
            flatpak uninstall --system -y --unused
            # Virtual keyboards go back to root's, unless the tablet driver still needs them
            if [[ ! -e /etc/udev/rules.d/71-opentabletdriver.rules ]]; then
                sudo /usr/libexec/amethystora-hardening set virtual-input on
            fi
            echo "$(gettext "Done. X11 is taken back from them with their overrides, and /dev/uinput at the next restart.")"
            ;;
        *) exit 0 ;;
    esac

# What a community list says of a game's anti-cheat on Linux, from a copy in the image: a game's name, or the list's own id. It says what
# the list says, with the day its entry changed, and never that a game will run; nothing is looked up on the network
[no-cd]
[no-exit-message]
[positional-arguments]
will-it-run *NAME:
    @/usr/libexec/amethystora-will-it-run "$@"

# Android apps, in Waydroid: set it up, start it, stop it, or take it all away again
[positional-arguments]
android ACTION="":
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    action="${1:-}"
    # The choices are shown in the session's language, and what gum prints back is matched against the same words
    # Translators: a choice in a menu: to set Android apps up
    set_up="$(gettext "Set up")"

    # Translators: a choice in a menu: to start Android
    start_label="$(gettext "Start")"

    # Translators: a choice in a menu: to stop Android
    stop_label="$(gettext "Stop")"

    take_away="$(gettext "Take it all away")"
    # Waydroid's container opens these to every account (chmod 777) and leaves them so: back to what udev gives them
    close_devices() {
        sudo chmod 0666 /dev/dri/renderD* 2>/dev/null || true
        sudo chmod 0660 /dev/dma_heap/system 2>/dev/null || true
        # ...and adds its bridge to the firewall's trusted zone, which it never takes back
        sudo firewall-cmd --zone=trusted --remove-interface=waydroid0 >/dev/null 2>&1 || true
    }
    # Written by `waydroid init`, so there whenever Android has been set up
    if sudo test -e /var/lib/waydroid/waydroid.cfg; then
        container_state="$(systemctl is-active waydroid-container.service || true)"
        echo "$(eval_gettext "Android is set up. Its container is \${container_state}.")"
        [[ -n "${action}" ]] || action="$(gum choose --header "$(gettext "Android apps (Waydroid)")" "${start_label}" "${stop_label}" "${take_away}" "$(gettext "Cancel")")"
    else
        [[ -n "${action}" ]] || action="$(gum choose --header "$(gettext "Android apps (Waydroid)")" "${set_up}" "$(gettext "Cancel")")"
    fi
    case "${action}" in
        "${set_up}" | "Set up" | on)
            echo "$(gettext "Waydroid runs Android, LineageOS 20, in a container beside your desktop, and the Android apps you install appear in the app grid. Setting it up downloads Android from Waydroid's servers, about a gigabyte, without Google's apps: get apps from F-Droid, or install an .apk with waydroid app install <file>. Its container service runs as root while it is on.")"
            nvidia=false
            if [[ "$(jq -r '."image-flavor" // ""' /usr/share/amethystora/image-info.json 2>/dev/null)" == nvidia* ]]; then
                nvidia=true
                echo
                echo "$(gettext "Waydroid cannot draw with NVIDIA's driver, so on this image Android draws in software: fine for most apps, slow for games.")"
            fi
            gum confirm "$(gettext "Set up Android apps?")" || exit 0
            # The image keeps the container's unit masked, since its D-Bus service would start it for any account
            sudo systemctl unmask waydroid-container.service
            sudo systemctl enable --now waydroid-container.service
            # Fedora's package leaves the download channels empty, so they are named here
            sudo waydroid init -c https://ota.waydro.id/system -v https://ota.waydro.id/vendor
            # What waydroid init writes has to carry the labels its own SELinux policy expects
            sudo restorecon -R /var/lib/waydroid
            if [[ "${nvidia}" == true ]]; then
                sudo sed -i '/^\[properties\]/a ro.hardware.gralloc=default\nro.hardware.egl=swiftshader' /var/lib/waydroid/waydroid.cfg
                sudo waydroid upgrade -o
            fi
            echo
            echo "$(gettext "Ready. Open Waydroid from the app grid; the first start takes a minute.")"
            ;;
        "${start_label}" | "Start" | start)
            # Android set up before the image masked the unit has it unmasked here
            if sudo test -e /var/lib/waydroid/waydroid.cfg; then sudo systemctl unmask waydroid-container.service; fi
            sudo systemctl start waydroid-container.service
            setsid -f waydroid show-full-ui >/dev/null 2>&1
            ;;
        "${stop_label}" | "Stop" | stop)
            waydroid session stop 2>/dev/null || true
            sudo systemctl stop waydroid-container.service
            close_devices
            echo "$(gettext "Stopped. It starts again with ame apps android start.")"
            ;;
        "${take_away}" | "Take it all away" | off)
            gum confirm --default=false "$(gettext "Remove Android, with every app and everything saved in it?")" || exit 0
            waydroid session stop 2>/dev/null || true
            sudo systemctl disable --now waydroid-container.service
            sudo systemctl mask waydroid-container.service
            close_devices
            # The container's mounts of Android's images go a moment after its service stops: any still there are taken
            # off first, and rm stays on the one file system, so that it never reaches into a mount
            mounts() { findmnt -rn -o TARGET | grep '^/var/lib/waydroid/' | sort -r || true; }
            for _ in $(seq 20); do [[ -n "$(mounts)" ]] || break; sleep 0.5; done
            for mount in $(mounts); do sudo umount "${mount}" 2>/dev/null || sudo umount -l "${mount}" || true; done
            sudo rm -rf --one-file-system /var/lib/waydroid
            rm -f "${XDG_DATA_HOME:-${HOME}/.local/share}"/applications/waydroid.*.desktop
            # What Android saved in the home belongs to the container's own users, not to you, so root removes it: only
            # a real folder that lies inside your home, found as you see it, and never across a mount
            data="${XDG_DATA_HOME:-${HOME}/.local/share}/waydroid"
            if [[ -e "${data}" || -L "${data}" ]]; then
                if [[ -d "${data}" && ! -L "${data}" && "$(realpath -e -- "${data}")" == "$(realpath -- "${HOME}")"/* ]]; then
                    sudo rm -rf --one-file-system -- "$(realpath -e -- "${data}")"
                else
                    echo "$(eval_gettext "\${data} is not a folder inside your home, so it was left alone. Remove it yourself if it is Android's.")"
                    exit 1
                fi
            fi
            echo "$(gettext "Removed. Waydroid itself stays in the image, set up only when you ask.")"
            ;;
        *) exit 0 ;;
    esac

# Drawing tablets: OpenTabletDriver from Flathub, with the udev rules of its pinned release (ACTION: on or off)
[positional-arguments]
opentabletdriver ACTION="":
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    APP=net.opentabletdriver.OpenTabletDriver
    RULES=/etc/udev/rules.d/71-opentabletdriver.rules
    BLACKLIST=/etc/modprobe.d/blacklist-opentabletdriver.conf
    # The image's own copy of the daemon's user unit (/usr/lib/systemd/user), off until this turns it on
    UNIT=amethystora-opentabletdriver.service
    # The release the udev rules come from, and the SHA-256 of its tarball, both bumped by Renovate
    # (.github/renovate.json5): nothing is copied into /etc from a download that does not match
    OTD_TAG="v0.6.8"
    OTD_SHA256="57255c83a84e4ca45b10dbf96f9e77951779131e9bd1e5e7e6fe1f233ee1e6bf"
    action="${1:-}"
    # The choices are shown in the session's language, and what gum prints back is matched against the same words
    # Translators: a choice in a menu: to set the drawing tablet driver up
    set_up="$(gettext "Set up")"

    # Translators: a choice in a menu: to uninstall the drawing tablet driver
    take_away="$(gettext "Take it away")"

    if flatpak info "${APP}" >/dev/null 2>&1 || [[ -e "${RULES}" ]]; then
        echo "$(gettext "OpenTabletDriver is set up.")"
        [[ -n "${action}" ]] || action="$(gum choose --header "$(gettext "Drawing tablets (OpenTabletDriver)")" "${take_away}" "$(gettext "Cancel")")"
    else
        [[ -n "${action}" ]] || action="$(gum choose --header "$(gettext "Drawing tablets (OpenTabletDriver)")" "${set_up}" "$(gettext "Cancel")")"
    fi
    case "${action}" in
        "${set_up}" | "Set up" | on)
            echo "$(eval_gettext "OpenTabletDriver drives most drawing tablets, Wacom, Huion, XP-Pen, Gaomon and many more, the same way on every one: pressure, the pen's buttons, and which part of the screen the tablet covers. This installs it from Flathub, and copies its udev rules from its \${OTD_TAG} release into /etc so that it can reach the tablet. It turns off the kernel's own tablet drivers (wacom, hid_uclogic), which would take the tablet first: if one already has, restart.")"
            echo
            echo "$(gettext "It moves the pointer through /dev/uinput, which the image keeps from apps: a virtual keyboard can type into any window. This gives it back to whoever sits at the machine (ame security virtual-input), and so to every app that may reach all of /dev, the Chromium browsers among them.")"
            gum confirm "$(gettext "Set up OpenTabletDriver?")" || exit 0
            sudo /usr/libexec/amethystora-hardening set virtual-input off
            # What root installs is a copy root made and checked in a folder of its own, never the account's download
            TMP="$(mktemp -d)"
            ROOT_TMP="$(sudo mktemp -d)"
            trap 'rm -rf "${TMP}"; sudo rm -rf "${ROOT_TMP}"' EXIT
            url="https://github.com/OpenTabletDriver/OpenTabletDriver/releases/download/${OTD_TAG}/opentabletdriver-${OTD_TAG#v}_linux-x64_binary.tar.gz"
            curl -fL --progress-bar -o "${TMP}/otd.tar.gz" "${url}"
            sudo install -m 0600 "${TMP}/otd.tar.gz" "${ROOT_TMP}/otd.tar.gz"
            if [[ "$(sudo sha256sum "${ROOT_TMP}/otd.tar.gz" | cut -d" " -f1)" != "${OTD_SHA256}" ]]; then
                echo "$(eval_gettext "The download does not match the checksum pinned for \${OTD_TAG}. Nothing was installed.")"
                exit 1
            fi
            sudo tar -xzf "${ROOT_TMP}/otd.tar.gz" -C "${ROOT_TMP}" --strip-components=1 --no-same-owner \
                opentabletdriver/etc/udev/rules.d/70-opentabletdriver.rules
            # https://opentabletdriver.net/Wiki/Documentation/RequiredPermissions
            sudo install -m 0644 "${ROOT_TMP}/etc/udev/rules.d/70-opentabletdriver.rules" "${RULES}"
            printf 'blacklist hid_uclogic\nblacklist wacom\n' | sudo tee "${BLACKLIST}" >/dev/null
            sudo udevadm control --reload-rules
            flatpak install --system -y flathub "${APP}"
            # An earlier recipe downloaded a unit of its own into the account; the image's takes its place
            if [[ -e "${HOME}/.config/systemd/user/opentabletdriver.service" ]]; then
                systemctl --user disable --now opentabletdriver.service 2>/dev/null || true
                rm -f "${HOME}/.config/systemd/user/opentabletdriver.service"
            fi
            systemctl --user daemon-reload
            systemctl --user enable --now "${UNIT}"
            echo
            echo "$(gettext "Ready. Plug the tablet in, and set it up in OpenTabletDriver, in the app grid.")"
            ;;
        "${take_away}" | "Take it away" | off)
            gum confirm --default=false "$(gettext "Uninstall OpenTabletDriver, with its settings and its udev rules?")" || exit 0
            # With the blacklist left behind, the kernel's own tablet drivers would stay off
            sudo rm -f "${BLACKLIST}" "${RULES}"
            sudo udevadm control --reload-rules
            # Virtual keyboards go back to root's, unless Steam Input still needs them
            if ! flatpak info --system com.valvesoftware.Steam >/dev/null 2>&1; then
                sudo /usr/libexec/amethystora-hardening set virtual-input on
            fi
            systemctl --user disable --now "${UNIT}" 2>/dev/null || true
            systemctl --user disable --now opentabletdriver.service 2>/dev/null || true
            rm -f "${HOME}/.config/systemd/user/opentabletdriver.service"
            systemctl --user daemon-reload
            if flatpak info "${APP}" >/dev/null 2>&1; then
                flatpak uninstall --system -y --delete-data "${APP}"
            fi
            echo "$(gettext "Uninstalled. Restart to let the kernel's own tablet drivers load again.")"
            ;;
        *) exit 0 ;;
    esac

# Microsoft's wireless adapter for Xbox controllers (ACTION: on or off; without it, you are asked). Its driver is in
# the image, and its firmware, which the image may not pass on, is downloaded from Microsoft. Wired and Bluetooth
# controllers need neither.
[positional-arguments]
xbox-adapter ACTION="":
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    # One line an adapter: product ID, driver package, its SHA-256, the file in it, that file's SHA-256
    PINS=/usr/share/amethystora/xone/firmware
    # Read by the kernel before the image's own firmware, so it is root's, and the security watcher takes no file
    # in it but the ones pinned above (tmpfiles.d/amethystora-firmware.conf)
    FIRMWARE=/var/lib/amethystora/firmware
    KARG="firmware_class.path=${FIRMWARE}"
    BLACKLIST=/etc/modprobe.d/xone.conf
    action="${1:-}"
    # The choices are shown in the session's language, and what gum prints back is matched against the same words
    # Translators: a choice in a menu: to set the wireless adapter up
    set_up="$(gettext "Set up")"

    # Translators: a choice in a menu: to uninstall the wireless adapter's firmware
    take_away="$(gettext "Take it away")"

    if [[ -e "${BLACKLIST}" ]] || compgen -G "${FIRMWARE}/xone_dongle_*.bin" >/dev/null; then
        echo "$(gettext "The Xbox wireless adapter is set up.")"
        [[ -n "${action}" ]] || action="$(gum choose --header "$(gettext "Xbox wireless adapter")" "${take_away}" "$(gettext "Cancel")")"
    else
        [[ -n "${action}" ]] || action="$(gum choose --header "$(gettext "Xbox wireless adapter")" "${set_up}" "$(gettext "Cancel")")"
    fi
    case "${action}" in
        "${set_up}" | "Set up" | on)
            if [[ -e /usr/share/amethystora/sealed ]]; then
                echo "$(gettext "This machine is sealed: its kernel arguments are inside the signed kernel image, and firmware kept outside the image would not be covered by its seal. The adapter cannot be set up here; Xbox controllers still work over Bluetooth or a USB cable.")"
                exit 1
            fi
            echo "$(eval_gettext "Microsoft's wireless adapter for Xbox controllers, and the one some laptops have built in, needs Microsoft's firmware, which the image may not pass on. This downloads Microsoft's driver packages from its update catalog, checks each against the checksum pinned in the image, and keeps the firmware in \${FIRMWARE}, where the kernel looks first from the next restart. The firmware is subject to Microsoft's Terms of Use: https://www.microsoft.com/en-us/legal/terms-of-use")"
            echo
            echo "$(gettext "The adapter is a MediaTek MT7612U chip, and Linux's Wi-Fi driver for that chip (mt76x2u) would take it first, so this keeps that driver from loading: a USB Wi-Fi stick with the same chip (Netgear A6210 and many AC1200 sticks) stops working until ame apps xbox-adapter off.")"
            gum confirm "$(gettext "Set up the Xbox wireless adapter?")" || exit 0
            # What root installs is a copy root made and checked in a folder of its own, never the account's download
            TMP="$(mktemp -d)"
            ROOT_TMP="$(sudo mktemp -d)"
            trap 'rm -rf "${TMP}"; sudo rm -rf "${ROOT_TMP}"' EXIT
            while read -r id url package file sum; do
                curl -fL --progress-bar -o "${TMP}/${id}.cab" "${url}"
                if [[ "$(sha256sum "${TMP}/${id}.cab" | cut -d" " -f1)" != "${package}" ]]; then
                    echo "$(eval_gettext "Microsoft's driver package for adapter \${id} does not match its pinned checksum. Nothing was installed.")"
                    exit 1
                fi
                cabextract -q -F "${file}" -d "${TMP}/${id}" "${TMP}/${id}.cab"
                sudo install -m 0600 "${TMP}/${id}/${file}" "${ROOT_TMP}/xone_dongle_${id}.bin"
                if [[ "$(sudo sha256sum "${ROOT_TMP}/xone_dongle_${id}.bin" | cut -d" " -f1)" != "${sum}" ]]; then
                    echo "$(gettext "The firmware in it does not match its pinned checksum. Nothing was installed.")"
                    exit 1
                fi
            done < <(grep -v '^#' "${PINS}")
            sudo install -d -m 0755 "${FIRMWARE}"
            sudo bash -c 'install -m 0644 "$1"/xone_dongle_*.bin "$2"/' _ "${ROOT_TMP}" "${FIRMWARE}"
            sudo restorecon -R "${FIRMWARE}" 2>/dev/null || true
            sudo install -m 0644 /usr/share/amethystora/xone/xone.conf "${BLACKLIST}"
            sudo rpm-ostree kargs --append-if-missing="${KARG}" >/dev/null
            echo
            echo "$(gettext "Ready from the next restart: restart, then plug the adapter in and pair a controller with it.")"
            ;;
        "${take_away}" | "Take it away" | off)
            sudo rm -f "${FIRMWARE}"/xone_dongle_*.bin "${BLACKLIST}"
            [[ -e /usr/share/amethystora/sealed ]] || sudo rpm-ostree kargs --delete-if-present="${KARG}" >/dev/null
            echo "$(gettext "Taken away, from the next restart: MT7612U Wi-Fi sticks work again then.")"
            ;;
        *) exit 0 ;;
    esac

# Install applications from curated Brewfiles (includes full-desktop.Brewfile with GNOME Circle apps)
bbrew:
    #!/usr/bin/env bash
    # shellcheck source=/dev/null
    source gettext.sh
    # Homebrew's own commands, which a terminal that is not a login shell (one Control opens) does not have
    PATH="${PATH}:/home/linuxbrew/.linuxbrew/bin"
    if ! command -v bbrew &>/dev/null ; then
        if gum confirm "$(gettext "Bold Brew is not installed, would you like to install it?")" ; then
            set -e
            brew install Valkyrie00/homebrew-bbrew/bbrew
            set +e
        else
            exit 0
        fi
    fi
    echo "$(gettext "Note: Some of these take a while to load, we'll keep working on it.")"
    bbrew -f "/usr/share/amethystora/homebrew/$(gum choose $(find "/usr/share/amethystora/homebrew"/*.Brewfile -exec basename '{}' '.Brewfile' ';')).Brewfile"

# Install CNCF projects from a curated Brewfile
cncf:
    #!/usr/bin/env bash
    # shellcheck source=/dev/null
    source gettext.sh
    # Homebrew's own commands, which a terminal that is not a login shell (one Control opens) does not have
    PATH="${PATH}:/home/linuxbrew/.linuxbrew/bin"
    if ! command -v bbrew &>/dev/null ; then
        if gum confirm "$(gettext "Bold Brew is not installed, would you like to install it?")" ; then
            brew install Valkyrie00/homebrew-bbrew/bbrew
        else
            exit 0
        fi
    fi
    bbrew -f "/usr/share/amethystora/homebrew/cncf.Brewfile"

# Install the apps this image comes with now, instead of waiting for flatpak-preinstall.service
flatpaks:
    flatpak preinstall

# Configure Amethystora-CLI Terminal Experience with Brew
[no-exit-message]
cli:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    brewfile=/usr/share/amethystora/homebrew/cli.Brewfile
    # Homebrew's folder belongs to the first account made: only that account installs into it and uses what is in it
    if [[ -d /home/linuxbrew/.linuxbrew && ! -O /home/linuxbrew/.linuxbrew ]]; then
        echo "$(gettext "Homebrew belongs to another account on this computer, so the command line tools cannot be installed from this one.")"
        exit 1
    fi
    echo "$(gettext "This turns the terminal's extras on in your shell's settings, and installs these from Homebrew:")"
    sed -n 's/^brew "\(.*\)"$/\1/p' "${brewfile}" | paste -sd' ' | fold -s -w 78
    gum confirm "$(gettext "Install the command line tools?")" || exit 0
    amethystora-bling on
    PATH="${PATH}:/home/linuxbrew/.linuxbrew/bin" brew bundle --file="${brewfile}"

# Sites in windows of their own, with a launcher in the app grid: list, install, remove (amethystora-webapp)
[no-cd]
[no-exit-message]
[positional-arguments]
webapps *ARGS:
    @amethystora-webapp "$@"

# What starts when you log in, and who put it there; off ID or on ID switches one (IDs as the list prints them). Off
# never uninstalls or deletes: an autostart entry gets a copy that only says Hidden, a service is disabled.
[positional-arguments]
startup *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    case "${1:-}" in
        "")
            list="$(/usr/libexec/amethystora-startup list --json)"
            [[ "$(jq '.entries | length' <<<"${list}")" -gt 0 ]] || { echo "$(gettext "Nothing starts when you log in.")"; exit 0; }
            jq -r '.entries[] | "\(.state)\t\(.who)\t\(.id)\t\(.title)"' <<<"${list}" | column -t -s $'\t'
            ;;
        off | on)
            [[ $# -eq 2 ]] || { echo "usage: ame apps startup [off|on ID]"; exit 64; }
            id="$2"
            /usr/libexec/amethystora-startup "$1" "${id}"
            if [[ "$1" == off ]]; then
                echo "$(eval_gettext "\${id} does not start when you log in any more.")"
            else
                echo "$(eval_gettext "\${id} starts when you log in again.")"
            fi
            ;;
        *)
            echo "usage: ame apps startup [off|on ID]"
            exit 64
            ;;
    esac

# The Flatpak apps not opened for 90 days, with what each keeps in its own folder; those picked are removed, their data going to the trash
unused:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    list="$(/usr/libexec/amethystora-uninstall unused --json)"
    if [[ "$(jq length <<<"${list}")" == 0 ]]; then
        echo "$(gettext "Every app was opened in the last 90 days.")"
        exit 0
    fi
    never="$(gettext "not lately")"
    mapfile -t rows < <(jq -r --arg never "${never}" '.[] | "\(.id)\t\(.name)\t\(if .last_opened then (.last_opened | strflocaltime("%B %Y")) else $never end)\t\(.data_bytes)"' <<<"${list}" |
        numfmt -d $'\t' --field=4 --to=iec --suffix=B --invalid=ignore)
    echo "$(gettext "Pick the ones to remove, or none. Each one's data goes to the trash; ame apps undo-uninstall ID brings it back until the trash is emptied.")"
    picked="$(printf '%s\n' "${rows[@]}" | gum choose --no-limit)" || exit 0
    while IFS=$'\t' read -r id _; do
        [[ -n "${id}" ]] || continue
        if /usr/libexec/amethystora-uninstall remove "${id}"; then
            echo "$(eval_gettext "\${id} is removed.")"
        else
            echo "$(eval_gettext "\${id} could not be removed, or its data could not be moved to the trash.")" >&2
        fi
    done <<<"${picked}"

# Brings a removed Flatpak back: installs it again and puts its data back from the trash
[positional-arguments]
undo-uninstall ID:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    if ! said="$(/usr/libexec/amethystora-uninstall undo "$1")"; then
        echo "$(gettext "It could not be brought back. Install it again in Bazaar; its data can be restored from the trash in Files.")" >&2
        exit 1
    fi
    if [[ "${said}" == data-stays-in-trash ]]; then
        echo "$(gettext "It is back. It has a folder of its own already, so what was removed stays in the trash.")"
    fi

# Let amethystora-pkg build packages from the Arch User Repository, or stop it again (ACTION: on or off; off by default, and without it, it flips)
[positional-arguments]
aur ACTION="":
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    # Read by amethystora-pkg, which shows its paru manager and arch-aur template only while it is there
    FLAG="${XDG_CONFIG_HOME:-$HOME/.config}/amethystora/aur"
    action="${1:-}"
    if [[ -z "${action}" ]]; then
        if [[ -e "${FLAG}" ]]; then action=off; else action=on; fi
    fi
    case "${action}" in
        on)
            if [[ -e "${FLAG}" ]]; then
                echo "$(gettext "The AUR is already on.")"
                exit 0
            fi
            ;;
        off)
            rm -f "${FLAG}"
            echo "$(gettext "The AUR is off. Containers made with it keep what they have, and what came from Arch's own repositories in them is still upgraded every day. Nothing more is built from the AUR.")"
            exit 0
            ;;
        *)
            echo "usage: ame apps aur [on|off]"
            exit 64
            ;;
    esac
    echo "$(gettext "The Arch User Repository (AUR) is build scripts, PKGBUILDs, that anyone can upload and nobody reviews, and malware has been found in it more than once. What you build from it runs as you, with your files, your display and your session, as anything in a container does.")"
    echo
    echo "$(gettext "Turned on, amethystora-pkg offers the arch-aur template, whose containers keep their settings in a home folder of their own, and the paru manager. Before anything is built it shows what the AUR knows of it: who maintains it, how many vote for it, how old it is, whether it is flagged out of date. paru then shows you the PKGBUILD itself: read it. Packages from the AUR are never upgraded unattended.")"
    gum confirm --default=false "$(gettext "Turn the AUR on?")" || exit 0
    mkdir -p "$(dirname "${FLAG}")"
    touch "${FLAG}"
    echo "$(gettext "On. Make a container for it with: amepkg containers new --template arch-aur")"

# The apps for a line of work in one go, from Flathub: list the kits, show one, add one (what is missing, shown and asked first) or remove one (app by app)
[no-exit-message]
[positional-arguments]
kit *ARGS:
    @/usr/libexec/amethystora-kit "$@"

# Open a file in its app with no network and none of your files, for that one time (also in Files: Scripts, Open safely)
[no-cd]
[positional-arguments]
open-safely +FILES:
    @/usr/libexec/amethystora-open-safely -- "$@"
