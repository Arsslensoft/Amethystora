# Quick settings

The menu at the right end of the top bar opens on tiles, two to a row, each saying what it knows: the Wi-Fi network
and its strength, the earbuds and their battery, the power mode and, while a paired phone is connected, the phone and
its battery (click it for the Phone app).

![Quick settings](media/quick-settings-tiles.webm) ![On a short screen](media/quick-short-screen.webm)

- **Click a tile** to switch it, and its arrow for its menu.
- **Under the tiles** are the sliders and the apps playing sound, and at the bottom Screenshot, Lock, Settings and
  Power.
- **On a screen too short for all of it** (a laptop 768 pixels high, with many tiles), the tiles and sliders scroll
  and their edges fade, while the bottom row stays in sight.

## Moving and hiding tiles

Hold a tile for half a second (or press `Menu` on it): the tiles shrink a little and each gets a round button at its
corner.

![Hold, then drag or hide](media/quick-tiles-move.webm)

- **Drag a tile** to its new place. **The button** puts it in a Hidden row, and brings it back from there.
- **Done**, `Esc` or closing the menu ends it.
- **Keyboard**: `Ctrl` and an arrow moves the tile you are on, `Delete` hides it, `Enter` brings a hidden one back.

`ame desktop quick-settings reset`, or **Quick settings tiles** in [Control](control.md), puts every tile back in its
first place and shows them all, with the theme swatches put away as at first.

## Keep the battery at 80%

On a laptop the first tile is the battery: how full it is, and when it runs out or is full. Its menu has **Keep the
battery at 80%**, so the laptop stops charging early and the battery lasts more years. It is GNOME's own charge limit,
which UPower keeps across restarts; a laptop that cannot stop charging early has no such switch.

## Each app's volume

While apps play sound, each has its own slider and mute button under the volume slider. With more than one output, a
button after the mute shows the outputs under the row: pick one, and that app's sound goes there.

![Music here, the call there](media/quick-app-output.webm)

- **It is remembered** for that app the next time it plays. **Default** follows the system's output again. The buttons
  beside "Playing now" send its sound to another output too.
- **What is making that noise?** Apps sending sound come first. A sandboxed app goes by its own name, and an app that
  only holds its sound open says **Paused**, dimmed.
- **It never listens**, so it cannot tell which is loudest, and an app sending silence counts as sending.

```bash
ame desktop quick-settings sounding off   # list them all by name instead (Which app is making sound in Control)
ame desktop quick-settings outputs off    # no output buttons (An output for each app in Control)
```

## Theme swatches

Quick settings can show a swatch for every theme under the sliders. They are put away at first; themes are always in
Control and `ame desktop theme`.

- **Show them** with `ame desktop quick-settings theme on`, or **Theme in quick settings** in [Control](control.md).
- **Tap one** to switch to that theme: the desktop and Amethystora's apps change at once, other apps the next time
  they start.
- **Put them away** with `ame desktop quick-settings theme off`, or hide them as you hide a tile.

## Send your screen to a TV

`ame desktop send-to-tv on`, or **Send to the TV** in [Control](control.md), adds a tile that opens GNOME Network
Displays. The app lists the TVs and screens it finds: pick one, then what to show.

**Nothing here has been seen working with a real TV yet.** Try your TV before the meeting.

- **The first press** says what it needs: the app is free, from Flathub, and a terminal fetches it after you press
  **Install** and say yes (`ame desktop send-to-tv setup`). Nothing runs until you press the tile.
- **It should count as a screen share**: the pill says so, the glow goes round the screen, and the [share
  guard](screen-privacy.md#share-guard) covers the windows on its list while the whole screen is shared.
- **Casting over your network**, as from a phone, should find a TV or stick if the network lets devices find each
  other. With `ame security firewall-away on`, a network you have not named home answers nothing, discovery included;
  with `ame security network-daemons on`, Avahi (which finds devices) is stopped. Either way nothing is found.
- **Miracast** (a TV reached straight over Wi-Fi Direct) is not expected to work: it needs a firewall zone that
  Amethystora does not carry or open.
- **What the app may do.** It may talk to NetworkManager, Avahi and the firewall on the system bus. It can read the
  firewall's configuration and may ask for a password to change it: **refuse a firewall prompt you did not expect**,
  since the firewall is set in [Security](security.md), not by this app.

## Tools at hand

### Pick a colour

`Super+Alt+C` holds the screen still and puts a loupe under the pointer, with the colour under it named.

![Pick a colour](media/colour-loupe.webm)

| Press | It copies |
| --- | --- |
| Click | `#9148F0` |
| `Shift`+click | `rgb(145, 72, 240)` |
| `Ctrl`+click | `hsl(266, 85%, 61%)` |
| `Esc`, a right click or the key again | Nothing, and it closes |

The colour goes on the clipboard (and its history), and your last eight are in the search: type `colour:`. Nothing of
the screen is kept once the loupe closes, and it does not open while the screen is shared.

### Mute the microphone

`Super+Alt+M` mutes the microphone for every app at once, in a call or not. While muted, **Mic off** stays in the top
bar; its menu, the key again or the microphone slider turns it back on.

A microphone you plug in meanwhile (a headset) is muted too. The [privacy dots](notifications.md#privacy-dots) list
has the same **Mute** beside the apps using the microphone.

### Share this Wi-Fi

The Wi-Fi menu has **Share this Wi-Fi** while you are on a network a phone can join with its password alone. It shows
a QR code that a guest's phone camera joins with, no password read aloud or typed.

- **The password** is read only then, may need yours to read, and goes when the menu closes.
- **Not offered** for a network that needs a user name (802.1X) or for this computer's own hotspot, and not shown
  while the screen is shared or recorded.

### Is it me or the internet?

The Wi-Fi and wired menus draw you, the router and the internet, with the line that broke in red, and say in a
sentence what it means and what to try. A network that wants you to sign in shows amber.

![Which line broke](media/net-line-broke.webm)

- **What it contacts, each time the menu opens**: one ping to your router and, while the [network connectivity
  check](what-leaves.md) is on, one lookup of that check's name at the name server you already use (encrypted if you
  chose [encrypted DNS](network-security.md#encrypted-dns)). Nothing else, and nothing while the menu is closed. It is
  listed in `ame security sends`.
- **With that check off**, no name is looked up and the drawing says less. For a connection that is not the one your
  internet goes through, only the router is asked.
- **The sentences say "may"**: a router may simply not answer pings, so a silent one is not blamed by itself, and a
  name server can fail alone while the internet answers.

`ame desktop network-check on|off`, also in [Control](control.md).
