# Clipboard, shelf and emoji

The clipboard history, the shelf for carrying things between apps, emoji and symbols, and text shortcuts.

## The clipboard

`Super+Shift+V` opens the clipboard history: the last 15 things you copied. Pick one to copy it again, type to search,
and pin the ones you keep coming back to. It is also the clipboard icon in the top bar.

![The clipboard history](media/clipboard-history.webm)

### Text actions and QR codes

The ⋯ button of a text in the history (or `A` on it) opens **Make a new copy** and counts the text's characters and
words. Each choice puts a new item on the clipboard, ready to paste; the original stays as it was.

- **Pretty JSON** (nested up to 32 levels deep), **UPPER CASE**, **lower case**, **Title Case** or **One line**, with its
  spaces trimmed, or with a web address's `%20`s decoded.
- **Show as QR code**, for a link or a short text: a code any phone's camera reads, for a phone that is not paired or is
  somebody else's. It is not shown while the screen is shared or recorded.

### How it is kept

Text and pictures are sealed (encrypted) on disk, in `~/.local/state/amethystora/clipboard`, under a key in your login
keyring. A copy of the disk, a snapshot or a stolen laptop shows nothing without your password. The history is left out
of [backups](backups.md).

**A keyring given no password**, as on some machines that sign in by themselves, keeps its key in the clear, and then the
history is only as safe as the disk.

Choose how long it is kept, here or in [Control](control.md)'s **Clipboard history**. Pinned items are always kept, and
locking the screen clears nothing.

```bash
ame desktop clipboard always    # everything, until you clear it (the default)
ame desktop clipboard restart   # pinned items, and the rest until the computer restarts
ame desktop clipboard session   # pinned items, and the rest until you log out
```

### Secrets, and a locked keyring

What a password manager marks secret, as KeePassXC does, is not recorded, nor anything you copy in KeePassXC, Secrets,
Bitwarden, 1Password or Proton Pass. Before copying anything else secret, turn on **Private mode** in the same menu:
nothing is recorded until you turn it off.

- **After a fingerprint or security key login** your keyring stays locked, and the menu shows only what you copy from
  then on. Click **Unlock to see earlier items** and type your password to see the rest.
- **On another machine**, or after an administrator resets your password, the history does not open. It is kept aside as
  `history.unreadable`.

## The shelf

The shelf carries things between two apps that are never on screen together. It is off until you turn it on in
Control (**The shelf**, on the Desktop page) or with `ame desktop shelf edge`.

Drag a file, some text or a picture to the glow at the right edge of the screen and let go. The shelf opens there, above
your windows on every workspace, until it is empty.

![Drop on the shelf](media/shelf-catch.webm)

- **Take an item** by dragging it out into any app; it then leaves the shelf. Hold **Ctrl** while you drag to keep it
  there as well.
- **Clear** empties the shelf, and it closes when the last item goes.
- **Rather not aim for the edge?** With `ame desktop shelf shake`, shake the pointer from side to side while dragging,
  and let go on the card that appears.
- **With the keyboard:** `Alt+Tab` reaches it, **Delete** takes the item in focus away, **Ctrl+Delete** clears it.
- **A right click** (or the Menu key) on an item has **Remove**, **Show in Files** for a file, and **Clear the shelf**.

### What the shelf holds

