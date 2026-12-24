# Move in from Windows

Your Documents, Pictures, Music, Videos and Desktop, from the Windows disk of this computer, or from one you plug in,
into the same folders here. The disk is only read. Nothing is written to it, and nothing on it is run.

![Your folders, copied from Windows](media/move-in-windows.webm)

If Windows is still on this computer, the first look offers it once, when it finds that disk. Start it any time on
Control's **System** page, **Move in from Windows**, or in a terminal:

```bash
ame system move-in
```

A disk inside this computer asks for an administrator's password to be opened; a USB disk you plugged in asks for none.

## What you choose

It lists the Windows accounts on the disk, then their five folders with how much is in each, and you answer yes or no for
each. Only an administrator sees every account. Anyone else sees the one named like them.

- **Documents, Pictures, Music, Videos and Desktop** go to the same folders here, in your own language's names.
- **Downloads is left out.** It is big, and mostly programs for Windows.
- **Nothing else is read.** Not your browser's data, passwords, e-mail or Windows' settings. Firefox has its own import
  for bookmarks, in its own settings. Programs are never copied: see [Windows programs](windows-programs.md).

## The disk is only read

It is mounted read-only, with nothing allowed to run from it, and put away again at the end. Windows' own boot, and
everything else on the disk, are left as they were.

- **A recent file is not there?** A disk Windows did not shut down fully (hibernated, or with Fast Startup on) can still be
  read, but may be missing what Windows kept in memory: shut Windows down properly first.
- **If Files already opened the disk for writing,** finding and looking leave it as it is and say so. Copying says so and
  asks first: it mounts the disk read-only for the copy, then again as it was.
- **If something is using that disk,** it is left alone and nothing is copied.

## A BitLocker disk

Most Windows 11 disks are encrypted. The terminal asks for the **48-digit recovery key**, which is on the Microsoft
account page of whoever set the computer up, or on a printout. Nothing shows as you type. Without the key the disk stays
locked.

The key goes to the disk service once, to open the disk read-only, and is kept nowhere: not in a file, not in a Vault, not
on a command line.

## A file you already have

A file is never replaced. If one with the same name is already here, the Windows one is copied beside it:
`report.docx` stays, and `report (from Windows).docx` comes next to it. If you copy again and it is the same file,
nothing is made twice.

![Yours stays, theirs lands beside it](media/move-in-beside.webm)

It runs at low priority and keeps a gigabyte free: if what you chose does not fit, it says so and copies nothing.

## OneDrive

A file you never opened on that computer may be only in OneDrive, with no content on the disk. Those are left and counted:
"N files are only in OneDrive". They are still in your OneDrive, on the web. Files that Windows did download, in the
`OneDrive` folder on the disk, are copied as usual.

## Another account

Copying another account's files is for an administrator, and it says so first and asks. Go on only if its owner agreed.

**Showing anyone else only the account named like them is a courtesy, not protection.** NTFS permissions are not enforced
here, so every account's folder on a mounted Windows disk can be read; a person can change their own name in Settings, and
a disk you plug in can be read in Files anyway.

## From another computer, over the network

A Mac's disk cannot be read here, but it does not have to be: this computer opens a shared folder for as long as you need
it, and the old computer drops its folders into it.

![A code, then the folders cross](media/move-in-share.webm)

```bash
ame system move-in share
```

1. Type an administrator's password, because the firewall has to let the old computer in. An address
   (`smb://name.local:44599`), your user name and a code appear. The code is shown once and kept nowhere.
2. On the old computer, in Finder, choose **Go, Connect to Server** and type the address and the code.
3. Drag in your Documents, Pictures, Music, Movies and Desktop, or your whole home folder. Fonts in `Library/Fonts` come
   too.
4. Press **Enter** here when the copying there is done.

What you should know:

- **It lasts as long as the window, and four hours at most.** Pressing Enter, closing the window, or a crash closes the
  share and takes the firewall's rule away, which never outlasts a restart. So does the network changing, or the computer
  going to sleep.
- **Only this network, and only Ethernet or Wi-Fi.** The firewall opens this one port, for your network's own addresses.
  If your way out is a VPN or a tunnel, it refuses and says so: disconnect it first.
- **The connection is encrypted, and nobody without the code gets in.** The code is twenty characters in five groups,
  because what is recorded on the network could be tried against offline; it is dead when the share closes.
- **Only one folder is shared**, `Moved in` in your home. Nothing else on this computer can be seen through it.
- **What was dropped is put in its folders** (Documents, Pictures, Music, Movies as Videos, Desktop and Downloads).
  Whatever it does not know stays in `Moved in`.
- **It never replaces a file you have**: the new one lands beside it as `report (from your old computer).docx`.
- **If a Mac's Finder will not take the port**, run `ame system move-in share --standard-port`, which sends the usual port
  (445) of this network to the share. It refuses when something here already answers on 445.

## Stopping, and carrying on

Press `Ctrl+C` at any time. A file appears under its name only when whole, so nothing half copied is left. Run it again
and it carries on with what is missing. A copy you have since edited, moved or deleted is not made again.

It knows from a short record of what it copied (`~/.local/state/amethystora/move-in`, names and sizes of files), which you
can delete. While it copies, the pill at the top shows how far it is, and no file name.

## In steps

For a script, each part is a command, with `--json`. `PART` is a disk from `find`, as `/dev/sda3`:

```bash
amethystora-move-in find --json                    # the disks with Windows on them, and their accounts
amethystora-move-in look /dev/sda3 --json          # one disk's folders, with sizes
amethystora-move-in copy /dev/sda3 Sam --yes       # copy; --folders documents,music for some only
```

[The agent](ai-agent.md) cannot start any of it: it opens a disk and a person's files. For the disk of another kind
of computer, or another Amethystora computer, see [Moving in](moving.md).
