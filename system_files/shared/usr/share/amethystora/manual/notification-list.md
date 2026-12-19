# Notifications from the list and the keyboard

More than [Notifications](notifications.md) holds: what you closed by mistake, an app you always ignore, and the keys that
walk the list without the mouse.

## Just dismissed

A notification you closed by mistake is not lost. The last five you closed, with the close button, `Delete` or Clear (not
the ones you opened or answered, and not ones that went by themselves), wait ten minutes under **Just dismissed** in the
calendar's list, each with how long is left and **Open**, which does what a click on it would have done: the app's own
action where it has one, else the app opens.

- They are kept in memory only, never written to disk or to a log: logging out, turning the key off or the ten minutes
  end them. The lock screen keeps them, as it keeps Later.

```bash
ame desktop notifications just-dismissed on|off
```

## Quiet what you always ignore

Offered, and off as the image ships. With it on, an app whose notifications you close twenty times in one week without
ever opening one is asked about once: **Show its notifications in the list only?** **List only** turns off that app's
banner and sound in Settings > Notifications, so its notifications still wait in the list and count on the dot;
**Keep banners** leaves it as it is. You can turn the banners back on in Settings at any time.

- Only the app and the count are kept (a number a week for each, in the one counter file); what a notification said is not.

```bash
ame desktop notifications quiet-ignored on|off
```

## Notifications from the keyboard

`Super+'` opens a small card under the top bar on the newest notification: its app, title and words, and "1 of 4". The
keys go to the card, not to the window, until you leave.

| Key | What it does |
| --- | --- |
| `Enter` | Open it, as a click would |
| `R` | Reply: the notification's own Reply button if it has one, else it opens, where you type the reply |
| `Delete`, `Shift+Delete` | Dismiss it and show the next, or dismiss them all (Just dismissed keeps the last five) |
| `Up`, `Down` | Move between them |
| `Esc` | Leave (a click elsewhere does too) |

GNOME has no reply box in its notifications, so the words you type are always the app's own, never the desktop's. Change
or turn off the key on Control's Keyboard page (`ame desktop shortcut`); on French, Belgian and Arabic layouts, where
`'` is another key, the key preset gives `Super+K`.

## Saved, and where

When you save a file in your home folder (not in a hidden folder), the pill says where for a few seconds: **Saved to
Documents › Notes.odt**, with **Show**, which opens Files with the file picked out, from where you can drag it into any
window. It learns of a save from the recent-files lists apps already write, so nothing is polled, and an old file you
only open does not count. The name lives in the pill while it shows and is never kept or logged. It stays quiet during a
call, a recording and Focus.

```bash
ame desktop notifications saved-where on|off
```