- **A file stays where it is.** Dragging it out gives the app a copy, never a move, even onto a folder in the
  [dock](dock.md#what-the-dock-holds). If the file is moved or deleted meanwhile, its item turns grey.
- **Text and pictures are kept in memory only**, never saved, and never reach the [clipboard history](#the-clipboard).
  They are let go when they leave the shelf, when it is cleared, or when you log out.
- **After a crash** of the shelf or the desktop, its crash report could hold them; `ame security no-coredumps` keeps
  crash reports from being written.
- **Its limits:** 32 items; 1 MB of text or of a list of files in a drop; a PNG picture of up to 32 MB and 64 million
  pixels. It says so when it cannot take something.

## Emoji and symbols

`Super+.` opens emoji and symbols under the text cursor. Type to search, in your language or in English (`euro`,
`arrow`, `smile`), and `Enter` or a click puts the one picked where you were typing.

![An emoji where you type](media/emoji-pick.webm)

- **Tabs:** **Recent**, **Smileys**, **Arrows**, **Maths**, **Money**, **Punctuation**, and the rest of Unicode's emoji.
- **Keys:** the arrow keys move in the grid, `Tab` goes between the search, the tabs and the grid, `Ctrl+Page Down` and
  `Ctrl+Page Up` change tab, and `Escape` closes it without typing anything.
- **Skin tones:** right-click a hand or a person, hold it, or press the `Menu` key on it. The tone you pick becomes the
  tone for the rest. It is also in Control's **Typing** group.
- **Where an app does not take typed emoji**, it is pasted with `Shift+Insert`, or `Ctrl+Shift+V` in a terminal, and then
  stays on the clipboard.

```bash
ame desktop emoji tone medium    # none, light, medium-light, medium, medium-dark or dark
```

### Where the emoji come from

Your recent picks are kept on this computer only, in `~/.local/state/amethystora/emoji.json`. The lists and the names
come from Unicode's emoji list (Emoji 16.0) and the Unicode CLDR, under the Unicode License. Smile, the emoji app, is
still on `Ctrl+Alt+Space`; IBus's own emoji panel has no shortcut.

## Text shortcuts

A text shortcut turns a few characters into a longer text as you type: `;addr` and a space becomes your address, `;sig`
your signature, `:shrug` becomes ¯\\\_(ツ)\_/¯.

![A few letters become a line](media/text-shortcut.webm)

Add them in Control's **Typing** group, which also has a field to try them in, and turn on **Expand text shortcuts**
there, or in a terminal:

```bash
ame desktop text-shortcut add ';addr'    # then type the text, and Ctrl+D on a line of its own
ame desktop text-shortcuts on
```

- **To use one**, type it where a word starts, then a space. Your app's Undo takes an expansion back.
- **Start it with a character you seldom type** before a word, like `;` or `:`, so that it never expands by accident.
- **`{date}`** in a text becomes today's date.
- **Limits:** 2 to 32 characters with no spaces, a text up to 2000 characters, 200 shortcuts.
- `ame desktop text-shortcut list` lists them, `ame desktop text-shortcut remove ';addr'` takes one away, and adding one
  you have already gives it the new text (Control asks first).

**Keep private text off the command line.** `ame desktop text-shortcut add ';addr' '4 Amethyst Lane'` works too, but every
account on the computer can see the text in the list of running programs while the command runs. Typed or piped in, and
from Control, it never is.

### What it reads while you type

Off until you turn it on. While it is on, the desktop looks at what you type in apps for your shortcuts.

- **It keeps only the last few characters**, as many as your longest shortcut, in memory, and never writes them anywhere.
- **It forgets them** when you switch windows, when a field of another kind (a password field, say) or one of the
  desktop's own takes the keyboard, and at every key that is not text, such as an arrow key, Enter or Tab.
- **It cannot tell when you click into another field of the same window**, and keeps them until one of those happens.
  Outside terminals, what you typed in one field is never replaced in another.
- **It never looks at** password or PIN fields, fields for numbers, phone numbers or dates, the desktop's own fields, or
  what an input method like Pinyin or Mozc is composing.

A key you press while a shortcut is being replaced stops the replacing. Your input sources and input methods stay as they
are.

### Where it works

- **It works** in apps that use GNOME's input method and tell it the text they hold: GNOME's apps, Amethystora's, Firefox
  and most others.
- **In terminals** it works only for a text of a single line, since a new line would run the command. If you paste into a
  shortcut halfway, or finish one in another pane of the same terminal window, what you pasted or typed there can be taken
  for part of it.
- **It does not work** in other apps that do not tell it their text, in apps that run through X11 (older apps, games,
  Wine), or in those that talk to IBus themselves.

The shortcuts are in `~/.config/amethystora/text-shortcuts.json`, and only you can read it. They are not part of your
setup file, since they are your own writing.
