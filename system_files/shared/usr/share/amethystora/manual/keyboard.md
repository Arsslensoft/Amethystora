# The keyboard

Control's **Keyboard** page (`amethystora-control keyboard`) has every keyboard shortcut, and the keyboard settings
GNOME's Settings does not show.

## Every shortcut

The **Shortcuts** card lists GNOME's shortcuts, the desktop's, the tiling's hundred and your own custom ones, with a
field to find one by what it does or by its keys. Each says whose it is, or **Yours** once you changed it.

- **Change** waits for the new keys: press them, `Escape` to give up, or `Backspace` to turn the shortcut off. GNOME
  asks once whether Control may have the desktop's own keys meanwhile. **Reset** puts back the keys it came with.
- **Two shortcuts on the same keys** are marked in red with the other one's name, unless both are as Amethystora ships
  them: the tiling takes some of GNOME's keys on purpose, and only while it is on.
- **A shortcut needs `Super`, `Ctrl` or `Alt`**, unless it is a function key, `Print` or a media key, so that no key
  stops typing.

GNOME's Settings and the tiling's own window show the same shortcuts, and your [setup file](setup.md) keeps what you
set. The AI agent may never change the shortcuts that open it.

```bash
ame desktop shortcut list
ame desktop shortcut set org.gnome.settings-daemon.plugins.media-keys previous '<Super>Left'
ame desktop shortcut clear org.gnome.settings-daemon.plugins.media-keys previous
ame desktop shortcut reset org.gnome.settings-daemon.plugins.media-keys previous
ame desktop shortcut set custom custom20 '<Super>t'    # a custom shortcut: custom and its id
```

## Keyboard settings

