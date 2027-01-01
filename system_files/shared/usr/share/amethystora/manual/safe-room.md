# A safe room for a file nobody else should read

Moving from one password manager to another often means exporting every password to a plain file. Until you delete it, any
program you run can read that file. A **safe room** is a browser on a screen of its own where the export never touches your
folders: your own programs cannot look inside it, and closing it wipes everything.

Open **Safe Room** in the app grid, or type `ame security safe-room`.

## Moving your passwords into the Vault

1. **Pick the manager you are moving from** and press **Open the safe room**. Your screen changes to the room.
2. **The first time, pick a picture and a word.** The real room shows them every time. A program that only pretends to be the
   room cannot know them: if they are missing or wrong, or you are asked to pick them again, type nothing. If somebody has seen them,
   `ame security safe-room new-picture` forgets them, and the next room asks for others.
3. **Sign in to the old manager** in the browser and export as CSV. The panel on the left shows the file and how many logins
   are in it.
4. **Press Send to the Vault**, then **Close the room**.
5. **Accept them in the Vault**, which shows the site and the name of each first. Look at the sites: a file that a program swapped for
   yours would name others. You have ten minutes from when you sent them. Logins you have
   already are not added twice.

Keep your old account until you have checked the new one. The panel names what stays out of the Vault (cards, identities,
secure notes, passkeys, one-time codes, hidden fields and columns it does not know), so that you can move those yourself.
You can send more than one file: each joins the ones that wait already.

It reads the CSV of NordPass, Bitwarden, LastPass, Proton Pass, Dashlane, RoboForm, KeePass, Chrome, Edge, Brave and Firefox,
and others whose columns have the usual names. Dashlane packs its files into a ZIP: press **Unpack the tables in it**. Keeper
writes no names of columns, so choose Keeper before you open the room. A vault holds 5,000 entries at most.

## Taking a file with you

- **To another manager:** open the tab **Safe room** in the browser, choose that manager there, and pick the file in its
  import page. It never leaves the room.
- **To keep it: Save encrypted.** The file goes to your Downloads as a `.7z`, which programs on Windows and macOS open too.
  The room makes its password, six words, and shows it once: **write them down first**. Nobody can open the file without them.

Nothing leaves a room in the clear, and copied text stays in it.

## If the export is a file already

Some managers export only from their app. On the page that opens the room, choose that file to bring it in. Afterwards the page
offers to delete the original. Programs may have read it in the meantime, and a backup or a synced folder may have a copy, so
change your most important passwords.

## What it protects you from, and what it does not

The room runs under an account of its own. No program of yours can open its files, read its memory, see its screen or press
keys in it. Its files are in memory only, never in swap, and that memory is wiped after the room closes.

It cannot protect you from:

- **a program that already runs as root**, or that can become root. An account in the `docker` group is warned before a room opens;
- **something that reads your keyboard itself**: an account in the `input` group is warned too, and so are you when a program
  has made a keyboard of its own, as programs that change keys do. Other devices that programs made, a headset's buttons among them, do
  nothing while a room is open;
- **a keyboard somebody else connects**, over Bluetooth for example: the panel tells you when one is connected while the room is open;
- **a camera, a microphone, or a device on the keyboard's cable**;
- **the password manager**, or a copy of the export you saved outside the room.

[Ask before connect](outbound.md) does not ask about the room's browser. Firefox contacts the sites you open, Google for its
lists of dangerous sites, and Mozilla for its lists of bad certificates and its own settings. It compares the sites you open
with those lists on your computer.

The room reaches the internet and your local network, but no service on this computer itself, such as a password manager you run
at `localhost`. If Firefox says that a site has no secure connection, do not press the button that goes on to it.

## When it closes by itself

- after **five minutes** in which nobody touches the keyboard or the mouse, with a warning a minute before. Your own screen is
  then locked;
- when the room **stops answering** for a few seconds. Your screen is locked then too;
- when a program makes **a keyboard or mouse of its own** while the room is open, since it could type in it;
- when the **computer sleeps**.

While it is open, Ctrl+Alt+F1 to F12 do nothing, so that no program can swap a screen under you. **Close the room** is always at
the bottom left.

## If it does not open

- **Not enough free memory:** it needs 1.5 GB. Close some apps.
- **Three rooms in ten minutes** is the most, so that no program can keep opening them.
- **Only at this computer's own screen**, while it is not locked, and not over a remote connection.

The screen reader does not work inside a room yet.
