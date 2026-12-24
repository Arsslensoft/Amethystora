# Installing software

There is no `dnf install` here. Each kind of software has its own place, and none of them changes the system image, so
no app can break an update or be broken by one.

| You want | Use | How |
| --- | --- | --- |
| An app with a window | Flatpak, from Flathub | Bazaar, the software centre |
| A command line tool | Homebrew | `brew install <name>` |
| A whole Linux userland: `apt`, `dnf`, `pacman`, a toolchain | A container | `amepkg` ([Containers](containers.md)) |
| A `.deb` or an `.rpm` from a website | A container made for it | Open it in Files ([A package file](containers.md#a-package-file)) |
| A website as an app | A web app | `amethystora-webapp install` ([Web apps](web-apps.md)) |
| A Windows program | The same app for Linux first, else Bottles | Open it in Files ([Windows programs](windows-programs.md)) |
| Something that must be on the host itself | Layering | `rpm-ostree install`, as a last resort |

## Apps: Bazaar and Flathub

Open **Bazaar** and install from [Flathub](https://flathub.org), where nearly every Linux desktop app is
published. Flatpak apps update with the system, and removing one leaves nothing behind.

![Install from Bazaar](media/bazaar-install.webm)

```bash
flatpak install flathub org.gimp.GIMP
flatpak list --app
flatpak uninstall --delete-data org.gimp.GIMP
```

Right-click a Flatpak app in the app grid: **Uninstall** says what it leaves behind, and its details open
its page in Bazaar.

### The apps it comes with

They install from Flathub the first time the machine is online; Firefox is the one in the image itself. The [developer
image](developer.md#what-it-adds) adds its own.

| For | Apps |
| --- | --- |
| **Mail and the day** | Thunderbird, Calendar, Contacts, Clocks, Weather, Maps, Calculator |
| **Pictures, sound and video** | Loupe for pictures, Showtime for videos, Decibels for sound, Snapshot for the camera, Gradia to annotate screenshots, Pinta to paint |
| **Documents and text** | Papers, Text Editor, Document Scanner, Characters, Fonts, Smile for emoji |
| **Files and disks** | File Roller for archives, Disk Usage Analyzer, Impression to write an ISO to a USB stick, Metadata Cleaner |
| **The computer** | Mission Center, Firmware, Connections for remote desktops, Ignition for what starts at login, Refine for GNOME's hidden settings, Extension Manager, DistroShelf and Bazaar itself |

### Removing an app

**Uninstall** says when you last opened the app and how much it keeps in its own folder, and takes that too, unless you
say otherwise.

![Uninstalled, and brought back](media/uninstall-undo.webm)

- **The folder goes to the trash.** **Undo** on the notice, or `ame apps undo-uninstall ID` until the trash is emptied
  (30 days as the image ships), brings the app and its folder back. Permissions you added are gone: it asks again.
- **Your documents are never part of it,** unless an app saved one only inside its own folder: look before you remove an
  app that keeps its work there.
- **To be asked each time** about the data: `ame desktop uninstall-data off`, or **Uninstall takes an app's data too**
  in [Control](control.md).
- **Unused apps:** `ame apps unused`, or **Apps you have not opened for months** in Control, lists those not opened for
  90 days, with what each keeps, and removes those you pick.

### Flatseal, Warehouse and stricter installing

- **Flatseal** changes what each app may reach: folders, devices, the network. **Warehouse** manages installed apps and
  cleans up what they leave behind.
- `ame security flathub-verified on` shows only the apps whose makers Flathub verified, and `ame security
  flatpak-password on` asks for an administrator's password to install or remove an app for the whole machine. Both are
  off until you turn them on ([Stricter settings](security-switches.md#stricter-settings)).

### What Flatpak apps may not do

Every Flatpak is refused X11, `/dev/input` and the Flatpak service itself, whatever its own manifest asks for: together
those are how one app could read what you type into another. An app that only speaks X11 (Wine, some games, some older
Electron builds) needs it granted back, one app at a time, in Flatseal or with:

```bash
flatpak override --user --socket=x11 <app-id>
```

- **Given the Flatpak service back,** since they need it: Mission Center, Bazaar, Warehouse, Refine, DistroShelf, and on
  the developer image Podman Desktop and Builder.
- **What each app can reach** is on the **Apps** page of the Security app and in `ame security apps` ([App
  permissions](app-permissions.md)). **What can it reach?** in an app's menu in the app grid opens it on that app.

### What starts with you

Control's **Apps** page, under **Starting with you**, lists what starts when you log in and who put it there: **The
app**, **You**, **The system**, **Amethystora** or **Unknown** (its program is not installed).

![Off, and it stays out at the next login](media/startup-switch.webm)

- **Off** stops it from the next login, and uninstalls nothing. A Flatpak app is also refused running in the background;
  a service of yours is disabled.
- **On** puts back what was there. Nothing is deleted.
- **Amethystora's own** (the phone link, the containers' upgrade, the backup...) are switched where each is set.
- **In files:** entries are in `~/.config/autostart`. One turned off gets a copy there that only says `Hidden=true`,
  with your own kept in `~/.local/share/amethystora/startup-off`. The [security watcher](security.md) records such an
  entry quietly, and tells you of any new one that says more.

```bash
ame apps startup                        # what starts, who put it there, and its ID
ame apps startup off autostart:org.example.Chat.desktop   # on brings it back
```

## Command line tools: Homebrew

Homebrew installs into its own prefix, without `sudo`, and is updated along with the system. The
[terminal](terminal.md#command-line-tools) page has more.

```bash
brew install ripgrep fd bat
brew search <name>
```

### Sets to pick from

`ame apps bbrew` offers ready-made sets and opens the one you choose in Bold Brew, where you pick what to install: AI
tools, wallpapers, the terminal's tools, CNCF projects, fonts, a full desktop of GNOME Circle and other Flathub apps,
editors, Kubernetes tools and Swift. `ame apps cncf` opens the CNCF one at once.

The sets are Brewfiles in `/usr/share/amethystora/homebrew`. Bold Brew comes from its author's own Homebrew tap, which
both ask before installing.

### Checks and analytics

`ame security brew-attestations on` has Homebrew check each bottle's build attestation before installing it, which needs
`gh` and `gh auth login` on every account. Homebrew's analytics are off (`/etc/homebrew/brew.env`).

## Layering: the last resort

`rpm-ostree install` adds a package to the image on this machine. Use it only for what cannot live anywhere else, such
as a driver or a system service, then restart:

```bash
sudo rpm-ostree install <package>
```

Every layered package makes every update slower, and is kept only while you update through `rpm-ostree`. System Updates
lists a newer version under **Waiting to be installed** ([what is waiting](updates.md#what-is-waiting)).

- **Switching images or streams:** `bootc switch` drops layered packages without a word. With layered packages, use
  `sudo rpm-ostree rebase ostree-image-signed:docker://ghcr.io/arsslensoft/<image>:<stream>` instead. Automatic updates
  handle this for you.
- **Undoing it:** `sudo rpm-ostree uninstall <package>` removes one, and `sudo rpm-ostree reset` goes back to the plain
  image.

A `dnf` repository or `dnf install` on the host does not work: the system has no writable package database.

## VPN

None of them runs until a connection is up. A VPN that will not connect: ask the agent, or see
`journalctl --no-hostname _COMM=nm-l2tp-service _COMM=pluto _COMM=kl2tpd _COMM=pppd`.

### Tailscale

Tailscale is installed, and off until you turn it on. Anything after `on` goes to `tailscale up`, such as
`--accept-routes`.

```bash
ame system tailscale on     # start it and join your tailnet
ame system tailscale off    # stop it
ame system tailscale        # whether it is on
```

- **It runs only when used:** once you turned it on, or where the machine had joined a tailnet before.
- **It asks for your password,** since whoever controls it can join the machine to somebody else's tailnet and turn on
  Tailscale SSH, which that tailnet can open to root. `sudo tailscale set --operator=$USER` lets your account run it
  without `sudo`, and so any program you run.
- **No logs are sent** to Tailscale by default. If their support asks for them, `TS_NO_LOGS_NO_SUPPORT=false` in
  `/etc/default/tailscaled` turns them back on.
- **The firewall trusts the tailnet,** where its own access rules apply.

### WireGuard

WireGuard configurations from any provider can be imported in **Settings → Network → VPN**.

### A VPN from work or school

Add it in **Settings → Network → VPN**: the **+** button, or **Import from file…** for a `.ovpn` or a file your
administrator sent.

![Import the file, and the way in opens](media/vpn-import.webm)

| Kind | For |
| --- | --- |
| **OpenVPN** | A `.ovpn` file: import it |
| **OpenConnect** | Cisco AnyConnect, Palo Alto GlobalProtect, Pulse and Ivanti, Juniper, F5 and Array, and Fortinet; choose the protocol in the dialog. Upstream calls every one but AnyConnect experimental |
| **Fortinet SSL VPN (openfortivpn)** | A FortiGate that OpenConnect's Fortinet protocol cannot reach (a realm, or a certificate to pin). Fedora 45 retired it, so an image built on 45 reaches a FortiGate through OpenConnect only |
| **SSTP** | Microsoft's VPN over HTTPS |
| **IPsec based VPN** | IPsec with IKEv2, certificates included, through Libreswan |
| **Layer 2 Tunneling Protocol (L2TP)** | Older servers and routers, with IPsec |
| **Cisco** `vpnc` | IPsec, with a `.pcf` file; up to Fedora 44, the last to have it |

- **L2TP refused with "global ikev1-policy does not allow IKEv1 connections":** Libreswan refuses the old IKEv1 these
  servers usually speak, as it should by default. If your server offers nothing else, `sudo sed -i
  's/^#ikev1-policy=accept/ikev1-policy=accept/' /etc/ipsec.conf` allows it for this machine; undo it by putting the `#`
  back.
- **PPTP is not offered.** Its login (MS-CHAPv2) can be broken from one recorded connection, whatever the password, and
  Microsoft's own servers are dropping it.
- **`ame security kernel strict` stops IPsec and L2TP/IPsec VPNs** (it blocks the kernel's IPsec modules, see [Stricter
  settings](security-switches.md#stricter-settings)); the others, WireGuard and Tailscale included, are not affected.
