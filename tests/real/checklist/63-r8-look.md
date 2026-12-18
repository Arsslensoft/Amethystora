# Round 8, look: Every icon the same shape, The pointer steps aside, Search results you can act on, The short way

Walk on a real machine running the image with round 8, as a person would. The spec is
`plans/ui-ideas/r8-r9/spec-look.md`. Mark each line as the other files do: `→ PASS`, `→ FAIL: what was seen`.

## R8-20 Every icon the same shape (offered, off)

- [x] R8-LOOK-01 Plates on. How: `ame desktop icon-plates on`, open the app grid, then search for an app whose icon is a full disc, a square picture or a wide logo (VSCodium, an old tool from a Flatpak). Expect: that icon sits on a soft plate in the accent's colour, its drawing a little smaller, the tile the same size as its neighbours; icons the pack draws (Files, Settings, Control) have no plate. [changes setting: put back with `ame desktop icon-plates off`] → PASS (headless GNOME Shell 51.2 on the real machine, 2026-12-18): VSCodium's disc on a purple plate in search and its folder; 19 icons looked at, 1 plated, the pack's own none
- [x] R8-LOOK-02 Off is as before. How: `ame desktop icon-plates off`. Expect: every plate gone at once, in the grid, the dock and search, without a re-login. → PASS (headless GNOME Shell 51.2, 2026-12-18): plate gone, the wrap taken off, nothing kept (answered 0)
- [ ] R8-LOOK-03 Your own icon stays. How: plates on, right-click an app with a plate › Change icon › a picture. Expect: your picture, with no plate; Reset gives back the app's own icon, on its plate. → NOT DONE: needs a picture chosen through the dialog
- [ ] R8-LOOK-04 Another icon pack. How: plates on, `ame desktop icons neon`. Expect: plates decided again for the new pack (an icon Neon draws has none); no stutter while the grid opens. [changes setting: put back with `ame desktop icons theme`] → NOT DONE: needs the image's theme tools (headless shell renders no theme)
- [ ] R8-LOOK-05 The dock and the windows' icons. How: plates on, pin an app with a plate to the dock, open two of its windows and the overview. Expect: the plate on its dock icon and on the windows' icons in the overview; nothing redrawn while the overview moves. → NOT DONE: the Lab or a real machine

## R8-22 The pointer steps aside (on)

- [x] R8-LOOK-06 It hides when you type. How: put the pointer over a text editor's text, type a few words. Expect: the pointer is gone at the first key; moving the mouse brings it back where it was; a click or a scroll does too. → PASS (headless GNOME Shell 51.2, 2026-12-18, virtual keyboard and pointer): hidden after typing, shown after a move and after a click; one hide and one show each time
- [ ] R8-LOOK-07 It never moves the strip. How: two screens, screen-follows-pointer on, the pointer on the other screen; type in the focused window, then move the mouse a pixel. Expect: hiding and showing never switches the screen or glides the strip. [needs: two screens] → NOT DONE: one virtual monitor
- [ ] R8-LOOK-08 A touchpad and a tablet. How: on a laptop, type, then touch the touchpad without moving; then use a pen. Expect: the pointer is back on the touch; a drag in progress is never hidden. [needs: a laptop, a pen tablet] → NOT DONE: no touchpad here
- [x] R8-LOOK-09 Off is as before. How: `ame desktop pointer-hide-typing off`, type. Expect: the pointer stays. Turning the extension off while it is hidden gives it back. [changes setting: put back with `ame desktop pointer-hide-typing on`] → PASS (headless GNOME Shell 51.2, 2026-12-18): stays visible with the key off; disabling the extension while hidden showed it
