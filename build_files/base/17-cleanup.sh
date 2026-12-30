#!/usr/bin/bash

echo "::group:: ===$(basename "$0")==="

set -eoux pipefail

# ibus-mozc starts Xwayland at every login, so that ibus-x11 runs before any X11 app does. IBus starts
# ibus-x11 itself whenever Xwayland starts (/etc/xdg/Xwayland-session.d/10-ibus-x11), and GNOME starts
# Xwayland when an X11 app needs it: without this, a session with no X11 app runs no Xwayland, some 80 MB.
test -x /etc/xdg/Xwayland-session.d/10-ibus-x11
rm -f /etc/xdg/autostart/ibus-mozc-launch-xwayland.desktop

# The login chord is Amethystora UI's sounds module's, once a session. libcanberra-gtk3 also plays desktop-login from an
# autostart entry, which the freedesktop theme never had a sound for, and which the Soft set has: it would play the chord
# a second time. gnome-session 50 reads /usr/share/gnome/autostart before /etc/xdg/autostart and keeps the first entry of
# a name, so the hidden copy in /etc/xdg/autostart alone cannot stand in for this one: it goes, and the copy stays for
# whatever reads only the XDG folders (systemd's autostart generator).
test -s /etc/xdg/autostart/libcanberra-login-sound.desktop
rm -f /usr/share/gnome/autostart/libcanberra-login-sound.desktop

# Setup Systemd
# systemctl --global enable bazaar.service
systemctl --global enable podman-auto-update.timer
systemctl --global enable amethystora-user-setup.service
# Says at login what the scheduled scans found while nobody was logged in, which would otherwise sit
# in a log file until somebody thought to look. Started by a short timer after graphical-session.target
# so login is never held up waiting for D-Bus notifications or mokutil.
systemctl --global enable amethystora-security-alert.timer
# Upgrades every account's amethystora-pkg containers once a day. It holds back the way uupd's automatic
# updates do, and does nothing for an account that has never made one.
systemctl --global enable amethystora-pkg-upgrade.timer
# Says at login when the machine started an older version than its default one, and opens System Updates
systemctl --global enable amethystora-update-alert.service
# With encrypted DNS on (ame security dns), offers to pause it on a network that wants a login first.
# It does not start while encrypted DNS is off.
systemctl --global enable amethystora-dns-portal.service
# Clear voice and the sound presets (ame desktop clear-voice, sound-preset) start with PipeWire, and only for an
# account that turned them on: their ExecCondition reads its key, so for everybody else nothing runs
systemctl --global enable amethystora-clear-voice.service amethystora-sound-presets.service
# Pauses the program that takes all of the memory before the desktop stops answering, and answers the rescue key. An account
# that does not want it masks it (ame system freeze-guard off)
systemctl --global enable amethystora-freeze-guard.service
# The guest's user manager ends with its session, for the guest alone (ConditionUser): a guest logging in right after the last
# would otherwise take over its manager, home and all
systemctl --global enable amethystora-guest-logout.service
# Offers the image whose NVIDIA driver drives the machine's card, or the one without it on a machine whose
# card none drives, once, to whoever logs in first
systemctl enable amethystora-gpu-check.timer
# One number a start, how long it took, for Control's System page (ame system start-times): nothing runs but for a moment
systemctl enable amethystora-start-times.service
# Looks once a day for a newer system and newer versions of layered packages, without installing them, for System
# Updates (ame update check off turns it off)
systemctl enable amethystora-update-check.timer
# Finds devices whose driver is missing, refused or without its firmware, for ame system drivers, and says each
# once with what fixes it
systemctl enable amethystora-driver-check.timer
# The pools of disks (ame system raid): an hourly health check that tells whoever is logged in, and a
# monthly scrub that repairs a damaged copy from a good one. Both are skipped on a machine with no pool
# and no btrfs over several disks; `ame system raid scrub off` turns the scrub off.
systemctl enable amethystora-raid-check.timer
systemctl enable amethystora-raid-scrub.timer
# A pool stays mounted when the disk the kernel names for it goes: its line in libmount's utab under that disk, at
# the start and after each mount. Skipped the same way.
systemctl enable amethystora-raid-mounts.service amethystora-raid-mounts.path
# The warning before the system's disk fails: an hourly read of its health, `ame system disk-warning off` turns it off
systemctl enable amethystora-disk-health.timer
# The system over several disks, at every start: a mirror onto a new disk finished after its restart, and the
# boot menu entry that starts the system with a disk missing kept current. Skipped on a system on one disk.
systemctl enable amethystora-raid-boot.service
# The boot menu is skipped after a start that was good
systemctl enable amethystora-boot-success.service

