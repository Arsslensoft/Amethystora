# Round 8, settings: Why is this off?, Settings with a past

Walk on a real machine running the image with round 8, as a person would. The spec is
`amethystora-plans/ui-ideas/r8-r9/spec-settings.md`. Mark each line as the other files do: `→ PASS`, `→ FAIL: what was seen`.

## R8-16 Why is this off?

- [ ] R8-SETTINGS-01 A reason and its step. How: turn **Phone pairing** off in Control › Desktop, then look at **Ring the phone**. Expect: it is greyed, "Turn Phone pairing on first." under it, and **Go to Phone pairing** beside it; pressing that scrolls to the Phone pairing card on the same page. With pairing on, neither line shows.
- [ ] R8-SETTINGS-02 Across pages. How: turn the AI agent off (Control › AI agent), go to any other page and search for "Ask about a selection", or open `amethystora-control agent agent-selection`. Expect: "The agentic features are off." and **Go to Agentic features**, which shows the AI agent page at that card.
- [ ] R8-SETTINGS-03 Security only opens. How: with Security's "Let another computer see or extend this screen" off, look at Control › Desktop › Sharing. Expect: both switches greyed with the reason, and **Open Security** opens Security on its Network page; nothing in Security changed by itself, and Control has no switch for it.
- [ ] R8-SETTINGS-04 No step where none exists. How: on a machine without a sealed image or a light sensor, find a greyed entry whose reason is the hardware or the image (for example the boot menu's artwork on a sealed machine, or the battery limit on a desktop). Expect: the reason alone, no button.

## R8-17 Settings with a past

- [ ] R8-SETTINGS-10 A change and its past. How: in Control › Appearance change the accent, then open Control › History. Expect: the newest line is the accent, "old → new · by Control · the time", with **Put back**; pressing it sets the old accent, and a new line "by Control" says so.
- [ ] R8-SETTINGS-11 By whom. How: `ame desktop dock size large` in a terminal; with the agent on and allowed to change, ask it to turn Night Light on; save a setup file with a changed tiling gap and `ame setup apply`. Expect: History shows "by a command", "by the AI agent" and "by a command" (the apply) for each, with the value before.
- [ ] R8-SETTINGS-12 Only what Amethystora writes. How: change Night Light and the wallpaper in GNOME's Settings, name a workspace, and add a custom shortcut whose command is `echo CANARY-R8-17`. Expect: none of them in History; `grep -r CANARY-R8-17 ~/.local/state ~/.cache /tmp` finds nothing; `ls -l ~/.local/state/amethystora/settings-history.json` is `-rw-------`.
- [ ] R8-SETTINGS-13 Canary through ame. How: `ame desktop space-names on`, then name a workspace `CANARY-R8-17` and change the tiling's gap with `ame desktop` commands in one terminal session. Expect: the gap is in History, the name is not; `grep -r CANARY-R8-17 ~/.local/state/amethystora` finds nothing.
- [ ] R8-SETTINGS-14 Off is off. How: Control › History › Keep a history of your settings: Off, then change the accent. Expect: no new line; the file's time does not change; `ame setup history on` starts again from the next change. `ame setup history forget` deletes the file.
- [ ] R8-SETTINGS-15 The terminal still works. How: `ame update check` (or any long command) and Ctrl+C it; `ame` with no arguments. Expect: as before: the list, Ctrl+C stops the command, the exit code is the command's (`echo $?`).
