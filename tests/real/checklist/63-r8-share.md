# Round 8, share: checks on the real machine

Each check names the idea, how to do it, and what to expect. Mark PASS, FAIL (with what happened) or NOT DONE (why). The spec is
`plans/ui-ideas/r8-r9/spec-share.md`. Marks `→ PASS (headless, 2026-12-19)` were tried in a headless shell: it has no udev events for
input or video devices, so the card was opened as if a device had arrived (`arriveForTest`) and a udev event was given as a stand-in.

## R8-18 Hello, anything you plug in

- [ ] R8-SHARE-01 A tablet. How: plug in a drawing tablet that was never plugged in here. Expect: within a second one card, "<name> connected", saying which screen it draws on (a button for each screen when there are two or more) and **Pen buttons…**; choosing a screen sets that tablet's `output` (`dconf read /org/gnome/desktop/peripherals/tablets/VID:PID/output`); **Pen buttons…** opens Settings on the tablet's page. → PASS (headless, 2026-12-19): the card showed with one screen; the screens and the setting NOT DONE: needs a tablet and a second screen
- [ ] R8-SHARE-02 A controller. How: plug in or connect a game controller. Expect: a card with its battery (when it has one) and **Test the buttons**; pressing buttons shows "Button N" for the last; **Done** closes. → PASS (headless, 2026-12-19) for the card and the test's start ("Press a button."); the battery and the buttons NOT DONE: needs a controller
- [ ] R8-SHARE-03 A camera. How: plug in a USB camera. Expect: a card with **Mirror**; it opens the small window with the camera (the call card's), the card stays while the window does and goes when the window is closed; not offered while the screen is shared. → PASS (headless, 2026-12-19) for the card and the process start (no systemd user manager there); the window NOT DONE: needs a camera
- [ ] R8-SHARE-04 Once. How: unplug the device, wait, plug it in again. Expect: no card the second time; another device of the same kind gets one. → PASS (headless, 2026-12-19): the same tablet's second arrival made no card, and its two nodes (tablet and pad) made one
- [ ] R8-SHARE-05 Quiet. How: during a call, with Focus on, or while recording, plug in a new device. Expect: no card; after the call the same device (still new) gets one. [needs: a call]
- [ ] R8-SHARE-06 Not a keyboard, mouse or virtual camera. How: plug in a keyboard, a mouse, and start the loopback camera (`ame desktop camera on`). Expect: no card for any. [needs: devices]
- [ ] R8-SHARE-07 Pull out. How: with the card open, unplug the device. Expect: the card goes. [needs: a device]
- [ ] R8-SHARE-08 Off is off, nothing between plugs. How: `ame desktop pill plugged off`, plug in a new device: no card; with it on and nothing plugged, the shell has no timer for it (`Main.extensionManager...pill.plugged._settle` is 0) and no process. Expect: as said. → PASS (headless, 2026-12-19) for the idle part: the settle timer exists only between a plug and its card; the key off NOT DONE in a picture
- [ ] R8-SHARE-09 Nothing kept but the counts. How: after a card, `cat ~/.local/state/amethystora/tally.json`. Expect: under `plugged`, only a type (`plugged-tablet`, …) and the maker's numbers (like `056a-0357`) with a count; no name, no serial; the file is 0600. [needs: a real session for the hourly write]
- [ ] R8-SHARE-10 A screen. How: plug in a monitor. Expect: no card from this idea (a screen's card is R8-07's, which is another group's). NOT DONE: not built here
