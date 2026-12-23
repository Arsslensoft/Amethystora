# Notifications

Notifications wait in the calendar's list (click the clock), an app's folded into one stack that says how many it
holds. Amethystora adds ways to hold banners back without losing anything.

## Do Not Disturb

GNOME's own switch, at the foot of the calendar's list. While it is on, banners do not pop up, and notifications still
wait in the list. Quiet, the digest, Later and mute never touch it: it stays yours.

## Privacy dots

While something uses the microphone, the camera, the screen or your location, a small pill in the top bar holds a dot
for each, always in this order: amber for the microphone, green for the camera, red for the screen (recorded or
shared), violet for the location.

![Privacy dots](media/privacy-dots.webm)

- **Click it** for the list of all four, each with its own icon: the apps recording sound, the apps using the camera,
  the screen with a **Stop** button, and the location. GNOME does not say which app asks for your location, so the
  list only says that it is in use.
- **GNOME's own icons** for the same four are hidden while the dots are on.
- **The recording glow.** While the screen is recorded or shared, a thin red glow runs round its edges, over
  everything. It shows in a recording of the whole screen: the desktop cannot leave it out.

```bash
ame desktop pill dots on|off
ame desktop pill glow on|off
```

## Quiet

While a window is fullscreen on the main screen, or the screen is shared or recorded, banners are quiet: a
notification waits in the list and counts on the clock's dot and on its app in the dock, but does not pop up or make a
sound. Calls, alarms, timers and anything marked urgent still come through.

![Quiet](media/notification-quiet.webm)

- **When quiet ends**, the pill says **2 waiting in the list**, and a click opens the list. While the top bar shows,
  the pill says that it is quiet and how many are held.
- **Quiet at night** does the same between Night Light's times (those set in Settings, or sunset to sunrise), whether
  or not Night Light itself is on. It is off until you turn it on.

```bash
ame desktop quiet on|off
ame desktop quiet night on|off
```

## The digest

With the digest on, banners that are not urgent wait and come together as one card at 12:00 and 18:00: one row per
app, **Show all** (the list) and **Clear**. Nothing is lost when the card goes: everything is in the list. Control
offers four sets of times.

![The digest](media/notification-digest.webm)

```bash
ame desktop digest on|off
ame desktop digest times 12:00 18:00     # other times, up to six
```

### Apps that come through or always wait

- **Always come through**: while the digest is on, these apps' banners show at once (quiet, a mute or a focus profile
  still hold them).
- **Always wait**: these apps' banners wait for the next digest time even while the digest itself is off, such as a
  noisy chat or store.

An app is on one list at most, and calls, alarms and urgent banners always pass. Pick them in Control (**Desktop**,
**Notifications**) or in a terminal:

```bash
ame desktop digest through org.gnome.Calendar.desktop     # or none, to pick from a list
ame desktop digest wait org.gnome.Fractal.desktop
ame desktop digest wait reset
```

## Later and mute

Rest the pointer on a banner (or reach it with the keyboard) and choose **Later**, after the app's own buttons. The
banner goes, and comes back at that time as it was, with its own buttons, and rings once.

![Later](media/notification-later.webm)

- **When**: **In an hour** (`L` with a banner focused), **This evening** (18:00), **Tomorrow morning** (09:00) or
  **When I next unlock**. The pill says when it comes back, with **Undo**.
- **Mute Notes for an hour** (with the app's own name) holds that app's banners for an hour, as quiet does: they still
  arrive in the list. Calls, alarms and urgent ones are never muted, only snoozed by your own hand.

### Nothing waits out of sight

- At the top of the calendar's list, **Later** says when each comes back, with **Now**, and **Muted** says until when
  and how many it holds, with **Unmute**, which shows the held ones together.
- A snoozed notification also stays in the list, so its buttons work from there at any time.
- What waits is in memory only, never on disk: it lasts through the lock screen, and logging out forgets it, as GNOME
  forgets the notifications themselves.

```bash
ame desktop notifications later on|off
ame desktop notifications later-times 19:00 08:00    # other evening and morning times; Control offers three pairs
```

## Volume and brightness

The volume, the brightness and the other signs GNOME shows for a key (Caps Lock, flight mode) appear as a slim pill
just under the top bar, instead of a card low in the middle of the screen.
