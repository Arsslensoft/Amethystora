# Tiling windows

The desktop arranges the windows for you. Each workspace is a strip of windows side by side at full height, and
the strip can be wider than the screen.

### The strip

A new window opens to the right of the one you are on, and windows never overlap. The strip scrolls to keep the focused
window in view, marked by a frame. The others are still open, just off the edge: `Super+Left` scrolls back to them.

![Scroll along the strip](media/tiling-strip.webm)

### With the pointer and the touchpad

- **Screen edges**: push the pointer against the left or right edge to see what is beyond it, and click a window there
  to go to it.
- **Three fingers**: sideways slides the strip, up opens the overview, and down shows the workspaces you have been on,
  as a pile of cards.
- **Drag a window** by its title bar and drop it where you want it; a screen edge shows where it will go first. The
  mouse wheel moves along the strip while you hold it.
- A window you resize by its edge onto another screen floats.

### The keys

The keys follow one pattern: `Super` and an arrow moves to another window, add `Ctrl` and the window moves instead,
add `Shift` and you go to another monitor.

## Moving around

| Key | Does |
| --- | --- |
| `Super+Left` / `Super+Right` | The window to the left / right |
| `Super+Up` / `Super+Down` | The window above / below, when windows share a column |
| `Super+Home` / `Super+End` | The first / last window on the workspace |
| `Super+[` / `Super+]` | Slide the strip; the window most in view is the one you land on when you let go of `Super` |
| `Super+Page Up` / `Super+Page Down` | The previous / next workspace, shown as cards in a row |
| `Super+Alt+Left` / `Right` / `Up` / `Down` | Swap this monitor's workspace with the one the monitor in that direction shows |
| `Ctrl+Alt+Shift` and an arrow | Move this monitor's workspace to the monitor in that direction |
| `Super+Shift` and an arrow | The monitor in that direction |

## Several monitors

Each monitor shows a workspace of its own, and a workspace is on one monitor at a time. The monitor the pointer is on is
the one you work on: move the pointer there and its workspace is the current one, with no animation.

![The pointer picks the monitor](media/tiling-monitors.webm)

