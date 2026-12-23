# Developer and security round: the router, VPN routes, the tunnel, lookalikes

Walk on a real machine with a real router. The spec is `plans/dev-security/spec-network.md` (N3, N6, N8, N10, N11).
Mark each line `→ PASS` or `→ FAIL: what was seen`.

- [ ] DSN-01 Pin the router. How: at home, `ame security home-networks` (name it), `ame security pin-router on`,
  then use the network for a while, suspend and resume, and rejoin. Expect: nothing breaks, IPv4 and IPv6; `ip neigh`
  shows the router PERMANENT.
- [ ] DSN-02 A replaced router. How: with the pin on, change the router's LAN hardware address (or pin a second
  network's router by hand), then rejoin the network. Expect: no address from the new router, and within seconds one
  notice that says the router's hardware address changed, with Pin again and Turn pinning off; each asks for the
  password, and Pin again gets an address from it.
- [ ] DSN-03 Protected frames. How: `ame security wifi protect <your network>` on your own router. Expect: WPA3 or
  protected frames where the router offers them and the network reconnects; `off` puts it back. A router without
  them is left as it was.
- [ ] DSN-04 VPN routes first with your own VPN. Expect: the VPN works; printers are not reachable while it is up.
- [ ] DSN-05 Tunnel away, WireGuard and then a Tailscale exit node. How: tether to a phone, `ame security tunnel
  on`. Expect: the tunnel comes up by itself; `sudo tcpdump -i <wifi>` shows only DHCP, ARP, ND and the tunnel's UDP
  (with a server written as a name, also the lookups before the tunnel is up); the speed is near what it was.
- [ ] DSN-06 Start and resume away with the tunnel on. Expect: nothing leaves before the tunnel is up, and no hang at
  start.
- [ ] DSN-07 A login page (hotel, train). Expect: the notice, Open login page shows the network's page in GNOME's
  window, a browser cannot load sites (only name lookups and that window get out), after logging in the tunnel comes up; after ten
  minutes the pause ends.
- [ ] DSN-08 The way back without a terminal: the notice's Turn the tunnel off, and the Security app's switch.
- [ ] DSN-09 Lookalikes, held. How: a Vault login for a site, `ame security lookalike hold`, look up a same-looking
  name of your own choosing, with a digit for a letter (`ping paypa1.com`). Expect: the lookup fails at once, a notice
  offers Allow this name, neither name is in `journalctl -b`; with the Vault locked the lookup passes. The site's name
  in front of another domain passes, and so does the first name while a second account is logged in.
- [ ] DSN-10 Idle cost. How: with every one of these off, `systemctl list-units 'amethystora-*'` and `sudo nft list
  ruleset`. Expect: none of their units runs and no table of theirs is loaded.
