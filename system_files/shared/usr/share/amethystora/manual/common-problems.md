# Common problems

The problems people meet most often, each with its cause and what fixes it. For anything else, start with
[Troubleshooting](troubleshooting.md).

## The computer freezes

When a program takes all of the memory, the **freeze guard** pauses it before the desktop stops answering, and a
notification asks what to do with it. A paused program stops where it is, with everything you had open in it.

- **Resume** lets it go on. Close something else first, or it is paused again after some seconds, enough to save. Closing the
  notification does the same.
- **Force quit** ends it, without saving, and gives back what it held. A paused program keeps its memory until then.

Do not leave an app paused for long: the desktop may close one that does not answer for minutes while you use its window.

If the computer still freezes, press `Ctrl+Alt+Shift+Esc`: it works even while the desktop hangs. This is the rescue key. Wait
up to ten seconds after each press:

1. The first press pauses the app that keeps the memory, the disk or the processor busy. Nothing is ended.
2. The second, within half a minute, force quits the paused app that keeps the memory. When it is the processor or the disk
   that is busy, it pauses the next app instead. If the desktop itself hangs, it ends your session and brings back the login
   screen: what was not saved is lost.

At a locked screen the key only pauses, since anybody could press it.

Only your own apps, containers and commands are ever paused. When something else holds the computer up, such as a system
service, a login over SSH or another account, a press of the key names it, and pauses nothing.

From another computer, over SSH, `ame system freeze-guard now` is one press of the key, and `ame system freeze-guard resume`
lets everything go on. `ame system freeze-guard off`, or **Freeze guard** on [Control](control.md)'s **System** page, turns it
off for your account, with the rescue key.

### When not even the rescue key answers

Hold `Alt` and `SysRq` (the `Print Screen` key, with `Fn` on some laptops) and press `S`, `U`, then `B`, a second apart. The
kernel writes to the disks what waits to be written, and restarts. It is safer than holding the power
button, but what your apps had not saved is lost.

## A package I layered is gone

