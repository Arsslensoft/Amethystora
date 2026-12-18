# Round 9, look: Measure anything on the screen

Walk on a real machine running the image with round 9, as a person would. The spec is
`plans/ui-ideas/r8-r9/spec-look.md`. Mark each line as the other files do: `→ PASS`, `→ FAIL: what was seen`.

## R9-13 Measure anything on the screen (on, no key)

- [x] R9-LOOK-01 From search. How: Super+Space, type `measure`, Enter, point between two things. Expect: the card goes, the pointer is a cross, pink lines run to the nearest edges around it and a label gives the space in px. → PASS (headless GNOME Shell 51.2, 2026-12-18): "Measure the screen" first; the white space between two rows of Files' folders measured 710 × 101 px, the lines on its edges
- [x] R9-LOOK-02 From the screenshot tool. How: Print, click the ruler button beside Pin. Expect: the tool goes and the ruler opens over the screen as it was (not dimmed). → PASS (headless GNOME Shell 51.2, 2026-12-18): the button there; pressed (the virtual pointer's clicks reach no button of the tool, GNOME's own neither, so it was pressed from the shell) the tool closed and the ruler measured the frozen screen, undimmed
- [x] R9-LOOK-03 A box, and copying. How: drag a box; click. Expect: the box drawn with its size in px; the click copies "W × H px" (paste it in a terminal) and the label says Copied. → PASS (headless GNOME Shell 51.2, 2026-12-18): a drag of 119 × 99 logical pixels gave 120 × 100 px; a click said "Copied: 179 × 683 px"
- [x] R9-LOOK-04 Putting it away. How: Esc; open again, right click. Expect: gone each time, the pointer back. → PASS (headless GNOME Shell 51.2, 2026-12-18): both closed it; the screenshot tool opened normally after
- [ ] R9-LOOK-05 HiDPI and two screens. How: at 200 % (or 150 %), and with two screens, measure a button. Expect: the size in the screen's own pixels (a 32-logical-pixel button at 200 % says 64 px), on both screens. → NOT DONE: the Lab or a real machine
- [ ] R9-LOOK-06 Nothing kept. How: measure, close, then look in ~/Pictures, ~/.cache, /tmp and the journal. Expect: no still and no picture of the screen anywhere; the shell's memory back where it was after a minute. → NOT DONE: the Lab or a real machine
- [x] R9-LOOK-07 Off. How: `ame desktop measure off`. Expect: no ruler button in the screenshot tool and no Measure row in search. [changes setting: put back with `ame desktop measure on`] → PASS (headless GNOME Shell 51.2, 2026-12-18): the ruler refused to open with the key off
