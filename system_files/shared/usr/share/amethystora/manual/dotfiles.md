# Bring your old window manager's setup

Point this at the configuration file of the tiling setup you used before. It reads the keys, the gaps, the frame, the
screens and what started with it, shows what each part becomes here, and changes nothing until you say **Apply**.

![Your old keys, here](media/dotfiles-keys.webm)

```bash
ame setup dotfiles                 # asks where the file is
ame setup dotfiles ~/old/config    # or name it
```

It reads the two kinds of file that tiling window managers use:

- lines like `bindsym KEYS COMMAND`, with `set $name value` and `{ }` blocks;
- lines like `bind = MODS, KEY, ACTION`, with `$name = value` and `section { }` blocks.

The file is only read: nothing in it is run, and nothing is sent anywhere. A file it includes is followed only inside your
home folder.

## What becomes what

| In your old file | Here |
| --- | --- |
| **Keys for windows and workspaces**: moving between windows, moving one, going to or sending one to a workspace, closing, full screen, floating, wider or narrower | The same actions, on the same keys, added to the keys the action already has |
| **Gaps and the frame** | The space between windows, at the sides, above and below, and the frame around the focused window, within what is possible here. The frame's colour is matched to the nearest accent, and you are asked |
| **A key that starts a program, and what started with the old setup** | Shown and left to you, since a setup file never holds a command. Add a shortcut in Control, Shortcuts, and a start-up app in Settings, Apps. The terminal opens with Super+Return here |
| **Screens** | Shown only. Set them in Settings, Displays |
| **Layouts, rules for particular windows, keys inside a mode, the status bar, keyboard and mouse settings** | No place here: counted and said |

**A key that another action has here is a clash.** It is shown and asked about, one at a time; the answer is yours. With
`--yes` the keys that are here stay as they are.

![One key, two actions: you choose](media/dotfiles-clash.webm)

## What it writes, and putting it back

It writes a setup file, `~/.config/amethystora/setup-from-old.json` (readable only by you), and `ame setup apply` applies
it, so the [setup file](setup.md) tools show it as they show any other. Beside it goes `setup-before-old.json`: the values
that were replaced. To undo everything:

```bash
ame setup apply ~/.config/amethystora/setup-before-old.json
```