# An update that does not start goes back by itself (ame update boot-guard). Both are skipped until it is turned on.
systemctl enable amethystora-boot-guard.service amethystora-boot-guard-good.service

# Clears the clock program's count once Linux is up (ame system clock-sync). Skipped until it is turned on.
systemctl enable amethystora-clock-sync.service
# A folder an earlier version's snapshot exclusion left in its folder of root's goes back to its owner at the next start
# (amethystora-snapshot-exclude recover). Skipped on every machine where none was left.
systemctl enable amethystora-snapshot-exclude-recover.service
# The folder `ame security ransomware location` named, mounted at /var/home/.snapshots at every start. Skipped where
# none was named.
systemctl enable amethystora-snapshot-location.service
# The image's kernel arguments for an update rpm-ostree stages, at the same restart (amethystora-kargs): after each
# staging, and at shutdown just before ostree finalizes it. Both are skipped on a sealed image.
systemctl enable amethystora-kargs.path amethystora-kargs-finalize.service
# A mirror's restart from its new disk, before /boot is mounted. Skipped unless a mirror waits for it.
systemctl enable amethystora-raid-mirror.service
# The file-watch sensor (amethystora-sensor, plans/done/PLAN-audit-cost.md): it records the files the
# audit rules watch without their per-system-call cost. Enabled, but its ExecCondition skips it unless the
# boot-time plan gives it a key, which it does only when its load probe passed and AUDIT_LOG and WATCHER are
# on; a kernel it cannot load on falls back to the audit rules, with nothing lost but the saving.
systemctl enable amethystora-sensor.service
# Swapped-out memory that stays unused, repacked smaller every hour on mains power (zram-generator.conf.d)
systemctl enable amethystora-zram-recompress.timer
# amepkg is amethystora-pkg under a shorter name. Made here, because a link in system_files is one the
# build's rsync would skip.
ln -sf amethystora-pkg /usr/bin/amepkg
systemctl enable brew-setup.service
# Update ClamAV signatures via timer (clamav-freshclam-once.service) instead of running the long-lived
# freshclam daemon on every boot, which pulled Wants=network-online.target into the boot critical path.
systemctl disable clamav-freshclam.service
systemctl enable amethystora-freshclam.timer
# Fedora's advisories against what is installed, daily; its unit does nothing until ADVISORIES is on
systemctl enable amethystora-advisories.timer
# Ask before connect: nothing runs until CONNECT_ASK is watch or ask
systemctl enable amethystora-outbound.service
# The network guard: its ExecCondition lets nothing run while every network key is off
systemctl enable amethystora-net-guard.service
# nfs-client.target pulls gssproxy and remote-fs-pre.target into every boot even when no NFS mounts exist;
# systemd-fstab-generator handles /etc/fstab NFS mounts dynamically when configured.
systemctl disable nfs-client.target || true
# clamd starts through its socket when something scans, and stops when nothing does (clamd@.socket)
systemctl enable clamd@scan.socket
systemctl enable amethystora-clamd-idle.timer
# The Vault's service starts through its socket when something asks, and exits when no vault is open (plans/done/PLAN-vault.md)
systemctl enable amethystora-vault.socket amethystora-vault-ssh.socket amethystora-vault-net.socket
# The safe room: only its socket, until somebody opens one (ame security safe-room)
systemctl enable amethystora-safe-room-service.socket
systemctl enable dconf-update.service
# Blocks addresses that fail to log in too often (08-hardening.sh, /etc/fail2ban/jail.d/10-amethystora.conf)
systemctl enable fail2ban.service
systemctl enable amethystora-flatpak-remotes.service
# input-remapper is installed but not enabled: it runs as root and reads every key pressed on every
# input device, which is a keylogger by any other name and is wanted only by people who remap keys.
# Move its udev rule out of /usr/lib/udev/rules.d so udev-trigger does not spawn 20+ failing Python
# autoload processes on every boot while the service is off. `ame security input-remapper` installs/removes it.
systemctl disable input-remapper.service
if [[ -f /usr/lib/udev/rules.d/99-input-remapper.rules ]]; then
    install -Dpm0644 /usr/lib/udev/rules.d/99-input-remapper.rules \
        /usr/share/amethystora/input-remapper/99-input-remapper.rules
    rm -f /usr/lib/udev/rules.d/99-input-remapper.rules
