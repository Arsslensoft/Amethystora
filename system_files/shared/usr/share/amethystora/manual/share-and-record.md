# Share and record

One sheet for sending something to someone, and a screen recording that shows where you clicked.

## Share, one sheet

**Share** opens one sheet of the ways to send, the same from every place that offers it. The ways that work **right now**
come first; one that is not ready is dimmed, with what it needs, and tapping it starts setting it up.

![One sheet, every way to send](media/share-sheet.webm)

Open it from:

- **Files**: select files, right-click, **Scripts**, **Share**.
- **A screenshot's thumbnail**, or **a recording's notice**: the **Share** button.
- **The clipboard's menu**: a history item's actions, **Share…**, for a web address or a note.
- **An app with no share button**: **Open with**, **Share**.
- **A program of your own**: `amethystora-share FILE...`, `amethystora-share https://example.org` or
  `amethystora-share --text "a note"`.

| Way | What it does |
| --- | --- |
| **Phone**, **Nearby computer** | The phone link's window, on a connected phone or computer (see [Sharing with your phone](phone-sharing.md)). Not connected: the Phone app, where one is paired. |
| **TV** | Opens GNOME Network Displays, which sends your **screen**, not the file. Only where Send to the TV is on. |
| **Mail** | A new message in your mail app, with the files attached, or the link or note in its body. A file with a comma or a backslash in its name, or in a folder's on the way to it, cannot be attached: rename it, or use another way. |
| **To anyone** | Opens Send to anyone's terminal, which says where the file passes and asks first. The other person gets three words to type, and you choose the file again in the app it opens. Files only. |
| **QR code** | A code any phone's camera reads, for a link or a short note. Hidden while the screen is shared. |
| **Copy** | The files, ready to paste in Files, or the link or note as text. |
| **Save to…** | Asks for a folder and puts a copy there. Nothing is replaced. |

**The sheet sends nothing by itself.** Each way is a click, and one that sends over the network (a phone, a computer, to
anyone) shows its own window and asks. The sheet names a file, never its folder.

An app in a sandbox (a Flatpak app) cannot open the sheet itself, so that none can show you a file of yours under a false
name. **Open with**, **Share** works for them. There is no share portal in this image for an app to call.

```bash
ame desktop share off     # or One share sheet in Control, Desktop
```

Off, **Share** does nothing, and `amethystora-share` says why.

## Record a how-to

**How-to** shows where you clicked in a screen recording, and zooms in on small text. It draws **only into the
recording**: your own screen never shows a ring, a zoom or the camera.

![Clicks as rings, and a zoom](media/howto-record.webm)

1. Press `Print`, choose the recording mode (the video button) and pick an area or the screen.
2. Press **How-to** (the mouse button at the right of the bar, beside the pointer button). For your face in a corner,
   press **Camera** next to it: **No camera**, **Bottom right**, **Bottom left**, **Top left**, **Top right**.
3. Press the red record button. GNOME's recording indicator and its stop button work as always.

While it records:

- **Every click is a ring** that grows and fades where the pointer was.
- **`Super+Alt+Z` zooms** on the pointer and follows it. Press it again to go back; it also goes back by itself after
  twenty seconds. Change the key in Control, **Keyboard**, **Zoom a how-to on the pointer**.
- **Your camera is a circle** at the corner you chose, opened only while the how-to records (its light shows it). If it is
  not there, the how-to goes on without the circle.

The recording is a WebM file in **Screencasts**, named **How-to From** and the day and time. Only you can read it, and it
never replaces another file. Its notice has **Show in Files**, **Trim** (see
[Trim a recording](screenshots.md#trim-a-recording)) and **Share** (the [sheet above](#share-one-sheet)).

- **What is kept:** only the video. The clicks, the pointer's places and the camera's picture are never written anywhere.
- **What it costs:** nothing between recordings. While one runs, a busier processor than GNOME's recorder, above all at a
  large screen size.
- **Lock the screen** or turn How-to off in the middle, and the file is finished and kept.

```bash
ame desktop screenshot howto off             # or Control, Desktop, Screenshots: GNOME's own recorder instead
ame desktop screenshot camera bottom-right   # the camera's corner, or off
```
