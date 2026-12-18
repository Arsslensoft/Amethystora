# Round 9, the strip: checks on the real machine

Each check names the idea, how to do it, and what to expect. Mark PASS, FAIL (with what happened) or NOT DONE (why).

## R9-15 The whole strip at once

- [x] R9-STRIP-01 The key. How: eight windows on the strip, Super+Alt+W. Expect: the strip zooms out until all of it fits, in its order, over the wallpaper; the chosen window is framed in the accent colour; a find box at the top. → PASS (headless, 2026-12-18): 4–5 windows fitted in order over the wallpaper, the focused one framed, find box (shot r915-a)
- [ ] R9-STRIP-02 The pinch. How: pinch four fingers together on the touchpad; then spread them apart. Expect: the whole strip opens; spread, it closes. Three fingers still open the app grid.
- [x] R9-STRIP-03 Click. How: click a window far along. Expect: the view fades, the strip goes to that window at full size, the keyboard in it. → PASS (headless, 2026-12-18): a click on Files went to it, view gone, modal count 0
- [x] R9-STRIP-04 Find. How: type part of an app's name or a title, then Enter. Expect: the others fade; Enter goes to the first found. → PASS (headless, 2026-12-18): "fil" faded the terminals; Enter went to Files
- [x] R9-STRIP-05 Back. How: Escape; then open again and press Super+Alt+W; then click beside the windows. Expect: back to the window you were in, each time. → PASS (headless, 2026-12-18): Escape, the key again, a click on the wallpaper: back, grab released each time; the overview opening closes it too
- [ ] R9-STRIP-06 Live and still. (headless: a still made by `_settle` and turned live by hover, by hand with 4 windows; the 12-window threshold and a playing video NOT DONE) How: a video playing in a browser window near the chosen one, and one fifteen windows away. Expect: the near one plays in the view; the far one is still until the pointer is over it.
- [ ] R9-STRIP-07 The open's time. How: open with 8, 20 and 30 windows, on the iGPU laptop and the NVIDIA desktop at 4K. Expect: within one frame of the overview's opening; no dropped frames in `ame bench` (or the frame clock). [needs: real GPU] → NOT DONE: Lab / real machine
- [x] R9-STRIP-08 Off. How: `ame desktop strip whole off`, Super+Alt+W and the pinch. Expect: nothing happens. → PASS (headless, 2026-12-18): whole-strip false: the key does nothing
- [ ] R9-STRIP-09 Other layouts. How: on French, German and Dvorak layouts press Super+Alt+W. Expect: the view opens as on US. [needs: keyboard layouts] → NOT DONE: Lab keys.py
