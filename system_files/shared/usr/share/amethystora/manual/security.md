# Security

Amethystora is hardened beyond Fedora's defaults. Everything below can be checked, and every part of it can be turned
off if it gets in your way ([Switches](security-switches.md#switches)).

## See where you stand

Open **Security** from the app grid, or run `ame security status`. Both show what the security settings are doing right
now and what to do about anything that is off. Neither changes anything or asks for a password.

![Fix what needs you](media/security-tiles-green.webm)

- **What needs you comes first**, with the command that fixes it and a button that runs it in a terminal.
- **Protections that are off until you want them** are each one button away.
- **Check again** reads the report anew.

```bash
ame security status     # the report, in the terminal
ame security audit      # Lynis: a few hundred checks, each finding explained
```

### Opening the app on a page

`amethystora-security` followed by `scan`, `network`, `apps`, `containers`, `events` or `settings` opens
the app on that page; `settings/logins`, `settings/devices` and the like open one category of the
settings.

### Apps and containers

- **Apps** lists what each Flatpak app can reach beyond its sandbox, and which of it was granted on this machine
  ([App permissions](app-permissions.md)).
- **Containers** lists what is installed outside Flatpak, each with when it was last upgraded: the containers `amepkg`
  made, the apps in your app grid that come from them, and what was built from the AUR.
- The report says so when a container has gone two weeks without an upgrade. **Upgrade them now** upgrades every one in a
  terminal ([Containers](containers.md)).

### Asking the agent

When something needs your attention and the [AI agent](ai-agent.md) is on, **Ask the agent** hands it to
the agent, which looks into it in a terminal and changes nothing until you agree.

## On from the start

These hold on every machine from the first start, except the last two sections, which are **off as shipped** and say so.
Each can be switched off ([Switches](security-switches.md#switches)).

### Signed updates

Only images signed with Amethystora's key are installed, so a tampered or substituted image is refused
([Updates](streams.md#signed-updates)).

### The firewall

Incoming connections are refused, except printer and device discovery, Windows file sharing and IPv6 setup. A server you
run here is not reachable from another computer until you let it in.

![Strangers bounce off, the printer gets in](media/security-firewall.webm)

- **Your Tailscale tailnet is trusted**: who on it may reach this machine is decided by the tailnet's own access rules
  (ACLs).
- **To let something else in**, use the **Firewall** app or the command below; add `--permanent` to keep it after a
  restart.
- **To answer nothing at all** on networks you have not named home, use `ame security firewall-away on`
  ([Stricter settings](security-switches.md#stricter-settings)).

```bash
sudo firewall-cmd --add-port=8080/tcp
```

### Your phone, only at home

The phone link, which pairs your phone, is open only on the networks you name home, and closed on every other, a café's
or a new one included. `ame security home-networks` names them, from the networks this machine has joined.

![Open at home, closed at the café](media/security-phone-home.webm)

- **A wired connection** is used on every wired network the machine is plugged into: name it home only if the machine is
  plugged in nowhere else.
- **A Wi-Fi network with no password** cannot be named home: any access point set up with its name would join it. A home
  Wi-Fi is only as private as its password.
- **The same networks keep the machine's real address** when `ame security mac away` is on
  ([A different address on each network](network-security.md#a-different-address-on-each-network)).

### Wrong passwords

Ten wrong passwords within a quarter of an hour lock an account for ten minutes.

![Too many wrong tries, then a wait](media/security-lockout.webm)

- **Unlock it early** from another administrator account with `sudo faillock --user <name> --reset`.
- **Over the network**, five failed logins within ten minutes block the address for an hour, and each further ban of
  the same address lasts longer, up to a day. This watches the SSH server, the only thing here that can be logged into
  over the network, and leaves the tailnet alone.

```bash
ame security addresses             # what is blocked
ame security addresses <address>   # let one back in
```

### SSH

The SSH server is off, and refuses root logins when you turn it on. If you log in with a password,
[one-time codes](logins.md#one-time-codes-for-ssh) can ask for a code from your phone as well.

### Keyboards stay private

Applications cannot watch each other's keyboards. Flatpak apps are refused X11 and input devices
([Installing software](software.md#what-flatpak-apps-may-not-do)), and the key remapper, which reads
every key, is off until you ask for it.

### The kernel

- Memory is wiped as it is handed out, and kernel addresses are hidden.
- Programs cannot read each other's memory, and only a program's own debugger can write over its code. `gdb -p` on a
  process you did not start needs `sudo`.
- Rarely used modules cannot load: old network protocols and filesystems, FireWire, test drivers, CAN, the floppy and
  parallel ports.

### Less to follow you by

Each network sees a temporary IPv6 address that changes, and Bluetooth a random address, visible and
pairable for 30 seconds when you ask for it.

### Lockdown

The kernel refuses to be rewritten while it runs: no modules without a signature it trusts, no writing to `/dev/mem`, no
BPF programs that write into another program's memory. A compromise of root ends at the next restart. Programs that only
read, such as `bpftrace`, work.

- **With Secure Boot on**, the kernel locks itself down at every start.
- **Without it**, the image turns lockdown on with a kernel argument, but the modules built into the image, such as
  DisplayLink's and the Xbox controllers', cannot load then ([Hardware](hardware.md#secure-boot)).
- **Where Secure Boot cannot be turned on**, `ame security lockdown off` leaves the argument out and
  `ame security lockdown on` puts it back, from the next restart.
- **The NVIDIA images** leave the argument out. On a sealed image it is part of the signed kernel and cannot be changed.

### Sealed images

A sealed image checks every file of the system as it is read. Its kernel carries the signed digest of
the whole system, and a file changed on the disk cannot be read at all, whoever changed it
([Sealed images](streams.md#sealed-images)).

![A changed file cannot be read](media/security-sealed.webm)

### What would survive a restart

The security watcher and the audit log are **off as shipped**; `ame security profile light` turns both on. Then the
changes an attack would need to outlive a restart are recorded, and [the watcher](security-watcher.md) reads them every
15 minutes and says what changed and which program changed it:

- accounts, who may use `sudo`, and the security settings;
- what starts by itself: your autostart entries, your own systemd services, the shell startup files;
- every program that opens an input device.

A small sensor records them. Where the kernel will not run it, the kernel's audit log does the same, which makes every
program a little slower.

**Something with root can stop the sensor.** That is said too, but what happens while it is down is not recorded. The
audit log, locked at boot, holds until the next restart: `ame security audit-locked` has it do the recording instead.

### Scans and audits

Both are **off as shipped**, and every [profile](security-switches.md#profiles-for-new-threats) turns them on. Then a
virus scan runs every week, on Sunday night, over your home and temporary folders, and Lynis audits the settings every
month. By default neither deletes or moves anything, since a match can be a false positive.

```bash
ame security scan       # what the last scan found
ame security scan now   # run one
```

[Scanning for viruses](viruses.md#scanning-for-viruses) does the same in a window, and
[Settings](security-settings.md) makes scans quarantine or delete what they find.

## Worth turning on

The [security watcher](security-watcher.md), the audit log, the weekly virus scan and the monthly audit are **off as
shipped**. One command turns on all four, and the [profiles](security-switches.md#profiles-for-new-threats) say what else
each brings:

```bash
ame security profile light
```

## The chip under the system

Most Intel computers have a second, small processor in the chipset, the Management Engine (ME), with firmware of its
own. It runs whenever the board has power, and no operating system, Amethystora included, can turn it off. AMD's
processors have a chip of the same kind.

### Active Management Technology

On business machines sold as **vPro**, ME carries Active Management Technology (AMT), which lets an administrator
control the computer over the network, even switched off. The firewall here never sees AMT's traffic: it is taken off
the network card first. ME is not known to have spied on anyone, but it has had serious flaws, most of them in AMT.

A machine has AMT if it has a vPro sticker or says vPro in its specifications, or if its firmware setup
(the menu a key opens as it starts) has an **Intel AMT** or **MEBx** entry. On such a machine:

1. **Set a firmware setup password, and change the MEBx password.** MEBx's password is `admin` until it
   is changed, and anyone with half a minute at the machine can use it to set up AMT for themselves, past
   the disk's encryption and a TPM PIN. This holds whether you keep AMT or not, so do it first.
2. **Turn AMT off** in the firmware setup, unless your organisation manages the machine with it.
3. **Block ports 16992 to 16995, 623 and 664** to the machine on your router, so that AMT cannot be
   reached from the internet. It does not help against someone on the same network.

### Keeping ME up to date

On every Intel machine, ME's fixes come as [firmware updates](updates.md#firmware) from the computer's
maker, which **Updates** installs; `fwupdmgr security` names ME's version and says whether it has known
flaws. A computer its maker no longer updates keeps the flaws it has, and the oldest chips (before the
10th generation) have one in ME's boot code that no update can fix.

### Disabling ME

Some computers are sold with ME disabled as far as it can be (System76, Purism, Tuxedo and Minifree sell such machines).

- **Disabling it yourself** means rewriting the board's flash, which can leave a computer unable to start and can take its
  firmware TPM with it, so Amethystora offers no command for it.
- **ME's drivers are not blocked either**: they bring protected video playback, Intel Arc cards' firmware updates, and
  fwupd's reading of ME's version, which is how you learn that ME needs an update.

### What talks to it

Amethystora installs nothing that talks to AMT from the computer itself (Intel's LMS). The keyboards and
input methods it comes with, for Chinese, Japanese, Korean and the rest, send nothing of what you type:
Chinese Pinyin's cloud suggestions are off, and Fedora builds it without the network code they need.