**If typing stops whenever the pointer drifts onto another monitor**, turn off **The screen the pointer goes to gets the
keyboard** under **Several screens** in the [tiling settings](#tiling-settings). The keyboard then stays where you
type until you click on another monitor or go to it with a key. That first click only chooses the monitor and the window
under it; the next one is the app's.

### Choosing workspaces across monitors

- **`Super+Page Up` and `Super+Page Down`** go through this monitor's workspaces and the empty ones, and the one you
  choose stays on this monitor.
- **Chosen another way** (`Super` and a number, the top bar, an app's window), a workspace comes up on the monitor it
  was last on, and the pointer goes there. When no monitor showed it, the monitors slide to it as GNOME's do.
- **Swapping or moving** a workspace between monitors needs one workspace more than you have monitors.
- **Dynamic workspaces** (Settings, Multitasking) keep one more than you have monitors, and any a monitor shows, even
  empty.
- **Unplug the monitor you are on** and the others' most recent workspace becomes the current one. Plugged back in, it
  shows the workspace it had, if that is still there.

### A top bar and a dock on every monitor

Both start on the main monitor only. These, or Control, put them on every other monitor too:

```bash
ame desktop top-bar screens on    # ame desktop top-bar screens off takes the other bars away
ame desktop dock screens every
```

- **The bar there** has the clock and the workspaces, the one that monitor shows lit. The tray, quick settings and the
  menus stay on the main monitor's bar.
- **Click a workspace** to show it on that monitor; one another monitor shows swaps places with it. Drop a window from
  the overview on a workspace to send it there.
- **`Super+Ctrl+B`** hides the bar on the monitor showing that workspace.
- **In the classic layout**, where the other monitors keep their windows on every workspace, their bars show the clock
  alone.

## Arranging

![Move a window along the strip](media/tiling-move-window.webm)

| Key | Does |
| --- | --- |
| `Super+Ctrl+Left` / `Super+Ctrl+Right` | Move the window, with the whole column it is in, left / right along the strip |
| `Super+Ctrl+Up` / `Super+Ctrl+Down` | Move it up / down in its column |
| `Super+I` | Pull the window on the right into this column, below this one |
| `Super+O` | Push the bottom window of this column out into a column of its own |
| `Super+Shift+O` | Push this window out into a column of its own |
| `Super+Ctrl+Page Up` / `Page Down` | Move it to the previous / next workspace |
| `Super+Shift+Ctrl` and an arrow | Move it to the monitor in that direction |
| `Super+T`, keep `Super` held | Carry the window along as you move around, and drop it where you let go |

## Sizing

![Step the width](media/tiling-width-steps.webm)

| Key | Does |
| --- | --- |
| `Super+R` | Step the width through 38%, 50% and 62% of the screen less its margins (`Super+Alt+R` steps back) |
| `Super+Shift+R` | The same for the height of a window in a column (`Super+Alt+Shift+R` steps back) |
| `Super` and `+` / `-` | Widen / narrow the window a step; with `Shift` as well, its height |
| `Super+F` | Fill the width of the screen, and back; maximising a window does the same |
| `Super+C` | Centre the window on the screen |
| `Super+Shift+C` | Where the strip scrolls a focused window to: just into view, the centre or the edge |
| `Super+Shift+W` | Where new windows open: to the right, to the left, or below this one |

## Floating windows

`Super+Ctrl+Escape` lifts the focused window out of the strip so that it floats above it, and puts it back. Every
window's menu, a dialog's too, has the same as **Float above the strip**. Dialogs float on their own.

![Lift a window out of the strip](media/tiling-float.webm)

- `Super+Alt+Escape` hides every window floated that way at once, and brings them back.
- A window you put on every workspace (**Always on Visible Workspace** in its menu) leaves the strip and stays where it
  is.

## And the rest

| Key | Does |
| --- | --- |
| `Super+N` | A new window of the app you are in |
| `Super+Ctrl+B` | Hide or show the top bar on this workspace |

## Tiling settings

**Tiling settings** on [Control](control.md)'s **Desktop** page, or `ame desktop tiling-settings`, opens the
tiling's settings window. Every change applies at once.

| Page | What you set there |
| --- | --- |
| **Windows** | The gap between tiled windows, the frame, where new windows open (and the places `Super+Shift+W` goes through), how a workspace scrolls to a window, the widths of `Super+R` and heights of `Super+Shift+R` (shares like `38%, 50%, 62%`, or widths like `800px`), the width of `Super+F`, and whether maximising fills the width or the whole screen |
| **Motion** | How long a window glides, the speed of `Super+[` and `Super+]`, the map of the strip and the darkening of other windows while you move around, the touchpad's swipes (fingers, speed, friction), the two icons in the top bar, the size of windows in `Alt+Tab`, and the screen edges: show the window beyond, go to it on a click, or after the pointer stays there |
| **Workspaces** | A picture for every workspace in place of the theme's wallpaper (or none, only each workspace's colour), and for each workspace a name, a picture, a colour and a folder |
| **Keyboard** | Every shortcut, including those left unbound |
| **Window rules** | What a window does as it opens, picked by its class or title |

- **Off as the desktop comes**, under Motion: the workspace's name in the top bar (a click opens the overview, the other
  button renames it), a line under the top bar marking where the window is in the strip, and an overview with only the
  floating windows or without them.
- **A workspace's colour** frames its card while you go through the workspaces, and apps started while it is shown start
  in its **folder**.
- **To change a shortcut**, click it and press the new keys; the first time, allow GNOME's question. A shortcut another
  one also uses is marked.
- **Left unbound**: the next window, the n-th column, the window above or else the previous workspace, centring both
  ways, closing, and a switcher through the windows used last, each drawn where its strip would show it.
- **A window rule** makes a window float, open at a width, or open on a workspace, once or every time. `/a pattern/`
  matches part of a name, and `*` any window no other rule picks.

`gsettings` changes them too: the settings are in `org.gnome.shell.extensions.amethystora-ui.tiling`, and the
shortcuts in `org.gnome.shell.extensions.amethystora-ui.tiling.keybindings`, which [the setup file](setup.md) keeps.

## Classic windows

For windows that float and overlap, as on most desktops, switch to the [classic layout](classic-layout.md):

```bash
ame desktop layout classic   # ame desktop layout tiling brings the strip back
```

It turns the tiling off, and updates leave it off. A notification at your first login offers the same choice, and
[Control](control.md)'s **Desktop** page has it any time, as **Window layout**.

Windows open where GNOME puts them, and you drag them by the title bar.

| Key | Does |
| --- | --- |
| `Super+Up` / `Super+Down` | Maximise / restore |
| `Super+Left` / `Super+Right` | Put the window on that half of the screen |
| `Super+Shift+Left` / `Super+Shift+Right` | Move it to the next monitor |
