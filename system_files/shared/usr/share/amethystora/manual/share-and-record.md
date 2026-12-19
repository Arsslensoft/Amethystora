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
| **Mail** | A new message in your mail app, with the files attached, or the link or note in its body. |
| **A link for anyone** | Opens Send to anyone's terminal, which says where the file passes and asks first. Files only. |
| **QR code** | A code any phone's camera reads, for a link or a short note. Hidden while the screen is shared. |
| **Copy** | The files, ready to paste in Files, or the link or note as text. |
| **Save to…** | Asks for a folder in the system's own chooser and puts a copy there. Nothing is replaced. |

**The sheet sends nothing by itself.** Each way is a click, and a way that sends over the network (a phone, a computer, a
link for anyone) shows its own window and asks, as it does when you open it yourself. There is no share portal in this
image for an app to call, so an app that wants to share offers **Open with**, **Share** instead; Flatpak apps do the same.

Turn it off with `ame desktop share off` (or Control, **Desktop**, **One share sheet**): **Share** then does nothing, and
`amethystora-share` says why.

## Record a how-to

(Coming with the recorder.)
