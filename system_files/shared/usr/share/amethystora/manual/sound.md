# Sound and captions

The desktop's own sounds, what happens to your sound and microphone, and captions and dictation made on this computer.

## Sounds

The desktop's own sounds are Amethystora's **Soft** set: lower and rounder, for a quiet room. The others are
**Glass**, bright, short chimes; **Wood**, warm knocks and taps; and **Retro**, eight-bit blips.

You hear them for:

- a message from a chat app that asks for one (GNOME plays no sound for an ordinary notification), and a text message
  from your [phone](wireless.md#phones);
- plugging in the power, a screenshot, each step of the volume, an error and the bell;
- the desktop having started: a slow chord.

Anything else an app asks for comes from the standard sound theme.

### Choosing a set

Pick a set, or silence, in a terminal:

```bash
ame desktop sounds soft|glass|wood|retro
ame desktop sounds off      # the desktop is silent; apps can still make sounds (a call, music, a game)
```

Control has the same choice under Appearance, in the **Sound** group. Choosing an alert sound in **Settings**, **Sound**,
gives the bell that sound; Control then shows none of the sets as chosen, and `ame desktop sounds soft` goes back to the
whole Soft set.

### Pause when the headphones come off

When the headphones you are listening on are unplugged or go away (a Bluetooth headset out of range or switched off),
every player that is playing pauses, so that nothing bursts out of the laptop in a quiet room.

![Unplugged, and the music pauses](media/sound-unplug-pause.webm)

A notice says **Your headphones went away**, with **Play on speakers** to play on; when the headphones come back while it
shows, it offers **Play**. Picking the speakers yourself while the headphones stay plugged in pauses nothing.

```bash
ame desktop pause-on-unplug on|off    # on as shipped; also in Control
```

### Calls to the headset

Music on the speakers, the call in the headset: with this on, a call's sound goes to the headset whenever one is
connected (Bluetooth, USB, or headphones that are an output of their own), while music stays where it is.

![The call moves, the music stays](media/sound-calls-headset.webm)

- **A call is what the app tells the sound server is a call**; a browser tab's call may not say so.
- **With several**, the headset in use is taken, else one that says it is a headset (before another Bluetooth output). A
  call already in a headset stays there.
- **Send a call back to the speakers** from its row in quick settings, and it stays there.
- **Headphones in the laptop's own jack** share one output with its speakers, so they cannot be split this way.
- **The app's other sounds follow its call** to the headset while it is connected, since the sound server remembers one
  place for each app (by its name).

Turning this off sends the calls it moved back to the system's output and lets the sound server forget them. For an app
whose call ended before, press **Default** in its row in quick settings the next time it plays.

```bash
ame desktop calls-to-headset on|off   # off as shipped; also in Control
```

### Clear voice

**Clear voice** takes background noise and echo out of your microphone: the fan, the keyboard, the street and the room.
It works in every app, as a microphone of its own named **Clear voice**, the one in use while it is on.

![Only your voice gets through](media/sound-clear-voice.webm)

It works only while an app records, and costs some processor time then; nothing is sent or saved. Turn it on at the end
of the microphone's menu in quick settings (shown while an app records), in Control, or here. Off puts back the
microphone you had.

```bash
ame desktop clear-voice on|off        # off as shipped
```

The cleaning is PipeWire's own echo cancel and noise suppression (its webrtc processor).

### Sound presets

**Sound presets** shape what an output plays, kept for each output: headphones keep Flat until you pick otherwise.

| Preset | For |
| --- | --- |
| **Laptop** | Fills out thin laptop speakers |
| **Speech** | Clearer voices and podcasts |
| **Bass** | Music |
| **Flat** | As it comes |

They are off, since a preset changes every app's sound. Once on, the output's menu in quick settings (the arrow beside
the volume) shows the four with the curve of the one chosen.

```bash
ame desktop sound-presets on
ame desktop sound-preset flat|laptop|speech|bass    # the output in use; also in Control
```

Each is PipeWire's own equaliser placed before that output.

## Live captions

Live captions put the words being said in a video, a call or a podcast in a dark box near the bottom of the screen, as
they are spoken. They are made on this computer from the sound it plays, by the Vosk speech recognizer.

![Live captions](media/live-captions.webm)

They are **off**: turn them on with

```bash
ame desktop captions on
```

or **Live captions** on [Control](control.md)'s **Appearance** page. The first time, it says what it downloads and asks:
a speech model of 39 MiB (68 MiB once unpacked), fetched once from alphacephei.com, the makers of Vosk, and checked
against the copy the image knows. After that, **Live captions** in [quick settings](quick-settings.md) turns them on and
off.

### Languages

Captions hear **English** unless you choose another with **Captions language** in Control or in a terminal: French,
Spanish, German, Italian, Turkish, Portuguese, Dutch, Russian or Polish. [Dictation](#dictation) hears the same language.

```bash
ame desktop captions language fr      # es, de, it, tr, pt, nl, ru, pl; en is English
```

Each language's speech model, 31 to 51 MiB, is downloaded once from alphacephei.com when you choose it, after it says so
and asks, and checked against the copy the image knows. Then it works offline like English. [What this machine
sends](what-leaves.md) names every language downloaded.

### Good to know

- **Nothing is kept.** The sound is listened to only while captions are on and an app plays something, in memory. Neither
  it nor the words are recorded, written down or sent, and the words are gone a few seconds after they are shown.
- **Your microphone is never used.** The checked **Live captions** toggle in quick settings is what shows they are on.
- **They are part of the screen**: a screenshot taken or a screen shared while words show has them in it. The box is over
  every window, a video in full screen too, and clicks go through it.
- **They cost** a part of one processor core while speech plays, and about 230 MB of memory while they are on. Silence,
  and an app that is paused, cost next to nothing.
- **They make mistakes** with music, accents and several voices at once.
- **To stop:** `ame desktop captions off` turns them off; `ame desktop captions remove` turns them and dictation off and
  deletes every model; `ame desktop captions status` says how things stand.

## Dictation

Dictation types what you say into the text field you are in: a note, a message, a search. It is made on this computer
by the same recognizer as [live captions](#live-captions), in their language, and it is **off**: turn it on with

```bash
ame desktop dictation on
```

or **Dictation** on [Control](control.md)'s **Appearance** page. If the speech model of the captions' language is not
on this computer yet, it says what it downloads and asks first, as captions do.

### Dictating

Click into a text field, press **Super+Ctrl+Shift+D** and speak. A small pill near the bottom of the screen says
*Listening on this computer only* and shows the words as they come; each sentence you finish is typed into the field.

![Speak, and it types](media/dictation-type.webm)

Press **Super+Ctrl+Shift+D** again to stop. It also stops by itself after 15 seconds without a word, after two minutes,
or when you go to another window.

### What dictation hears and types

- The microphone is listened to only while the pill shows, and GNOME's microphone indicator shows in the top bar
  meanwhile. Nothing is recorded or written down, and nothing is sent anywhere.
- It never types into a password field.
- Most apps take the words as typed text. In a terminal, and in an app that does not take text from the input method,
  each sentence is pasted instead, so it also lands on the [clipboard](clipboard.md#the-clipboard) and in its history.
- Dictation writes what it hears without punctuation, and makes the mistakes captions make with noise and accents.
- `ame desktop dictation off` turns it off, and its shortcut with it.
