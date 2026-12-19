# Round 9, movein: Move in from a Mac, Bring your dotfiles, Set up with your phone

Walk on a real machine running the image with rounds 8 and 9, as a person would. The spec is `plans/ui-ideas/r8-r9/spec-movein.md`. Mark each
line as the other files do: `→ PASS`, `→ FAIL: what was seen`. Most of this needs a Mac or a phone, which the machine this was built on lacks:
those lines say what is needed. What was proved without them is in `build_files/shared/test-move-in-share.sh` (the share's helper and the
firewall's `hold-port` against stand-ins, and a real `smbd` on a private loopback), `test-dotfiles.sh` and cargo (`cargo test -p
amethystora-qr -p amethystora-control -p amethystora-agent-tools`), which `20-tests.sh` runs.

## R9-02 Move in from a Mac

- [ ] R9-MOVEIN-01 The entry is in Control. How: Control, System, Moving. Expect: **Move in from a Mac, over the network** beside Move in from Windows, with **Open the share…**, in your language. → NOT DONE: needs a real session
- [ ] R9-MOVEIN-02 The first look offers it once. How: a new account's first look, with no Windows disk in the computer. Expect: a card **Coming from a Mac?** with **Not now** and **Move in**; **Not now** puts it away, and a later first look does not show it again. With a Windows disk present only the Windows card shows. → NOT DONE: needs a real session
- [ ] R9-MOVEIN-03 Opening it asks for a password and shows the address. How: `ame system move-in share` in a terminal. Expect: an administrator's password prompt (the firewall), then an address `smb://NAME.local:44599`, the user name, a code in three groups of four, and what Enter does. Nothing was listening before: `ss -ltn` shows 44599 only now, on this network's address and not on `0.0.0.0`. [needs: a network] → NOT DONE: needs a real session on a network
- [ ] R9-MOVEIN-04 A Mac connects. How: on a Mac, Finder, Go, Connect to Server, the address, the name and the code; drag Documents, Pictures, Music, Movies and Desktop in, and `Library/Fonts` from a home folder. Expect: it connects (macOS 14, 15 and 26 each), the files copy, a wrong code is refused, and the Finder's Network sidebar shows the computer. If Finder will not take a port, `--standard-port` makes `smb://NAME.local` work. [needs: a Mac] → NOT DONE: needs a Mac
- [ ] R9-MOVEIN-05 Enter closes it and sorts what was dropped. How: press Enter. Expect: "Closing the share…", then the counts; the files are in Documents, Pictures, Music, Videos, Desktop and Downloads, the fonts in Files' font list (Fonts, "Moved in"), a file that was already here is not replaced (the new one is beside it), and `ss -ltn` has no 44599, `firewall-cmd --list-rich-rules` has no rule for it, `pgrep -x smbd` finds nothing, and `$XDG_RUNTIME_DIR/amethystora/move-in-share` is gone. → NOT DONE: needs a real session on a network
- [ ] R9-MOVEIN-06 A crash closes it too. How: open the share, then close the terminal's window (and, another time, `kill -9` the helper by its PID from another terminal). Expect: the same as Enter, within seconds, and the rule gone; only what was dropped stays in `~/Moved in`. → NOT DONE: needs a real session on a network
- [ ] R9-MOVEIN-07 Nothing of the code is kept. How: with the share open, `grep -r CODE ~ /tmp /var/tmp $XDG_RUNTIME_DIR` and `journalctl --user -b | grep CODE`, then again after closing. Expect: nothing found either time. → NOT DONE: needs a real session on a network
- [ ] R9-MOVEIN-08 Only this network. How: from another network (a phone's hotspot) try the address. Expect: it does not connect. [needs: two networks] → NOT DONE: needs two networks
- [ ] R9-MOVEIN-09 Four hours at most. How: leave it open. Expect: it closes by itself at the time shown. → NOT DONE: needs four hours; the wait is tested by `test-move-in-share.py`