It was layered with `rpm-ostree install`, and the machine was then switched with `bootc switch`, which
builds the new system from the image alone. Install it again, and switch images or streams with
`rpm-ostree rebase` from now on ([Installing software](software.md#layering-the-last-resort)).

## An app cannot see a folder, a device, or will not open at all

Flatpak apps reach only what they are allowed to, and on Amethystora that excludes X11 and input devices.
Open **Flatseal**, pick the app, and grant what it needs: a folder under **Filesystem**, or **X11
windowing system** for an app that does not speak Wayland.

## An extension misbehaves, or the desktop looks wrong

Turn the extension off in **Extension Manager**, then log out and back in. If the desktop still misbehaves,
put your account's settings back as the image ships them:

```bash
ame system reset-settings account
```

That resets the dock, your custom hotkeys, your extension choices and the theme, and keeps your language,
keyboard and accessibility settings. It saves them first, so `ame system reset-settings undo` brings them
back ([Resetting settings](starting-over.md#resetting-settings)).

## `Super+Ctrl+Space` changes nothing

It moves to the next wallpaper of the current theme. A theme of your own with a single picture has nothing
to move to, and a notification says so: add more ([Themes](wallpapers.md)). The theme picker is
`Super+Ctrl+Shift+Space`.

## The account is locked after wrong passwords

Ten wrong passwords lock the account for ten minutes. Wait, or unlock it from another administrator account
with `sudo faillock --user <name> --reset`.

## A DisplayLink dock shows nothing

The image carries what it needs: its driver, evdi, and `displaylink.service`, which starts when the dock is plugged
in.

- **With Secure Boot on,** the driver loads only once Amethystora's key is enrolled: `ame security secure-boot`, then
  restart ([Hardware](hardware.md#secure-boot)). Until then the screens stay dark, and `systemctl status
  displaylink.service` says the service was skipped because its condition failed.
- **With Secure Boot off,** the key cannot help: `ame system drivers` says what stands in the way on this machine, and
  what to run.
- **With the driver loaded,** the sandbox around the dock's program may be in the way: it was tried with one dock
  only. Turn it off as below and plug the dock in again.

```bash
sudo mkdir -p /etc/systemd/system/displaylink.service.d
sudo ln -s /dev/null /etc/systemd/system/displaylink.service.d/20-amethystora-sandbox.conf
sudo systemctl daemon-reload
```

If that helps, report it with `journalctl -u displaylink.service`, and remove the link afterwards: any USB device can
claim to be a DisplayLink dock, and the sandbox is what keeps it in.

## Switching keyboard layouts

`Super+Space` is search here, so the next keyboard layout is on `Super+Shift+Space`. Add layouts in
**Settings → Keyboard**.

## The disk is filling up

```bash
ame system clean
```

It asks before each step: the container images no container uses and unused volumes, Podman's and
Docker's; the Flatpak runtimes no app needs; rpm-ostree's temporary files and cached metadata; and what
Homebrew no longer needs, with its download cache. It removes no container and no deployment: those are
`podman rm`'s and [rolling back](rolling-back.md)'s business.

### When the disk runs low

A notice says **Nearly out of room**, how much can be cleared and that none of it is your work, with **Show me first**
and **Clear**. `ame system free-space` does the same in a terminal, whenever you like.

![Leftovers go, your work stays](media/low-space-clear.webm)

- **What it clears:** runtimes no app uses, Homebrew's old versions, container layers without a name, the caches of
  Flatpak apps that are not running, and thumbnails.
- **Old trash too:** what is older than the days your Privacy settings chose, never younger than 30. With removing old
  trash turned off there, it takes nothing from the trash.
- **What it never takes:** a document, a container's volume or a named image.
- **With the hourly snapshots on,** what was in your home folder comes free only as they expire, within 14 days, and
  the notice says so.

`ame desktop low-space off`, or **Offer to clear space when the disk runs low** in [Control](control.md), leaves
GNOME's own notice.

## Everything is a little slow, and the clock is why

On some AMD laptops the firmware starts the processor's cores with clocks that disagree. Linux then reads the time
from a much slower timer, which every program pays for. `ame system doctor` says when that is so.

![Put right before the start](media/clock-sync.webm)

```bash
ame system clock-sync check   # measures at the next start, and changes nothing
ame system clock-sync on      # puts the clocks right before Linux, at every start
ame system clock-sync         # how it stands
ame system clock-sync off
```

It is off unless you turn it on.

- **If the TPM opens your disk, the next start asks for the disk passphrase**, because one more signed program runs
  before Linux: have it at hand. Then run `ame security disk-unlock on-pin` to use the TPM again. Turning clock-sync
  off asks for the same.
- **If it ever hangs a start**, turn the computer off and on once: that start skips it, and it stays off.
- **Some laptops lose the correction in deep sleep**, and are slow again until the next restart.

## Everything is a little slow, and the clock is why

On some AMD laptops the firmware starts the processor's cores with clocks that disagree. Linux then stops using them and
reads the time from a much slower timer, which every program pays for. `ame system doctor` says when that is so.

```bash
ame system clock-sync check   # measures at the next start, and changes nothing
ame system clock-sync on      # puts the clocks right before Linux, at every start
ame system clock-sync         # how it stands
ame system clock-sync off
```

It is off unless you turn it on. If it ever hangs a start, turn the computer off and on once: that start skips it, and it
stays off. Some laptops lose the correction in deep sleep, and are slow again until the next restart.

If the TPM opens your disk, the next start asks for the disk passphrase, because one more signed program runs before Linux:
have it at hand. Then run `ame security disk-unlock on-pin` to use the TPM again. Turning clock-sync off asks for the same.

## A disk of a pool failed

The notification names the pool and the disk, and says whether every file is still there. **Open Control**, or run
`ame system raid`, and replace the disk with a spare one at least as large; a pool that did not open at all can be
opened with a disk missing first. [When a disk fails](disks.md#when-a-disk-fails) explains each step.

For the reason, `journalctl -k -g btrfs` shows what the kernel said about the disk, and `ame system raid status` what
each disk is counting.

## The machine waits at the start with a disk dead

A system on two disks waits for both at the start, with no end, when one has died: the screen stays on the
boot logo, or on "A start job is running for /dev/disk/by-uuid/…". Turn the machine off and on again,
choose **Start with a disk missing** in the boot menu, then replace the disk
([The system's own disks](disks.md#the-systems-own-disks)).
