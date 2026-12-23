# Is this network safe to use?

A network can listen, redirect and rewrite. These commands show what your computer already trusts it with, and test the
network you are on. None of them changes anything unless you ask, and none says a network is safe: they say what they
looked at, what they found and what they could not look at.

## Test the network you are on

```bash
ame security network check
```

The same test is behind **Is this network safe to use?** on Security's Network page and under the drawing in the Wi-Fi
and wired menus. It looks at:

- the saved profile of the network, and whether another access point with the same name offers weaker protection;
- the router (one device, or two answering for it) and the address server (one, or several);
- whether something answers for a name that does not exist, and whether the network's name server invents addresses or
  points the sites it tests at your own network;
- routes and a proxy script the network pushes;
- whether secure sites show a certificate the distribution's own authorities trust, and whether a plain web page arrives
  unchanged;
- the clock, and any proxy or added authority on this computer.

It runs only when you start it. It contacts your local network, `fedoraproject.org` and `ghcr.io`, which this computer
already contacts, and asks the network's name server for a made-up name. It takes no address from the address server.
What it cannot see it says: forced disconnects, forged router messages and what a neighbour does later are for the
network watch.

## Saved networks

```bash
ame security wifi            # the saved networks worth a look
ame security wifi fix NAME   # the one change that helps, asked first
```

- **Open networks joined by themselves**: anyone's access point with that name is joined. The fix stops joining it by
  itself; you can still choose it by hand.
- **Company or university networks that check no server**: a copy of the network can take your password. The fix asks for
  the name of the sign-in server, which your organisation knows.
- **WEP**: broken. Ask whoever runs it for WPA2 or WPA3.
- **Hidden networks**: your computer calls their name out wherever it goes. Only the access point's owner can stop it
  being hidden.

The security report shows them under **Saved Wi-Fi networks**.

## Who can vouch for websites

```bash
ame security trust
```

Lists every certificate authority trusted on this computer or by your apps beyond what the image ships: the system's
own, the stores of your browsers and Thunderbird (Flatpak apps too), browser policies, and tools told to trust a file of
their own. Whoever controls such an authority can read the secure (HTTPS) connections of whoever trusts it. If you expect one, run the
`ame security allow net-trust` line it prints. An organisation's [own image](own-image.md) declares its authorities in
the policy's `trust` folder.

## Checks that were switched off

```bash
ame security checks          # each with the file and line
ame security checks fix ID   # undone with the tool's own command
```

Lists git, npm, pip, curl, wget, Yarn, conda, uv, Go, Maven, Composer, RubyGems, Ansible, SSH, container registries,
Kubernetes, the package manager and Flatpak remotes told to skip certificate, host-key or signature checks. A setting for
one host is marked. Where the tool has no command to undo it, the line to remove is named; your start-up files are never
edited for you.

## Proxies

```bash
ame security proxy
```

Lists every proxy setting: GNOME's, the shells' and environment files', git's, npm's, pip's, curl's, wget's, Docker's,
containers', the package manager's, NetworkManager's, a lease's, browsers' and browser policies'. A login in a proxy's
address is never shown.

## Watched all the time

With `net-proxy`, `net-trust` and `net-checks` on (`ame security settings`, or a security profile), the
[security watcher](security-watcher.md) says when one of these appears. A file that is a link is not followed; the
watcher says when one becomes a link.

See also: [The network guard](network-guard.md), [On the network](network-security.md).
