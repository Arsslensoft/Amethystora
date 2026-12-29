# What the image does on purpose

Written for AI agents: the defaults Amethystora hardens, each with the symptom it causes, the command that
confirms it, and the switch that changes it. These are the usual root causes of "it works on Fedora but not
here". Name the switch and what it gives up, and let the user run any switch that loosens protection: the
agent never does. `state security-settings` shows which of these are on.

## Apps and devices

### Flatpak apps get no X11, input devices or Flatpak service

Symptom: an app has no window or crashes at start (it needs X11), a game or tool cannot see a controller or
tablet, a launcher app cannot start other Flatpaks. Confirm: `state app-permissions` with the app's id as
filter, or `flatpak info --show-permissions APP`; the image's override is `/etc/flatpak/overrides/global`.
Change: one app, one permission, for the user: `flatpak override --user --socket=x11 APP` (or
`--device=input`, `--talk-name=org.freedesktop.Flatpak`); say what it gives the app first. `ame security
app-sandbox off` drops the whole override for every app (the user's choice).

### Docker does not answer (developer image)

Symptom: `docker` says it cannot connect to the Docker daemon, or an editor finds no Docker. Confirm:
`ame dev docker`. Change: `ame dev docker on`, run by the user: whoever is in the `docker` group can become root
through it, so the image ships it off. Podman needs none of this.

### /dev/uinput is root's

Symptom: Steam Input, a drawing tablet's driver or a key remapper cannot make a virtual device. Confirm:
`ls -l /dev/uinput`. Change: `ame security virtual-input off` gives it back (the user runs it); `ame apps
gaming` and `ame apps opentabletdriver` do it for what they install.

### Some devices are given only to the person at the seat

Symptom: a keyboard's configuration tool, a microcontroller board or a USB DAC works for the person logged
in at the screen but not over SSH or for another account. Confirm: the device's rule in
`/usr/lib/udev/rules.d` uses `TAG+="uaccess"`. Change: nothing to change: log in at the machine.

### A debug probe, a serial adapter or a logic analyser is root's (until lab devices are on)

Symptom: a flashing or debugging tool (OpenOCD, a probe's own app, an Arduino or ESP tool, PulseView) says permission denied
on a probe, on `/dev/ttyUSB0` or `/dev/ttyACM0`, or cannot open a logic analyser, though it works as root. Confirm: `lsusb` shows
the device, `getfacl` on its node does not name the user, and `/etc/udev/rules.d/70-amethystora-lab-devices.rules` is absent.
Change: `ame system lab-devices list` says which of the plugged-in devices it covers (the agent may run that); the user
runs `ame system lab-devices on`, which says first what it gives the person at the seat and asks. A serial adapter is a modem's
too, which is why it is a choice. Software-defined radios and many analysers need nothing: the system's own rules give
them to the person at the seat.

### Pulling a device locks or powers off the computer (only with pull the key on)

Symptom: the screen locked, or the computer powered off, when a USB device came out. Confirm: `ame security status` names it
under what is off unless turned on; `journalctl -t amethystora-pull-key`. Change: the user's choice, `ame security pull-key off` stops it; the
agent never runs that, and does not choose the device. Plugging the device back in unlocks nothing.

### USB devices plugged in later are refused (only with USBGuard on)

Symptom: a new USB device does nothing. Confirm: `systemctl is-active usbguard.service`, `usbguard
list-devices` (root); with `usbguard-dbus.service` not masked, the mode is `locked`, which blocks only what
is plugged in while the screen is locked. Change: `ame security usb` lets the user allow it; off as the
image ships.

### Rarely used kernel modules do not load

Symptom: a floppy, a parallel port, some old network protocols (SCTP, DCCP, TIPC) or filesystems (HFS, JFFS2,
UFS, minix) do nothing. Confirm: `modprobe -n -v MODULE` prints `install /usr/bin/false`; the list is
`/usr/lib/modprobe.d/60-amethystora-hardening.conf`. Change: `ame security blocked-modules off` (the user's).

### FireWire does not load

Symptom: a FireWire sound card, DV camera or disk does nothing; a FireWire device reads and writes memory by
itself. Confirm: `modprobe -n -v firewire_ohci` prints `install /usr/bin/false`; the file is
`/usr/lib/modprobe.d/61-amethystora-firewire.conf`. Change: `ame security firewire off` (the user's).

### Kernel lockdown keeps unsigned modules out

Symptom: a module built outside the image (an out-of-tree driver, VirtualBox) will not load, or DisplayLink's
`evdi`, `xone` or `hid-xpadneo` fails with Secure Boot off. Confirm: `cat /sys/kernel/security/lockdown`; `mokutil --sb-state`.
Change: with Secure Boot on, `ame security secure-boot` enrolls the image's key for its own modules. With it off,
enrolling alone does nothing: Secure Boot on in the firmware and then enrolling, or `ame security lockdown off` (the
user's), as for the rest.

### Some programs lost their setuid bit

Symptom: `chfn`, `chage`, `gpasswd`, `newgrp`, `ksu`, `mount.davfs`, `pam_timestamp_check` or (on a
machine without the `lxc` package) `lxc-user-nic` fail for a normal account. Confirm: `ls -l
/usr/bin/chfn`. Change: run them with `sudo`; this is by design.

### The clipboard history is sealed under the login keyring

Symptom: the clipboard history (`Super+Shift+V`) shows only what was copied since login, under a row "Unlock
to see earlier items" (a login by fingerprint or security key leaves the login keyring locked), or says
"Not saved" (there is no keyring). Confirm: the history is Amethystora Clipboard's, sealed in
`~/.local/state/amethystora/clipboard` under a key kept in the login keyring; `busctl --user get-property
org.freedesktop.secrets /org/freedesktop/secrets/collection/login org.freedesktop.Secret.Collection Locked`
says whether that keyring is locked (never print the key). Change: click the row and type the login password,
or log in with the password. How long it is kept: `ame desktop clipboard always|restart|session`. A history
that did not open with the keyring's key (another machine's, or a keyring made again after a password reset)
was moved aside to `history.unreadable`, not deleted.

### The trash empties itself after 30 days

Symptom: a file deleted a month or more ago is gone from the trash, on the machine or on a USB disk. Confirm:
`gsettings get org.gnome.desktop.privacy remove-old-trash-files` (`true` as the image ships it) and `old-files-age`
(30); GNOME's housekeeping checks every hour of a session. Change: `ame desktop privacy trash DAYS|off` (Control's
Empty the trash), which applies to the running session at once. Get the file back from the hourly snapshots or the
backup (`amethystora-backups`), where they are on.

### Firefox says it is managed by your organization, and some data settings are greyed out

Symptom: Firefox's menu shows "Your browser is being managed by your organization", Telemetry, studies or
installing extensions cannot be changed in its settings, or an extension is refused. Confirm:
`about:policies` in Firefox, `/usr/libexec/amethystora-browser-policy status` (protection: the extension
list) and `status privacy` (data collection off), and `/etc/firefox/policies/policies.json`, which holds
either part's policies. The image ships none: the user turned one on. Change: `ame security browser` for
the extension list, `ame security browser privacy off` to let browsers send data again (the user's).
Anti-fingerprinting (`status fingerprint`) writes a third part, `ame security anti-fingerprint` (below).

## The kernel

### dmesg, ptrace and core dumps are restricted

Symptom: `dmesg` says "Operation not permitted" without sudo; a debugger cannot attach to a program it did not
start (`ptrace_scope` 1); a crashed setuid program leaves no core. Confirm: `sysctl kernel.dmesg_restrict
kernel.yama.ptrace_scope fs.suid_dumpable`, set in `/usr/lib/sysctl.d/60-amethystora-hardening.conf`. Change:
use `sudo dmesg`; start the program under the debugger; `ame security kernel off` (the user's) drops the whole
set.

### The image's kernel arguments

Symptom: rare: a debugging tool that needs `vsyscall`, or memory that is zeroed on allocation costing a little
speed. Confirm: `cat /proc/cmdline`; the image's are in `/usr/lib/bootc/kargs.d/10-amethystora-hardening.toml`.
Change: `ame security kernel-args ARGUMENT off` (the user's). On a machine with layered packages, kernel
arguments the image added later never arrive: rpm-ostree ignores kargs.d.

### An app is paused when the memory runs out

Symptom: an app stands still, and a notification says that it is paused, with Resume and Force quit. The freeze guard stopped it before
the desktop would have; nothing in it is ended. Confirm: `ame system freeze-guard`, or `logs` with user_unit
`amethystora-freeze-guard.service`. Change: `ame system freeze-guard off`, or the Control entry `freeze-guard`, for this account (the user's
choice): `Ctrl+Alt+Shift+Esc` (the rescue key) goes with it, and the computer may freeze again.

### Only some SysRq keys work

Symptom: `Alt+SysRq` does nothing with R, E, I or K. Only S, U and B work: write to the disks, make them read-only, restart. Confirm:
`sysctl kernel.sysrq` is 176, set in `/usr/lib/sysctl.d/60-amethystora-rescue.conf`. Change: none is offered: the others weaken a
locked screen.

## The network

### The firewall answers only what a desktop needs

Symptom: a server started on this machine (a dev server, a game host, SSH) is unreachable from another
machine. Confirm: `firewall-cmd --get-active-zones`, `firewall-cmd --zone=amethystora --list-all`. Change: open
the one port for the user to confirm: `sudo firewall-cmd --permanent --zone=amethystora --add-port=PORT/tcp` then
`sudo firewall-cmd --reload` (root); `ame security firewall off` (the user's) puts Fedora's zone back.

### Phone pairing is open only at home

Symptom: the phone link does not find the phone, or the KDE Connect app does not find this computer. Confirm:
`systemctl --user is-enabled amethystora-connect.service` (off until `ame desktop phone on`), then
`nmcli -g connection.zone connection show NAME` for the network; only the networks named home use `amethystora-home`.
Change: `ame security home-networks` names this network home (the user's choice).

### Away from home, nothing answers (only with firewall-away on)

Symptom: on an unnamed network even ping fails. Confirm: the default zone is `amethystora-away`. Change: name
the network home, or `ame security firewall-away off`.

### fail2ban blocks an address after failed SSH logins

Symptom: SSH from one machine is refused after a few wrong passwords. Confirm: `ame security addresses`.
Change: `ame security addresses ADDRESS` lets it back in.

### Encrypted DNS behind a network's login page (only with DNS on)

Symptom: a hotel or café network's login page will not load, or names do not resolve on one network. Confirm:
`/usr/libexec/amethystora-dns status`, `resolvectl status`. Change: `ame security dns pause` (ten minutes, a
password); never pause or turn it off for the user.

### A new hardware address on each network (only with it on or away)

Symptom: a network that registers devices by address refuses the machine, or a router's reservation stops
working. Confirm: `/usr/libexec/amethystora-mac status` (`on`, `away` or `off`). `away` leaves the networks
named home (`ame security home-networks`) their real address and the machine's name, so a reservation
returns once its network is named home. Change: `ame security mac off` or `away` (the user's).

### Network protection blocks a connection (only with NETWORK=block)

Symptom: one site or app suddenly cannot connect. Confirm: `ame security connections`. Change: `ame security
connections allow RULE` leaves one rule out (the user's).

### No login page on a hotel or train network, or no firmware offered (only with a sending switch off)

Symptom: a network's login page does not open by itself and GNOME shows no "no internet" warning; or Updates lists
no firmware. Confirm: `ame security sends` (the connectivity check and the firmware catalogue rows say `not sent`;
the first reads what NetworkManager does, so GNOME's own Connectivity switch counts too), `ame security
connectivity-check`, `ame security firmware-metadata`. Change: `ame security connectivity-check on` or `ame
security firmware-metadata on` (the user's: each sends a request to Fedora or LVFS). Opening any plain web page still
reaches a login page by hand. `ame security countme` is Fedora's weekly count of its machines and changes nothing
on the machine.

### A network adapter plugged in while locked is not used

Symptom: a USB or Thunderbolt network adapter or dock has no network after the screen was locked, or after
suspend, and a notice asks whether to use it. Confirm: `ls /run/amethystora/adapter-hold/held`, and
`nmcli device status` says `unmanaged`. Change: unlock (a known adapter is used at once), press Use it, or
unplug it and plug it in again while unlocked; `ame security adapter-hold off` (the user's) lets go of all.

### SSH refuses a code host's key, or says it is not one the host publishes

Symptom: `git`, `ssh`, `scp` or `rsync` to GitHub, GitLab, Bitbucket, SourceHut or Codeberg ends with "Host key
verification failed" after "amethystora: The key ... offers is not one it publishes". Confirm: it is the image's
known-hosts check. Change: the user runs `ame security known-hosts check HOST`, which compares the host's keys
with the published ones and saves them; if they are not published, the network may be attacking: do not turn
the check off to get past it, and do not edit `known_hosts` for them.

### A network's time servers, and names without a dot

Symptom: a company network's time server is not used (`chronyc sources` does not list it), or a device is not
found by a short name such as `nas`. Confirm: `ame security network-time`, `ame security short-names`. Change:
`ame security network-time use` or `ame security short-names on` (the user's: both loosen).

### Temporary IPv6 addresses and Bluetooth privacy

Symptom: a server that allows by IPv6 address sees a new one; a Bluetooth device is visible for 30 seconds
only. Confirm: `ame security ipv6-privacy`, `ame security bluetooth-privacy`. Change: their `off` (the user's).

### An app's connection hangs for half a minute, or is refused (only with ask before connect)

Symptom: the first connection of an app takes 30 seconds, or an app cannot connect while others can. Confirm:
the user looks for a block of it in Security's Network page (or runs `ame security ask-before-connect list`, which
you do not: it names the hosts they reached), or says the pill showed a question nobody answered. Change:
`ame security ask-before-connect forget KEY` or `off` (the user's to run).

### A network disconnects right after joining (only with the network guard and net-response away or always)

Symptom: a Wi-Fi or wired network connects, then drops, and does not join again by itself; a notice says it may be under
attack. Confirm: `ame security events` names what was seen, and `state security-settings` shows `net-response` `away` or
`always`. Change: **Reconnect** on the notice, or `nmcli connection up` it, which the next login does anyway; a known,
expected cause is allowed with **This is expected** or `ame security allow net-...`, and `ame security settings
net-response ask` only asks. Both loosen protection: the user runs them.

## The security lab (developer image)

### An engagement room reaches only its written scope, between its dates

Symptom: a tool in `ame lab room` cannot reach a host, a name does not resolve, or nothing answers after a day. Confirm:
`ame lab room status NAME` (its targets and dates). By design: the scope is kept in the lab's own record, so editing
`scope.md` changes nothing, the computer's own addresses are never reachable, and nothing inside the room can change the
rules. Change: the person makes a new room for a new scope (`ame lab room new`, the user's). Never suggest a way around it.

### A challenge box has no network

Symptom: `apt`, `pip` or `curl` fails in `ame lab box`. By design: its network is internal. Change: the person adds packages
with `ame lab box add NAME PACKAGE`, which builds the box again (the user's).

### Kali Linux in the security lab

The developer image has the security lab, `ame lab`: Kali Linux's official image in rootless containers, pinned by digest,
its tools installed into the container and never into the system (KALI LINUX ™ is a trademark of OffSec). Its manual page
is `security-lab`. Lab commands are the user's; `ame lab box list` and `ame lab room list` or `status NAME` are yours.

## Logins

### Ten wrong passwords lock an account for ten minutes

Symptom: the right password is refused at login, sudo or the lock screen. Confirm: `faillock --user ACCOUNT`.
Change: wait ten minutes, or `sudo faillock --user ACCOUNT --reset`; `ame security lockout off` (the user's).

### Parental Controls' hours at the text consoles and over SSH

Symptom: a child's account is refused at a text console or over SSH outside its hours, while the desktop shows
GNOME's own lock. Confirm: the account's hours in Settings, Parental Controls. Change: the hours there.

### The sudo PATH is fixed

Symptom: `sudo mytool` finds no `mytool` installed in the home or by Homebrew. Confirm: `sudo sh -c 'echo $PATH'`.
Change: give the full path, `sudo /home/linuxbrew/.linuxbrew/bin/TOOL`.

### Login stacks are the image's

Symptom: a change to PAM by hand is undone, or the security report calls it drift. Change: never run
`authselect select` or edit `/etc/pam.d`: the image's features (lockout, fingerprint, security keys) come from
its own profile; domains join with `realm join`.

## Updates and the image

### Only signed images are installed

Symptom: `bootc switch` or a rebase to another image is refused. Confirm: `/etc/containers/policy.json`.
Change: `ame system trust-image` trusts the owner's key for their own image (the user's); `ame system rebase`
takes signed images only.

### Layered packages slow every update

Symptom: updates take long or fail on a package conflict. Confirm: `state overview` lists layered packages.
Change: move the package to a Flatpak, Homebrew or a container, then `rpm-ostree uninstall PACKAGE` (root,
restart).

## The desktop

### The glass shows the wallpaper, and windows you are not using are slightly see-through

Symptom: the top bar, the dock, menus and notifications are frosted, and an application window that is not the
focused one lets a little of what is behind it through; a window under a menu is not blurred through it.
Confirm: it is Amethystora UI's `glass` module (`gnome-extensions info amethystora-ui@arsslensoft.github.io`), with
nothing to set: a stylesheet and a shader. The glass blurs the wallpaper once per picture and draws that behind each
surface, never the windows behind it. Change: nothing; turning the Amethystora UI extension off removes it and the
rest of the desktop's modules with it, until the next update turns it back on.

## The stricter settings (off unless turned on)

Each is `ame security NAME on|off`, said in the report's `stricter` check when on.

### noexec-temp

Symptom: an installer or build script fails with "Permission denied" running something from `/tmp`. Confirm:
`findmnt /tmp`. Change: run it from the home; `ame security noexec-temp off` (the user's).

### time

Symptom: the clock does not set on a network that blocks NTS. Confirm: `chronyc sources`. Change: `ame security
time off` (the user's).

### block-xwayland

Symptom: every X11-only app fails, games included. Confirm: `ame security block-xwayland`. Change: its `off`.

### block-webcam, block-bluetooth, block-automount, block-user-extensions

Symptom: no camera; no Bluetooth at all; a USB stick does not mount until opened in Files; extensions cannot
be installed from extensions.gnome.org. Change: each one's `off` (the user's).

### flathub-verified, flatpak-password

Symptom: an app from an unverified maker cannot be installed; installing for the whole machine asks for an
administrator's password. Change: install into an installation of the account's own that has Flathub, or each one's `off`.

### plugin-approval

Symptom: installing a plugin (`ame plugin add`) opens an administrator's password dialog. By design: a plugin's code and grants are
root's, and only an administrator gives more. Never turn it off for the user, and never suggest it to make a task easier: the agent
may run `ame security plugin-approval on`, never `off`.

### package-cooldown, brew-attestations

Symptom: npm, pnpm or uv refuse a version published in the last few days; Homebrew refuses a bottle without a
build attestation, or needs gh and a GitHub login. Change: wait, pin an older version, or each one's `off`.

### anti-fingerprint

Symptom: a tracker's or telemetry host (Sentry's, Datadog's, Segment's and others' intake) does not resolve, or a developer's own
test events do not arrive; Firefox shows times in UTC, and sites see fewer processors; a site cannot get the location, or a browser cannot
cast; a Flatpak app does not know the computer's name. Confirm: `/usr/libexec/amethystora-anti-fingerprint status --json` (the
level, the blocker, and the names added or allowed), `resolvectl status amethyst-af0`. Change, the user's own to run: `ame
security anti-fingerprint pause` (ten minutes) or `allow NAME` for a name, `standard` for what only strict does, or `off`, which
puts back what the switch changed. Never loosen it for the user; `standard` and `strict` the agent may run when asked.

### no-coredumps, locked-poweroff, boot-password, network-daemons

Symptom: a crash leaves no core for `coredumpctl debug`; the machine powers off after 18 hours locked; the
boot menu asks for a password to edit an entry; printers and devices are not discovered and mobile broadband
does not work (Avahi and ModemManager are off by the switch, passim is off in the image). Change: `ame security network-daemons off` (the user's) brings Avahi and ModemManager back; passim stays off unless `systemctl unmask passim.service`.

### The network check finds an authority or a proxy of the organisation's own

Symptom: `ame security network check` or `ame security trust` names a certificate authority or a proxy at work or school.
By design: it lists what this computer was told to trust; an image of one's own declares it in the policy's `trust` folder
and it is then expected. Confirm with whoever manages the computer before removing it.
