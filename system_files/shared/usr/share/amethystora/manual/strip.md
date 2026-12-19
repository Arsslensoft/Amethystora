# The strip

The ways of the strip that came after the tiling itself: what happens when a window opens by itself, and how to find
your way along a long strip. Each is a switch in Control (**Desktop › The strip**) and in a terminal:

```bash
ame desktop strip                 # every one, and whether it is on
ame desktop strip typing off      # one of them off, or on
```

They work in the tiling layout; in the classic layout they wait until it is back. The tiling itself is on its own
page, [Tiling](tiling.md).

## No window steals your typing

A window you did not ask for, opening while you type, used to take the keyboard and the rest of your sentence with
it. Now, while you have used the keyboard or the mouse in the last second and a half, such a window takes its place
on the strip as any new window does, right of yours, but the strip stays still and the keyboard stays with you. The
pill says **Software update is waiting**, with **Show**, which takes you there; so does moving along the strip.

Windows you asked for come forward as before: one opened from the dock, search, the app grid, a shortcut of your own or a launch of yours,
one from a link you clicked in another app, a new window or a dialog of the app you are in, and a window started from
the window you are in, such as a program you ran in the terminal.

The desktop cannot tell typing from clicking without reading your keys, which it never does: it knows only the time
of your last key or click. This stops careless apps, not hostile ones: an app can claim to have been asked for.

```bash
ame desktop strip typing on       # on as shipped; off, every new window takes the keyboard
```

## Each app opens at its own width

A terminal may want a third of the screen and a browser two thirds. When you give an app's window the same width twice,
with **Super+R**, the width keys or by dragging its edge, on the same day or another, the pill asks once: **Open Terminal
this wide?** with **Remember**. Remembered, the app's new windows open at that width, as a share of the
screen.

What you remember is a window rule like the ones you can write yourself: **Tiling settings › Window rules** shows it,
and changes or deletes it. Each app is asked only once. What is counted is the app and the width, never what is in
the window.

```bash
ame desktop strip widths off      # on as shipped; off, nothing is counted and nothing asked
```

## The far end folds away

By afternoon a strip can hold ten windows, and the ones from this morning sit between you and everything else. With
this on, the windows you have not used for 4 hours fold into one stack at the far end of the strip, as **Super+I**
stacks windows. Nothing closes. Click any of them, or move onto one with the keys, and they all open out again in the
order they had, each at its width.

It folds only a strip wider than the screen, and only two columns or more; the window you are in never folds. When
each window was last used is kept in memory only.

```bash
ame desktop strip fold on         # offered, off as shipped
gsettings set org.gnome.shell.extensions.amethystora-ui.tiling fold-after-minutes 120   # after 2 hours instead
```

## Back to where you were

A link in your report raises the browser five windows along, and the strip glides all the way there. When another app
makes the strip jump like that (a link, a notification, a file opened from a chat) to a window that was off the screen,
the pill offers **Back to Text Editor** for a minute, and **Super+Alt+Backspace** does the same: the strip goes back to
the window and the place you left. Press the key again to return.

Moving along the strip with its keys, clicking a window you can see, and choosing one in the overview are not jumps.
The window you came from is remembered in memory only, for that minute.

```bash
ame desktop strip back off        # on as shipped
```

## Pairs stay together

A document and its notes sit side by side, but coming back to the notes from far along the strip scrolls just far
enough to show them, and the document goes off the screen. With this on, open the window menu (**Alt+Space**, or a
right click on a title bar) on the left one of two neighbours and choose **Pair with the window on the right**. From
then on, focusing either glides the strip until both are in view, **Super+R** steps the one you are in through its
widths and gives the other the rest, and the tiling's live switcher (once you give it a key in Tiling settings)
lists the two once.

They stay two windows side by side, not tabs. **Unpair** in the same menu makes them ordinary again, and so does
taking one of them to another workspace or screen. A pair lasts until you log out.

```bash
ame desktop strip pairs on        # offered, off as shipped
```

## The whole strip at once

With eight windows on the strip you see two at a time and keep the rest in your head. Press **Super+Alt+W**, or pinch
four fingers together on the touchpad, and the strip zooms out until all of it fits on the screen, in its order, over
your wallpaper. The windows near the one you were in are live; those further along show how they looked when you opened
the view, and come alive when you point at them.

- **Click** a window to go to it at full size.
- **Type** to find one by its app or its title: the others fade, and **Enter** goes to the first found.
- The **arrow keys** move the choice; **Escape**, **Super+Alt+W** again, a click beside the windows, or four fingers
  spread apart go back to where you were.

Nothing of it runs while it is closed. While it is open, the live windows' apps keep drawing, as they do in the overview.
What you type into the find box is forgotten when the view closes.

```bash
ame desktop strip whole off       # on as shipped
```

## The wallpaper follows the strip

When the strip glides, the wallpaper stands still, and a long strip can feel like a conveyor belt. With this on, the
wallpaper moves a little the same way as the strip, at most three hundredths of the screen each way between the
strip's two ends, so the windows seem to pass over a place. The wallpaper is drawn a little larger meanwhile, so that its
edges never show. A strip that fits on the screen leaves it where it is.

It stays still with **Reduce motion** on (or GNOME's animations off) and while the power saver is on.

```bash
ame desktop strip drift on        # offered, off as shipped
```

## Carry it along the strip

You want to drop a file from Files into a chat window three windows along. Drag the file, hold it still at the left
or right side of the screen for a moment, and the strip drifts that way, as it does when you drag a window. Move away
from the side when the chat window is in view and drop the file in it.

The top corners are left out, so that dragging to the top left corner still opens the overview, and so is a side with
another screen beyond it, which the pointer only passes through.

```bash
ame desktop strip carry off       # on as shipped
```

## Rest what you're not looking at

A chat app far along the strip keeps working all afternoon, and on battery that costs you. With this on, choose the apps
that may rest: open the window menu (**Alt+Space**) on one of their windows and tick **Rest this app while off the
screen**. On battery, once every window of a chosen app has been off the screen for five minutes (scrolled away,
minimized, or on another workspace), the app is paused: it uses no processor at all. It carries on the moment you come
back to it: the strip gliding towards one of its windows, a click in the dock, Alt+Tab, the overview, a search (for an app
that answers searches), or opening the notifications. On mains, nothing rests.

**A paused app shows no new messages or notifications until you go back to it**: choose only apps you can miss for a
while. An app never rests while it plays sound or its media player says it is playing, nor while it holds back a log-out or a
sleep (a download, a backup), nor while the microphone or the camera is in use or the screen is shared or recorded, nor
when it shares its place with another app's window or with programs running of their own (an app another app started,
a terminal's commands, a download), nor when anything that keeps the computer awake cannot be told whose it is. If the desktop crashes while an app
rests, it is resumed when the desktop starts again.

```bash
ame desktop strip rest on         # offered, off as shipped
```
