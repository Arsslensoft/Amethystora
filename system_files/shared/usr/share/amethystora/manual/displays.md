# Docks and displays

Docks and screens mostly work as they are plugged in. DisplayLink docks need the image's key enrolled, and external
screens' brightness is a switch you turn on.

## DisplayLink docks

They work with the driver built into the image, whose manager starts when the dock is plugged in and stops when it is
unplugged. A dock whose video comes over USB-C's DisplayPort has no DisplayLink device in `lsusb` (vendor `17e9`) and
needs none of this.

![Plug in a dock](media/dock-screens.webm)

### When the dock stays dark

With Secure Boot on, the dock stays dark until the image's key is enrolled ([Secure Boot](hardware.md#secure-boot)).
When the driver cannot load, a notification says so as the dock arrives, once for each state the machine is in, and
`ame system drivers` keeps saying it:

- **Secure Boot on:** it offers to enroll the key, which asks first and takes a restart through the blue screen.
- **Secure Boot off:** enrolling cannot help, since kernel lockdown refuses the driver, so it offers `ame security
  lockdown off`. Turning Secure Boot on and enrolling is the choice that keeps lockdown.

## The right size on every screen

The first time a screen is connected, the size of its text is picked from its physical size and its kind (a laptop's
own panel, a desk monitor, a TV across the room). One card appears on that screen: **Text this size?**

![Pick a size, and it stays](media/screen-text-size.webm)

- **Smaller** and **Larger** show the next size at once. **Keep** remembers it for that screen. Leave the card alone
  for a minute and it goes, keeping the size shown.
- **Plug the same screen in again**, on this computer or at another desk, and it comes back at the size you kept, with
  no question.
- **No card** for a screen that is already the right size, nor for those connected when you log in: both are
  remembered as they are. If you change a screen's size in Settings, that is what is remembered.
- **A TV that does not say its size** (many say only a ratio) takes the size GNOME itself would pick, and the same
  card.
- **When no other size fits** beside the other screens (a grid of four, say), the card says so and nothing changes;
  Settings still can.
- **GNOME's own display file is left alone**: the size is put on again each time the screen is plugged in, and nothing
  changes while GNOME's own countdown waits for an answer (after a change in Settings).

Only a short hash of each screen, its size and the day it was last seen are kept, in
`~/.local/state/amethystora/screens.json`, for the 64 screens seen last. Turning it off forgets them.

```bash
ame desktop screen-sizes on|off
```

## Thunderbolt docks and devices

They read and write memory by themselves unless the IOMMU keeps each to what it was given. The
[security report](security.md#see-where-you-stand)'s **DMA protection** check says whether this machine's does, and
`ame security kernel-args iommu.strict=1 on` turns it on where the firmware has VT-d or AMD-Vi.

## External screens' brightness

With **Brightness of external screens** on, each external screen gets a slider in quick settings, after the brightness
slider, named as the Displays settings name it. On a laptop the brightness keys move them with the built-in screen.

![A slider for each screen](media/screen-brightness.webm)

It works with screens that speak DDC/CI: most made in the last ten years, unless it is turned off in the screen's own
menu. With it on, `ddcutil` can set them from the command line too.

### Turning it on

It is off, and turning it on asks for an administrator's password. It is also in Control, under System.

```bash
ame desktop screen-brightness on
ame desktop screen-brightness off
```

It gives the person at the machine the i2c buses of the graphics card's display connectors, which `ddcutil` talks to
the screens on. **Such a bus can also reach other chips of the card**, so it is a grant the machine's owner makes, and
the [security report](security.md#see-where-you-stand) lists it while it is on.

A screen's brightness is read when quick settings opens and set when a slider moves; nothing runs otherwise.