| Setting | What it does | In a terminal |
| --- | --- | --- |
| **Caps Lock acts as** | Escape, Ctrl, Backspace, nothing, or Caps Lock | `ame desktop keyboard caps escape` |
| **Compose key** | Right Alt, Right Ctrl, Menu, Right Super or Caps Lock starts a composed character: Compose, then `'` and `e`, types é | `ame desktop keyboard compose ralt` |
| **Super on its own opens** | The overview, the [search box](search.md), or nothing; Super's shortcuts work either way | `ame desktop keyboard super search` |
| **Middle click pastes** | The middle button pastes the last text selected, anywhere | `ame desktop keyboard middle-paste off` |
| **Keys from where you came from** | The key beside the space bar copies, pastes, undoes and saves, and the corner key takes over the windows' shortcuts; see [below](#keys-from-where-you-came-from) | `ame desktop keyboard preset alt` |
| **An app by its letter** | `Super+;` and then a letter opens an app; see [below](#an-app-by-its-letter) | `ame desktop app-letters on` |
| **Look it up** | `Super+Alt+U` gives the meaning of the selected word; see [below](#look-it-up) | `ame desktop look-up on` |
| **Num Lock on at start** | On at every start, rather than as it was left | `ame desktop keyboard numlock on` |
| **Repeat after** | How long a key is held before it repeats, 150 to 1000 ms | `ame desktop keyboard repeat-delay 400` |
| **Each window keeps its keyboard layout** | See [below](#a-layout-for-each-window) | `ame desktop keyboard per-window on` |

`ame desktop keyboard` alone says how each is set. The Caps Lock and Compose settings change only their own part of
GNOME's keyboard options and keep the rest. All of them are in your setup file.

## Keys from where you came from

If your thumb reaches for the key beside the space bar to copy, put Ctrl there, and Super in the corner. Pick one on the
Keyboard page, or on the first page you see, under **Keys**:

![Ctrl moves under the thumb](media/keyboard-thumb-key.webm)

| Choice | For a keyboard with | In a terminal |
| --- | --- | --- |
| **Alt beside the space bar** | Ctrl, Super, Alt in that order on the left of the space bar | `ame desktop keyboard preset alt` |
| **⌘ or Super beside the space bar** | The Super key beside the space bar (marked ⌘ on some keyboards) | `ame desktop keyboard preset super` |
| **As they are** | Every key back in its place | `ame desktop keyboard preset off` |

- **Every shortcut follows it**: the tiling's, the desktop's, GNOME's, and `Super` on its own. Only the left-hand keys
  change, so AltGr's characters stay.
- **In the terminal**, Ctrl+C copies when something is selected and stops a program when nothing is. Ctrl+V pastes, as
  `Ctrl+Shift+V` still does, so it **no longer reaches programs that use it themselves** there (a text editor's block
  select, the shell's quoted insert).
- **The terminal that comes with GNOME's apps** (Ptyxis) has no such setting: it copies only on `Ctrl+Shift+C`.
- **It does not reach** virtual machines and remote desktops, which pass on the physical keys, games that read them, or
  the login screen.

It is one keyboard option, `ctrl:swap_lalt_lctl_lwin` or `ctrl:swap_lwin_lctl`, and no program reads your keys. Your
[setup file](setup.md) keeps it; after you applied one, `ame desktop keyboard preset sync` writes the terminal's two
lines again.

### A second key where a key is missing

On French, Belgian, Arabic and about fifty more layouts and variants, one or both of these shortcuts are already taken. A
second key then takes over, for as long as the layout is in use:

| Shortcut | Opens | Where it is taken |
| --- | --- | --- |
| `Super+'` | [Notifications from the keyboard](notification-list.md) | `Super+K` |
| `Super+;` | [An app by its letter](#an-app-by-its-letter) | `Super+J` |

On a French or Belgian layout, `Super+'` is workspace 4 and `Super+;` the emoji picker's; on an Arabic one, `Super+'` is
the message tray's. A key you chose yourself stays yours. The Shortcuts card lists both, and the Hold Super card shows
the one in use.

## An app by its letter

Press `Super+;`, then a letter: **T** is the terminal, **B** the browser and **F** Files. If the app is open, the strip
glides to its window; if not, it opens beside the window you are in.

![A letter goes to its app](media/keyboard-app-letter.webm)

- **The other apps**, pinned to the dock or open, take the first letter of their name that is free (`Thunderbird` is
  **H** when **T** is the terminal). A card at the bottom of the screen lists them, with a dot after those that are
  open.
- **`Esc`**, a click elsewhere, or a letter nothing has, closes the card. The keys you press while it is up go to the
  card alone, and it keeps nothing of them.
- **On a keyboard with no Latin letters** (Russian, Arabic, Greek), a letter's key is the American keyboard's.
- **Your own letters**, set in a terminal, come first. The key itself changes on the Shortcuts card, and your [setup
  file](setup.md) keeps both.

```bash
ame desktop app-letters set T org.gnome.Ptyxis.desktop   # an app's launcher file, which has to be installed
ame desktop app-letters clear T                          # back to what Amethystora gives it
ame desktop app-letters list
ame desktop app-letters off                              # the key does nothing; `on` puts it back
```

## Look it up

Select a word anywhere, with the mouse or the keyboard, and press `Super+Alt+U`: a small card by the pointer gives what
it means, its kind (noun, verb, adjective, adverb), an example and words like it. Any key, or a click, closes the card.

![What the word means](media/keyboard-look-up.webm)

- **English only**: a word of another language says so.
- **One word or a few**: a short phrase such as `ice cream` works, a paragraph is not looked up. A plural or an ending
  is looked up by its base (`mice` is `mouse`, `ran` is `go`).
- **Nothing is sent anywhere**: the dictionary is on this computer, and the word is held only while the card is up,
  never written down or logged.

`ame desktop look-up off` turns the key off; change it on the Shortcuts card. The dictionary is
[WordNet](https://wordnet.princeton.edu)'s, Copyright 2006 by Princeton University, used under its licence
(`/usr/share/licenses/wordnet/LICENSE`).

## A layout for each window

With more than one keyboard layout (GNOME's Settings, **Keyboard**), each window can keep its own: Arabic in a chat,
French in work mail, English in the terminal, each coming back when you return to that window.

![A layout per window](media/layout-per-window.webm)

Turn on **Each window keeps its keyboard layout** on the Keyboard page, or `ame desktop keyboard per-window on`.
`Super+Shift+Space` still switches the layout of the window in use.

## Paste as plain text

`Super+Alt+V` pastes what is copied without its fonts, colours and links, into any app; `Ctrl+V` pastes as before.

![Colours in, plain text out](media/keyboard-paste-plain.webm)

Where an app does not let the text be typed in, it is put back on the clipboard as plain text and pasted. A password
that a password manager marks secret is never put back there, so the clipboard's history still keeps no copy of it.
Change or turn off the key on the Shortcuts card.

## Hold a key for accents

Hold a letter and its accented forms appear in a strip over the text cursor: hold `e` for é è ê ë ē ė ę. It is for
writing French, Spanish, German, Polish or Turkish on an English keyboard.

![Hold a key for accents](media/hold-accents.webm)

Press `1` to `8`, or the arrow keys and `Enter`, to type one in place of the letter; `Escape`, or any other key, leaves
the letter as it is.

- **Off until you turn it on**: **Hold a key for accents** on the Keyboard page, or `ame desktop accents on`. While it
  is on, a held letter no longer repeats in the apps it works in.
- **What it sees**: like text shortcuts, it looks at the keys you type in apps, keeps nothing of them but the letter
  held, and never looks at password fields.
- **Where it works**: in apps that tell GNOME's input method their text (GNOME's apps, Amethystora's, Firefox and most
  others), not in terminals, fullscreen windows such as games, or apps that run through X11.
- It is not part of your setup file.
