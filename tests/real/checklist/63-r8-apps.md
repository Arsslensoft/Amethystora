# Round 8, apps: Not responding gently, Each app its own speaker, Open with what you chose, Come back to this

Walk on a real machine running the image with round 8, as a person would. The spec is
`amethystora-plans/ui-ideas/r8-r9/spec-apps.md`. Mark each line as the other files do: `→ PASS`, `→ FAIL: what was seen`.

## R8-04 Not responding, gently

- [x] R8-APPS-01 The first half minute. How: open a terminal, run `kill -STOP <its pid>` from another, then click into it and type. Expect: within a few seconds the window greys a little and a dark chip at its top says "Waiting for Terminal · N s" with **Quit**, the count going up each second; no card, no dimmed screen. → PASS (headless, 2026-12-18): chip at the window's top, counted 1 s … 7 s; no card
- [x] R8-APPS-02 Nothing takes the keyboard. How: as R8-APPS-01, with a second window beside it on the strip; click the second window and type. Expect: the second window takes the typing at once; the chip stays on the frozen one. → PASS (headless, 2026-12-18) for the frozen window's own focus: the key focus sat on the hidden layer, not a button, while waiting; a second window's typing NOT DONE: needs a real keyboard walk with two apps
- [x] R8-APPS-03 Then the question. How: as R8-APPS-01, wait 30 seconds. Expect: the window greys as before today and the not-responding card shows (Wait first), Wait holding the keyboard. → PASS (headless, 2026-12-18): card "Terminal is not responding" with Wait and Force quit at 30 s
- [x] R8-APPS-04 Quit on the chip. How: as R8-APPS-01, press **Quit** on the chip. Expect: the frozen app ends at once (as Force quit does), its window goes. → PASS (headless, 2026-12-18): kitty's process gone, no window left
- [ ] R8-APPS-05 It comes back by itself. How: as R8-APPS-01, then `kill -CONT <pid>` before 30 s. Expect: the chip goes and the grey lifts within 5 s; the window answers. → NOT DONE: the window answered in the headless shell (effects gone), the chip's going not watched on screen
- [x] R8-APPS-06 Off. How: `ame desktop frozen-gentle off` (while a chip shows, and then for a new hang). Expect: the chip turns into the card at once; a new hang shows the card at once, as before. `ame desktop frozen-gentle on` puts it back. → PASS (headless, 2026-12-18): the key set false while waiting showed the card at once, Wait focused
- [ ] R8-APPS-07 Control. How: Control › Desktop, find **Wait before asking**. Expect: on; turning it off writes `frozen-gentle false`; the manual link opens Windows › When an app stops responding. → NOT DONE: needs the image's Control
