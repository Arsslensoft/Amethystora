# Testing your alarms

An alarm you have never seen go off is a guess. These set your alarms off with harmless stand-ins and say
which spoke and how fast. None of them sends anything anywhere.

## The fire drill

`ame security drill`, on the developer image. It asks for your password, then does one harmless thing for
each alarm that is on: a program run from the temporary files' folder, an autostart entry, a startup hook
for Python, a program waiting for connections, and so on. Each is the image's own, takes itself away again,
and touches none of your files.

The result says which alarm spoke and after how long, which stayed **SILENT**, and which were not tested
because their switch is off, with the command that turns it on. What the drill finds is kept in the history
labelled **Drill**, is not notified and counts for no chain of steps. Only your administrator can mark
something as part of a drill, so nothing else can hide behind that label.

The watcher runs every 15 minutes unless you chose otherwise (`ame security settings watch-every`), so on a
normal day the same alarm would be said that much later.

A few things cannot be staged safely on your computer and are not drilled, such as a new account, an AI
agent run with its checks off and ransomware.

## The network drill

`ame security network drill` puts an attacker on a practice network inside your computer: a virtual cable
with nothing else on it and no way to reach your own network. It stages a second address server, another
machine claiming the router's address, and a route pushed by the network, and says which network alarm
spoke. The practice network is gone afterwards. It needs the network guard on (`ame security network`).

The Wi-Fi alarms need a radio and are not drilled.

## What is covered

`ame security coverage`, on the developer image, lists the techniques of MITRE ATT&CK, the public
catalogue of how attacks work, in two lists:

- **Covered and on**: what your alarms watch for now, what they catch of it and what they do not.
- **Covered but off**: with the command that turns it on.

`ame security coverage --layer coverage.json` also writes it as a layer for the
[ATT&CK Navigator](https://mitre-attack.github.io/attack-navigator/), which you open there yourself
(**Open Existing Layer**).

Covered is not the same as caught: an attacker who knows an alarm can go around it, and each line says
where it ends.

On another image, the developer image's commands say so and do nothing.

See also: [The watcher](security-watcher.md), [The network guard](network-guard.md),
[Records and erasing](evidence.md).
