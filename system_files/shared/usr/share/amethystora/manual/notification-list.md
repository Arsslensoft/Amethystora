# Notifications from the list and the keyboard

More than [Notifications](notifications.md) holds: what you closed by mistake, an app you always ignore, and the keys
that walk the list.

## Just dismissed

A notification you closed by mistake is not lost. The last five you closed wait ten minutes under **Just dismissed**
in the calendar's list, each with how long is left and **Open**, which does what a click on it would have done.

![Closed by mistake, still there](media/notification-dismissed.webm)

- **What counts as closed**: the close button, `Delete` or Clear, not the ones you opened or answered, nor ones that
  went by themselves.
- **Kept in memory only**, never written to disk or to a log: logging out, turning this off or the ten minutes end
  them. The lock screen keeps them, as it keeps Later.

```bash
ame desktop notifications just-dismissed on|off
```

## Quiet what you always ignore

Close an app's notifications twenty times in one week without ever opening one, and you are asked once: **Show its
notifications in the list only?** Offered, and off as the image ships.

![Always closed, now only listed](media/notification-ignored.webm)

- **List only** turns off that app's banner and sound in Settings > Notifications: they still wait in the list and
  count on the dot. You can turn the banners back on there at any time.
- **Keep banners** leaves it as it is.
- **Only the app and the count are kept** (a number a week for each), never what a notification said.

```bash
ame desktop notifications quiet-ignored on|off
```

## Notifications from the keyboard

`Super+'` opens a small card under the top bar on the newest notification: its app, title and words, and "1 of 4". The
keys go to the card, not to the window, until you leave.

![Answered without the mouse](media/notification-keys.webm)

| Key | What it does |
| --- | --- |
| `Enter` | Open it, as a click would |
| `R` | Reply: the notification's own Reply button if it has one, else it opens, where you type the reply |
| `Delete`, `Shift+Delete` | Dismiss it and show the next, or dismiss them all (Just dismissed keeps the last five) |
| `Up`, `Down` | Move between them |
| `Esc` | Leave (a click elsewhere does too) |

The words you type are always the app's own, since GNOME's notifications have no reply box. Change or turn off the key
on Control's Keyboard page (`ame desktop shortcut`); on French, Belgian and Arabic layouts, where `'` is another key,
the key preset gives `Super+K`.

## Saved, and where

When you save a file in your home folder (not in a hidden folder), the pill says where for a few seconds: **Saved to
Documents › Notes.odt**. **Show** opens Files with the file picked out, ready to drag into any window.

![Saved, then shown](media/saved-where.webm)

- **It learns of a save** from the recent-files lists apps already write. An old file you only open does not count.
- **The name** is never kept or logged, and is gone when the pill is.
- **It stays quiet** during a call, a recording and Focus.

```bash
ame desktop notifications saved-where on|off
```
