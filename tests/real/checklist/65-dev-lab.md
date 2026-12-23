# Testing the alarms: fire drill, coverage, network drill

Walk on a real machine running the developer image, as a person would. Mark each line as the other files do:
`→ PASS`, `→ FAIL: what was seen`, `→ NOT DONE: needs ...`.

- [ ] DEVLAB-01 The fire drill with the thorough profile on, after a restart. How: `ame security drill`. Expect:
  every alarm that is on says "spoke after", none SILENT; no notification pops up; `ame security events` shows the
  findings marked Drill; nothing named amethystora-drill is left in your home or in /var/tmp.
- [ ] DEVLAB-02 The drill with the watcher off. How: `ame security settings watcher off`, `ame security drill`.
  Expect: one sentence saying the watcher is off and the command that turns it on.
- [ ] DEVLAB-03 Coverage. How: `ame security coverage`, then `--layer ~/coverage.json` and open the file in the
  ATT&CK Navigator. Expect: three lists that match your switches; the layer loads with its colours.
- [ ] DEVLAB-04 The network drill on a machine with Wi-Fi in use. How: `ame security network guard on`,
  `ame security network drill` while a video plays. Expect: three alarms spoke; the video does not stop; no
  "Practice network" is left in the network settings; no disconnect.
- [ ] DEVLAB-05 The network drill with a VPN up. Expect: as above, and the VPN stays up.
- [ ] DEVLAB-06 On the base image. How: `ame security drill`, `ame security coverage`. Expect: each says it is
  part of the developer image and does nothing.