fi
# The same for Android apps, whose container runs as root (ame apps android), and for the sched-ext CPU
# schedulers, which replace the kernel's own (ame system scheduler). Waydroid's unit is masked, not disabled:
# its D-Bus service (id.waydro.Container) would start it as root for any account that calls it, and its Stop,
# Freeze and GetSession check nobody. Only `ame apps android` unmasks it.
systemctl mask waydroid-container.service
systemctl disable scx_loader.service
# L2TP/IPsec VPNs (NetworkManager-l2tp, 04-packages.sh): Fedora's kernel blacklists every module of
# kernel-modules-extra that a net- alias would let any account load, and the plugin's L2TP daemon gets
# l2tp_netlink and l2tp_ppp by those aliases, which a blacklist stops. They load on demand when a VPN
# uses them; l2tp_eth (L2TPv3 Ethernet pseudowires, which no VPN plugin uses) stays blacklisted.
rm -f /etc/modprobe.d/l2tp_netlink-blacklist.conf /etc/modprobe.d/l2tp_ppp-blacklist.conf
# USBGuard's D-Bus service, masked, not disabled: D-Bus activation would start it, it would start USBGuard
# with whatever rules are there, and GNOME's plugin in every session would add a rule that allows every new
# device while the screen is unlocked, which undoes `ame security usb on`. Only `ame security usb locked`
# unmasks it.
systemctl mask usbguard-dbus.service
# fwupd's passim, which offers the firmware metadata fwupd downloaded to every machine on the network: fwupd starts it
# over D-Bus when firmware is looked for, and it listens on 0.0.0.0:27500 with a service of its own (a mount namespace
# of its own), which the security watcher by design never takes for the program it names. So it is off, masked
# (D-Bus activation would start it): each machine downloads its own firmware updates. `ame security network-daemons
# off` unmasks it, as it unmasks Avahi and ModemManager
systemctl mask passim.service
# The base image's appstream cache refresh runs `appstreamcli refresh --force`
# ordered Before=multi-user.target on every boot, which gated graphical.target by
# ~6-11 s (measured on the critical chain). GNOME Software is not in the image, so
# the only consumers are libdnf5's appstream plugin and Flathub metadata, neither of
# which needs a fresh cache at boot. Masked, not disabled, so a leftover /etc wants
# symlink on an upgraded machine cannot start it either; amethystora-appstream-refresh
# .timer keeps the cache fresh daily, after boot.
systemctl mask fedora-atomic-desktop-appstream-cache-refresh.service
systemctl enable amethystora-appstream-refresh.timer
# Same for mandb-update: running `mandb -q` on every boot added ~600 ms of I/O contention during
# multi-user.target. Move it to a post-boot/weekly timer.
systemctl mask fedora-atomic-desktop-mandb-update.service
systemctl enable amethystora-mandb-update.timer
# On NVIDIA images, refresh the CDI spec via post-boot timer (and container runtime drop-ins) instead of
# stalling multi-user.target and waking a D3cold dGPU on every boot.
if [[ -f /usr/lib/bootc/kargs.d/00-nvidia.toml ]]; then
    systemctl disable nvidia-cdi-refresh.service
    systemctl enable amethystora-nvidia-cdi-refresh.timer
fi
systemctl enable rpm-ostree-countme.timer
# tailscaled is not enabled here: a machine that never joins a tailnet paid its ExecCondition and its
# ExecStopPost `tailscaled --cleanup` (~0.4 s) on every boot. `ame system tailscale on` enables it
# (amethystora-tailscale), and the system-setup hook 34-tailscale-kept.sh enables it once on a machine
# that had it on or had joined a tailnet before this.
# systemd's namespace manager (systemd-container, systemd 262) is for unprivileged containers with a range of
# user ids of their own (systemd-nspawn/vmspawn --private-users=managed), which nothing on the desktop starts. Its
# socket is in the userdb directory, so the first account lookup at boot that the files miss (udev's rules, sysusers
# after an update) started it, and it loads eight BPF-LSM programs before it answers: sysinit.target waited
# 0.3-0.6 s for it on every boot and udev 2.3 s after an update. Masked, not disabled, so an upgraded machine's /etc
# wants symlink cannot start it; `systemctl unmask --now systemd-nsresourced.socket` (root) brings it back.
systemctl mask systemd-nsresourced.socket
# GNOME's first-run setup runs as an account GDM makes for it, gnome-initial-setup (numbered from 60578, GDM 49 and later).
# Fedora's package makes a fixed account of the same name as well, and the files answer before GDM does: on a machine with no
# account yet, the session ran as the fixed one with the other's /run/user folder and ended, or crashed once dbus-daemon was in
# the image, and the setup only came up at GDM's second try, as gnome-initial-setup-2. So the name is GDM's alone here. The group
# stays: GDM puts its account in it, and polkit's rule for the setup asks for it.
if grep -qs '^u gnome-initial-setup ' /usr/lib/sysusers.d/gnome-initial-setup.conf; then
    echo 'g gnome-initial-setup -' >/usr/lib/sysusers.d/gnome-initial-setup.conf
    sed -i '/^gnome-initial-setup:/d' /usr/lib/passwd /etc/passwd /etc/shadow
    sed -i 's|^\(d /var/lib/gnome-initial-setup 0755\) gnome-initial-setup |\1 root |' /usr/lib/tmpfiles.d/gnome-initial-setup.conf
