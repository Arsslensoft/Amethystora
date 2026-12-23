# Evidence tools and careful opening: checks on the real machine

Each check names the idea, how to do it, and what to expect. Mark PASS, FAIL (with what happened) or NOT DONE (why).

## Open a file safely

- [ ] EV-OPEN-01 A PDF, a picture and a text file. How: right-click, Open safely. Expect: each opens in its usual app; no window can reach the network; saving keeps nothing after closing. [needs: a graphical session]
- [ ] EV-OPEN-02 A format with no Flatpak app. Expect: it offers to install one, and does nothing when declined.

## Known vulnerabilities

- [ ] EV-ADV-01 How: `ame security settings advisories on`, wait five minutes, `ame security advisories`. Expect: Fedora packages older than a fix are listed with whether Update now brings it; administrators get one notice for high or urgent ones. [needs: network]

## While you were away

- [ ] EV-AWAY-01 How: `ame security while-away on`, lock, type a wrong password, plug a USB stick, close and open the lid, unplug power, unlock. Expect: one notification naming each; nothing when nothing happened. [needs: a laptop]
- [ ] EV-AWAY-02 A firmware update or a change in firmware settings, then restart. Expect: the next login says the firmware's measurements changed. [needs: TPM]

## Record, freeze, erase

- [ ] EV-REC-01 How: `ame security record start`, `shot`, `stop`, `export`, with a Vault SSH key. Expect: the screenshot asks what to take; the Vault asks before signing; the report checks out with the commands it gives.
- [ ] EV-REC-02 A time-stamp server you trust. Expect: head.tsr verifies with its certificate. [needs: network]
- [ ] EV-FRZ-01 How: `ame security freeze --memory` with Secure Boot on. Expect: either a memory image or a plain sentence that the kernel refused; the rest of the bundle is there. [needs: network for AVML]
- [ ] EV-ERASE-01 A drive you can lose, NVMe. Expect: sanitize or format, the record says which, samples pass. [needs: spare NVMe]
- [ ] EV-ERASE-02 A drive you can lose, SATA, frozen by the firmware. Expect: offers to suspend, then erases with its own secure erase. [needs: spare SATA drive]
- [ ] EV-ERASE-03 A USB stick. Expect: overwritten, with the words about wear levelling.

## Developer

- [ ] EV-AUDIT-01 How: `ame dev audit` in a real npm project. Expect: it asks before downloading the scanner and the list, then shows fixable holes; `refresh weekly` enables the timer, `off` removes it. [needs: network]
