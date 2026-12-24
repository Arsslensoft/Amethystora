# Viruses and ransomware

A virus scanner that only reports unless you tell it otherwise, and hourly snapshots of every home folder
that ransomware cannot write to.

## Scanning for viruses

To scan for viruses whenever you like, use **Virus scan** in the **Security** app (or `amethystora-security scan`):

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

Every hour, or as often as you choose, a read-only snapshot of every home folder on this machine. Ransomware running as
you can encrypt everything you can write, and a snapshot is not something you can write: changing or deleting one takes
an administrator.

![Files scrambled, then brought back](media/snapshot-undo-ransomware.webm)

- **On or off:** on from the first start of a machine installed from an Amethystora ISO; on one that was running before,
  it stays as you left it.
- **What is kept:** every snapshot from the last day, and one a day for two weeks, in `/var/home/.snapshots`.
- **The report says** when the latest one is more than two of those intervals old.

```bash
ame security ransomware
```

### Getting files back

Open **Backups** and pick a time from before the attack ([Backups](backups.md)): **Put the whole folder
back** replaces the files the folder had then and leaves the ones it did not, such as what ransomware
renamed.

In a terminal, `ame security ransomware restore` asks for the time to go back to. **Open it in Files** shows your home
folder as it was then, to copy from, and **Put a folder back** does what Backups does. Nobody else's files are visible in
a snapshot, and yours are not visible to them.

### What it needs and costs

It needs the home folders on a btrfs subvolume of their own, which is how the installer sets up a disk
unless it was partitioned by hand.

- **The cost is disk space:** a file you delete to make room frees its space only when the last snapshot that has it
  goes, up to two weeks later.
- **Snapshots are never deleted to make room**, because ransomware that rewrites every file would then delete the ones
  from before it. Turning it off offers to delete them.
- **More often** keeps more of what changes in a day and costs only the space of what changes in between; **less often**
  loses more of the hours before an attack. Which are kept stays the same.

How often they are taken is yours to choose, in **Backups**, **Status** (**How often**), or here:

```bash
ame security ransomware frequency      # how often now, and the space they hold
ame security ransomware frequency 6h   # 15min, 30min, hourly, 2h, 4h, 6h, 12h or daily
ame security ransomware sizes on       # measure the space they hold; off stops
```

**Measure their size…** in Backups turns the measuring on too. It uses btrfs quota groups, which cost a little time
whenever a snapshot is taken or deleted, and the first count takes a while. After each new snapshot btrfs counts again in
the background, and the sizes say they are being measured until it has. Each snapshot's size is what it alone holds,
which deleting it would free; the total is what all of them hold together, for every account's home folder.

### Where they are kept

They are kept in `/var/home/.snapshots`, on the home folders' own disk, unless you name another folder:
**Security**, **Settings**, **Ransomware protection**, **Where they are kept**, **Change…**, or here:

```bash
ame security ransomware location                     # where now, and whether it is there
ame security ransomware location /var/mnt/snapshots  # another folder, or a folder on another drive
ame security ransomware location default             # back to the home folders' disk
ame security ransomware location missing skip        # while that drive is away: skip, or fallback
```

On another drive they survive this disk's failure: each snapshot is sent there after it is taken, and this disk keeps
only the latest.

![Each snapshot sent to a second drive](media/snapshot-other-drive.webm)

- **The first takes as long** as copying the home folders once; after that, only what changed since the one before is
  sent.
- **The drive must be btrfs and mounted by the system at every start**, with an `/etc/fstab` line (with `nofail`), never
  by Files for you: ransomware running as you could unmount or format a drive Files mounted. Once named, it becomes a
  system disk that only an administrator can unmount or format.
- **The folder, and every folder above it, must be root's** and writable by root alone, or a program running as you could
  change what arrives there. A folder that no longer is counts as away, and the report says so. An administrator puts it
  right with `sudo chown root: FOLDER` and `sudo chmod go-w FOLDER`.
- **A snapshot on its way** is in `.receiving` there, which only root can open, and shows once it is whole.
- **While the drive is away**, **fallback** (the default) keeps taking them on the home folders' disk and sends them once
  it is back; **skip** takes none until then. The report says when the drive is away.
- **Backups finds them as before**, and so does `ame security ransomware restore`: `/var/home/.snapshots` shows them
  wherever they are kept.
- **The snapshots already taken** in a folder you stop using stay there.

### Leaving a folder out

Games, containers, virtual machines and other folders that change a lot can be left out to save space. **From then on,
what changes in it is not kept, so ransomware that encrypts it can be undone only from a backup.** The snapshots already
taken keep it as it was.

Choose **Backups**, **Status**, **Leave a folder out of the snapshots…**, or **Security**, **Settings**, **Ransomware
protection**, **Leave a folder out…**. Both list the folders left out, each with **Include again…**.

```bash
ame security ransomware exclude                  # the folders left out
ame security ransomware exclude add ~/Games      # leave one out
ame security ransomware exclude remove ~/Games   # snapshot it again
```

- **The folder stays where it is** and you go on using it: nothing is moved or copied.
- **Each change asks for an administrator's password**, so ransomware running as you cannot take your folders out of the
  snapshots.

**From an earlier version:** it made a folder left out a subvolume of its own, and moved it out of reach while it did.

- **Interrupted then**, it left the folder in `/var/home/.amethystora-snapshot-exclude`. The next start puts it back
  where it was and deletes nothing; `ame security ransomware exclude recover` does it at once. When something is there
  now, it goes beside it, as `Name (recovered …)`, and a half-made copy as `Name (copy, recovered …)`.
- **A folder that is a subvolume** stays one where it is, and is left out either way. Including it again makes it a plain
  folder with the same files, so close the apps that use it first.

### Keep a backup elsewhere

Snapshots live on the same disk, and ransomware that gets administrator rights can delete them. Keep a
[backup](backups.md) somewhere else as well.
