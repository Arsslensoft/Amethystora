# Comfort and reading

Switches for a calmer, clearer desktop, and help with seeing and reading what is on it.

## Comfort

Control's **Appearance** page has a **Comfort** group; `ame desktop comfort` alone shows how each is set.

![Glass turns solid](media/reduce-transparency.webm)

| Switch | What it does | In a terminal |
| --- | --- | --- |
| **Reduce transparency** | Every glass surface in the theme's solid colours, with nothing blurred, which also costs less | `ame desktop comfort reduce-transparency on` |
| **Reduce motion** | Animations that travel (the dock's, a window going down to the dock) fade in place instead. It is GNOME's own Reduced Motion, which apps follow too | `ame desktop comfort reduce-motion on` |
| **Increase contrast** | GNOME's High Contrast (Settings, Accessibility): solid glass, a strong outline in the text colour round every surface and control, no dimmed text. libadwaita apps follow (see [Colours in applications](themes.md#colours-in-applications)) | `ame desktop comfort increase-contrast on` |
| **Animation speed** | Snappy, normal (the image's), relaxed, or off, without touching GNOME's own Animations switch | `ame desktop animation-speed relaxed` |
| **Text size** | 90 to 150 percent, apart from the screen's scale, which stays whole. It is GNOME's text scaling: the shell and Amethystora's apps follow at once, other apps at their next start | `ame desktop text-size 115` |

For the first three, `off` in place of `on` goes back.

- **Reduce motion also counts as on** with **Animations** off in Settings, Accessibility, on a screen drawn without a
  graphics card's help (some virtual machines) and on a remote desktop. It turns travel into fades whatever the speed.
- **The power saver** (quick settings' power menu) makes the glass solid and every animation take half its time while it is
  on. Nothing here turns it on by itself.

### The light desktop

The look without the costly parts, for a computer without a graphics card: the glass is solid, motion is short and
simple, and the dock shows no live window previews.

A computer that draws without a graphics driver, or has less than 8 GB of memory, is offered it once in a notification after
the first login (and again if its graphics change); either answer is remembered. Control's **Light desktop** switch, or:

```bash
ame desktop light-desktop on    # off to go back
```

## Seeing and reading

GNOME has a screen reader, zoom and large text in Settings, **Accessibility**. Amethystora adds the ones below, in
Control's **Appearance** page, group **Seeing and reading**, and with `ame desktop access` (alone, it shows how each is
set). All are off until you choose them.

### Colour filters

A filter over the whole screen, every app and the desktop itself, to pull apart colours your eyes mix up.

![Red and green pulled apart](media/colour-filter.webm)

| Filter | For | In a terminal |
| --- | --- | --- |
| **Red (protan)** | Reds and greens, for an eye with a red weakness | `ame desktop access filter protan` |
| **Green (deutan)** | Reds and greens, for an eye with a green weakness | `ame desktop access filter deutan` |
| **Blue-yellow** | Blues and yellows | `ame desktop access filter tritan` |
| **Grey** | Everything in grey, for fewer distractions | `ame desktop access filter grey` |
| **None** | Takes the filter and its tile away | `ame desktop access filter none` |

The strength is **Half**, **¾** or **Full** (`ame desktop access strength 75`; any number from 25 to 100). While a
filter is chosen, quick settings has a **Colour filter** tile to turn it off and on and pick another filter or strength.

#### What the filter covers

- **Screenshots are saved without the filter**, in the apps' own colours, so they look right to everyone.
- **Recordings and screen shares may show the apps' own colours**: for a whole screen it depends on the program that
  makes it; an area or a window never shows the filter.
- **Not filtered:** the lock screen, a screen in HDR (it says so the first time), and the pointer (except in some virtual
  machines). Zoom's magnified picture is.
- **It costs a little speed and battery** while it is on, in a fullscreen game too.

### The reading ruler

A band that follows the pointer, for anyone who loses their line: dyslexia, tired eyes, long pages. **Super+Ctrl+R**
hides it and shows it again.

![The reading ruler](media/reading-ruler.webm)

It lies across the window you are using while the pointer is over it, else across the screen, and is as tall as a
line of text (taller when you make text larger in Settings).

- **Band**: a highlighter's yellow band: `ame desktop access ruler band`.
- **Dim the rest**: the window (or screen) above and below the line is veiled: `ame desktop access ruler dim`.
- **Underline**: a line in the theme's accent under the line you read: `ame desktop access ruler underline`.

`ame desktop access ruler off` turns it off, and its shortcut with it. The ruler shows in screenshots.

### Reading aloud

With `ame desktop access read-aloud on`, select text in any app and press **Super+Ctrl+S**: it is read aloud on this
computer with the screen reader's voice. Nothing is sent anywhere, and no screen reader needs to be on.

![Select, and it is read aloud](media/read-aloud.webm)

- **The live pill** says **Reading aloud**, with **Stop** and the speed, which steps through 1×, 1.5×, 2× and 0.75× from the
  next sentence (roughly).
- **Super+Ctrl+S** again stops too, and also cuts short the sentence the screen reader is saying at that moment.
- **A long selection** is read up to about twenty thousand characters.
- **The voice** is eSpeak NG through Speech Dispatcher, as Orca's is; other voices Speech Dispatcher knows can be set in its
  own settings.

### Click with the keyboard

Press **Super+Alt+K** in any window: a small letter appears on each button, link, box, tab and menu item. Type a control's
letters to click it (a text field gets the cursor instead).

![Type the letter to click](media/click-letters.webm)

Turn it on with `ame desktop access letters on`, or **Click with the keyboard** in [Control](control.md). `Backspace` takes
back a letter; `Escape`, a click or a letter that matches nothing takes them away. With many controls each has two letters.

- **GTK apps** (Settings, Files, Amethystora's own) say the most about their controls.
- **Firefox and Chromium or Electron apps may show no letters**: they say what their controls are only while a screen reader
  runs.
- **Nothing is read before Super+Alt+K** and nothing is kept after. It is what screen readers use, the window's
  accessibility tree.

`ame desktop access letters off` turns it off, and its shortcut with it.
