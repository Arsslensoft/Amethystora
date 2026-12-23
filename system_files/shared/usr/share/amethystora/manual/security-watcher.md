# The security watcher

Every 15 minutes, or as things happen with [real-time watching](security-settings.md) on, the
watcher looks at what is listed below and tells you what changed and which program changed it. It is **off as shipped**:
a [profile](security-switches.md#profiles-for-new-threats) turns it on, with the audit log it reads, or the command below
turns it on alone.

![A change, and which program made it](media/watcher-names-program.webm)

On battery, its runs wait for mains power, and the next one reads the audit log and the journal from where the last one
stopped.

```bash
ame security settings watcher on       # off as shipped
ame security settings on-battery run   # keep it going on battery too
```

## The audit log

Each of these, with the program that made the change:

- accounts and `sudo` rules;
- what starts by itself: services, autostart entries, the shell startup files, `~/.ssh`, GNOME Shell extensions, top-bar
  widgets, D-Bus services, udev rules, git's settings;
- the security settings, SELinux's, and kernel modules loaded from a login.

A program opening the keyboard directly is said the first time that program does it; games and key
remappers do it too. When too many events come at once, the kernel drops some rather than slow the
machine down, and **Audit rules** in the report says how many it dropped in the last week.

## The journal

An account locked after wrong passwords, three or more wrong `sudo` or administrator passwords, and USB
devices [USB protection](devices-security.md#block-usb-devices-you-did-not-plug-in) blocked.

## /etc against the image

The image keeps its own copy of `/etc` in `/usr/etc`, so a changed security setting, or a file in `/etc`
that replaces one of the image's in `/usr/lib`, shows as **Image settings** in the report.

## What should not exist

**Rootkit checks** in the report look for:

- a setuid program outside `/usr` (searched for once a day), and `/etc/ld.so.preload`;
- a plain file in `/dev`, and a file or folder in `/etc` or `/usr/local` that belongs to a login account rather than to
  root;
- a kernel module that did not come with the image or is not signed;
- a network interface reading every packet.

## What accepts connections

Each program that listens on the network, which every device on your tailnet can reach. A new one is said once. The
image's own services are known by the file they run, in the system's own folders, never by the name a program gives
itself.

## What your session finds first

A program named like one of the system's commands, in a folder your shell looks in first, runs in place of the real one.
A fake `sudo` or `ssh` there can catch a password, so those are said loudest.

![A fake command in front of the real one](media/watcher-fake-command.webm)

- **Where it looks:** `~/.local/bin`, `~/bin` and Homebrew's folder, which only counts for `sudo`, `ssh` and the like.
- **Launchers too:** one in your app grid that no container export made.
- **Each is said** when it appears, and again if it changes.
- **A watched folder made a link** to somewhere outside your home folder, such as `~/.config`, is said once: the audit
  log stops watching it.

## Network protection and the report

- **Network protection**, while it is on: each connection it blocked, with the way to allow it again,
  and what it recognised without blocking when the rule rates it serious
  ([Network protection](network-security.md#network-protection)).
- **The report itself**: when a check that says something was turned off, such as the firewall, signed
  updates, SELinux or the audit log, stops being fine, and when one of the protections that are off until
  you turn them on is turned off again. A change you make with its own command is recorded and not said
  ([Switches](security-switches.md#switches)).
- **Itself**: a run that failed, or none for an hour, is said by the report, and by the next run that
  finishes.

## Events

Anything new is a notification, and waits in the report until you read it. If you made the change, or installed
something that did, there is nothing to do.

It is said all the same when what the watcher reads may not be what was written: the file was written more than once
since the last check, it has gone or changed since, or it is older than the write and a folder above it has changed,
which is what putting another folder in its place looks like.

A startup file over 1 MiB is said as critical, since none is that long and the watcher reads no further. One it could not
read, or one written through a link of yours, is said each time and never taken for one seen before: a link can be moved
after the write. If your dotfiles are links into a folder of their own, expect a line in the events at each change. The
same goes for a file only `root` can read, such as `/etc/shadow`: it is not summed, so each write of it is said. A write
the system refused is never read.

```bash
ame security events       # what was found, marked read
ame security events now   # look first
```

- **How often:** a notification comes at most once an hour, with everything found since. A critical finding comes at
  once.
- **Repeats:** the same finding within 30 days (a day, for a critical one) is only recorded, marked as a repeat.
- **Said every time:** a change to the accounts, to `sudo` or to the kernel's modules. A file written again with
  something else in it is a new finding.
- **Recorded, not said:** what starts nothing, such as a key written in `~/.ssh`, a file taken away from your home, a
  program rebuilt from a project, the Vault's own SSH settings, or files a git checkout took away.
- **Startup files** start from what they held when the watcher first read them. One written with what it held before is
  recorded, with anything new said. A new line that downloads and runs something, or takes the place of `sudo`, is
  critical whoever wrote it, and again each time it comes back.

The newest 200 are on the Security app's **Events** page, which only administrators see. **Mark them read, in a
terminal** there does what `ame security events` does. **Open in Backups**, on an event about your own files, opens
Backups at the snapshot before it.

Each finding is kept in `/var/log/amethystora-security-events.jsonl`: when it happened, which part of the watcher found
it, the account it is about and the kind of attack it would belong to. Names that somebody else wrote (a file's, a
program's, a launcher's command, a host's) are shown as plain text everywhere, so a name cannot pretend to be another
line of the history.
