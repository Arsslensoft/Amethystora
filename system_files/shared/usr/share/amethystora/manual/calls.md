# Calls and other screens

Check yourself before a call, look better in every app, and let another computer extend or see this screen over your home
network.

## How do I look and sound?

A meeting's card in the pill offers **How do I look and sound?**: a small window with your camera, a microphone level
and the name of the microphone in use.

![A look before the call](media/call-mirror.webm)

- **It warns you** when nothing is heard, or when a Bluetooth headset's microphone would lower your sound.
- **It closes by itself** after three minutes, when the screen locks, and when the screen starts being shared. It is not
  offered while the screen is shared.
- **The camera opens only while the window shows**, so its light is on only then, and the privacy dots say so. Nothing is
  recorded or sent.
- **A camera blocked in Security stays blocked**, and the window says it found none.

`ame desktop pill mirror off` takes it out of the card.

## Another screen from what you have

`ame desktop second-screen on` turns an old laptop or tablet into a **second screen** next to this one, over your home
network, with GNOME's own remote desktop.

![An old laptop becomes a screen](media/second-screen.webm)

1. This computer shows a **new twelve-character code**, an address and the certificate's fingerprint.
2. Type the address into any RDP app on the other computer. It has never seen the certificate and says so: **compare the
   fingerprint it shows with the one here before you accept it**.
3. Only then type the code. A virtual monitor appears next to yours.

### Before you start

- **The other computer's keyboard and pointer can use this whole computer**, every window on it, not only its own
  screen.
- **It needs a Security switch**, **Let another computer see or extend this screen** (`ame security remote-screen on`, off
  as shipped), which opens its one port in the firewall's home zone only. It refuses while that switch or the firewall is
  off.
- **A username and password in GNOME Settings' Remote Desktop** cannot be kept while this runs: it says so and asks first.

### How long it lasts

The code stays valid until you turn it off, **lock the screen**, or two hours pass. `ame desktop second-screen off` ends
it and puts the settings back. The certificate is made for this alone, and the service runs for this session only.

Use it at home: across the internet it cannot work, because that needs a relay, and Amethystora runs none.

## Help from someone you trust

`ame desktop help-me on` lets a person on your home network **see your whole screen and nothing more**. They connect with
any RDP app and the new code it shows each time.

![They see, and point only when you allow it](media/help-me-look.webm)

- **Close what is private first**: nothing here promises that windows such as Notes or the Vault are hidden from them.
- **They cannot move the mouse or type** until you allow it with `ame desktop help-me control on`; `control off` takes it
  back.
- **It ends** when you lock the screen (within a second), after an hour, or at once with `ame desktop help-me off`; the
  code is good until then. GNOME shows its own indicator in the top bar while anyone is connected.
- **It needs the same Security switch** (`ame security remote-screen on`, one port in the home zone only).
- **On the home network only.** Reaching a computer behind a router needs a relay both sides can dial out to, and
  Amethystora runs no servers.

## Look good in every call

`ame desktop camera on` blurs what is behind you and evens out the light in every app at once. It is off until you choose
it. Apps then see a second camera, the virtual one: pick it in each app.

![The room behind you blurs](media/camera-blur.webm)

- **It downloads one small model once** (6 MiB, Apache-2.0, checked against the SHA-256 in the image).
- **It turns on only where it is light enough**: it measures what 720p video costs on this computer, and is not offered
  unless that is under 15% of one processor core. Turning an effect on measures again.
- **It runs only while an app has that camera open.** With no camera it ends and does not start again by itself: run
  `ame desktop camera on` after plugging one in.
- **Your video is made here** and never written, logged or sent. Blocking the webcam in [Security](security.md) still
  blocks it.

```bash
ame desktop camera blur on     # or off
ame desktop camera light on    # or off
ame desktop camera off
ame desktop camera remove      # deletes the model
```
