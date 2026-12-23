# Viruses and ransomware

A virus scanner that only reports unless you tell it otherwise, and hourly snapshots of every home folder
that ransomware cannot write to.

## Scanning for viruses

**Virus scan** in the **Security** app (or `amethystora-security scan`) scans whenever you ask:

- **Your home folder**, apart from caches.
- **A file or folder**: choose it, or drop it anywhere on the window.
- **The whole machine**: every home and temporary folder, as the weekly scan does. It asks for no
  password and carries on if you close the window. What it finds is kept where only an administrator can
  read it, so seeing that does ask for your password.

A scan you start runs as you, so it checks what your account can read. While the virus scanner is off,
the page offers **Turn it on…** instead.

### What a scan finds

By default nothing a scan finds is deleted, quarantined or moved: the result lists each file, with
**Show in Files**, **Copy path** and **Scan again**, and leaves the decision to you. **Stop the scan**
stops one you started. A match can be a false positive, so check where a file came from before you delete
it, then scan again.

![A scan that quarantines](media/virus-scan-quarantine.webm)

If you set scans to quarantine or delete ([Settings](security-settings.md#what-happens-to-what-a-scan-finds)),
the app asks for your password once the scan is done and says what happened to each file.

### What was scanned

What a scan of yours found stays on the app's overview until a clean scan of the same place, or
**Dismiss**. The scans you ran are listed in `~/.local/state/amethystora/security-scans.json`, and
`ame security scan log` shows everything the weekly scan and real-time scanning logged.

## Ransomware protection

Every hour, or as often as you choose, a read-only snapshot of every home folder on this machine, kept in
`/var/home/.snapshots`.
Ransomware running as you can encrypt everything you can write, and a snapshot is not something you can
write: changing or deleting one takes an administrator.

```bash
ame security ransomware
```

It is on from the first start of a machine installed from an Amethystora ISO; on one that was running
before, it stays as you left it. Every snapshot from the last day is kept, and one a day for two weeks.
The report says when the latest one is more than two of those intervals old.

### Getting files back

Open **Backups** and pick a time from before the attack ([Backups](backups.md)): **Put the whole folder
back** replaces the files the folder had then and leaves the ones it did not, such as what ransomware
renamed.

In a terminal, `ame security ransomware restore` asks for the time to go back to: **Open it in Files**
shows your home folder as it was then, to copy from, and **Put a folder back** does what Backups does.
Nobody else's files are visible in a snapshot, and yours are not visible to them.

### What it needs and costs

It needs the home folders on a btrfs subvolume of their own, which is how the installer sets up a disk
unless it was partitioned by hand. The cost is disk space: a snapshot holds on to what was changed or
deleted since, so a file you delete to make room frees its space only when the last snapshot that has it
goes, up to two weeks later.

Snapshots are never deleted to make room, because ransomware that rewrites every file would then delete
the ones from before it. Turning it off offers to delete them.

How often they are taken is yours to choose, in **Backups**, **Status** (**How often**), or here:

```bash
ame security ransomware frequency      # how often now, and the space they hold
ame security ransomware frequency 6h   # 15min, 30min, hourly, 2h, 4h, 6h, 12h or daily
```

More often keeps more of what changes in a day and costs only the space of what changes in between; less
often loses more of the hours before an attack. Which are kept stays the same.

The space they hold is shown once btrfs measures it: **Measure their size…** in Backups, or `ame security
ransomware sizes on` (`off` stops). It turns on btrfs quota groups, which cost a little time whenever a
snapshot is taken or deleted, and counting everything takes a while the first time; until then the size
says it is being measured, never a number that is not right yet. Each snapshot's size is what it alone
holds, which deleting it would free, and the total what all of them hold together. They hold every
account's home folder.

### Where they are kept

They are kept in `/var/home/.snapshots`, on the home folders' own disk, unless you name another folder:
**Security**, **Settings**, **Ransomware protection**, **Where they are kept**, **Change…**, or here:

```bash
ame security ransomware location                     # where now, and whether it is there
ame security ransomware location /var/mnt/snapshots  # another folder, or a folder on another drive
ame security ransomware location default             # back to the home folders' disk
ame security ransomware location missing skip        # while that drive is away: skip, or fallback
```

A folder on the same disk holds them as before. On another drive, which keeps them when this disk fails,
each snapshot is sent there after it is taken, as what changed since the one before: the first takes as long
as copying the home folders once, and this disk keeps only the latest. The drive must be btrfs and mounted
by the system at every start, with an `/etc/fstab` line (with `nofail`), never by Files for you: ransomware
running as you could unmount or format a drive Files mounted. Once named, it becomes a system disk that only
an administrator can unmount or format.

The folder, and every folder above it, must belong to root and be writable by root alone, or a program running as you
could change what arrives there. That is looked at each time: a folder that no longer is counts as away, and the report
says it is no longer root's alone. An administrator puts it right with `sudo chown root: FOLDER` and `sudo chmod go-w
FOLDER`. A snapshot on its way is in `.receiving` there, which only root can open, and shows once it is whole.

Either way, `/var/home/.snapshots` shows them, so Backups and
`ame security ransomware restore` find them there.

While the drive is away, **fallback** (the default) keeps taking them on the home folders' disk and sends
them once it is back; **skip** takes none until then. The report says when the drive is away. The snapshots
already taken in a folder you stop using stay there.

### Leaving a folder out

A folder that changes a lot and comes back by itself, such as games, containers or virtual machines, can
be left out to save that space: **Backups**, **Status**, **Leave a folder out of the snapshots…**, or
**Security**, **Settings**, **Ransomware protection**, **Leave a folder out…**. From then on, what changes
in it is not kept, so ransomware that encrypts it can be undone only from a backup. The snapshots already
taken keep it as it was. Both list the folders left out, each with **Include again…**.

```bash
ame security ransomware exclude                  # the folders left out
ame security ransomware exclude add ~/Games      # leave one out
ame security ransomware exclude remove ~/Games   # snapshot it again
```

The folder stays where it is, as it is, and you go on using it: nothing is moved or copied, so leaving it
out or putting it back takes a moment, whatever is using it. Each snapshot is taken where no account can
reach it, the folders left out are emptied in it, and only then is it made read-only beside the others.
Each change asks for an administrator's password, so ransomware running as you cannot take your folders
out of the snapshots.

Earlier versions made a folder left out a subvolume of its own, and moved it out of reach while they did;
one interrupted then left the folder in `/var/home/.amethystora-snapshot-exclude`. The next start puts
such a folder back where it was (or beside it, as `Name (recovered …)`, when something is there now, and
a half-made copy as `Name (copy, recovered …)`), and deletes nothing; `ame security ransomware exclude
recover` does it at once. A folder an earlier version made a subvolume stays one where it is, and is left
out either way; including it again makes it a plain folder with the same files, so close the apps that
use it first.

### Keep a backup elsewhere

Snapshots live on the same disk, and ransomware that gets administrator rights can delete them. Keep a
[backup](backups.md) somewhere else as well.
