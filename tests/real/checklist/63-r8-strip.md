# Round 8, the strip: no window steals your typing, widths, folding, back, pairs, carrying, resting

Walk on a real machine running the image with rounds 8 and 9, as a person would. The spec is
`amethystora-plans/ui-ideas/r8-r9/spec-strip.md`. Mark each line as the other files do: `→ PASS`, `→ FAIL: what was seen`.

## R8-01 No window steals your typing

- [x] R8-STRIP-01 A window that opens while you type waits. How: type in a terminal; while typing, start Files from outside it (another terminal tab's `sleep 2; nautilus --new-window &` and go on typing in the first). Expect: Files takes its place right of the terminal, the strip does not glide, every letter lands in the terminal, the pill says **Files is waiting** with **Show**. → PASS (headless, 2026-12-18): typed text stayed in kitty, Files at its place, pill "Files is waiting · Show"
- [x] R8-STRIP-02 Show takes you there. How: press **Show** in the pill. Expect: the strip glides to Files and it has the keyboard; the line goes. → PASS (headless, 2026-12-18)
- [x] R8-STRIP-03 What you start from the window you are in comes forward. How: in the terminal type `gnome-system-monitor &`, Enter, and keep typing. Expect: System Monitor opens and takes the keyboard. → PASS (headless, 2026-12-18): its process descends from kitty's, focused
- [ ] R8-STRIP-04 Launches come forward. How: while typing in one window, open an app from the dock, from search (Super, type, Enter) and from a link in a chat app (Flatpak). Expect: each comes forward and takes the keyboard. [needs: real session with Flatpak apps] → NOT DONE: needs a real launch with a startup sequence and a Flatpak activation token
- [ ] R8-STRIP-05 Ctrl+N and dialogs. How: in Text Editor type, press Ctrl+N, and Ctrl+O. Expect: the new window and the dialog come forward. → NOT DONE: Lab / real machine
- [ ] R8-STRIP-06 An autostarted app and an Xwayland app. How: log in and start typing at once while an autostarted app (Element) opens; run an X11 app that opens a window by itself. Expect: they wait, with the pill's line. [needs: real login, Xwayland app] → NOT DONE: needs a real login
- [x] R8-STRIP-07 Off is as before. How: `ame desktop strip typing off`, repeat R8-STRIP-01. Expect: Files takes the keyboard and the strip glides to it, as before. → PASS (headless, 2026-12-18)
- [ ] R8-STRIP-08 Nothing kept. How: after R8-STRIP-01, `grep -r "is waiting" ~/.local ~/.config /tmp 2>/dev/null; journalctl --user -b | grep -i waiting`. Expect: nothing. → NOT DONE: real machine

## R8-02 Each app opens at its own width

- [ ] R8-STRIP-09 Asked once. How: open a terminal, press Super+R until it is at 38%, wait 3 s; later (or another day) give it 38% again. Expect: the pill asks **Open Terminal at this width from now on?** with **Remember**. Stepping through 38, 50, 62% quickly counts only where it stopped.
- [ ] R8-STRIP-10 Remembered. How: press **Remember**, open a new terminal window. Expect: it opens at 38%; Tiling settings › Window rules lists `{"wm_class":"kitty","preferredWidth":"38%"}` and deleting it there brings back the old width.
- [ ] R8-STRIP-11 A drag counts. How: drag a Files window's edge to about a third, twice. Expect: the question, at the nearest 5%.
- [ ] R8-STRIP-12 Never asked again, and nothing private. How: after the question (remembered or not), give the same app the same width twice more; then `cat ~/.local/state/amethystora/tally.json`. Expect: no question; the file (0600) holds only `tiling` › `width-NN` and `width-asked` by window class and counts, never a title.
- [ ] R8-STRIP-13 Off. How: `ame desktop strip widths off`, repeat R8-STRIP-09 with another app. Expect: no question, and no new count in tally.json.
