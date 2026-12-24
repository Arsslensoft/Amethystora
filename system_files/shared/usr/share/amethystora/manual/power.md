# Power you can see

Why is the fan loud, and why did the battery go so fast? On a laptop, the battery tile's menu opens on the answer:

- **The battery now**: how full it is, when it will be empty or full, the watts it gives or takes, and when it was
  unplugged.
- **The apps that used the most** since it was last plugged in or out. This is an estimate from processor time, and
  the menu says so: the screen and graphics are not counted, nor an app that came and went in between.
- **Its health**: how much it holds against when it was new, and how many times it has been charged, when the battery
  says.

Nothing is measured while the menu is closed but one look when you log in and each time you plug in or unplug.

```bash
ame desktop power battery on|off
ame desktop power busy on|off
ame desktop power devices on|off
ame desktop power flat on|off
ame desktop power sleep on|off
ame desktop power charge on|off
```

Each is also in [Control](control.md).

## A busy app

When the processor has been at 70% or more for two minutes, a chip beside the meters names the app that kept it busy,
such as **Firefox is busy**.

![A busy app](media/busy-app-chip.webm)

- **Click it** for **Show it**, **Not now** and **Quit Firefox**, which asks the app to quit as its own menu would.
- **It is said** once per app per hour, never while a window is fullscreen in front (a game), and goes when the
  processor calms down.
- **It still reads the processor** with the processor's meter off the bar.

## Your devices' batteries

The same menu lists, under **This computer**, every device that says how full it is: a wireless mouse or keyboard,
headphones, a game controller, a pen, your paired [phone](wireless.md#phones).

- A row says **charge it soon** under 20%, and a notice says once when a device is at 15% or less (again only after it
  has been charged).
- On a computer without a battery of its own, the tile shows as **Batteries** while such a device is there, naming the
  emptiest.

It is what UPower already knows, followed as UPower says it changes: nothing is asked on a timer.

## A flat battery

At 3% the laptop does not simply die. A card says **Closing safely in 60 seconds**, the pill shows the charge in red,
and the computer powers off when the time is up or at **Close now**.

![Closed safely, apps kept](media/flat-battery.webm)

**It cannot save an app's work for you**: the 60 seconds are yours. Which apps were open and where is kept at once,
and at the next start the pill offers **Reopen your apps**.

- **Not yet** (`Super+Shift+N` while the card shows, since the card takes no typing) holds it until the charge falls
  further. Plugging in ends it.
- **It closes rather than hibernates**, since [kernel lockdown](security.md) refuses hibernation.
- **If an app holds the logout**, GNOME's dialog names it and asks; if you then go on, what was kept stays only until
  you plug in.
- **Below 2%** the system closes by itself, also while the screen is locked. A lock on battery keeps the same list,
  and the unlock takes it away.
- **Only app names and window places are kept**, never a title, a file or a page. A call or a recording keeps its
  place in the pill, with this one listed in its card.

## What happened while it slept

Open the lid to a much emptier battery and a notice says how much went, how many times the computer woke by itself and
when, and what fired before the wake that was yours, which may not be the whole story.

![What woke it, stopped](media/sleep-woken.webm)

- **Stop it waking the computer**, offered for a USB or Bluetooth device or a network card, keeps that device from
  waking it, after an administrator's password. A mouse or keyboard kept from waking it needs the power button or the
  lid.
- **Undo**, `ame system wake-device on ID`, or the entry in [Control](control.md) under System puts it back
  (`ame system wake-device` lists them).
- **What it cannot tell**, it says it did not say why, never that nothing woke it. It never names the key or mouse
  that woke it for you, a USB hub or a controller, and times need an administrator's account.
- **Unusual** is 10 points gone or more, faster than 1.5 points an hour, over at least half an hour's sleep; nothing
  is read unless it is. Each device is said once, and a loss with nothing to name once a day.
- **What is kept** is a salted checksum of what was said, in `~/.local/state/amethystora/sleep-report.json`: no name,
  ID or address of anything.

## Charged by the time you leave

A battery that sits full all night wears faster. With this on, a laptop plugged in for the night **waits at its charge
limit and finishes 75 minutes before you usually leave**. Off until you turn it on.

![Held, then full by morning](media/charge-by-leaving.webm)

The pill says **Held at 80%** and when it will be full. **Full now, just this once** in its card charges it now, until
you next unplug.

- **How it learns.** Each time you unplug after a night on mains it keeps the minute of the day and whether it was a
  weekend (the last thirty, nothing else: no date, no place), **sealed in your [Vault](vault.md)** under its own key
  in `~/.local/state/amethystora/charge-pattern.avs`. It needs three of a kind. An earlier event in your calendar (its
  start time only, never its title) moves the time earlier.
- **The Vault.** Nothing asks for it by itself: after you log in the pill says once that it is **charging fully**
  while the pattern is sealed, and **Use my pattern** opens it. A night's lesson is sealed at its end if the Vault is
  open; if closed, it stays in memory and the pill says so once, with **Keep it**.
- **Always safe.** The time it works out is only in memory: a restart or a closed Vault means the battery charges
  fully. A limit you, a vendor tool or the firmware set is never touched.
- **It gives back what it set** when you unplug, turn it off, go to sleep, shut down or log out, and when the release
  time comes, even after the computer slept. If the system refuses to take it off, the pill says so and it tries again
  at the next change and the next start.
- **Where it is offered.** Only where `/usr/libexec/amethystora-charge-limit support` finds a battery with a
  `charge_control_end_threshold` that root may write (ThinkPads, many ASUS, Dell, Framework and others). If a laptop
  does not accept the change, the pill says so and nothing is held.

## Get me through

At 20%, the pill's question offers **Get me through**, to make the charge last. It never comes on by itself.

![Less light, more time](media/get-through.webm)

- **What it changes**: the power saver, the built-in screen at 60% of what it was, and the backup and containers'
  upgrade waiting, for a week at most (a backup to a disk in this computer never waits). An update or backup you start
  yourself still runs, and the system update waits on its own only on a battery under 20%.
- **How long it gives.** The pill says **Lasting until about 17:20**, the battery's own estimate; its card also says
  what the battery estimated when you pressed the button.
- **Back to normal.** The moment you plug in, or at **Back to normal** in the card, the power mode and the screen go
  back (the screen unless you moved it since), and what waited runs at its next turn. It also ends if you choose
  another power mode by hand, and after a lock if the machine was plugged in meanwhile.
- **If the battery runs out first**, the screen's brightness is put back at the next start, from a small file kept in
  your home until then.
- **Not dimmed** while a call, a recording or a share, the microphone or the camera is on (with the privacy dots off,
  a call on this computer cannot be told, and the card says so); the power saver is held in any case.

`ame desktop get-through off`, or **Get me through on a low battery** in Control, makes the question offer power
saving alone.
