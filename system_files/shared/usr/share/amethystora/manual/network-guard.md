# The network guard

Says when a network this computer joins looks like someone is in the middle: a fake copy of a Wi-Fi network you know, a
router another machine takes the place of, forged disconnections, a machine that answers for names that do not exist. It
is off as the image ships it. Two minutes after an administrator first logs in, it asks once whether to watch the
networks this computer joins; Not now is final, and the switches stay in the Security app's Settings.

```bash
ame security network                   # which of its switches are on
ame security network guard on|off      # all of them at once
ame security settings net-twin record  # one of them: off, record or on
ame security events                    # what it saw
```

The detection profiles light, balanced and thorough turn it on. It runs whether or not the security watcher is on, on
battery too, and costs nothing while every switch is off.

## What it watches

| Switch | Says |
| --- | --- |
| `net-twin` | A Wi-Fi network you know now asks for weaker protection, comes from an access point that looks like it, or has another router behind it. |
| `net-deauth` | Forged messages knock this computer off Wi-Fi, or it rejoins an access point never seen right after. |
| `net-router` | Another machine takes the router's place, a second server hands out addresses, or new name servers are pushed. |
| `net-poison` | On networks not named home, something answers for a computer name that cannot exist. |
| `net-answers` | The network's name server invents answers, or a public name turns to an address inside your network. |
| `net-lookalike` | A site name written to look like one you use. |
| `net-routes` | A network pushes traffic past a VPN, or an adapter just plugged in takes all traffic. |
| `net-proxy` | A proxy that sends what you do through someone else. |
| `net-trust` | A certificate authority added to what this computer trusts. |
| `net-checks` | A check switched off that keeps connections honest, such as SSH host key checking. |
| `clock-jump` | The clock set far forward or back. |

`net-proxy`, `net-trust` and `net-checks` are read when you join a network, at most once an hour, and whenever the
security watcher runs.

The first three joins of a network, or its first seven days, only learn what it looks like. `record` keeps what a switch
sees in the history without saying it.

## When something is certain

A critical finding about the network itself shows a notice with **Disconnect**, **This is expected** (an administrator)
and **Open Security**. What happens besides is `net-response`:

```bash
ame security settings net-response ask      # the notice, and you decide (as shipped)
ame security settings net-response away     # disconnect on networks not named home, ask at home
ame security settings net-response always   # disconnect everywhere
```

Somebody on a network can make up any number of such things. One notice for each switch and network is open at a time,
and after eight findings of a kind in an hour one line in the history says that there are more. An address server that
answers a question this computer did not ask is kept in the history as an ordinary finding, not a certain one.

A network it disconnected joins again by itself the next time somebody logs in at the computer, or with **Reconnect** on the notice. Name your home
networks with `ame security home-networks`.

**This is expected** allows that one thing for that one network. See and undo what is allowed with
`ame security allow net-router` (and `net-twin`, `net-deauth`, `net-poison`, `net-routes`, `net-answers`).

## Proof

With `net-evidence` on `away` (as the guard's own switch sets it) or `on`, the few packets that showed an attack are kept
where only an administrator can read them: at most 50 files or 50 MB, for 30 days. They name other devices on that
network, so `away` keeps them only on networks you have not named home. When there are too many, the switch and network
with the most files loses some that came close together, so that a flood does not take older proof away.

```bash
ame security network evidence list
ame security network evidence export ID attack.pcapng   # for Wireshark
ame security network evidence forget
```

## What it keeps and sends

For each network it keeps the access points, the router's and address server's hardware addresses and the network's name,
for the last 256 networks, readable by root alone. `ame security network list` shows them and
`ame security network forget NAME` or `forget all` deletes them and takes the name out of the security events; a network
you delete in Settings is forgotten too.

It sends two things, both to the network itself and neither about you. On networks not named home it asks the other machines
for a made-up computer name, again from time to time; `net-answers` asks the network's own name server for a made-up name,
once each time you connect to it, and that server may pass the question on. `ame security sends` lists both.

It sees what reaches this computer. An attacker who only listens, without sending anything, is not seen by any of this:
use a VPN on networks you do not trust.

See also: [On the network](network-security.md), [Is this network safe?](network-check.md),
[Ask before apps connect](outbound.md), [Do the alarms work?](alarm-drills.md), [Records and erasing](evidence.md).