fi
# TuneD's bootloader plugin, which only a profile with a [bootloader] section uses (none of the image's): at every
# start it ran `rpm-ostree status` (starting rpm-ostreed) and `bootc loader-entries set-options-for-source`, which
# remounts /boot read-write and runs a chcon SELinux refuses tuned (starting setroubleshootd): ~1 s of tuned's start
# and ~1 s of setroubleshootd's CPU while the login screen started. The plugin turns itself off when its GRUB template
# is missing; the image's kernel arguments are bootc's (/usr/lib/bootc/kargs.d).
rm -f /etc/grub.d/00_tuned
# Map GNOME's Performance power mode to amethystora-performance instead of TuneD's server-oriented
# throughput-performance profile, which overwrote 60-amethystora-network.conf's bounded dirty_bytes
# with 40% dirty_ratio (11+ GB on 32 GB machines), forced swappiness=10, and forced 2 MiB disk readahead.
if [[ -f /etc/tuned/ppd.conf ]]; then
    sed -i 's/^performance=throughput-performance$/performance=amethystora-performance/' /etc/tuned/ppd.conf
fi
systemctl enable amethystora-system-setup.service
# Keeps updates signature-checked (/usr/libexec/amethystora-signed-updates)
systemctl enable amethystora-signed-updates.service

# Audit watches on the paths that would have to change for something to survive a reboot, which this
# service writes at every boot from /usr/share/amethystora/audit and for each home, for every key not
# switched off in /etc/amethystora/security.conf (AUDIT_LOG=off skips both units)
systemctl enable auditd.service
systemctl enable amethystora-audit-rules.service

# Weekly ClamAV scan of the home and temporary directories, monthly Lynis audit of the settings. What
# the scan finds is only reported unless ON_DETECTION in /etc/amethystora/security.conf says otherwise.
systemctl enable amethystora-clamav-scan.timer
systemctl enable amethystora-lynis-audit.timer
# The security watcher reads the audit log and the journal every 15 minutes (amethystora-security-watch)
systemctl enable amethystora-security-watch.timer
# Real-time watching and scanning. Enabled, but each checks REALTIME in /etc/amethystora/security.conf as
# it starts and is skipped while that is off, which is the default
systemctl enable amethystora-security-realtime.service
systemctl enable amethystora-clamav-onaccess.service
# Network protection and its daily rules, the same way: enabled, and skipped while NETWORK=off. The
# package's own unit sniffs one named interface and never blocks, so it stays off.
systemctl enable amethystora-ips.service
systemctl enable amethystora-ips-rules.timer
systemctl disable suricata.service
# Odd names in DNS, the same way: enabled, and skipped while DNS_NAMES=off
systemctl enable amethystora-dns-names.service
# Encrypted DNS's keeping of a network's search domains from taking names back; it runs only while that is on
systemctl enable amethystora-dns-domains.service
# The tracker blocker of ame security anti-fingerprint, the same way: skipped, with no process started, until a stricter switch is on
systemctl enable amethystora-dns-block.service
# ...and its files brought up to the image after an update, the same way
systemctl enable amethystora-anti-fingerprint.service
# YARA rules for the virus scanner, daily, skipped while every YARA_* switch is off
systemctl enable amethystora-yara.timer
# Installed apps and the system's files checked against their updates, daily and after each change to the
# system's Flatpaks, the same way: skipped while APP_INTEGRITY=off
systemctl enable amethystora-integrity.timer amethystora-integrity.path
# The behaviour sensor, Falco, the same way: enabled, and skipped while BEHAVIOUR=off. Falco's own units stay
# off, and its rules follower, which would download rules, is masked: the rules are the package's.
systemctl enable amethystora-behaviour.service
systemctl mask falcoctl-artifact-follow.service

