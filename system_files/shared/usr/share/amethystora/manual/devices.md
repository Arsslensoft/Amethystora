# Devices

Most printers, keyboards, controllers, sound cards and tablets work as they are plugged in. This page covers the few
that need a step from you.

## Printers and scanners

Most printers are found on the network and just work, without a driver. Drivers for HP printers and many Brother and
older laser printers are included for the rest. Add a printer in **Settings → Printers**.

## Keyboards, mice and security keys

- **Gaming mice:** the service that configures them is included; install **Piper** from Bazaar to change buttons,
  lighting and resolution. Piper works from an administrator's account.
- **Remapping keys:** `ame security input-remapper` turns on Input Remapper
  ([Security](devices-security.md#key-remapping) explains why it starts off).
- **FIDO2 security keys** can replace your password: [Security](logins.md#security-keys).

### Keyboard configurators

VIA, Vial, Keychron Launcher, ZSA's Oryx and Keymapp, Wootility, Solaar and lighting apps such as OpenRGB reach a
keyboard for whoever is at the machine through its configuration channel, never the one its keys are typed on, whoever
made it: what a configurator reads is every key typed. A keyboard that offers configuration only on the interface it
types on (some Bluetooth ones) is no longer reachable by those apps without root. To configure one anyway, give it to
whoever is at the machine with its vendor ID from `lsusb`, then plug it in again:

```bash
echo 'KERNEL=="hidraw*", ATTRS{idVendor}=="1234", TAG+="uaccess"' | sudo tee /etc/udev/rules.d/72-zz-keyboard.rules
```

## Game controllers

Xbox, PlayStation, Nintendo and Steam controllers work over a USB cable or Bluetooth as soon as they are connected. Xbox
controllers over Bluetooth get rumble, their battery level and the right button mappings from xpadneo, which is in the
image.

### Microsoft's wireless adapter

The adapter for Xbox controllers, and the one some laptops have built in, needs Microsoft's firmware, which the image
may not pass on. This downloads it from Microsoft, checks it against the checksum Amethystora pins, and points the
kernel at it from the next restart:

```bash
ame apps xbox-adapter on
```

- The firmware is subject to Microsoft's terms of use.
- The adapter is a MediaTek MT7612U chip, so Linux's Wi-Fi driver for that chip is kept from loading while it is on: a
  USB Wi-Fi stick with the same chip (the Netgear A6210 and many AC1200 sticks) stops working until
  `ame apps xbox-adapter off`.
- A [sealed image](streams.md#sealed-images) cannot take firmware from outside the image, so there the adapter cannot be
  set up; controllers still work over Bluetooth or a cable.

## Sound cards

USB sound cards and audio interfaces work as they are plugged in. FireWire ones need FireWire, which is blocked, since a
FireWire device can read and write the machine's memory by itself: `ame security firewire off` lets it load, for
FireWire sound cards, DV cameras and disks, and `on` blocks it again ([Switches](security-switches.md#switches)). The
Neutron HiFi DAC V1's own settings app reaches it for whoever is at the machine.

## Drawing tablets

Most drawing tablets work as soon as they are plugged in, and GNOME's Settings has a page for one once it is. For a
tablet the kernel's drivers handle badly (often Huion, XP-Pen and Gaomon), or to set every tablet up the same way, use
OpenTabletDriver:

```bash
ame apps opentabletdriver on
```

### What it changes

- It installs OpenTabletDriver from Flathub, copies its device rules into `/etc` from the release Amethystora pins
  (checked against that release's checksum), and starts its driver at each login.
- It turns off the kernel's own tablet drivers, which would take the tablet first, so restart if the tablet was plugged
  in.
- It moves the pointer through `/dev/uinput`, which the image keeps from apps, so it gives that back to whoever sits at
  the machine ([Switches](security-switches.md#switches), `ame security virtual-input`).

Set the pen's pressure, its buttons and the part of the screen the tablet covers in **OpenTabletDriver**, in the app
grid. `ame apps opentabletdriver off` takes it all away, and the kernel's drivers come back after a restart. The
**Drawing tablets** switch on [Control](control.md)'s **Apps** page does either in a terminal.

## Lab devices

Debug probes, USB serial adapters and logic analysers belong to root until you say otherwise, so a flashing tool or a
debugger from Flathub, or one you installed yourself, says *permission denied* on them. One command gives them to you,
the person at the machine:

```bash
ame system lab-devices list   # which of the devices plugged in now it covers
ame system lab-devices on     # says what it gives, asks, and copies its rules into /etc
ame system lab-devices off
```

- It covers ST-LINK, J-Link, DAPLink, Black Magic and Raspberry Pi probes, the USB port of ESP32 chips, FTDI, CP210x,
  CH340 and PL2303 serial adapters, Arduino Uno and Leonardo boards, Saleae and sigrok logic analysers, and the Flipper
  Zero, Proxmark3, ChameleonUltra and Bus Pirate 5. Each is given by its vendor and product (the Flipper's with its maker's
  name), to you and to the apps that may reach devices, never to every account or over SSH.
- A debug probe reads and writes the memory of the board it is connected to, firmware included. A serial adapter is a
  modem's too: a program of yours that opens one can talk to whatever is on its other end. That is why it is a choice.
- A Flipper in its update or repair mode shows a number every chip of its maker shares, so it is not covered. To the
  USB guard (`ame security usb`) a device in its update mode is a new device: allow it when it asks.
- Radios (RTL-SDR, HackRF, Airspy, bladeRF, SDRplay) and many analysers need nothing: the system already gives them to
  you. Keyboards are never given this way, whatever chip they are built on.
- The same switch is **Lab devices** on [Control](control.md)'s **System** page. A device already plugged in may need to be
  plugged in again. Security's report says when it is on.

## Cameras

Virtual cameras (OBS's, for instance) work without anything to install, through the loopback module built into the
image.

## Hello, anything you plug in

The first time a **drawing tablet**, a **game controller** or a **camera** is plugged in, one card appears at the top right
and offers the one thing it needs:

- A tablet: which screen it draws on (when you have more than one), and **Pen buttons…**, which opens Settings where the pen's
  buttons are set.
- A controller: its battery, and **Test the buttons**, which shows the last button you pressed while the card is open.
- A camera: **Mirror**, a small window with you in it, the one a call's card offers. The camera is on only while it shows.

The card is there for thirty seconds, or until you press **Done**; pulling the device out takes it away. It comes **once for
each device**: plug the same tablet in again and there is no card. For that the computer counts, in
`~/.local/state/amethystora/tally.json` (the one counter file, readable by you alone), the maker's two numbers of each device
(never its name or serial): which models of tablet, controller and camera were plugged in. `ame desktop pill plugged forget`
forgets them all, and each device gets its card again. Nothing is said during a call, a recording, Focus or quiet
hours, and then the device still counts as new next time. udev tells the desktop a device arrived: nothing looks for devices
on a timer.

A Bluetooth controller or tablet is known by the numbers its Bluetooth connection gives it, the same ones.

Turn it off with `ame desktop pill plugged off` (or Control, **Top bar**, **Hello, anything you plug in**).
