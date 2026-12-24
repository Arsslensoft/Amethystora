# Network guard

## The first question

- [ ] NG-ASK-01 Asked once. How: on a machine that never answered, log in as an administrator and wait two minutes. Expect: one notice, "Watch the networks this computer joins?", with Turn on, Not now and What it does; after any answer, none at the next login. [safe]
- [ ] NG-ASK-02 What it does. How: press it. Expect: the manual's network guard page opens, then the question once more without that button. [safe]

## On a real network

- [ ] NG-WIFI-01 Home. How: `ame security network guard on`, join the home Wi-Fi, use it for a day. Expect: nothing said; `ame security network list` names it; `journalctl -u amethystora-net-guard` names no address or site.
- [ ] NG-WIFI-02 A router restarted. How: restart the home router. Expect: at most a normal finding, never a critical one.
- [ ] NG-WIFI-03 Another access point of the same network (a mesh or a repeater). How: walk between them. Expect: nothing critical.
- [ ] NG-WIFI-04 A phone hotspot and a hotel or café network. Expect: the portal is reached as before, joining takes no longer, nothing critical on a network that is not attacked.
- [ ] NG-CLOCK-01 Suspend for a night. Expect: no clock jump said on waking.

## Attacks (two machines of your own, on a network of your own)

- [ ] NG-ATT-01 ARP spoofing of the router by a second machine. Expect: a critical "router replaced" notice with Disconnect, This is expected and Open Security; Disconnect leaves the network; after logging in again it joins.
- [ ] NG-ATT-02 A second DHCP server. Expect: said; critical when it names another router or name server.
- [ ] NG-ATT-03 Responder on an away network. Expect: within 45 minutes, "answers for names that do not exist".
- [ ] NG-ATT-04 A copy of a WPA2/WPA3 network offered open or with WPA2 only. Expect: a critical notice when this machine joins it.
- [ ] NG-ATT-05 `ame security settings net-response away`, then NG-ATT-01 on a network not named home. Expect: disconnected by itself, the notice has Reconnect.
- [ ] NG-ATT-06 Proof. How: after NG-ATT-01 away from home, `ame security network evidence list` and `export`. Expect: a pcapng Wireshark opens, showing the spoofed replies.

## Off

- [ ] NG-OFF-01 `ame security network guard off`. Expect: `pgrep -f amethystora-net-guard` finds nothing; `ss --packet -p` shows no socket of it. [password]
