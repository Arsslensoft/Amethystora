# Ask before apps connect

## Ask before connect (ASK)

- [ ] S-ASK-01 Off leaves nothing. How: `ame security ask-before-connect list; systemctl is-active amethystora-outbound.service; sudo nft list tables | grep -c outbound`. Expect: "off", `inactive`, `0`. [password] [safe]
- [ ] S-ASK-02 Watch names the apps you use. How: `ame security ask-before-connect watch`, use the browser, a Flatpak and `curl https://example.org` in a terminal for a minute, then **Security**, **Network**, "Which hosts apps reach". Expect: the browser and the Flatpak under their own names with host names, curl as a program; nothing under the wrong app. [password] [changes setting: `ame security ask-before-connect off`]
- [ ] S-ASK-03 The card. How: `ame security ask-before-connect ask`, open an app that has not connected since. Expect: the pill says it wants to connect; the card names the app and host, says how sure the name is, and fits in every style and in the classic layout; Allow once, Always and Block do what they say. [password] [changes setting] [eyes]
- [ ] S-ASK-04 Nothing feels slower. How: with `ask` on and the apps answered, browse and play a video for ten minutes. Expect: no stall, and `systemd-cgtop` shows the service idle. [changes setting] [eyes]
- [ ] S-ASK-05 Locked and unlocked. How: with `ask` on, lock while an app retries a connection, then unlock. Expect: the app connected while locked; the question is there after the unlock. [changes setting] [eyes]
- [ ] S-ASK-06 Suspend and a VPN. How: with `ask` on, suspend and resume, then connect a VPN. Expect: the shell listens again, questions still come, the VPN connects. [changes setting] [eyes]
