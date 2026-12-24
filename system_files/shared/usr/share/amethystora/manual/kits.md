# Kits

A kit is the dozen or so apps that electronics, music or security work needs, picked for you, shown first and installed
in one go. Each app comes from Flathub, and a kit changes nothing else.

![One kit, and its apps arrive](media/kit-add.webm)

```bash
ame apps kit list             # the kits, and how much of each is here
ame apps kit show electronics # each app in it, and why
ame apps kit add electronics  # install what is missing, after showing it and asking
```

[Control](control.md)'s **Apps** page has the same list under **Kits**, with **Show** and **Add** on each. Both open a
terminal, since adding asks first.

## The kits

| Kit | For | Apps |
| --- | --- | --- |
| Electronics | Draw schematics, lay out circuit boards, simulate circuits and program microcontrollers | KiCad, LibrePCB, Arduino IDE, Qucs-S, QElectroTech, GTKWave, OpenSCAD |
| CAD and 3D printing | Design a part, slice it and print it | FreeCAD, OpenSCAD, LibreCAD, Blender, PrusaSlicer, OrcaSlicer, UltiMaker Cura |
| Music production | Record, arrange, mix and score music | Ardour, LMMS, Hydrogen, MuseScore, Audacity, Carla, qpwgraph |
| Streaming | Stream or record video, edit it and make the pictures around it | OBS Studio, Kdenlive, Easy Effects, Audacity, Inkscape, Krita, VLC |
| Game development | Make a game: the engine, the art, the levels and the sound | Godot Engine, Blender, Krita, Inkscape, Tiled, LibreSprite, Pixelorama, Audacity |
| Data science | Look at data, test an idea and draw the result | JASP, GNU Octave, LabPlot, Cantor, DB Browser for SQLite, DBeaver Community, QGIS |
| Security lab | Look at traffic, programs and web apps you have the right to test | Wireshark, ZAP, Ghidra, Cutter, ImHex, Boxes |
| Security hardware | Work with radios, card tools and firmware files of your own | qFlipper, Chameleon Ultra GUI, Gqrx, Tauno Monitor, toolBLEx, ImHex, UEFITool |

`ame apps kit list` shows the word to type for each kit, such as `hardware-lab` for Security hardware.

The apps are free software, picked for what the work needs, from those Flathub has. A kit is a starting
point: it is not a list of the only apps for the work, and you can add or remove any of them yourself.

## Adding a kit

`ame apps kit add electronics` shows what the kit is for and each app with the reason it is there, then what it would
install, and asks **Go ahead?** before anything is fetched.

- **An app you have already** is left as it is, so adding a kit twice, or two kits that share an app, installs each app
  once.
- **It never takes anything away,** and nothing is installed into the system image.
- **For every account on the computer,** as Flathub's apps are; they update with the rest.
- **Sandboxed, and without X11,** as [Flatpak apps are](software.md#what-flatpak-apps-may-not-do) here.

## Taking a kit away

```bash
ame apps kit remove electronics
```

It asks about each of the kit's installed apps, so that you keep what you use: say no and it stays. An app that a second
kit also names, or that you installed yourself, is asked about like the rest. An app's data goes to the trash, and `ame
apps undo-uninstall APP` brings the app and its data back until the trash is emptied.

## What a kit does not hold

- **Libraries and command-line tools.** Python, R and Jupyter packages come from Homebrew or a container ([Packages from
  other distributions](containers.md)).
- **Anything that is not an app from Flathub:** no setting, no Homebrew package, no container and no remote. A kit is a
  [setup file](setup.md) with its apps part only.
- **Access to devices.** Serial ports and card tools are root's until [lab devices](devices.md#lab-devices) are on. The
  Proxmark client is not on Flathub: it runs from a [security lab](security-lab.md) box with the serial port passed in.
- **Security that is not an app.** The security lab kit turns on none of Amethystora's own protection and takes none
  away.

### Your own kit

Write the apps you want in a setup file, as [Your setup in a file](setup.md) describes, keep it in git and
run `ame setup apply FILE` on a new machine: that is how a kit from anyone else is used. The kits above are
the image's own and live in `/usr/share/amethystora/kits`.

## Questions

**An app is not in the kit I wanted.** The kits are short on purpose. Find the app in Bazaar, or with
`flatpak search`, and install it as any other.

**An install stopped part way.** Run the same command again: it installs what is still missing.
