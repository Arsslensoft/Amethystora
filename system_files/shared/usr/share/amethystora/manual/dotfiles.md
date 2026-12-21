# Bring your old window manager's setup

If you spent years on a tiling setup somewhere else, point this at its configuration file. It reads the keys, the gaps,
the frame, the screens and what started with it, shows what each part becomes here, asks only where a key clashes, and
changes nothing until you say **Apply**.

```bash
ame setup dotfiles                 # asks where the file is
ame setup dotfiles ~/old/config    # or name it
```

Two kinds of file are read, the two that tiling window managers use: lines like `bindsym KEYS COMMAND` with
`set $name value` and `{ }` blocks, and lines like `bind = MODS, KEY, ACTION` with `$name = value` and `section { }` blocks.
The file is yours and is only read: nothing in it is run, and nothing is sent anywhere. A file it includes is followed only
inside your home folder.

## What becomes what

- **Moving between windows, moving a window, going to and sending a window to a workspace, closing, full screen, floating and
  making a window wider or narrower** become the same actions here, on the same keys. A key that is already the same is said to
  be the same.
- **A key that another action has here is a clash.** It is shown and asked about, one at a time; the answer is yours. With
  `--yes` the keys that are here stay as they are.
- **What is added joins the action's own keys.** Nothing is taken from them.
- **Gaps and the frame** become the space between windows, the space at the sides, above and below, and the frame around the
  focused window, within what is possible here. The frame's colour is matched to the nearest accent, and you are asked.
- **A key that starts a program, and what started with the old setup, are shown and left to you.** A setup file never holds a
  command. Add a shortcut in Control, Shortcuts, and a start-up app in Settings, Apps. The terminal opens with Super+Return here.
- **Screens are shown only.** Set them in Settings, Displays.
- **What has no place here is counted and said:** layouts, rules for particular windows, keys inside a mode, the status bar,
  keyboard and mouse settings.

## What it writes, and putting it back

What it writes is a setup file, `~/.config/amethystora/setup-from-old.json` (readable only by you), and `ame setup apply`
applies it, so [your setup file](setup.md) tools show it as they show any other. Beside it goes `setup-before-old.json`: the values
that were replaced. To undo everything:

```bash
ame setup apply ~/.config/amethystora/setup-before-old.json
```
