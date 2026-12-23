# Files

`Super+Shift+F` opens a Files window and `Super+E` your home folder. Folders open on a grid, where the icon theme's
folders show as the artwork they are. Many of the extras below are in Files' **Scripts** menu, which shows only for
something selected: for the folder you are in, right-click it in the folder above.

## Folder colours

Select folders, right-click, and pick **Scripts › Folder colour ›** Amethyst, Sky, Jade, Amber, Coral or Slate (listed
alphabetically). They take that colour at once.

![A folder takes a colour](media/folder-colour.webm)

- **In the dock**, a stack of the folder takes it as you open the stack or bring the pointer to the dock.
- **Your icon pack draws it**, so it follows when you change the pack.
- **No colour** takes it away, and gives Documents, Music, Pictures and the other special folders their emblem back.
- **Left alone:** an icon picture you set yourself, and files in the selection.

Stars are Files' own: the star in the list view, and **Starred** in the sidebar.

## Back in time

Right-click a folder (or a file) in your home folder and pick **Scripts › Back in time**: [Backups](backups.md) opens
on that folder's timeline, where you see it as it was and put back what is gone. For the folder you are in, right-click
it in the folder above, or use **Open With › Backups**.

![Back in time](media/files-back-in-time.webm)

Folders outside your home folder are not in the snapshots or the backup, and the menu says so.

## Earlier versions

Right-click a file in your home folder and pick **Scripts › Earlier versions**: [Backups](backups.md) opens on that
file's own versions, each with when it was made.

- **Look** opens one read-only, beside the file you have.
- **Keep this one too** puts it next to your file with its date in its name; your file is never touched.

