# Today and rest

The calendar menu (click the clock, or `Super+V`) holds your day; GNOME's rest reminders and a resting screen help you
step away from it.

## Today

Under the calendar: the events from your calendars, the tasks due today and the overdue ones from
[Notes](notes.md#tasks), your world clocks and the weather. On a touchpad, four fingers to the left open it and to the
right close it ([Touchpad gestures](classic-layout.md#touchpad-gestures)).

![Four fingers for Today](media/four-left-today.webm)

**Tasks from Notes** show only on today's page, while Notes is open and unlocked (or not encrypted); click them to
open Notes' tasks.

- **What Notes tells**: only those tasks' titles, only to GNOME Shell, and only while the menu is open.
- **Who else could ask**: not an app in a sandbox. A program you run yourself outside one could, as it could read
  anything else of yours while your notes are open.
- **Leave them out** with `ame desktop today tasks off`.

### Getting set

For your first four weeks, the calendar menu starts with **Getting set**, the few steps that protect the machine and
make it yours: pick a look, automatic updates, a backup of your home folder, a PIN to unlock the disk, and pairing
your phone.

![Ticked when it is true](media/getting-set.webm)

- **Each is ticked by what the machine already says** (a backup ran, a phone is paired), never by clicking it. A click
  opens the place that does it; the security line only opens [Security](security.md).
- **A step with nothing to do** (a disk that is not encrypted, say) is left out. Nothing is read until you open the
  menu.
- **Hide**, or `ame desktop getting-set off`, puts it away for good; once every step is done it goes by itself.

### Your year

From mid-December to mid-January, a card in Today offers **Your year, on this machine**: how long you have been
together, the apps you used most, and what was looked after. **Not this year** puts the card away until next year.

It is worked out when you open it and gone when you close it: nothing is collected, kept or sent. A line it cannot
read is left out, such as the days when the file system does not keep the day it was installed.

```bash
ame desktop your-year now    # the page in a terminal, at any time
ame desktop your-year off    # no card
```

## The weather

The temperature and sky beside the clock and in the calendar menu. **Off until you choose it, because it sends your
place to weather services** each time the weather is shown:

- the place you chose in Weather to MET Norway (api.met.no) and OpenWeatherMap (api.openweathermap.org, which refuses
  it, since Fedora's weather library has no key for it);
- the code of the nearest airport to NOAA's aviation reports (aviationweather.gov).

**Turn on…** in the calendar menu asks once more, and `ame desktop weather on` says what it sends first. The weather
is then refreshed when you open the menu, when the computer wakes and once an hour. If Weather has no place yet, the
menu offers to open it. `ame desktop weather off` stops it, and **What this machine sends** in Security lists it.

**On or off, GNOME Shell itself asks for the weather** once as you log in, and when Weather's place changes while the
screen is locked, if you set a place in Weather.

## Rest reminders

GNOME can remind you to look away from the screen now and then, and to stand up and move, with **Delay**, **Skip** and
**Take**; the screen fades gently when a break begins.

![Look away for a moment](media/rest-reminder.webm)

Both are off until you turn them on, here or in Control's **Rest reminders**; the times are in Settings, under
**Wellbeing**.

```bash
ame desktop breaks on          # look away for 20 seconds every 20 minutes
ame desktop breaks movement    # stand up for 5 minutes every 30 minutes
ame desktop breaks both        # or off
```

## A resting screen

A computer left alone for a few minutes rests: a large clock and the day over your slowly drifting wallpaper, what is
playing, and when the screen will lock. Any key, a click or moving the pointer brings your windows back, and that key
never reaches one.

![A resting screen](media/resting-screen.webm)

- **Off until you turn it on**: Control (**Desktop**, **Resting**) or `ame desktop resting-screen on`.
- **The screen locks** when it would have anyway.
- **It does not come** while something keeps the computer awake (a video, a presentation), a window is fullscreen, or
  the screen is shared or recorded.
- **The wallpaper holds still** on battery, in the power saver and with reduced motion.

```bash
ame desktop resting-screen after 5    # minutes left alone first, 1 to 30
```
