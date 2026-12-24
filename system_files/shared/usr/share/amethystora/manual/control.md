# Control

**Control** puts most of what you can change about Amethystora in one window, settings that are otherwise commands in
the terminal.

## Opening Control

`Super+Ctrl+Shift+C`, **Control** in the app grid, or **Control** in the Amethystora menu. From a terminal:

```bash
amethystora-control desktop          # a page: appearance, desktop, keyboard, apps, agent, system, setup or history
amethystora-control desktop focus    # one setting's card on a page
amethystora-control welcome          # Pick a look
```

**Pick a look** is the page a new account sees once: the theme, the style, the dock, the pointer and the windows, with
a preview of the desktop as you pick.

## How a change works

Each setting says what it is now, what it changes, and the page of this manual it is on.

![A switch runs a command](media/control-same-command.webm)

- **A change runs the same `ame` command** you could type yourself, shown under the card.
- **One that asks something**, explains a risk first or needs your password opens in a terminal, marked **Terminal**
  on its card. Control reads everything again when you come back to it.

## Why is this off?

A setting that cannot be changed here is greyed, and says why on a line under it: this machine has no such device, the
image does not have it, or it waits for another setting.

![The step beside the reason](media/control-why-off.webm)

Where one step turns it on, that step is beside the reason:

- **Go to** another setting: Control shows its page and the card.
- **Open Security**, for a switch that only Security changes. Control never changes a security setting itself.

`ame control` prints the same reasons in a terminal.

## What is where