It shows what the hourly snapshots and the backup hold, and says when either is off. Those in the backup show when it
answers. A file in the [private folder](disk-encryption.md#a-private-folder-that-locks-with-the-screen) is in neither.

```bash
ame desktop earlier-versions off   # or Earlier versions in Files in Control: takes the entry away
```

## A file nothing opens

Open a kind of file nothing here opens and a card says what it is, in plain words, and which app on Flathub opens it,
with **Install and open**. That app takes those files from then on.

- **Check who made it.** Any app can claim a kind of file, and the one you install is started on this file with whatever
  it asks for. Each app says whether Flathub has checked its maker.
- **The file stays here.** Only its type is looked up, in the list of apps Flatpak keeps on this computer. Nothing is sent
  until you press the button.
- **No app claims it**, or the file does not say what it is? The card says so, and **Open With** can still try any app.

```bash
ame desktop open-anything off   # GNOME's own message instead, for your account
```

In [Control](control.md) it is **A file nothing opens says what it is**.

## Open with what you chose

Pick **Open With** › Text Editor for a Markdown file twice, and a notification asks once: **Always open Markdown
documents with Text Editor?**

![Asked after the second time](media/open-with-ask.webm)

- **Yes** makes it the app for that kind of file, as Files' Properties would.
- **No** asks again only after two more.
- **Don't ask** never asks about that kind again.

Opening with the app that is already the default counts for nothing. It learns from the list of recent files that Files
keeps, and counts only the kind of file and the app, never a file's name, in `~/.local/state/amethystora/tally.json`.

```bash
ame desktop open-with-ask off   # or Offer the app you keep choosing in Control
```

## Look at a file with Space

Select a file and press `Space` for a preview: pictures, PDFs, text and video. The arrow keys walk the folder, the
button in the preview opens the file in its app, and `Space` or `Esc` closes it.

![A look with Space](media/files-preview.webm)

It can read your home folder only, so a file on a USB stick does not preview. It is GNOME's previewer, one of the apps
that [install the first time the machine is online](software.md#apps-bazaar-and-flathub), and keeps nothing.

## Copy without hidden data

Select files and pick **Scripts › Copy without hidden data**: beside each, a copy named `NAME (clean).EXT` without what
the file carries besides its content. A notification says what was taken out (*Removed: place, camera, time*). The
original is never changed.

![A copy without its hidden data](media/files-clean-copy.webm)

| Kind | Taken out, by mat2 |
| --- | --- |
| **Photos and pictures** (JPEG, PNG, TIFF, WebP, HEIC, GIF, SVG) | Place, camera and lens, times, author, program, comments. The picture is saved anew. |
| **PDF** | Author, title, subject, keywords, programs, dates, XMP data. Text stays selectable and links work; **comments, form fields and files attached inside may stay**. |
| **Office documents** (LibreOffice's and Microsoft's, and EPUB) | Author, who saved it last, how many times and how long it was edited, program, dates. A document with a part mat2 does not know is not cleaned at all. |
| **Music and sound** (MP3, FLAC, Ogg, WAV, AIFF) | Tags, comments, embedded pictures. |
| **Video** (MP4, AVI, WMV) | Its metadata. |
| **Archives** (zip, tar) | Their own details and each file's inside. |

**What the content itself shows or says stays**: a face, a street sign, words in a picture, a name typed in a document,
and the file's own name. A file of another kind is left as it was, and the notification says so.

## Sign a PDF

Select PDFs and pick **Scripts › Sign a PDF**: a card first, then a signed copy named `NAME (signed).pdf` beside each
original, which is never touched. The certificate stays in the [Vault](vault-certificates.md#signing-a-pdf), which asks
you to approve each signature.

**Before you sign, know what a reader makes of it:** no authority issued the certificate, this computer did, so a PDF
reader calls the signer unknown until it trusts this machine's root certificate.

- **On this account**, the readers trust it once you have signed.
- **On another computer** it stays unknown until you give it the root (`ame vault root`) and it chooses to trust it.
- **With no vault**, a closed one, or no certificate for documents yet, the card offers the command that fixes it.

## What is using this?

When a stick will not eject or a file will not go, select it (or the stick's folder) and pick **Scripts › What is
using this?** A window lists the programs that hold it, and what each holds (*its folder is open here*, *report.txt is
open*), each with **Quit**.

Only your own programs are listed: never another account's. GNOME's own **Volume is busy** dialog and the dock's notice
when a drive cannot be ejected have **Show what is using it** too.

## Convert and shrink

Offered and off. Turned on, **Scripts › Convert** has **As PNG**, **As JPEG**, **As WebP**, **Half the size**, **1920
pixels wide** and **Into one PDF**.

```bash
ame desktop files-convert on    # or Convert pictures in Files in Control
ame desktop files-convert off   # takes the menu away
```

- **Each writes a new file** beside the picture, never over one: `holiday.png`, `holiday (half size).jpg`,
  `holiday (1920 px).jpg`. Several pictures make one PDF named after the first, a page each.
- **Pictures are turned upright**, and metadata (where a photo was taken among it) is not carried over. A JPEG is saved
  over white where the picture was transparent.
- **An iPhone's HEIC cannot be converted**, like any picture Files cannot show: it needs a decoder Fedora does not ship.

The **Scripts** entries are files in `~/.local/share/nautilus/scripts`. Delete one of the first five and it stays gone;
Convert is there exactly while it is on.

## New documents

Right-click inside a folder in Files and pick **New Document**: an **Empty text**, a **Markdown note**, a **Shell
script** or a **Python script**, with its first line written, ready to be named.

They are the files in your Templates folder: change them, add your own or delete them, and Files offers what is there. A
script made this way is a text file until you make it executable yourself.

## Downloads keeps itself tidy

Off until you turn it on, here or in Control's **Apps** page. Then old files in Downloads are put away once a day.
Nothing is deleted.

![Old downloads put away](media/downloads-tidy.webm)

- **Installers** (`.exe`, `.msi`, `.deb`, `.rpm`, `.AppImage`, `.flatpakref` and the like) last opened more than a week
  ago go to the [trash](#the-trash), which keeps them for 30 days.
- **Other files** last opened and changed more than a month ago go into a folder for their month, such as `2026-09`.
- **Never moved:** folders, hidden files and files still downloading. No file is put over another.

A notice says what moved, with **Undo**; `ame desktop tidy-downloads undo` puts the last tidying back later.

```bash
ame desktop tidy-downloads on          # off, undo, or now to tidy at once
```

## The trash

The trash empties itself of what you deleted more than 30 days ago. A file emptied from it is still in the [hourly
snapshots and the backup](backups.md), where you have them on.

GNOME checks every hour while you are logged in, first an hour after you log in, and the trash of a plugged-in removable
drive too.

Choose another age, or never, in [Control](control.md)'s **Empty the trash**, in GNOME Settings under **Privacy**, or in
a terminal:

```bash
ame desktop privacy trash 7     # what was deleted more than a week ago
ame desktop privacy trash off   # only when you empty it yourself
```

**Empty Trash** in Files empties all of it at once, whatever the age.
