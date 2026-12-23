# Share and record

One sheet for sending something to someone, and a screen recording that shows where you clicked.

## Share, one sheet

**Share** opens one sheet of the ways to send, the same from every place that offers it:

- **Files**: select files, right-click, **Scripts**, **Share**.
- **A screenshot's thumbnail**: its **Share** button, on the saved picture.
- **A recording's notice**: **Share**, once a recording is saved (see below).
- **The clipboard's menu**: a history item's actions, **Share…**, for a web address or a note.
- **A program of your own**: `amethystora-share FILE...`, `amethystora-share https://example.org` or
  `amethystora-share --text "a note"`. An app with no share button can be asked through **Open with**, **Share**.

The sheet shows what it was given (a file's name, never its folder) and the ways that work **right now** first. A way
that is not ready yet is still there, dimmed, with what it needs: tapping it starts setting it up.

| Way | What it does |
| --- | --- |
| **Phone**, **Nearby computer** | The phone link's window, on a connected phone or computer (see [Sharing with your phone](phone-sharing.md)). Not connected: the Phone app, where one is paired. |
| **TV** | Opens GNOME Network Displays, which sends your **screen**, not the file. Only where Send to the TV is on. |
| **Mail** | A new message in your mail app, with the files attached, or the link or note in its body. A file with a comma or a backslash in its name, or in a folder's on the way to it, cannot be attached: rename it, or use another way. |
| **To anyone** | Opens Send to anyone's terminal, which says where the file passes and asks first; the person you send to gets three words to type, and you choose the file again in the app it opens. Files only. |
| **QR code** | A code any phone's camera reads, for a link or a short note. Hidden while the screen is shared. |
| **Copy** | The files, ready to paste in Files, or the link or note as text. |
| **Save to…** | Asks for a folder in the system's own chooser and puts a copy there. Nothing is replaced. |

**The sheet sends nothing by itself.** Each way is a click, and a way that sends over the network (a phone, a computer,
to anyone) shows its own window and asks, as it does when you open it yourself. There is no share portal in this
image for an app to call, so an app that wants to share offers **Open with**, **Share** instead. A program in a sandbox (a Flatpak
app) cannot open the sheet by calling the desktop itself, so that no app can show you a file of yours under a false name: **Open
with**, **Share** starts it from the system, and works for them.

Turn it off with `ame desktop share off` (or Control, **Desktop**, **One share sheet**): **Share** then does nothing, and
`amethystora-share` says why.

## Record a how-to

A screen recording shows the switch move but not where you clicked, and small text is unreadable. **How-to** fixes both:
it draws into the recording, and **only into the recording**: your own screen never shows a ring, a zoom or the camera.

1. Press `Print`, choose the recording mode (the video button) and pick an area or the screen.
2. Press **How-to** (the mouse button at the right of the bar, beside the pointer button). The **Camera** button next to it
   goes through **No camera**, **Bottom right**, **Bottom left**, **Top left** and **Top right** each time you press it.
3. Press the red record button. GNOME's recording indicator and its stop button work as always.

While it records:

- **Every click is a ring** that grows and fades where the pointer was.
- **`Super+Alt+Z` zooms the recording** on the pointer, smoothly, and follows the pointer. Press it again to go back; it also
  goes back by itself after twenty seconds. Change the key in Control, **Keyboard**, **Zoom a how-to on the pointer**.
- **Your camera is a circle** at the corner you chose. The camera is opened through the camera portal, only while the how-to records (its
  light shows it). If it is not there, the how-to goes on without the circle.

The recording is a WebM file in **Screencasts**, like GNOME's own, named **How-to From** and the day and time. It is private
to you (only you can read it) and never replaces another file. Its notice has **Show in Files**, **Trim** (see
[Trim a recording](screenshots.md#trim-a-recording)) and **Share** (the [sheet above](#share-one-sheet)).

What it costs: nothing between recordings. While one runs, the recorder makes the picture itself, so it is somewhat more
than GNOME's: expect a busier processor at a large screen size. Lock the screen or turn How-to off in the middle and the file
is finished and kept. The clicks, the pointer's places and the camera's picture are never written anywhere: only the video.

Turn it off with `ame desktop screenshot howto off` (or Control, **Desktop**, **Screenshots**): the bar then records as GNOME's
own recorder does. `ame desktop screenshot camera bottom-right` (or `off`) sets the camera's corner.
