# Round 9, settings: Edit it as text, Type that looks right

Walk on a real machine running the image with round 9, as a person would. The spec is
`amethystora-plans/ui-ideas/r8-r9/spec-settings.md`. Mark each line as the other files do: `→ PASS`, `→ FAIL: what was seen`.

## R9-11 Edit it as text, see it at once

- [ ] R9-SETTINGS-01 Off by default. How: on a new account, `gsettings get org.gnome.shell.extensions.amethystora-ui.setup live`; `ame setup save`, change `"window-gap"` in `~/.config/amethystora/setup.json` in Text Editor and save. Expect: `false`; nothing changes until `ame setup apply`.
- [ ] R9-SETTINGS-02 Saved, applied. How: Control › Your setup › Apply the file as you save it: On. Change the tiling's `"window-gap"` to 24 and save in Text Editor (Ctrl+S); then again in `vim` (`:w`, which writes a new file over it). Expect: the gaps change within a second each time, no notification; Control › History lists the change "from your setup file".
- [ ] R9-SETTINGS-03 A mistake. How: write `"magnify": "huge"` in `settings.dock`, save; then delete a comma, save. Expect: a notification "setup.json not applied" naming `settings.dock.magnify` and what it takes; then one saying it is not JSON, with the line; nothing changed either time; fixing it and saving applies it and the notification goes.
- [ ] R9-SETTINGS-04 Apps wait. How: add `{"app": "org.gnome.Maps", "origin": "flathub"}` to `flatpaks.system` and change one setting, save. Expect: the setting changes; a notification says one app waits, **Apply in a terminal** opens `ame setup apply`, which lists Maps and asks first. Nothing was installed before that.
- [ ] R9-SETTINGS-05 Canary. How: with it on, put `"CANARY-R9-11"` as a dock magnify value, save, read the notification, dismiss it. Expect: `grep -r CANARY-R9-11 ~/.local/state ~/.cache /tmp /var/tmp 2>/dev/null; journalctl --user -b | grep CANARY-R9-11` find nothing (the file itself aside).
- [ ] R9-SETTINGS-06 Off is off. How: turn it off; save a change. Expect: nothing applied; `ls -l /proc/$(pgrep -x gnome-shell)/fd | grep -c inotify` is as before it was on.
- [ ] R9-SETTINGS-07 A save is cheap, and an extension waits. How: with it on, save the file twice unchanged (`time` is not needed: watch `top` or `systemd-cgtop` for a burst), then add an installed but disabled extension's id under `extensions` and save. Expect: the first save sets what the file names, the second does nothing, the third says "1 waiting" with **Apply in a terminal** and `gnome-extensions list --enabled` does not show the extension; `ps` shows no `flatpak`, `brew`, `podman` or `rpm-ostree` started by a save.

## R9-03 Type that looks right

- [ ] R9-SETTINGS-10 Balanced is as before. How: on a new account, Control › Appearance › How letters are drawn. Expect: Balanced chosen; `gsettings get org.gnome.desktop.interface font-rendering` is `'automatic'`, `font-antialiasing` `'rgba'`; no `~/.config/environment.d/60-amethystora-letters.conf`.
- [ ] R9-SETTINGS-11 Sharp at once. How: pick Sharp. Expect: Control's own text and an open Text Editor redraw thinner and snapped at once; `font-rendering` `'manual'`, `font-hinting` `'full'`; no environment.d file.
- [ ] R9-SETTINGS-12 Like print. How: pick Like print; Control says "It is complete after you log in again". Open a new Text Editor from the dock and Firefox, log out and in, open them again. Expect: after logging in again the top bar, the dock and every app draw the fuller strokes (compare a screenshot of the same paragraph with Balanced at 1× and at 2×); the environment.d file holds the one FREETYPE_PROPERTIES line and `systemctl --user show-environment | grep FREETYPE` shows it; a Flatpak GTK 4 app and a Chromium-based app take it too (say which did not).
- [ ] R9-SETTINGS-13 One choice for every screen. How: with a second screen of another density, pick each in turn. Expect: both screens change together; nothing restarts.
- [ ] R9-SETTINGS-14 Back. How: pick Like print, then run Reset settings (Control › System) and look at `systemctl --user show-environment | grep FREETYPE`, then log in again. Expect: the keys reset, the environment.d file gone and the variable gone from the user manager without a login; after the next login the strokes as before; Reset's undo brings Like print back with its file and the variable.
- [ ] R9-SETTINGS-15 Its history. How: pick Sharp, then Like print, then open Control › History. Expect: two lines, "How letters are drawn: Balanced → Sharp" and "Sharp → Like print"; **Put back** on the newest sets Sharp again (its keys, no environment.d file).
