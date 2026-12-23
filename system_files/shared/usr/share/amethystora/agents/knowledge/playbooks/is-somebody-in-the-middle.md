# Is somebody in the middle: this network feels wrong

## Symptom

"Is someone in the middle of my Wi-Fi?", "is someone listening?", "is this Wi-Fi network safe to use?", a
man-in-the-middle (MITM) warning, an evil twin, ARP or DNS spoofing,
a certificate warning on many sites, a changed SSH host key, a notice that the router was replaced, a network that
keeps disconnecting, or a hotel, café or airport network the user does not trust.

## Look

- `state network`: whether anything watches this network, the guard's findings and when, tunnel, pinned router,
  encrypted DNS, home or not.
- `ame security events` (the findings `net-*` and `clock-jump`); `state security`.
- Read-only looks at this machine: `ame security trust` (certificate authorities beyond the image's), `ame security
  proxy`, `ame security checks` (tools told not to check certificates or host keys), `ame security wifi`.
- `timedatectl` (a clock far off makes every certificate fail).

## Causes on Amethystora

1. **Nothing is watching.** The network guard ships off. Say so: no finding is then no answer.
2. **A finding of the guard.** `net-twin` (a copy of a known Wi-Fi), `net-router` (another machine takes the router's
   place, or a second DHCP server), `net-deauth` (forged disconnections), `net-poison`, `net-answers`, `net-routes`,
   `net-proxy`, `net-trust`, `net-checks`, `net-lookalike`, `clock-jump`. `ame security events` says what was seen.
3. **Innocent causes**: a new router or access point, a mesh with several, a login page, a company's proxy and
   certificate authority, a repeater. A finding is what was seen, not proof of an attacker.
4. **A changed SSH host key**: the server was reinstalled, or the connection is intercepted. Never edit `known_hosts` to
   get past it; `ame security known-hosts check HOST` compares it with what the host publishes (the user's to run).

## Fix

- Now, on a network that is not trusted: disconnect, or use a phone's hotspot. With a tunnel set up,
  `ame security tunnel on` sends everything through it (hand it over with `run`).
- To watch from now on: `ame security network guard on`, and `ame security dns quad9` for encrypted names.
- To test this network once: the user runs `ame security network check` (it contacts fedoraproject.org and ghcr.io).
  Report what was tested, found and could not be tested; never call a network safe.
- At home: `ame security home-networks`, then `ame security pin-router on`.
- After a password was typed on a suspect network: change it from another network, starting with the email account.

## Verify

- `state network`: the guard on, no finding since. `ame security trust` and `proxy`: only what the user knows.

## Undo

- `ame security network guard off`, `ame security tunnel off`, `ame security pin-router off` (the user's).
