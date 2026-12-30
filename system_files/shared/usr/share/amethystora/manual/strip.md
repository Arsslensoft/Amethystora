# The strip

What the strip does beyond [tiling](tiling.md): when a window opens by itself, and how to find your way along many of
them. Each is a switch in Control (**Desktop › The strip**) and in a terminal, and works in the tiling layout.

```bash
ame desktop strip                 # every one, and whether it is on
ame desktop strip typing off      # one of them off, or on
```

## No window steals your typing

A window you did not ask for, opening while you type, takes its place on the strip, but the strip stays still and the
keyboard stays with you. The pill says **Software update is waiting**, with **Show** to go there.

![Your typing stays yours](media/strip-typing.webm)

- **It counts as typing** for a second and a half after your last key or click. The desktop knows only when that was,
  never which key.
- **Windows you asked for come forward as before**: from the dock, search, the app grid, a shortcut, a link you clicked, the
  app you are in, or a program you ran in the terminal. So does the list of screens and windows an app opens when you share.
- **It stops careless apps, not hostile ones**: an app can claim to have been asked for.

```bash
ame desktop strip typing on       # on as shipped; off, every new window takes the keyboard
```

## Each app opens at its own width

Give an app's window the same width twice, with **Super+R**, the width keys or by dragging its edge, and the pill asks
once: **Open Terminal this wide?** Choose **Remember**, and its new windows open at that share of the screen.

![A width remembered](media/strip-width.webm)

It becomes a window rule, which **Tiling settings › Window rules** changes or deletes. Only the app and the width are
counted, never what is in the window.

```bash
ame desktop strip widths off      # on as shipped; off, nothing is counted and nothing asked
```

## The far end folds away

Windows you have not used for 4 hours fold into one stack at the far end, as **Super+I** stacks windows. Nothing closes:
click one, or move onto it with the keys, and they open out again in their order, each at its width.

![Old windows fold into a stack](media/strip-fold.webm)

Only a strip wider than the screen folds, only two columns or more, and never the window you are in. When each was last
used is kept in memory only.

```bash
ame desktop strip fold on         # offered, off as shipped
gsettings set org.gnome.shell.extensions.amethystora-ui.tiling fold-after-minutes 120   # after 2 hours instead
```

## Back to where you were

A link, a notification or a file from a chat can glide the strip to a window far away. **Super+Alt+Backspace**, or **Back
to Text Editor** in the pill, glides it back to the place you left. Press the key again to return.

![There and back](media/strip-back.webm)

It is offered for a minute, and remembered in memory only. Moving along the strip yourself, clicking a window you can
see, and choosing one in the overview are not jumps.

```bash
ame desktop strip back off        # on as shipped
```

## Pairs stay together

Link a document and its notes, and coming back to either brings both into view. Open the window menu (**Alt+Space**, or a
right click on a title bar) on the left one and choose **Pair with the window on the right**.

![Two windows as a pair](media/strip-pair.webm)

- **Super+R** steps the one you are in through its widths and gives the other the rest.
- The tiling's live switcher (once you give it a key in Tiling settings) lists the two once.
- They stay two windows, not tabs. **Unpair**, moving one to another workspace or screen, or logging out ends the pair.

```bash
ame desktop strip pairs on        # offered, off as shipped
```

## The whole strip at once

Press **Super+Alt+W**, or pinch four fingers together on the touchpad, and the strip zooms out until all of it fits on
the screen.

![Every window at once](media/strip-whole.webm)

| Do this | And |
| --- | --- |
| **Click** a window | Go to it at full size |
| **Type** | Find one by its app or title; **Enter** goes to the first found |
| **Arrow keys** | Move the choice |
| **Escape**, **Super+Alt+W**, a click beside the windows, or four fingers spread apart | Go back to where you were |

Windows near yours are live; those further along show how they looked, and come alive when you point at them. Nothing of
it runs while it is closed, and what you typed is forgotten.

```bash
ame desktop strip whole off       # on as shipped
```

## The wallpaper follows the strip

As the strip glides, the wallpaper moves a little the same way, at most three hundredths of the screen each way, so the
windows seem to pass over a place.

![The windows pass over a place](media/strip-drift.webm)

It is drawn slightly larger so that its edges never show, and stays still with **Reduce motion** on (or GNOME's
animations off), in power saver, and for a strip that fits on the screen.

```bash
ame desktop strip drift on        # offered, off as shipped
```

## Carry it along the strip

To drop a file into a chat window three windows along, hold it still at the left or right side of the screen: the strip
drifts that way. Move away from the side when the chat window is in view, and drop it.

![A file carried along](media/strip-carry.webm)

The top corners are left out, since the left one opens the overview, and so is a side with another screen beyond it.

```bash
ame desktop strip carry off       # on as shipped
```

## Rest what you're not looking at

On battery, an app you choose is paused once all its windows have been off the screen for five minutes, and uses no
processor at all. It carries on the moment you come back to it. On mains, nothing rests.

![An app rests off the screen](media/strip-rest.webm)

Choose an app in the window menu (**Alt+Space**) with **Rest this app while off the screen**.

**A paused app shows no new messages or notifications until you go back to it**: choose only apps you can miss for a
while.

- **It wakes** when the strip glides towards it, and from the dock, Alt+Tab, the overview, a search (for an app that
  answers searches), or opening the notifications.
- **It never rests** while it plays sound, holds back a log-out or a sleep (a download, a backup), or while the
  microphone or camera is in use or the screen is shared or recorded.
- **Nor when it shares its place** with another app's window or with programs of their own, such as a terminal's
  commands, or when it cannot be told what is keeping the computer awake.

If the desktop crashes while an app rests, it is resumed when the desktop starts again.

```bash
ame desktop strip rest on         # offered, off as shipped
```
