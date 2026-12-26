# Records, evidence and erasing

Tools of the developer image for the day something has to be shown: what you did, what was on the computer, and that a
drive was wiped. Each signs its record with an SSH key of your [Vault](vault.md) when it offers one.

## Record your own work

```bash
ame security record start case-12   # records this terminal until you leave the shell
ame security record shot            # adds a screenshot that you choose
ame security record stop
ame security record verify case-12
ame security record export case-12  # a report to edit, with how anyone can check it
```

Each thing added is a line holding the hash of its content and of the line before, and the last line's hash is signed.
Changing, removing or adding a line afterwards shows. Closing the terminal ends a recording as leaving the shell does.
If the computer stops before one ends, `verify` names its files, and the next recording of the same name adds them as
files that cannot be checked. It does not prove who you are or when it happened. For the time,
choose a time-stamp server, which receives the hash and nothing else:

```bash
ame security record timestamp https://your.time-stamp.server/tsr
ame security record timestamp off
```

A record holds what the terminal showed and the commands your shell kept, not what was typed at a password prompt.
Secrets written on a command line are in it, so read a report before you give it away.

## Freeze what happened

When something odd is going on, collect what a restart would lose, as an administrator:

```bash
ame security freeze
ame security freeze show            # the timeline
ame security freeze export ID evidence.tar
```

It takes, in the order it disappears: processes with their program's hash, what they hold open, connections, routes and
neighbours, sessions, loaded modules and BPF programs, what starts by itself and differs from the image, the journal and
audit log of the last hours, the watcher's events, and a read-only snapshot of the homes. Where a folder of start-up files holds
too many names, or a link that is not followed, the bundle's `summary.json` says so under `failed`. The bundle stays in
`/var/lib/amethystora/evidence`, readable by administrators only, and nothing sends it anywhere. If the disk
fills up or the freeze is stopped, the bundle is marked unfinished.

A bundle holds names, addresses and command lines, and nothing removes it by itself. Delete it when you are done:

```
ame security freeze remove 20260101-000000
ame security freeze remove all
```

A bundle takes its own copy of the network guard's proof, so `ame security network evidence forget` does not delete
that copy, nor any bundle: only `freeze remove` does. Neither deletes a file you wrote with `export`, or the snapshot
of the homes, which is kept and pruned with your other snapshots.

Two things are only taken when you ask, because they hold passwords and keys: `--environments` (what programs were
started with) and `--memory`. Memory needs AVML, a small program fetched on first use. It may fail while the kernel is
locked down, and says so.

Do not restart first, and do not install anything. For a computer that is not yours, start it
[without touching its disks](forensic-start.md) instead.

## Erase a drive for good

```bash
ame security erase              # the drives
ame security erase /dev/sdb
```

To wipe a drive, a USB drive included, before selling it or giving it away: deleting and formatting leave the data readable. This uses the drive's own secure erase (NVMe sanitize or format, ATA
secure erase), else discards it, else overwrites it. It refuses the disks the system runs from and anything mounted or
in use, asks you to type the model and the end of the serial number, and checks again that it is the same drive before
writing. Sixteen places are sampled before and after. The record says the drive, the method, its NIST SP 800-88 category,
the times and the result of the samples.

On a USB stick or memory card it can only overwrite, and wear levelling may keep old blocks no program can reach. For
those, encrypt before you write anything, or destroy them.

See also: [Untrusted files and known holes](security-tools.md), [Do the alarms work?](alarm-drills.md).
