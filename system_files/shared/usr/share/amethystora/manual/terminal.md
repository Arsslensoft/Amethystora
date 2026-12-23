# The terminal

For people who like the command line as much as for people who never open it.

## Opening one

`Super+Return` opens a terminal, and so do `Ctrl+Alt+T` and `Ctrl+Alt+Return`, the shortcuts most Linux
desktops use ([Hotkeys](../keybindings.md#launching)), **Terminal** in the app grid, and **Open in Console**
on a folder in Files.

### kitty, and Ptyxis

The terminal is kitty, a fast one that draws on the graphics card. A line of your own in `~/.config/kitty/kitty.conf`
wins over the image's settings in `/etc/xdg/kitty/kitty.conf`.

Ptyxis is still installed, without a launcher: run `ptyxis`. Its menu opens a tab inside any of your [Distrobox and
Toolbox containers](containers.md).

### Colours and the prompt

Colours and prompt follow the [theme](themes.md), in open windows too. The prompt shows your name and machine, the
folder, and in a git repository its branch, then the command on a line of its own.

### Splits, search and picking

A new window, tab or split opens in the folder you are in, and each split has a bar with its own title.

![One window, split and split again](media/terminal-splits.webm)

| Keys | Do |
| --- | --- |
| `Ctrl+Shift+Return` | Split the window in front along its longer side |
| `Ctrl+Shift+]`, `Ctrl+Shift+[` | Move between the splits |
| `Ctrl+Shift+L` | Show one split at a time, and back |
| `Ctrl+Shift+/` | Search what scrolled past |
| `Ctrl+Shift+G` | Show the last command's output alone |
| `Ctrl+Shift+E` | Pick a link to open with the keyboard |
| `Ctrl+Shift+P` then `F` | Pick a path to type |
| `Ctrl+Shift+I` | Type a character by its code, or by its name after `F2` |
| `Ctrl+Shift+U` then a code | Type a character, as in every app |
| `Ctrl+Shift+F3` | List every action and its keys |

- **The title** says what the program is doing, if it sets one, as Claude Code does. A split running an agent (Claude
  Code, Opencode, Codex and the like) also shows its agent profile and folder.
- **A ● on a tab** means its window printed something while it was behind.
- **Pointing at a link** shows where it really goes.
- **From a terminal of `ame agent profile terminal`** the new one is on the same profile ([agent
  profiles](agent-profiles.md#two-at-once)).

## The greeting

The first terminal of a session says hello with the Amethystora logo, a summary of the machine, the image you are
running, a few useful commands and a tip; later ones just say welcome, so they open sooner. `ame desktop greeting off`
turns it off, `on` brings it back, and without either it switches; so does [Control](control.md)'s **Desktop** page.

### fetch

`fetch` shows the logo and the system summary again whenever you like, with a glint across the logo's facets first;
anything you add after it goes to fastfetch, which it runs.

- **You get the still logo** over SSH, in the text console, in a terminal without full colour, with `NO_COLOR` set, or
  with **Reduce Animation** on in **Settings → Accessibility**.
- **`fastfetch` itself, and `neofetch`,** show the same summary beside a logo picked at random, as
  `/etc/amethystora/fastfetch.json` says.

### The lock in the summary

The image's name ends with a lock. Closed, 🔐, this machine takes only updates signed with Amethystora's
key; open and blinking, 🔓, it takes its updates unchecked, and `ame system rebase` switches it back
([Signed updates](streams.md#signed-updates)).

## Shells

The shell is bash, with the Starship prompt; fish and zsh are installed too, with the same prompt. You
switch in the terminal rather than system-wide, so that a broken shell configuration can never lock you out
of logging in: put `shell /usr/bin/fish` or `shell /usr/bin/zsh` in `~/.config/kitty/kitty.conf`, and open a
new window.

## Told when a command ends

Start something long, a build or a download, and go and read something else. When a command that ran ten
seconds or more ends while its terminal is behind, a notification says so, and clicking it brings the
terminal to the front.

![A long command ends, and a notice says so](media/command-done.webm)

It is kitty's own setting (`notify_on_cmd_finish`), and the words are kitty's: the command, never what it
printed. `ame desktop command-done off` turns it off and `on` back on; Control has it as **Told when a long
command ends**. A line of your own in `~/.config/kitty/kitty.conf` wins over both.

## A missing command

Type a command this computer does not have, and the terminal can say where it can come from instead of a bare *command
not found*. It is off until you turn it on.

![Not here, but it can come from](media/missing-command.webm)

```text
htop is not on this computer. It can come from:
  A container  ame pkg containers new --template fedora --name fedora && ame pkg fedora install htop
Nothing was installed.
```

Turn it on with `ame desktop missing-command on`, or **Where a missing command comes from** in Control; new terminals
follow it, in bash, zsh and fish.

### Where it looks

Only at what is already on this computer. It never installs anything and asks nothing of the network, so it says *can
come from*: a list can be out of date.

- **Fedora's packages** as the system was built, for a [container](software.md).
- **Homebrew's formulas,** once Homebrew has fetched its list.
- **Flathub's apps,** once Flatpak has fetched its list.
- **Programs an `ame` command brings,** such as Steam.

## ame

`ame` runs the commands that come with the system: small, tested scripts for the jobs that would otherwise take a web
search, in groups such as `desktop`, `security` and `system`.

```bash
ame                           # the groups, and the commands outside them
ame security                  # the commands in one group, with a line about what each does
ame --list --list-submodules  # every command, in every group
ame -n security status        # print what a command would run, without running it
```

- **`ame pkg`** is [amethystora-pkg](containers.md#packages-from-other-distributions).
- **`ujust`**, the older name of `ame`, still works, with the names from before the groups, such as `ujust
  setup-backup`.
- **Your own projects** can use `just`, which `ame` is made with: a `justfile` in any folder turns its commands into
  recipes.

## Command line tools

Command line tools come from Homebrew, which installs into your home and is updated along with the system. **Never run
it with `sudo`:** it is yours, not root's. Browse what there is at [formulae.brew.sh](https://formulae.brew.sh).

```bash
brew install ripgrep
brew search <name>
brew upgrade
```

### Already on the image

`just`, `gum`, `glow`, `tmux`, `fastfetch`, `git` and the rest of the usual tools, and `open`, which opens a
file or a link in its app, as on a Mac. With RamaLama installed from Homebrew, `rl` runs it. The fonts
include Inter, JetBrains Mono and the Nerd Fonts symbols, so prompts and file managers in the terminal draw
their icons.

### Newer tools in place of the usual ones

`ame apps cli` installs a set of newer tools from Homebrew, eza, bat, ripgrep, zoxide and more, and sets your shell up
to use them: `ls` lists with eza, `cat` shows with bat, `grep` searches with ugrep.

- **Also installed:** direnv, mise, atuin, gh and more, and the Rust versions of the core tools (`cp`, `mv`, `find`,
  `diff` and the rest), which then come first in your account's `PATH`. Uninstalling `uutils-coreutils` puts the
  system's own back.
- **To undo the shell's part,** `ame desktop bling off` takes it out of your shell's settings and `on` puts it back; the
  **Terminal tools** switch on Control's **Desktop** page does the same.
