# An app or a site cannot connect

## Symptom

What is blocking my network? One app, site, command or host cannot connect, hangs for half a minute or is
refused, while the rest works; or nothing at all goes out on one network; or `npm`, `pip` or `cargo` is refused a download; or a container, a box or a
sandboxed command has no network.

## Look

- `state network` first: it says what on this machine could be stopping a connection now (a question waiting, the
  tunnel down, the guard's disconnect, encrypted DNS, a held adapter, network protection) and the guard's findings.
- `state security-settings` filter `connect-ask`, then `network`, `net-response`.
- `logs` unit `amethystora-ips.service`, unit `amethystora-net-guard.service`, unit `NetworkManager.service`.
- `/usr/libexec/amethystora-dns status`, `resolvectl query HOST`, `nmcli networking connectivity check`.

## Causes on Amethystora

Settle them in this order, the cheapest tell first.

1. **A question nobody answered** (ask before apps connect, `CONNECT_ASK=ask`). The pill asked whether the app may
   reach the host; unanswered, it passes after 30 s; answered no, it stays blocked. Tell: `state network`. The user's way
   out: `ame security ask-before-connect list`, then `forget KEY` or `off`.
2. **The tunnel is on and down** (`ame security tunnel`, on a network not named home). Nothing goes out at all. Tell: a
   notice, `state network`. The user's way out: **Reconnect** on the notice; **Open login page** or
   `ame security tunnel pause` for a hotel's login; **Turn the tunnel off** or `ame security tunnel off`.
3. **The network guard disconnected the network** (`net-response` `away` or `always`). Tell: its notice, `state network`
   and `ame security events`. The user's way out: **Reconnect** on the notice (or the next login), after reading what it
   saw; **This is expected** when it was; `ame security settings net-response ask`. Read `playbook/is-somebody-in-the-middle`.
4. **Network protection blocked it** (`NETWORK=block`). One host fails everywhere. Tell: `ame security connections`. The
   user's way out: `ame security connections allow RULE`.
5. **A lookalike name is held** (`ame security lookalike hold`, Vault open). One name does not resolve. Tell: its notice.
   The user's way out: check the address, then **Allow this name** or `ame security lookalike allow NAME`.
6. **Encrypted DNS** on a network that blocks it or wants a login first: no name resolves while `ping 9.9.9.9` answers.
   The user runs `ame security dns pause`.
7. **A held adapter** (`adapter-hold`): a USB or Thunderbolt network adapter plugged in while locked is not used. Tell:
   `state network`. **Use it** on the notice, or unplug and plug it in again while unlocked.
8. **The install guard** (`ame dev install-guard on`): a build reaches registries and code hosts only, and asks once for
   another host. Tell: the line "Held: ..." before the command. The user answers, or runs it outside the guard.
9. **A closed place**: a lab box and a lab machine have no network; an engagement room reaches only its written scope,
   between its dates (`ame lab room status NAME`); `ame dev run-closed` has none unless asked (`--net list|open`); an
   agent sandbox reaches a list of hosts.
10. **None of the above**: `playbook/wifi-dns` (the firewall zone, the clock, the address per network, the driver).

## Fix

Name the one thing that stops it and its way out, and what that way out gives up. Turning a protection off is the
user's: hand nothing that loosens to `run`. `ame security tunnel pause` and `ame security dns pause` end by themselves.

## Verify

- The same app or host connects; `state network` names nothing blocking.

## Undo

- A pause ends by itself. `ame security ask-before-connect ask`, `tunnel on`, `dns on`, `lookalike hold`,
  `adapter-hold on`, `connections block RULE` and `ame dev install-guard on` put a protection back.
