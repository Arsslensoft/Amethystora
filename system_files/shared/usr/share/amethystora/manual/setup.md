# Your setup in a file

Your apps, Homebrew packages, containers, extensions, theme and a few settings, written down in one file that is yours.
Apply it to a new machine and it installs what is missing; apply it here after trying things out and it puts back what
you had.

![One file, and a new machine fills in](media/setup-file-apply.webm)

```bash
ame setup save      # write this machine's setup to ~/.config/amethystora/setup.json
ame setup diff      # what this machine and the file disagree on
ame setup apply     # add what the file names and this machine lacks
```

### Where else it is used

- [Control](control.md)'s **Your setup** page shows what `ame setup diff` says, saves the file, and
  applies it in a terminal.
- [Backups](backups.md) keep the same setup beside your files, and `ame restore-setup` makes it again from
  there. `ame setup` is for a file you keep, read and edit yourself.
- An [image of your own](own-image.md) takes the same file as what every machine and account starts with.

## Saving it

One command saves your setup to a file:

```bash
ame setup save
```

`ame setup save ~/setup.json` writes it somewhere else, and `ame setup save -` prints it. Run it again
whenever your setup changes: it writes the whole file anew, every list sorted, so that git shows only what
changed. It holds:

| Key | What |
| --- | --- |
| `image` | The image and stream this machine follows |
| `flatpaks` | Your Flatpak apps, those of the machine (`system`) and your own (`user`), each with the remote it came from |
| `brew` | Your Homebrew taps, formulae and casks |
| `containers` | The containers `amepkg` made, with their templates and the packages you installed in them |
| `extensions` | The GNOME extensions you have on |
| `theme` | Your [theme](themes.md) |
| `settings` | The window layout, the dock's apps, the keybindings and the [tiling's settings](tiling.md#tiling-settings) you changed |

A setting goes in only where you changed it from the image's, so that what a later image changes still
reaches you.

### What it never holds

The file names things, and nothing else. One that somebody shares with you must not be able to run anything on your
machine, so any address to download from and any command stays out:

- no Flatpak remotes (apps come from the remotes this machine has, Flathub on every one),
- no Brewfile (Homebrew runs one as a program),
- no templates or package managers of your own (each is an image's address and commands): move one as a file of its own,
  with `amepkg templates export` and `import` ([Templates and package
  managers](containers.md#templates-and-package-managers)),
- none of your own custom keybindings (each is a command), and no other GNOME setting,
- no passwords, keys or tokens: a file with a key the format does not know is refused, by `save` as well.

## Comparing

`ame setup diff` changes nothing, and lists:

- `+` what the file names and this machine does not have,
- `~` what is set differently here,
- `-` what this machine has and the file does not name,
- `!` what the file names that this machine cannot have, and why.

![What each side has that the other lacks](media/setup-diff.webm)

It cannot have:

- an app from a remote it lacks,
- a container from a template that is not here, or from the AUR while [the AUR](containers.md#the-aur) is off,
- an extension or theme that is not installed,
- a Homebrew tap (`brew tap` is yours to run), or a Homebrew name that is not a plain formula or cask of Homebrew's own
  taps.

`ame setup diff ~/setup.json` compares another file, and `--json` prints the same for scripts.

## Applying

`ame setup apply` installs the apps, Homebrew packages and containers, turns the extensions on, and sets the theme and
the settings. It shows what it would do and asks first. Run it twice and the second run
finds nothing to do.

- **It takes nothing away**, unless you add `--remove`: then it also lists what this machine has and the file does not
  name, and asks again before it uninstalls, turns off, or puts a setting back as the image has it. Apps keep their
  data, and a container's home folder stays.
- **Homebrew** installs only plain names from its own taps. A tap, a name with its tap (`user/tap/name`) or a file
  (`name.rb`) is listed as one this machine cannot have and left out, with `--yes` too.
- **The system** is switched through `ame system rebase`, which takes signed images only and asks its own questions. The
  new system takes over at the next restart.
- **`--yes`** skips the first question, for a script. It skips neither `--remove`'s question nor the system switch,
  which both need a terminal.

## Editing it

The file is JSON. A list it leaves out counts as empty: a file that names only your apps makes
`ame setup diff` list everything else as not in the file. A setting it leaves out is left as the machine
has it. Everything in the file is checked before anything runs, and `ame setup diff` says what is wrong
with one it refuses.

```json
{
  "version": 1,
  "flatpaks": {
    "system": [{"app": "org.gimp.GIMP", "origin": "flathub"}],
    "user": []
  },
  "settings": {
    "layout": "classic",
    "keybindings": {
      "org.gnome.desktop.wm.keybindings": {"close": ["<Super>q"]},
      "custom": {"custom20": ["<Super>t"]}
    },
    "tiling": {"window-gap": 12, "cycle-width-steps": [0.5, 0.75, 1]}
  }
}
```

### Edit it as text

Save the file in any editor and the desktop changes at once: the layout, the keys, the tiling, the dock, the look and
every other setting in it. Turn on **Apply the file as you save it** (Control › Your setup); it is off until you do.

![Save the file, and the desktop follows](media/setup-live-edit.webm)

- **A mistake changes nothing.** The whole file is checked first: a notification says what is wrong and where, and the
  next save tries again.
- **Nothing is installed, switched or taken away.** Apps, Homebrew packages, containers, the system and turning on a
  GNOME extension wait: the notification says how many, and **Apply in a terminal** runs `ame setup apply`, which shows
  them and asks first.
- **Only what you changed since the last save is set.** A setting you changed by hand, whose value in the file is the
  same as before, comes back with `ame setup apply`.
- **The changes are in Control's [History](control.md#settings-with-a-past),** as made by your setup file.

```bash
ame setup live on       # off as shipped; ame setup live off turns it off
```

### Layout and keybindings

`layout` is `tiling` or `classic` ([Classic windows](tiling.md#classic-windows)). A keybinding is the keys
of a GNOME keybinding by its schema and name, as `gsettings get org.gnome.desktop.wm.keybindings close`
shows it. `custom` holds the image's own [keybindings](../keybindings.md) by their id (`custom20` opens the
terminal), and only their keys:
`dconf dump /org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/` lists them. The tiling's own
keys are keybindings too, under `org.gnome.shell.extensions.amethystora-ui.tiling.keybindings`.

### The tiling's settings

`tiling` holds the [tiling's settings](tiling.md#tiling-settings) by their names in
`org.gnome.shell.extensions.amethystora-ui.tiling`, as `gsettings list-recursively` shows them.

- **A number** is a number, and one outside the range the setting takes is refused. **On or off** is `true` or `false`.
- **A list** is a list: the widths and heights `Super+R` and `Super+Shift+R` step through, the swipes' speed and
  friction, the workspaces' colours, each `""` or one such as `"#314e6c"`.
- **Never in it:** whether the tiling is on, which is `layout`, and the window rules, which match windows by patterns.
- **An older file's `paperwm` gaps,** from before the tiling replaced PaperWM, are read as the tiling's (`window-gap`,
  `horizontal-margin`, `vertical-margin` and `vertical-margin-bottom`) when it has no `tiling`, less one larger than the
  tiling takes.

## Keeping it in git

The folder the file is in also holds the password of your [backups](backups.md), so keep only the file in
git:

```bash
cd ~/.config/amethystora
git init
printf '*\n!.gitignore\n!setup.json\n' >.gitignore
git add .gitignore setup.json
git commit -m "My setup"
```

Then push it to a private repository on GitHub, GitLab or Codeberg. After `ame setup save`, `git diff` shows
what changed since. On another machine, clone the repository anywhere and apply its file:

```bash
git clone <your repository> ~/setup
ame setup apply ~/setup/setup.json
```
