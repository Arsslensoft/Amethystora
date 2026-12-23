# Screenshots

`Print` opens GNOME's screenshot bar, with tools to draw on the picture, pin it on top, and read, hide or translate what
it holds.

### Drawing on a screenshot

Above the bar, for an area or the whole screen, are tools to draw on the picture before it is saved: a pen, a box, a
filled box to hide something, a highlighter, an arrow, text, numbered markers, and one to move a mark. There are eight
colours, and the slider (or the mouse wheel) sets the width.

| Key | Does |
| --- | --- |
| `1` to `9` | Pick a tool |
| `Ctrl+Z` | Undo |
| `Delete` | Remove the mark you picked up |
| `Ctrl+C` | Copy the picture without saving it |
| `Ctrl+S` | Save it where you choose |

### The thumbnail

Once it is taken, a thumbnail rests at the bottom right for six seconds, longer while the pointer is on it. Click it to
open the picture in your image viewer, or use a button:

| Button | Does |
| --- | --- |
| **Edit** | Opens it in Gradia |
| **Copy** | Copies it again |
| **Share** | Opens the [share sheet](share-and-record.md#share-one-sheet) |
| **Pin on top** | Pins it (see [Pinned pictures](#pinned-pictures)) |
| **Show in Files** | Shows it in its folder |
| **Delete** | Moves it to the trash |

`ame desktop screenshot thumbnail off` (or Control, **Desktop**, **Screenshots**) puts GNOME's own notification back.

## Hide what's private

**Hide what's private**, the button beside the pointer button in the screenshot bar, draws a solid black box over each
e-mail address, card number, phone number and bank account number it finds, and says what it covered. A solid box cannot
be undone in the picture, as a blur sometimes can.

![Hide what's private](media/hide-private.webm)

- **It will miss things**: a name, a street address, small or unusual text, or a number written in another script. Look
  at the picture before you send it.
- **Uncover** takes the boxes off, and **Copy** copies the picture with them; any other way of taking the picture keeps
  them too. Each box is a mark you can move or remove.
- **Wait for it**: a picture asked for while it is still being read is not taken, and the card says so.
- **Not in a window or a recording**, where boxes cannot be burnt in: the button is off.
- **It is read on this computer**, only when you press the button. Nothing is sent or written.

`ame desktop screenshot private off` takes the button away.

## Read it in your language

A button in the screenshot bar reads what your box holds and translates it, on this computer, into a card with **Copy**
and **Translate more**: for anything on the screen, in any app, picture or paused video. It is off until you choose it,
with `ame desktop translate`.

![Words in your language](media/screenshot-translate.webm)

Nothing you translate is written or sent, and it is gone with the card.

### Setting it up

The first time, it **builds the translator on your computer** from its published source, in a Fedora container that is
removed afterwards. That takes about 20 minutes of up to four cores and a few hundred megabytes of downloads, which it
says first and asks about. It is not in the image, since every update would then cost twenty minutes.

Then it asks which language you read from and which you read in, says what it downloads, and fetches it once. Each
language's model comes from Mozilla's servers, and the data to read its script from the Tesseract project (on GitHub),
each file checked against the SHA-256 in the image.

### What it cannot do

- Machine translation can be wrong, and small or unusual text can be misread first: do not lean on it for what matters
  most.
- A box takes about 4,000 characters, and the card says when it held more.
- Chinese, Japanese and Korean are not offered: their models hold more memory than this feature allows itself.
- It cannot tell what language a box is in, so you pick.

```bash
ame desktop translate languages    # what can be chosen
ame desktop translate off          # takes the button away
ame desktop translate remove       # deletes the models and the reading data
ame desktop translate remove all   # the translator too (building it again takes the 20 minutes)
```

## Pinned pictures

A pinned picture stays above every window, on every workspace, while you work in the window below. Pin one from the
thumbnail, or frame an area in the screenshot bar and click **Pin on top** beside the pointer button (or press
`Ctrl+P`): it stays exactly where it was, without being saved or copied.

![Pin a screenshot on top](media/screenshot-pin.webm)

- **Drag** it to move it; **scroll** over it to change its size; `Ctrl` and scroll make it see-through.
- **The arrow in its corner** lets clicks pass through it to the window below, for tracing; its ring turns amber. Click
  the arrow again to take it back.
- **The cross**, or `Esc` after clicking it, lets it go. Right-click it to copy it, save it, or pick **Solid**,
  **See-through** or **Faint**.
- **Up to six at a time**; a seventh lets the oldest go. They stay while the screen is locked and are gone when you log
  out.
- **While you share or record the whole screen**, pinned pictures and the thumbnail are blurred, for everyone and for
  you, until the share ends.

`ame desktop screenshot pin off` turns pinning off and lets go of every pinned picture.

## Trim a recording

Turn it on, and the notice that a screen recording was saved offers **Trim**: the recording as a strip of frames. Drag
its two ends (or use the **Start** and **End** sliders), and the frame at the end you move shows above.

![Cut off both ends](media/recording-trim.webm)

- **Save as WebM** keeps that part as a video; **Save as GIF** makes a short GIF for a chat or an issue.
- **Both land beside the recording**, as `NAME (trimmed).webm` or `.gif`; **Show in Files** shows it.
- **The recording itself is never changed**, and nothing is written over.

```bash
ame desktop screenshot trim on    # or Trim a recording in Control, Desktop, Screenshots
amethystora-trim ~/Videos/Screencasts/recording.webm    # any recording
```

## Copying text from the screen

Gradia reads text you cannot select, in a picture, a video call, an error dialog or a scanned page, and copies it for
you, on your machine.

![Copy text from the screen](media/extract-text.webm)

1. Press `Print` and drag over the text. It works on an area only, not on a window, the whole screen or a recording.
2. Click **Extract Text** in the screenshot bar, or press `Ctrl+E`.
3. The first time, pick a language: its data comes from GitHub, the one download, and it is yours to agree to. After it,
   nothing leaves the machine.
4. Gradia says **Copied!**. Paste the text anywhere; it is in the [clipboard history](clipboard.md#the-clipboard) too.

Good to know:

- **The capture is saved** like any screenshot, in your screenshot folder. Delete it there if you do not want it.
- **Another language:** open Gradia's preferences. The data lives in
  `~/.var/app/be.alexandervanhee.gradia/data/tessdata`.
- **No button?** Gradia comes with every machine; if you removed it, install it again from Bazaar.

## Measure anything on the screen

How wide is that gap? Press `Print` and click **Measure** in the screenshot bar (the ruler), or
type `measure` in the search and press `Enter`.

![The gap, in pixels](media/screenshot-measure.webm)

- **Point**: lines run to the nearest edges, left and right, up and down, and a label gives the space between them in
  screen pixels.
- **Drag** to measure a box instead.
- **Click** to copy what the label says (`120 × 48 px`).
- **`Esc`** or a right click puts the ruler away.

The edges are found in a still of the screen, kept in memory only while the ruler is open and never written anywhere.
Measure has no key of its own; `ame desktop measure off` takes it out of the bar and the search.
