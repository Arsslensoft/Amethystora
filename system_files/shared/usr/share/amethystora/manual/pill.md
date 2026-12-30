# The live pill

While something is happening, the clock in the middle of the top bar grows into a small round pill that shows it. When
nothing is, it is the clock again.

![The pill grows](media/pill-grows.webm)

- **Click it** for its card: its buttons, whatever else is happening, and the date and time, which opens the calendar.
- **Rest the pointer on it** for the [date and the time](#the-time-while-the-pill-is-busy).
- **Right-click it**, or press `Super+V`, for the calendar at any time.
- `ame desktop pill off` gives you GNOME's clock alone; `ame desktop pill on` brings the pill back.

## What the pill shows

The first of these that is happening shows in the pill, and the second [beside it](#two-at-once):

| In the pill | What you can do |
| --- | --- |
| **A timer** | **Start a timer** at the end of the calendar's column (1, 5, 10 or 25 minutes); the same buttons add that many. The card adds a minute, pauses or cancels |
| **What is playing**, from any player that tells the desktop | Pause; the card has the cover, Back, Next and how far into the track you are. A paused player stays for ten minutes |
| **A call** on your [paired phone](phone.md) | **Mute ringer**, or **Reply with a text** in the card. You answer on the phone itself |
| **A recording** of the screen, and how long it has run | **Stop**. GNOME's own recordings go to Videos › Screencasts |
| **A link from your phone** | **Open in browser**, **Copy**, or **Not now**, which leaves it in the notification list |
| **An update ready** | **Soft reboot**, **Restart now**, or **Tonight**, which puts it out of sight until 8 in the evening |
| **Installing your apps · 12 of 38**, on a new computer | Use the computer meanwhile. It also says when they **wait for the internet**, and **Your apps are ready** |
| **Updated**, once, at the first login after an update | Read what it brought, and [What's new](updates.md#whats-new) |
| **A meeting about to start** | Join it: see [Meetings in the pill](#meetings-in-the-pill) |
| **The battery**, amber at 20% | [Get me through](power.md#get-me-through), offered once. Rest the pointer on the top bar's battery for the time left, or until full |
| **A disk still being written to** | Wait to unplug it: see [A USB stick that tells the truth](#a-usb-stick-that-tells-the-truth) |
| **Printing** | See [Printing](#printing) |
| **A word that something just finished** | |
| **Playing**, while a game is registered with GameMode and the switch is on | See [While you play](games.md#while-you-play) |
| **Quiet**, and how many banners it holds | See [Quiet](notifications.md#quiet) |

- **The end of a timer** rings, with a notification even when banners are quiet and **Timer done** in the pill. It runs
  on while the screen is locked, and rings as you unlock if it ended meanwhile.
- **A link is never opened by itself.** A name in another alphabet is shown in its plain form (`xn--…`), so a look-alike
  cannot pass for the site it imitates.
- **An update** says **Ready · soft reboot** when it can finish without restarting the computer ([restarting in
  seconds](restarting.md#restarting-in-seconds)), else **Ready · restart**. A soft reboot closes your apps and brings the
  login screen back in a few seconds, on the new version. **Restart now** opens GNOME's restart dialog, as a soft reboot
  does while an app asks not to end the session.

## The time while the pill is busy

Rest the pointer on the pill, and its two ends slide out: the date on the left, the time on the right. What it was
showing stays where it is, so its buttons do not move from under the pointer.

![The date and the time](media/pill-time.webm)

- **Click the date or the time** to open the calendar.
- The time is written as the clock writes it, with 24 hours or 12, and with its seconds if you show them.
- Pointing at the [second thing](#two-at-once) beside the pill leaves the pill as it is, so you can click it.
- Where something else on the top bar is in the way, the pill does not open. The time is still in its card.

## Two at once

When two things are happening, the second sits as a small bubble beside the pill, with its icon and a few characters,
so music stays in sight during a timer. A click on either opens its own card. A call, a recording and Present keep the
place alone; anything else waits in the card.

![Two at once](media/pill-two-at-once.webm)

`ame desktop pill two-at-once off`, or Control's **Two at once**, shows only the first.

## The pill's weight

The pill overshoots a little and settles, gives a little when pressed, and banners grow out of it and go back in.
Reduce motion and the animation speed still rule, and the [light desktop](comfort.md#the-light-desktop) and power
saving have the plain motion. `ame desktop pill weight off` keeps the plain motion always.

## A timer you can feel

The ring drains round the pill itself, a second timer sits beside the first, and the end comes with a gentle glow as
well as the sound.

![A timer you can feel](media/pill-timer.webm)

Type `tea 4 min` in search and press `Enter` for a timer called Tea (`5 min` for one with no name). Its name is kept in
memory only. `ame desktop search timers off` takes that search answer away; `ame desktop pill timer off` goes back to
one timer with its small ring.

## Everything moving

Downloads, Flatpak updates, copies in Files, backups and files you send to your phone show as one thing in the pill,
with one ring, and its card lists each.

![Many copies, one ring](media/pill-moving.webm)

- **The ring** shows how far it has got where something says so, and is whole where nothing does. What a terminal
  copies with `cp` is not shown.
- **File names** stay in memory, and are not in the pill or its card while the screen is recorded or shared.
- **What stops saying anything**, or has gone on for hours, drops out by itself.
- **The computer stays awake** while something moves, for twelve hours in a stretch at most. The screen can still go
  dark, closing the lid or choosing Suspend yourself still sleeps, with no password, and on battery it gives way below
  15% (and takes hold again when you plug in).

```bash
ame desktop pill moving off        # not shown
ame desktop pill stay-awake off    # the computer may sleep while something moves
```

## Hello, headphones

Headphones, a speaker, a game controller, a phone or a dock arriving grow the pill for two seconds, with the device's
name and battery. It asks nothing, and says nothing during a call, a recording, [Focus](focus.md#focus) or quiet hours.
`ame desktop pill hello off` turns it off.

## Drop things on the pill

Drag a file up to the pill and it opens into targets: **Send to phone**, **Shelf**, **Convert**, **Copy without hidden
data** and **Ask the agent**. A target that is off or not installed is not there, and nothing happens until you let go
on one.

![Drop on the pill](media/pill-drop.webm)

`ame desktop pill drop off` turns it off.

## Music you can see

The pill and its card take the album's colour where the text still reads on it, and you can drag the position in the
card where the player can seek. A cover is read once per track, only from a file on this computer.
`ame desktop pill music off` turns that off.

**Bars that follow the sound** of the player's own stream are **off** until that is shown to cost no more than 1% of a
processor: `ame desktop pill music-bars on`, or the switch in [Control](control.md). The level is read and thrown
away, never recorded. Reduce motion, power saving, the light desktop, a blank screen, the battery and a player whose
stream cannot be told keep the four beats.

## Printing

While a job of yours is in the queue the pill says **Printing**, with **3 of 12 pages** or **page 3** when the printer
gives those, and **Printed** at the end. When something is wrong it says so in words: out of paper, paper stuck, out
of ink or toner, a cover open, the printer not answering.

- **Paper added or a cover closed** carries on by itself. The card has **Cancel**, which clears your job, and **Try
  again** when the job needs a push.
- **Starting a printer that has stopped** takes an administrator's account; anyone else is offered Settings' Printers.
- **A job unchanged for ten minutes** (a printer left off, a job held on purpose) steps back behind music and updates,
  still in the card.
- **Only your own jobs** are followed, and the document's name is never asked for. GNOME's own printer notices stay.

`ame desktop printing off`, or **Printing in the pill** in Control, turns this off.

## Meetings in the pill

Five minutes before an event of today's calendar that has a video-call link, the pill counts down, *Design review in 4
min*, then says *Design review now* for ten minutes or until it ends.

![Join from the pill](media/pill-meeting.webm)

- **Join** opens the link in your browser; nothing opens until you click it.
- **Later** puts it away until the meeting starts, and for good once it has.
- **The events** are the ones the calendar menu shows, from calendars added in Settings › Online Accounts or in
  Calendar. The link is read from the event itself (its conference link, location, link or description), and only one
  that looks like a call counts. Nothing is sent anywhere.

`ame desktop pill meetings off|on`, or **Meetings in the pill** in Control.

## A USB stick that tells the truth

A copy can say it is done while most of it is still in memory. While a removable disk is written to, the pill says
**Still writing to “Photos”**, with about how far it has got, and once everything is there, **All on “Photos”**.

![Written, put away, then unplugged](media/usb-still-writing.webm)

The card says about how much is still waiting, names what of yours is holding the disk, with **Quit**, and has **Put
it away**; if that is refused, the list says why. It says the disk is safe to unplug only when the whole drive is put
away, not just one partition.

### How sure "All on" is

The percentage and amount say "about": Linux tells how much the whole computer has waiting, not this disk alone, so
they can include other writes. "All on" is said only when all of this holds:

- the disk's file system was asked to finish (`sync -f`) and wrote nothing more while it did;
- the computer's waiting data did not rise during it or since;
- none of your programs holds the disk (else the pill says **Something is still using** it).

What it can miss:

- **Another account's program** that writes, and a copy of a few megabytes, which may finish before the pill notices.
- **An NTFS stick mounted through `ntfs-3g`**, or another disk that cannot be asked to finish from here, never gets
  "All on": it stays on **Still writing** until you put it away.

A stick is asked to start writing as soon as the waiting data rises, at most once a minute; a disk that may be asleep
is left to the kernel.

### What it reads

While such a disk is mounted and you are at the computer, it reads one small number every 15 seconds (30 after a
minute of calm), and each second while the disk is busy. Nothing at all with no such disk, a disk mounted read-only,
or after a minute with no input. Nothing is written down.

`ame desktop usb-writes on|off`, also in [Control](control.md).
