# Round 9, the strip: checks on the real machine

Each check names the idea, how to do it, and what to expect. Mark PASS, FAIL (with what happened) or NOT DONE (why).

## R9-15 The whole strip at once

- [x] R9-STRIP-01 The key. How: eight windows on the strip, Super+Alt+W. Expect: the strip zooms out until all of it fits, in its order, over the wallpaper; the chosen window is framed in the accent colour; a find box at the top. → PASS (headless, 2026-12-18): 4–5 windows fitted in order over the wallpaper, the focused one framed, find box (shot r915-a)
- [ ] R9-STRIP-02 The pinch. How: pinch four fingers together on the touchpad; then spread them apart. Expect: the whole strip opens; spread, it closes. Three fingers still open the app grid.
- [x] R9-STRIP-03 Click. How: click a window far along. Expect: the view fades, the strip goes to that window at full size, the keyboard in it. → PASS (headless, 2026-12-18): a click on Files went to it, view gone, modal count 0
- [x] R9-STRIP-04 Find. How: type part of an app's name or a title, then Enter. Expect: the others fade; Enter goes to the first found. → PASS (headless, 2026-12-18): "fil" faded the terminals; Enter went to Files
- [x] R9-STRIP-05 Back. How: Escape; then open again and press Super+Alt+W; then click beside the windows. Expect: back to the window you were in, each time. → PASS (headless, 2026-12-18): Escape, the key again, a click on the wallpaper: back, grab released each time; the overview opening closes it too
- [ ] R9-STRIP-06 Live and still. (headless: a still made by `_stills` and turned live by hover, by hand with 4 windows; the 12-window threshold and a playing video NOT DONE) How: a video playing in a browser window near the chosen one, and one fifteen windows away. Expect: the near one plays in the view; the far one is still until the pointer is over it.
- [ ] R9-STRIP-07 The open's time. How: open with 8, 20 and 30 windows, on the iGPU laptop and the NVIDIA desktop at 4K. Expect: within one frame of the overview's opening; no dropped frames in `ame bench` (or the frame clock). [needs: real GPU] → NOT DONE: Lab / real machine
- [x] R9-STRIP-08 Off. How: `ame desktop strip whole off`, Super+Alt+W and the pinch. Expect: nothing happens. → PASS (headless, 2026-12-18): whole-strip false: the key does nothing
- [ ] R9-STRIP-09 Other layouts. How: on French, German and Dvorak layouts press Super+Alt+W. Expect: the view opens as on US. [needs: keyboard layouts] → NOT DONE: Lab keys.py
- [ ] R9-STRIP-20 The input method comes back. How: in a text editor with an IBus engine, Super+Alt+W, Escape, then type with the engine. Expect: the engine still works without clicking away and back. → PASS in part (headless, 2026-12-19): the key focus is null and no modal after Escape; NOT DONE: an IBus engine
- [ ] R9-STRIP-21 Far windows' pictures arrive one at a time. How: 20 windows, open the view. Expect: the open does not hitch; the far cards fill in nearest first within about a second; `pw-top`/`top`: far apps do not draw while the view is open. → PASS in part (headless, 2026-12-19): 6 windows with 2 live: 4 stills filled in, clones removed; NOT DONE: timings, a real GPU

## R9-16 The wallpaper follows the strip

- [x] R9-STRIP-10 It drifts. How: `ame desktop strip drift on`, five windows, Super+Home and Super+End. Expect: the wallpaper moves a little the same way as the strip, smoothly, no edge shows. → PASS (headless, 2026-12-18): +58 px at the start, −57 at the end of a 1920 screen, scaled 1.06, followed frame by frame (−57 … 22, 47, 58) through the glide
- [x] R9-STRIP-11 Reduce motion. How: Reduce motion on in Control, then glide. Expect: the wallpaper back in its place and still. → PASS (headless, 2026-12-18): back to 0 and scale 1 at once; still through a glide; moves again once reduce motion is off
- [ ] R9-STRIP-12 The power saver. How: choose Power Saver in quick settings, glide. Expect: still; back to Balanced, it moves again. [needs: real power profiles] → NOT DONE: headless shares the real system bus
- [x] R9-STRIP-13 Off. How: `ame desktop strip drift off`. Expect: the wallpaper back in its place at once. → PASS (headless, 2026-12-18)
- [ ] R9-STRIP-14 A workspace picture and two screens. How: a workspace with its own picture, a second screen; glide on each. Expect: each screen's wallpaper follows its own strip; on another workspace, the right picture follows; no slice of one screen's wallpaper shows on the other screen. → NOT DONE: Lab / real machine
- [ ] R9-STRIP-15 Frame time. How: glide back and forth on the iGPU laptop at 4K with drift on and off. Expect: no dropped frames more with it on. [needs: real GPU] → NOT DONE
- [ ] R9-STRIP-22 Nothing kept of what was typed (Memory). How: open the whole strip, type `CANARY-R9-15` in the find box, Escape; then `grep -r CANARY-R9-15 ~ /tmp $XDG_RUNTIME_DIR 2>/dev/null; journalctl --user -b | grep CANARY-R9-15`. Expect: nothing. [needs: real machine]
- [ ] R9-STRIP-23 The frame stays visible. How: 8, then 20 windows; open the whole strip and move the choice with the arrows. Expect: the chosen window's frame is as thick on the screen with 20 windows as with 8, and the hover ring too; the window is whole inside its frame (its right edge and bottom line are not cut off) and the frame lies over its neighbours, not under. → NOT DONE: Lab / real machine
- [ ] R9-STRIP-24 A window that closes while the view is open. How: open the view with a download dialog or a timer app about to quit itself, let it quit. Expect: its card goes, the others stay, Enter and the arrows still work; no error in the journal. Unplug a screen with the view open: it closes and the keyboard is the window's again. → NOT DONE: real machine
- [ ] R9-STRIP-25 Hover. How: 20 windows, move the pointer across the far cards and out. Expect: a card is live only while the pointer is on it, and a still again after; far apps do not draw while it is not. → NOT DONE: real machine
