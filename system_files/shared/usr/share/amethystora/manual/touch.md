# Touch and pen

For a computer you touch or draw on, Control's **Desktop** page has a **Touch and pen** group, and `ame desktop touch`
alone shows how each is set. Both are off until you choose them.

## Touch mode

The desktop sized for a fingertip: a top bar 12 px taller with larger text, the dock's icons up to 64 px, and menu rows
at least 44 px high. **Today from the right edge** opens the calendar menu with a swipe in from that edge, where there
is a handle. Apps keep their own sizes.

![Touch mode](media/touch-mode.webm)

- `ame desktop touch mode follow` turns it on while the computer is folded into a tablet, told by the hinge's tablet
  switch or, where there is none, by a touch screen with no mouse or touchpad. GNOME's on-screen keyboard follows the
  same signal by itself.
- `ame desktop touch mode on` keeps it on; `off` turns it off.

While it is chosen, quick settings has a **Touch mode** tile. Some hinges report the wrong thing: a click on the tile
changes it until the hinge next moves (or you log out), without changing your choice.

## The pen ring

Six tools at the pen's tip, each run where the ring was opened. `Super+Ctrl+P` opens it, once you turn it on. Move the
pen toward a tool to light it, then touch the screen, or carry on past the ring's edge. A touch in the middle, `Escape`
or a click outside closes it.

![The pen ring](media/pen-ring.webm)

| Tool | Does |
| --- | --- |
| **Scribble** | Draws on the screen, where present mode offers it |
| **Area** | A screenshot of an area |
| **Note** | A quick note into Notes |
| **Text** | Copies the text in an area, with Gradia |
| **Right click** and **Back** | A click of a mouse's right button, or of its back button |

```bash
ame desktop touch pen-ring ring    # strip shows a column at the screen's edge instead; off turns them off
ame desktop touch pen-tools area note text right-click back   # the tools and their order, from the top, clockwise
```

### The pen's button

The pen's side button opens the tools once it sends that shortcut. `ame desktop touch pen-button on` sets it up and says
which pens it set, and `ame desktop touch pen-button off` gives back what each button did, where the button still does
what it set.

- **It covers** each pen whose settings GNOME has or that has touched the tools, and pens without a serial number of
  their own on the tablets attached now.
- **A pen with a serial number of its own** (most Wacom pens) is known only once it has been used: open the tools with
  `Super+Ctrl+P`, touch them with the pen and run the command again. Or choose `Super+Ctrl+P` for its button in
  Settings, under **Wacom Tablet**.
