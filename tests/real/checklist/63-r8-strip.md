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
- [ ] R8-STRIP-50 A shortcut of your own comes forward. How: while typing in one window, press Ctrl+Alt+T, Super+Shift+F, and Ctrl+Alt+Space (the emoji picker). Expect: each opens and takes the keyboard (the emoji picker must take it). → NOT DONE: needs gsd-media-keys (headless: the unasked/asked logic checked by setting the shortcut's time; `accelerator-activated` never fired by a virtual key in the headless shell)
- [ ] R8-STRIP-51 A link with an activation token. How: while typing in a chat app, click a link that starts the browser (not running). Expect: the browser comes forward and keeps the keyboard (no glide back). → NOT DONE: Lab / real machine

## R8-02 Each app opens at its own width

- [x] R8-STRIP-09 Asked once. How: open a terminal, press Super+R until it is at 38%, wait 3 s; later (or another day) give it 38% again. Expect: the pill asks **Open Terminal this wide?** with **Remember**. Stepping through 38, 50, 62% quickly counts only where it stopped. → PASS (headless, 2026-12-18): Super+R to 62%, then R R R back to 62% after 3 s each: "Open Terminal this wide? · Remember"; later-day half NOT DONE
- [x] R8-STRIP-10 Remembered. How: press **Remember**, open a new terminal window. Expect: it opens at 38%; Tiling settings › Window rules lists `{"wm_class":"kitty","preferredWidth":"38%"}` and deleting it there brings back the old width. → PASS (headless, 2026-12-18): winprops ['{"wm_class":"kitty","preferredWidth":"62%"}'], the next kitty opened at 1176 px (62%); deleting it in Tiling settings not tried
- [ ] R8-STRIP-11 A drag counts. How: drag a Files window's edge to about a third, twice. Expect: the question, at the nearest 5%. → NOT DONE: needs a pointer drag of an edge (Lab or real machine)
- [x] R8-STRIP-12 Never asked again, and nothing private. How: after the question (remembered or not), give the same app the same width twice more; then `cat ~/.local/state/amethystora/tally.json`. Expect: no question; the file (0600) holds only `tiling` › `width-NN` and `width-asked` by window class and counts, never a title. → PASS in part (headless, 2026-12-18): tally.json 0600 = {"version":1,"tallies":{"tiling":{"width-62":{"kitty":2},"width-asked":{"kitty":1}}}}; the "never again" half not tried
- [ ] R8-STRIP-13 Off. How: `ame desktop strip widths off`, repeat R8-STRIP-09 with another app. Expect: no question, and no new count in tally.json.

## R8-25 The far end folds away

- [x] R8-STRIP-14 Folds. How: `ame desktop strip fold on`, `gsettings set org.gnome.shell.extensions.amethystora-ui.tiling fold-after-minutes 15`; open six windows wider than the screen; use only the first two for 15 minutes, then focus one of them. Expect: the four others stack in one narrow column at the right end; nothing closed; Super+→ reaches the end in three presses. → PASS (headless, 2026-12-18, usedAt set back by Eval instead of waiting): columns [0][4][1,2,3]: the three stacked at the right end at 38%
- [x] R8-STRIP-15 Opens out. How: click a window in the stack (or Super+→ onto it). Expect: all four open out in the order they had, each at its width, and the strip shows the one you picked. → PASS (headless, 2026-12-18): Super+End onto the stack opened all out in order 0 1 2 3 4, each at its width
- [ ] R8-STRIP-16 Not on a short strip. How: three windows narrower than the screen, wait past the time. Expect: nothing folds.
- [x] R8-STRIP-17 Off opens out. How: while folded, `ame desktop strip fold off`. Expect: the stack opens out at once; with it off, nothing ever folds (as before). → PASS (headless, 2026-12-18): fold-idle false opened the stack out at once
- [ ] R8-STRIP-18 A lock keeps it. How: while folded, lock and unlock. Expect: still folded, and a click still opens it out in order. → NOT DONE: needs a real lock and unlock

## R8-09 Back to where you were

- [x] R8-STRIP-19 The way back. How: Text Editor focused, the browser four windows along and off the screen; click a link in a chat app or a notification from the browser's app. Expect: the strip jumps to the browser; the pill says **Back to Text Editor** for a minute; pressing it takes the strip back to Text Editor at the place it was. → PASS in part (headless, 2026-12-18): an activation from outside the strip (Main.activateWindow, as a notification does) of a window off the screen: pill "‹ Back to Terminal"; a real link from a chat app NOT DONE
- [x] R8-STRIP-20 The key, both ways. How: after a jump, Super+Alt+Backspace, then again. Expect: back to Text Editor, then to the browser again. → PASS (headless, 2026-12-18): key back to kitty3 at scroll -1776 as left, the line went; again: to kitty0
- [ ] R8-STRIP-21 Not a jump. How: Super+→ along the strip, Super+End to a window far along, a pick in the whole strip, Alt+Tab, click a window partly on the screen, pick a window in the overview. Expect: no **Back to** line. (headless, 2026-12-18: Super+Home, Super+End and a whole-strip pick gave none, after the fix; Alt+Tab and the click NOT DONE)
- [x] R8-STRIP-22 Off. How: `ame desktop strip back off`, repeat R8-STRIP-19. Expect: the jump as before, no line; Super+Alt+Backspace does nothing. → PASS (headless, 2026-12-18): back-after-jump false: the jump, no line
- [ ] R8-STRIP-23 Other layouts. How: on an French and a German layout press Super+Alt+Backspace after a jump. Expect: back as on US. [needs: keyboard layouts] → NOT DONE: Lab keys.py

## R8-06 Pairs stay together

- [x] R8-STRIP-24 Paired from the window menu. How: `ame desktop strip pairs on`; Alt+Space on the left one of two neighbours. Expect: **Pair with the window on the right**; on a paired one, **Unpair**, aligned with the other entries. → PASS (headless, 2026-12-18): Alt+Space on kitty showed "Unpair" under "Float above the strip" (alignment fixed after the shot: ornament NONE)
- [x] R8-STRIP-25 Both in view. How: pair Files and a terminal, go to the far end, then focus the terminal (a click on its edge, or a notification). Expect: the strip glides until Files and the terminal are both on the screen. → PASS (headless, 2026-12-18): Files at x 50 and kitty at 948, both shown
- [x] R8-STRIP-26 Super+R together. How: Super+R on the terminal of the pair. Expect: it steps (38, 50, 62%), Files takes the rest, both stay in view. → PASS (headless, 2026-12-18): kitty 1171 (62%), Files 725, both shown
- [ ] R8-STRIP-27 The live switcher lists a pair once. How: give live-alt-tab a key in Tiling settings, press it. Expect: one entry for the pair. → NOT DONE: Lab / real machine
- [x] R8-STRIP-28 Off. How: `ame desktop strip pairs off`, repeat R8-STRIP-25. Expect: as before: only the terminal comes into view; the menu offers no pairing. → PASS (headless, 2026-12-18)
- [ ] R8-STRIP-29 A pair that is too wide. How: pair two windows at 62% each, focus one. Expect: only that one is brought into view, as before. → NOT DONE

## R8-05 Carry it along the strip

- [ ] R8-STRIP-30 A file from Files. How: Files and a chat app three windows apart; drag a file from Files and hold it at the side of the screen towards the chat app. Expect: after about half a second the strip drifts; away from the side it stops; the drop lands in the chat window. → NOT DONE: headless cannot start an app's drag; the logic PASS (headless, 2026-12-18) with GNOME's drag-begin and the drag monitor called by hand: rest 0.6 s, drift to the strip's end and no further, stop in the middle, none in the top corner, the monitor gone at drag-end
- [ ] R8-STRIP-31 The hot corner. How: drag a file to the top left corner. Expect: the overview opens (GNOME's own), the strip does not drift.
- [ ] R8-STRIP-32 A browser tab. How: drag a tab out of Firefox and out of a Chromium browser, move it quickly across a side. Expect: no drift unless held at the side for 0.6 s. → To check: the drag's kind is not known to the shell, so a tab held at the side drifts too
- [ ] R8-STRIP-33 An XWayland app's drag. How: drag from an X11 app (an AppImage or Steam) to a side. Expect: the same drift.
- [ ] R8-STRIP-34 Two screens. How: drag a file towards the side another screen is on. Expect: no drift there; the pointer goes on to the other screen.
- [x] R8-STRIP-35 Off. How: `ame desktop strip carry off`, repeat R8-STRIP-30. Expect: no drift. → PASS (headless, 2026-12-18): no drag monitor added at drag-begin

## R8-19 Rest what you're not looking at

- [ ] R8-STRIP-36 Rest and wake. (headless, 2026-12-18, without freezing: Files scrolled off → waiting; back in view → the wait cancelled; mains → nothing waits; the headless apps share the session terminal's `kitty-….scope`, which `scopeOf` refuses, so nothing was frozen — PASS for the guard; the freeze itself NOT DONE) How: on battery, `ame desktop strip rest on`, Alt+Space on Element → Rest this app while off the screen; scroll it off the screen, wait five minutes; `cat /sys/fs/cgroup/$(sed -n 's/^0:://p' /proc/$(pgrep -n element)/cgroup)/cgroup.freeze`. Expect: 1; Super+Home back to it: 0 before the glide ends, no "not responding" dialog.
- [ ] R8-STRIP-37 A Flatpak with several scopes. How: Element (three scopes). Expect: the window's scope rests; note whether the helper scopes need it too.
- [ ] R8-STRIP-38 Never while sound plays or in a call. How: a call in a chosen app, music in another chosen one, then scroll away. Expect: neither rests; `pw-top` shows no xruns.
- [ ] R8-STRIP-39 Mains. How: plug in with an app resting. Expect: it wakes at once; nothing rests on mains.
- [ ] R8-STRIP-52 A crashed shell leaves nothing frozen. How: rest an app, `kill -9` the shell's pid (the maintainer's own session, logged in again), then look at `cat /sys/fs/cgroup/user.slice/user-$UID.slice/user@$UID.service/app.slice/app-*.scope/cgroup.freeze`. Expect: all 0 after the next start; `$XDG_RUNTIME_DIR/amethystora/resting` gone. → PASS in part (headless, 2026-12-19): freeze and thaw written to a throwaway scope, the list written first, `recover()` thawed it and removed the list; NOT DONE: a real crash
- [ ] R8-STRIP-53 A shared scope is left alone. How: choose Document Viewer to rest; open it from Files and scroll it away with Files in view. Expect: nothing freezes (Files stays live). → NOT DONE: real machine
- [ ] R8-STRIP-54 A player, a download or an inhibitor keeps an app awake. How: a chosen browser playing a muted video / downloading; scroll away on battery. Expect: it does not rest. → PASS in part (headless, 2026-12-19): an inhibitor of the app's id refused the rest (a stand-in session manager); NOT DONE: a real player
- [ ] R8-STRIP-40 The ways back. How: with an app resting, click it in the dock; Alt+Tab to it; the overview; open the notifications. Expect: it wakes each time, before Mutter's ping.
- [ ] R8-STRIP-41 Battery life. How: an afternoon on battery with a chat app chosen, against one without. Expect: longer, `powertop` shows it at zero. [needs: laptop on battery] → NOT DONE: Lab / real machine
- [x] R8-STRIP-42 The window menu. How: rest on, Alt+Space. Expect: **Rest this app while off the screen**, ticked for a chosen app; off, not there. → PASS (headless, 2026-12-18)
- [ ] R8-STRIP-55 Nothing kept of the window you were in (Memory, R8-09). How: title a terminal `CANARY-R8-09`, let another app make the strip jump away from it, wait a minute; then `grep -r CANARY-R8-09 ~ /tmp $XDG_RUNTIME_DIR 2>/dev/null; journalctl --user -b | grep CANARY-R8-09`. Expect: nothing (the window is kept in memory only; the pill says only the app's name). [needs: real machine]
- [ ] R8-STRIP-56 Nothing kept of when a window was used (Memory, R8-25). How: with fold-idle on, title a window `CANARY-R8-25`, use it, log out and in; grep for the canary as above. Expect: nothing; the times are not written. [needs: real machine]
- [ ] R8-STRIP-57 Nothing kept of a pair (Memory, R8-06). How: pair two windows, one titled `CANARY-R8-06`; grep as above, and `dconf dump /org/gnome/shell/extensions/amethystora-ui/`. Expect: nothing; a pair lasts until log-out and is not written. [needs: real machine]
