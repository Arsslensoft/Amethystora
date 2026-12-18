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
