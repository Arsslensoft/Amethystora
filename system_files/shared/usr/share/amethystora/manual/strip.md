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

Windows you asked for come forward as before: one opened from the dock, search, the app grid or a launch of yours,
one from a link you clicked in another app, a new window or a dialog of the app you are in, and a window started from
the window you are in, such as a program you ran in the terminal.

The desktop cannot tell typing from clicking without reading your keys, which it never does: it knows only the time
of your last key or click.

```bash
ame desktop strip typing on       # on as shipped; off, every new window takes the keyboard
```
