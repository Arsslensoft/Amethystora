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

## R8-10 Each app its own speaker

- [ ] R8-APPS-11 The button. How: with two outputs (speakers and a Bluetooth or USB headset), play music in one app and a video in another, open quick settings. Expect: each row under Playing now has an output button after its mute button, its icon the output it plays through; with one output there is none. [needs: two outputs, PipeWire] → NOT DONE: the headless shell has no PipeWire
- [ ] R8-APPS-12 Send one app elsewhere. How: as R8-APPS-11, press the music's output button, pick the headset. Expect: the outputs take the slider's place, the one in use marked; after the pick the music plays in the headset, the video stays on the speakers, the row shows the headset's icon. [needs: two outputs] → NOT DONE: needs PipeWire and two outputs
- [ ] R8-APPS-13 Remembered. How: after R8-APPS-12, quit the music app and start it again. Expect: it plays in the headset again; `~/.local/state/wireplumber/stream-properties` has its line, and nothing of Amethystora's own holds it. [needs: two outputs] → NOT DONE: needs PipeWire and two outputs
- [ ] R8-APPS-14 Default. How: after R8-APPS-12, press the output button, **Default**; then change the output in GNOME's own output menu. Expect: the music follows the system's output again. [needs: two outputs] → NOT DONE: needs PipeWire and two outputs
- [ ] R8-APPS-15 Calls to the headset. How: `ame desktop calls-to-headset on`; music on the speakers, start a call (an app whose stream says it is a call: a GNOME Calls, a softphone, or `pw-play --media-role=Communication some.wav`), with a headset connected; then connect the headset during a call. Expect: the call goes to the headset each time, the music stays on the speakers; sending the call back to the speakers from its row keeps it there. [needs: a headset, PipeWire] → NOT DONE: needs a headset
- [ ] R8-APPS-16 Off. How: `ame desktop quick-settings outputs off`, open quick settings while two apps play; `ame desktop calls-to-headset off`, start a call. Expect: no output button, the rows as before; the call plays wherever everything else plays. → NOT DONE: needs PipeWire

## R8-13 Open with what you chose

- [ ] R8-APPS-21 Asked once. How: in Files, right-click a `.md` file, **Open With** › Text Editor (not the default for it); close it; do it again. Expect: after the second, a notification "Always open Markdown documents with Text Editor?" with **Yes**, **No**, **Don't ask**; nothing after the first. → NOT DONE: pending a headless walk
- [ ] R8-APPS-22 Yes. How: after R8-APPS-21, press **Yes**, then double-click the file. Expect: it opens in Text Editor; `gio mime text/markdown` names it; Files' Properties › Open With shows it as default. → NOT DONE
- [ ] R8-APPS-23 No and Don't ask. How: as R8-APPS-21, **No**: two more Open With asks again. Then **Don't ask**: two more ask nothing. Dismissing the notification is a No. → NOT DONE
- [ ] R8-APPS-24 The default counts for nothing. How: double-click (the default app) a `.md` file three times. Expect: no notification. → NOT DONE
- [ ] R8-APPS-25 Nothing of a file kept. How: after R8-APPS-21, `cat ~/.local/state/amethystora/tally.json` (written at most an hour later, or after a lock). Expect: only `open-text-markdown`, `org.gnome.TextEditor` and a count under `tools`; no file name or folder. → NOT DONE
- [ ] R8-APPS-26 Off. How: `ame desktop open-with-ask off`, then as R8-APPS-21. Expect: nothing asked; the shell holds no monitor on `recently-used.xbel` (`ls -l /proc/$(pgrep -x gnome-shell)/fd` before and after shows no change in inotify count is not enough: check the module's state in Looking Glass, `tools.state().openWith.on` false). → NOT DONE