| Page | Settings |
| --- | --- |
| **Appearance** | The [theme](themes.md#switching), with a preview of each one you point at, its [accent](themes.md#accents), [colours from the wallpaper](themes.md#colours-from-your-wallpaper), its [wallpapers](wallpapers.md) and [Daylight](wallpapers.md#daylight), [an accent per workspace](themes.md#an-accent-per-workspace), the [transition](wallpapers.md#transitions) that reveals a new one and how long it takes, the [reveal at login](login.md#the-reveal-at-login), the [style](styles.md#styles), the [font](styles.md#fonts), the [icons](styles.md#icons), [rounded screen corners](styles.md#rounded-screen-corners), the [boot menu](make-a-theme.md#the-boot-menu)'s artwork, and the desktop's [sounds](sound.md#sounds) |
| **Desktop** | The [window layout](tiling.md), the [recently used apps](search.md#the-app-grid) in the app grid, the one-time [tips](desktop.md#tips), how long the [clipboard history](clipboard.md#the-clipboard) is kept, when the [trash](files.md#the-trash) empties itself, the [widgets](widgets.md) in the top bar, the terminal's [greeting](terminal.md#the-greeting) and its [tools](terminal.md#command-line-tools), [phone pairing](wireless.md#phones), whether the clipboard is shared with it and where its [photos](phone-sharing.md#photos) go, [ringing it](phone-calls.md#ringing-the-phone), [music from either side](phone-calls.md#music-from-either-side) and [the phone as a slide clicker](phone-calls.md#the-phone-as-a-slide-clicker), and a link to the [hotkeys](../keybindings.md) |
| **Keyboard** | [Every shortcut](keyboard.md#every-shortcut), GNOME's, the desktop's, the tiling's and your own, changed by pressing the new keys; the [keyboard settings](keyboard.md#keyboard-settings) GNOME keeps out of sight: Caps Lock, the Compose key, what Super alone opens, middle-click paste, Num Lock and the repeat delay; [a layout for each window](keyboard.md#a-layout-for-each-window); and [holding a key for accents](keyboard.md#hold-a-key-for-accents) |
| **Apps** | [Games](games.md#games), [Android apps](games.md#android-apps), [drawing tablets](devices.md#drawing-tablets), [the AUR](containers.md#the-aur), [web apps](web-apps.md), other game stores once Steam is in, starting and stopping Android once it is set up, and add-ons that install with one command: JetBrains Toolbox, the command-line tools, Homebrew's collections, the CNCF's tools and the apps the image comes with |
| **AI agent** | Whether the [AI agent](ai-agent.md) is on (it is off until you turn it on), which one, and installing it; whether it may [make changes](ai-agent.md#what-it-can-do), and [what it changed](agent-control.md#history-and-undo); and, for every account and with an administrator's password, how it runs [root commands](agent-control.md#root-commands) and [the lock](agent-control.md#the-lock) on how far anyone may turn it on |
| **System** | The [image and the stream](streams.md#switching-streams-and-images) this machine follows, [developer mode](developer.md#turning-it-on) and, while it is on, its [groups](developer.md#groups), [an image of your own](own-image.md), the [CPU scheduler](games.md#a-faster-cpu-scheduler-for-games), how [swapped-out memory](hardware.md#memory) is compressed, the [freeze guard](common-problems.md#the-computer-freezes), restarting into [the firmware's settings](hardware.md#secure-boot), [freeing disk space](common-problems.md#the-disk-is-filling-up), the [pools of disks](disks.md#pools-of-disks-raid) and [the system's own disks](disks.md#the-systems-own-disks) in a **Disks** group, where each says how it is doing and offers what it needs, [resetting settings](starting-over.md#resetting-settings) and [starting over](starting-over.md#starting-over) |
| **Your setup** | Your [setup file](setup.md): saving it, what this machine and the file disagree on, and applying it; and, once a [backup](backups.md) is set up, making the setup again from one |
| **History** | [What changed in your settings](#settings-with-a-past), when, by what, and what it was before, with **Put back** on each |

The search box finds a setting on any page by what it is called or what it does.

## Settings with a past

Something changed last week, and you do not know which setting did it: **History** lists every change to the desktop's
settings, newest first, with its time, what it was before and what changed it. **Put back** sets the value it had
before, and that is kept in the list too.

![Put it back as it was](media/control-put-back.webm)

- **Who is listed**: Control, an `ame` command, the AI agent and your [setup file](setup.md). A change made in GNOME's
  Settings or by an app is not in it. A long command (a menu you answered, a download) says "while it ran" instead of
  "by" it, since another program may have changed a setting meanwhile.
- **What is kept**: Amethystora's own settings and the GNOME ones Control changes, and of those only switches,
  numbers, a choice from a list, keyboard shortcuts and the apps in the dock.
- **Never kept**: a name, a folder, a picture's place, a command, a font's name or anything you typed, and no security
  setting (Security keeps its own).
- **Where, and how long**: on this computer for 90 days, at most 300 changes, in
  `~/.local/state/amethystora/settings-history.json`, which only you can read. With the history off, nothing is
  written.

How letters are drawn is one line, "Sharp → Like print", and **Put back** changes its file and the session together,
as Control's choice does.

```bash
ame setup history                 # the list, in a terminal
ame setup history put-back ID     # one change back
ame setup history forget          # delete what was kept
ame setup history off             # keep nothing more (on to start again)
```

## What is not here

Control's sidebar opens the first three:

- **Security settings** are in Amethystora Security, whose report says what each protection does and turns it on
  ([Security](security.md#see-where-you-stand)). The one exception is the AI agent's root commands and lock, which
  govern the agent rather than protect the machine.
- **Automatic updates** are switched in Updates, which shows when the next one comes ([Updates](updates.md)). The
  sidebar says whether they are on.
- **Backups**, setting one up, backing up now, the daily run and putting files back, are in Backups
  ([Backups](backups.md)).
- **GNOME's own settings**, such as displays, sound, networks and accounts, are in GNOME's Settings.

## In a terminal

`ame control` lists every setting, what it is now, and the command that changes it. Those commands take their choice
as an argument, so a script can use them too:

```bash
ame desktop layout classic
ame desktop greeting off
ame agent use opencode
ame apps aur off
```