systemctl enable flatpak-preinstall.service

# Updater
systemctl enable uupd.timer
# uupd's timer wants network-online.target, which timers.target then pulls into every boot, and with it
# NetworkManager-wait-online, which held multi-user.target back ~7 s online and up to its timeout offline. The
# update itself waits for the network instead, when it runs (uupd.service.d/54-amethystora-network.conf).
sed -i '/^Wants=network-online\.target$/d' /usr/lib/systemd/system/uupd.timer
# dnf's cache timer wants it too, and a timer's Wants= are pulled in whether or not its condition holds: this one
# never runs here (ConditionPathExists=!/run/ostree-booted). Masked, not only disabled: Fedora's preset enables it,
# which a preset pass on a new install would do again, and a masked unit pulls in nothing even from a wants link left
# in /etc on an upgraded machine
systemctl disable dnf-makecache.timer
systemctl mask dnf-makecache.timer

# Firmware: fwupd's daily look at LVFS for new firmware, which Fedora leaves to GNOME Software on its
# desktops. This image has no GNOME Software, so without it the Updates app and `fwupdmgr get-updates`
# would only ever know of the firmware there was when somebody last ran `fwupdmgr refresh`.
systemctl enable fwupd-refresh.timer

#disable the old rpm-ostreed-automatic.timer
systemctl disable rpm-ostreed-automatic.timer

# The image's own file types (usr/share/mime/packages: a shared look, ame desktop theme share), which the package
# manager's trigger would read in for a package's file but not for one the build copies in
update-mime-database /usr/share/mime

# Hide Desktop Files. Hidden removes mime associations
for file in fish htop nvtop kitty-open; do
    if [[ -f "/usr/share/applications/$file.desktop" ]]; then
        sed -i 's@\[Desktop Entry\]@\[Desktop Entry\]\nHidden=true@g' /usr/share/applications/"$file".desktop
    fi
done

# One Terminal in the app grid: kitty's launcher, under the names and keywords of Ptyxis's and the icon packs' terminal.
# Ptyxis's is NoDisplay and not Hidden, since xdg-terminal-exec drops a Hidden one and Ptyxis stays its second choice.
# Its D-Bus name, which is all Files' Open in Console asks for, starts the default terminal instead
sed '/^\[Desktop Action/q' /usr/share/applications/org.gnome.Ptyxis.desktop | grep -E '^(Name\[|GenericName|Keywords)' |
    sed 's/ptyxis;//' >/tmp/terminal-names
sed -i -e 's/^Name=kitty$/Name=Terminal/' -e '/^GenericName=/d' -e '/^Name=Terminal$/r /tmp/terminal-names' \
    -e 's/^Icon=kitty$/Icon=utilities-terminal/' /usr/share/applications/kitty.desktop
rm -f /tmp/terminal-names
sed -i '0,/^\[Desktop Entry\]$/s//[Desktop Entry]\nNoDisplay=true/' /usr/share/applications/org.gnome.Ptyxis.desktop
sed -i 's|^Exec=.*|Exec=/usr/libexec/amethystora-terminal-here|' /usr/share/dbus-1/services/org.gnome.Ptyxis.service

#Add the Flathub Flatpak remote and remove the Fedora Flatpak remote. It is added from the .flatpakrepo
# the base image carries, which machines add it from too (flatpak-add-flathub-repos.service), once the
# key inside has been checked against Flathub's fingerprint, rather than from Flathub's server unchecked
# shellcheck source=build_files/shared/copr-helpers.sh
source /ctx/build_files/shared/copr-helpers.sh
FLATHUB_REPO=/etc/flatpak/remotes.d/flathub.flatpakrepo
sed -n 's/^GPGKey=//p' "${FLATHUB_REPO}" | base64 -d >/tmp/flathub.gpg
[[ "$(key_fingerprints /tmp/flathub.gpg)" == 6E5C05D979C76DAF93C081354184DD4D907A7CAE ]]
flatpak remote-add --system --if-not-exists flathub "${FLATHUB_REPO}"
systemctl disable flatpak-add-fedora-repos.service

# Every repository but Fedora's own off (copr-helpers.sh says why)
disable_third_party_repos

echo "::endgroup::"
