# On the network

What your browsers may install and send, who sees the names you look up, how networks tell this machine apart, and the
inspection of its connections. Each section says whether its part is on or off as the image ships it. To test the network
you are on, and to see the proxies, certificate authorities and switched-off checks on this computer, see
[Is this network safe to use?](network-check.md).

Which hosts each app reaches, and asking before an app connects, have [a page of their own](outbound.md).

## Browser protection

An extension sees every page you open. With browser protection on, browsers install only the extensions on a list, and
web pages are kept from USB, serial, HID and Bluetooth devices. It is **off by default**.

![Only what is on the list](media/browser-list.webm)

```bash
ame security browser                 # the menu
ame security browser on|off
ame security browser allow <id>      # add an extension to the list
ame security browser disallow <id>   # take it back
```

### What the list holds

The Bitwarden, 1Password, Proton Pass and KeePassXC password managers, and the ones you add. What you allowed is in
`/etc/amethystora/browser-extensions`, one ID a line.

- **Allow the extensions you use before you turn it on.** Firefox **removes** the ones that are not on the list, **with
  their settings**, the next time it starts; the other browsers turn theirs off.
- **To find an extension's ID:** Firefox shows it in `about:support`, under Add-ons, and the others on their extensions
  page with developer mode on.
- **Left alone:** themes, dictionaries and language packs in Firefox.
- **Turned off,** browsers install any extension again, but the ones Firefox removed do not come back by themselves.

### Which browsers

Firefox, Brave, Chrome, Chromium, ungoogled-chromium and Edge, as packages or Flatpaks, whether installed now or later,
for every account on the machine. Other browsers are not covered, nor is Firefox while it has a policy file of somebody
else's, which is left alone.

### Site checking

`ame security browser osprey` allows Osprey: Browser Protection, which checks each site you open against more than twenty
threat-intelligence providers, and warns you or blocks the site.

- **It sends the address of every site you open** to Osprey Project LLC, in California, which passes it on to its
  providers without the query string and without your address. That is why it is off until you choose it, and why no
  profile turns it on.
- **You install it**, from your browser's own store, which the command opens, and it can be removed there like any other
  extension. Amethystora does not make it, and never installs it.
- **Which providers it asks** is set in Osprey's own settings, and Amethystora sets none of them.
- **`ame security browser osprey off`** takes it off the list again: with browser protection on, browsers then turn it
  off, and Firefox removes it; with protection off, remove it yourself.

### Data collection off

`ame security browser privacy` tells the browsers not to send their makers data about you. It is **off by default**, no
security profile turns it on, and it does not depend on the extension list: either can be on without the other.
`ame security browser privacy off` lets the browsers send data again, from their next start.

| Browser | What it sends without it |
| --- | --- |
| **Firefox**, as Fedora builds it | Usage data to Mozilla (Telemetry and its usage ping). It takes part in studies, and shows sponsored shortcuts and stories on its new tab page. Where Firefox Suggest exists, it can send what you type in the address bar |
| **Chrome, Chromium, Brave and Edge** | Usage and crash reports, URLs, survey answers and personalisation data to their makers; Brave adds its own usage statistics |

- **What does not change:** it installs nothing, sets no home page and changes nothing about what a site can do. What you
  search for still goes to the search engine you chose.
- **Firefox** then says it is managed by your organization, and greys out its Telemetry and studies settings. The
  sponsored shortcuts, stories and suggestions are off but not locked, so you can turn them back on in its settings.
- **Edge** still sends the data it needs to work (`DiagnosticData` is set to required data, not off). Whether Edge on
  Linux honours its two policies is Microsoft's to say: it documents them for Windows and macOS.

## Encrypted DNS

Every site you open is first a name looked up with a DNS server. **By default** that is whichever one the network hands
out, asked in plain text: the network sees every name, and can answer with any address it likes. With encrypted DNS on,
lookups go to one resolver you choose, over DNS-over-TLS, apart from
[what still goes to the network](#what-still-goes-to-the-network).

![Names the network cannot read](media/dns-encrypted.webm)

```bash
ame security dns                                     # the menu: it says who runs each resolver
ame security dns quad9                               # pick one straight away
ame security dns custom 192.0.2.1#dns.example.net    # servers of your own
ame security dns pause|resume|off
```

### Choosing a resolver

**The resolver sees every name in the network's place, so choose one you trust**: Quad9, Mullvad, Cloudflare, Google, or
servers of your own.

- **Quad9** also refuses to look up sites known for malware.
- **Google** keeps the address each lookup came from for a day or two.
- **Your own:** an address, not a name, then the name its certificate is for; several can be given, separated by spaces.

### What still goes to the network

- **Names on the network itself**, such as a printer's, still go to the network's own servers, and so does the check of
  whether a network reaches the internet.
- **A VPN's own names** keep working, and Tailscale's.
- **Firefox** asks the same resolver, since its own DNS-over-HTTPS is off as Fedora builds it. Turned on in Firefox's
  settings (**Privacy & Security**, **DNS over HTTPS**), it sends Firefox's lookups to the provider chosen there
  instead, encrypted too.

**Search domains.** A network can claim a whole domain, such as `com`, with its search domains, and every name in it
would then be asked of its own servers, in plain text. So while encrypted DNS is on, the search domains that a Wi-Fi or
wired network handed out are taken off it when it connects and when its lease changes.

- **Kept:** names only a network has (`.local`, `.lan`, `.home`, `.home.arpa`, `.internal`, `.intranet`, `.private`,
  `.corp`, `.localdomain`), and a VPN's or Tailscale's domains, which are never touched.
- **To keep another**, say it yourself in that connection's DNS search domains (in Settings, or `ipv4.dns-search` and
  `ipv6.dns-search`): with a `~` in front to send only its names there (`~corp.example.com`), or plain to also complete
  short names. A `~` that the network itself put in front of a domain does not keep it.
- **To see** what each network has now, run `resolvectl domain`.

### Login pages

A network that wants you to log in first, in a hotel or on a train, **cannot show its login page while this is on**. A
notification offers to pause it: for ten minutes, the network's own servers answer, in plain text.
`ame security dns pause` does the same, `ame security dns resume` ends the pause early, and `ame security dns off` turns
encrypted DNS off.

## A different address on each network

Without this, a café, an office and an airport can each tell it is the same machine: a wired network knows it by its
hardware (MAC) address, and every network is told its name, and over IPv6 an identity made from it. Wi-Fi networks
already see an address of their own, one for each network name.

![Each network sees another address](media/mac-each-network.webm)

```bash
ame security mac        # the menu
ame security mac on     # every network
ame security mac away   # only away from home
ame security mac off    # off everywhere
```

### What each network sees

With this on, each Wi-Fi and wired network sees an address and an identity of its own for this machine, the same each
time it comes back, so your router keeps what it reserved for it and a login page remembers it, and no network is told
the machine's name. It applies from the next time each network connects.

- **Wired networks** cannot be told apart before they connect, so every one without a saved connection of its own sees the
  same made-up address: not the hardware's, but the same in an office and in a hotel.
- **Temporary IPv6 addresses**, which change over time, are on already (`ame security ipv6-privacy`).

### Only away from home

`away` leaves out the networks you named home with `ame security home-networks`: they keep the machine's own hardware
address and are told its name, so that your router's reservation and Wake-on-LAN keep working, and every other network,
a new one included, sees none of it.

- **A wired connection named home** is the one used on every wired network.
- **Away from home**, the machine also stops asking networks about single-word names over LLMNR, when
  [short names](#short-names) are looked up at all.
- **An address you set to Permanent by hand stays**: naming a network home, or taking it off the list, changes only the
  settings this command set.

### Networks that register devices

A network that lets in only devices it has registered, as some universities and offices do, then refuses the machine.
For that one network, open it in **Settings**, then **Identity**, and set **Cloned Address** to **Permanent**, or name it
home with `away`.

Avahi, which lets printers and other devices find this machine by name, still announces the machine's name on every
network, as it can be told about interfaces and not networks. `ame security network-daemons` turns it off
([Stricter settings](security-switches.md#stricter-settings)).

## Anti-fingerprinting

Sites, trackers and networks can recognise a computer without a cookie, by what it says about itself: its address, its
name, its fonts, its screens, its time zone. This makes it say less. It is **off by default**.

```bash
ame security anti-fingerprint            # the menu
ame security anti-fingerprint standard   # what costs little
ame security anti-fingerprint strict     # more, at a price
ame security anti-fingerprint off        # everything back as it was
ame security anti-fingerprint status
```

`off` puts back what the switch changed, and leaves what you changed yourself since.

### What each level does

| | `standard` | `strict` adds |
| --- | --- | --- |
| Networks | [An address of its own on each](#a-different-address-on-each-network), if you had not set it; IPv6 and Bluetooth privacy on | |
| Firefox | Its fingerprinting and tracker protection on for every site, and sites told not to sell or share your data | Every protection it has: sites see the time as UTC and common values for the processor and the screen; no location, no gamepads, and calls that give sites no address of your network |
| Brave, Chrome, Chromium, Edge | No list of your fonts or screens, no sensors, no idle time | No location, no casting to a TV, and calls through TCP or a relay |
| Developer tools | Asked, by the variables their makers read (`DO_NOT_TRACK` and others), to send no usage data | Claude Code asked to send nothing that is not needed |
| Flatpak apps | Cannot ask the system for the computer's name, its place or its neighbours | Cannot list disks or read NetworkManager's networks |
| Trackers | The names of servers that only collect usage data, errors or visits do not resolve | |
| This computer's own reports | | [Fedora's count and the firmware catalogue](security-switches.md#what-the-image-enforces) off |

Browsers and apps follow from their next start, developer tools from your next login, networks from the next time each
connects, and trackers at once. An update of the system brings the files it writes up to date at the next start, but for one
you have changed yourself.

### Blocked trackers

The names blocked, and everything under them, are in `ame security anti-fingerprint list`, with whose each is in
`/usr/share/amethystora/anti-fingerprint/blocklist.txt`. Only servers that do nothing but receive are on it, so the sites and
tools of the same companies go on working. It works beside [encrypted DNS](#encrypted-dns), and sends no name anywhere.

```bash
ame security anti-fingerprint allow <name>   # let one through, with what is under it
ame security anti-fingerprint block <name>   # block one more
ame security anti-fingerprint reset <name>   # as the image has it
ame security anti-fingerprint pause          # block nothing for ten minutes
ame security anti-fingerprint resume
```

**If you make apps that report to one of these**, such as Sentry or Datadog, your own test events are blocked too: allow the
name, or pause.

An app that looks names up over its own encrypted DNS, or connects to an address without a name, is not stopped.

### What stays visible

- **An account you sign in to** knows you, wherever you sign in from.
- **Your internet address**, which only a [VPN](#the-tunnel-away-from-home) hides, with the languages your browser asks for.
- **Your graphics card's brand** and the size of your browser's window.
- **Programs outside Flatpak** read what they like about the computer, and so may a Flatpak app installed for your account alone
  (`flatpak install --user`), which Flatpak keeps from the system's rules. Apps from the store are installed for everyone.
- **Being unusual**: few people use these settings, so a site that looks closely can see that they are on. For browsing that
  has to be anonymous, use the Tor Browser.

## Short names

A name without a dot, `nas` or `printer`, is not asked of the devices on the network (LLMNR): any of them may answer
such a question, and have a program connect to it instead of what you meant. Names with a dot, and `.local` names
(mDNS, which printers use), are looked up as usual. If a device of yours is found only by a short name,
`ame security short-names on` brings Fedora's way back; `off` takes it away again.

## A network's time servers

A network can hand out time servers with the address it gives your machine. A wrong clock can make an expired
certificate look valid, so they are ignored, and the clock is set from the image's own servers. A company network
that allows no other may need `ame security network-time use`; `ignore` goes back. It applies from each network's next
connection. [Authenticated time](security-switches.md#stricter-settings) (`ame security time`) goes further, and takes
the time only from servers that prove who they are.

## The code hosts' SSH keys

The first time SSH connects to a server, it asks you to trust whatever key it is offered, on whatever network you
are on. The image knows the keys GitHub, GitLab, Bitbucket, SourceHut and Codeberg publish, and SSH checks them: a
different key is refused, and you are told in the terminal and in a notice not to type a password. `git`, `scp` and
`rsync` go through the same check. A key you saved yourself in `~/.ssh/known_hosts` still wins.

A host changes its keys now and then. `ame security known-hosts check github.com` asks the host for its keys and
fetches the ones it publishes over HTTPS, and, when every key matches, offers to save them in place of the old
ones. Azure DevOps publishes no keys, so it is checked as any other server. `ame security known-hosts off` turns the
check off.

## Adapters plugged in while locked

A small device in a port of a locked computer can present itself as a network card and become the machine's
network. So a network adapter on a USB or Thunderbolt port, or another computer at the end of a Thunderbolt or USB4
cable, that appears while every screen is locked is not used.
When you unlock, an adapter this machine has used before is used at once, and for a new one a notice asks:
**Use it** or **Leave it off**. Unplugging it and plugging it in again while unlocked uses it too. A text console you
are logged in to counts as unlocked, and a machine with nothing on screen holds nothing. An adapter you were using that
drops out and is back in the same port within 15 seconds, as after a driver reset or a resume, is not held, so that a
computer you reach over the network stays reachable.
`ame security adapter-hold off` turns it off and lets go of every adapter held.

To know which adapters you have used, the machine keeps their maker, model and hardware address (for another computer on a
cable, that computer's own number) in a list only root
can read; one not seen for a year is dropped from it, and turning the switch off deletes it.

## Network protection

Suricata inspects every connection this machine makes and receives against the Emerging Threats Open rules, which it
downloads every day, as `amethystora-ips.service`. Its setting, `NETWORK`, is **`off` by default**.

![A known bad address cut off](media/network-block.webm)

```bash
ame security settings network
```

- **`watch`** says what it recognises and blocks nothing. Start here: a week of it shows what blocking would get in the
  way of.
- **`block`** also cuts off connections to known malware and its command servers, exploits, phishing pages and
  cryptominers, and to addresses on the Spamhaus and DShield block lists. What the rules recognise with less certainty
  is only reported.

### What it blocked

Each blocked connection is a notification. **Network** in the **Security** app lists what was blocked and noticed, and
so does `ame security connections`. If a connection was yours and wanted, **Allow** (which asks for an administrator's
password) or `ame security connections allow <rule>` leaves that one rule out on this machine, and
`ame security connections block <rule>` puts it back.

### What it never does

- **It never cuts you off by failing:** while Suricata starts, restarts, falls behind or stops, your connections **pass
  uninspected** rather than not at all.
- **It cannot read an encrypted connection** past its handshake, the server name and certificate.
- **It keeps no list of the sites you visit**: its log holds what it recognised and nothing else.
- **It does not inspect** what this machine forwards for virtual machines or containers run as root, only its own
  connections. It takes a few hundred megabytes of memory.

### More rules

Two more sets of rules can join it, each off until you turn it on:

- **Faster command-server lists** (`ame security settings network-feeds daily` or `hourly`): abuse.ch's lists of botnet
  servers, of the certificates command servers use, and of addresses that served malware, which know a new campaign
  within hours, where the rules above take days. Under `block`, the first two block; the malware addresses only report,
  since one is often a shared host. They are not downloaded on a metered connection, and take more memory.
- **Hunting rules** (`ame security settings network-hunting record`): Emerging Threats' rules for what is suspicious but
  uncertain. They are recorded, for the [chains of steps](new-threats.md), and never said or blocked.

### Odd names in DNS

`ame security settings dns-names` (`record` or `on`, and **off by default**) needs none of the above. It follows what the
system's resolver is asked, encrypted DNS or not, and keeps only a name that looks made by a program, as malware makes
the names of its command servers, or one long enough to carry data, as DNS tunnelling does.

- **It keeps no history of the sites you visit:** every name passes through it, and only those are kept, for up to 15
  minutes, where only root can read them.
- **What goes past it:** a browser that sends its own encrypted DNS. Firefox does not unless you turn that on in its
  settings.
- **Allowed already:** CDNs, which name their servers at random.

## The router at home, pinned

On a network you named home (`ame security home-networks`), your computer can stop believing anything that claims to be
your router but is not: a forged ARP answer, a forged IPv6 router advertisement, a second DHCP server.

```bash
ame security pin-router on
```

It reads your router's hardware address from the network you are on and keeps it. From then on, on that network, what
claims the router's address from other hardware is dropped. If you have two routers that take over from each other,
pin one and add the other with `ame security pin-router add`.

The filters stay on the network card while the connection is down, and are put back before the network comes up when the
computer starts, so that the first answers of a join meet them. Another network on the same card takes them away.

If you replace your router, this computer gets no address from the new one, says within seconds that the router's
hardware address changed, and offers to pin the new one (**Pin again**). If you did not replace it, something on the
network is answering in its place: leave the network. A notice nobody was logged in to see is given at the next login.

Pinning does not stop someone who copies your router's hardware address, and it says nothing about what your router
itself does.

## Protected management frames on Wi-Fi

A forged "you are disconnected" message can throw any device off a Wi-Fi network that does not protect its management
frames, which is often the first step of a fake access point.

```bash
ame security wifi protect "My network"
ame security wifi protect "My network" off
```

Only what your access point offers is asked for: WPA3 where it has it, protected frames where it can require them. The
network reconnects; after two failed attempts the old settings come back. Where the access point offers neither,
nothing is changed and you are told.

## VPN routes first

A network can hand your computer a route that leads around your VPN. With the VPN's routes looked up first, it cannot.

```bash
ame security vpn-routes on
```

While such a VPN is up, the local network (printers, the router's own page) and login pages are not reachable.
`ame security vpn-routes off` gives the connection its usual routes back.

## The tunnel away from home

On every network you have not named home, your traffic leaves through your tunnel or not at all, from the moment the
computer starts. The tunnel is a WireGuard connection you added in Settings, or a Tailscale exit node.

```bash
ame security tunnel on
```

The network you are on only sees your computer ask for an address and talk to the tunnel, with two exceptions:

- **Name lookups until the tunnel is up**, when it needs a name to come up: a WireGuard server written as a name, or
  Tailscale. The network's name server then sees the lookups this computer makes meanwhile, those of your programs
  too. They cannot be told apart from the tunnel's own. With the server written as an address in the connection, none
  leave.
- **The ten minutes for a login page** (below), which you can start without a password.

On each new network the tunnel is checked once, whoever brought it up. When it cannot be brought up, or the other end
does not answer, a notice says so and offers to reconnect, to leave the network, to open the network's login page, or
to turn the tunnel off.

**Login pages.** Hotels and trains often want a login before anything goes through. **Open login page** in the notice,
or `ame security tunnel pause`, lets GNOME's login window, and name lookups, out for ten minutes: the window reaches
web sites, and any port of the network's own machines. The tunnel is down meanwhile, and the pause ends by itself. It
needs no password once for each time you join a network, and three times in six hours; after that it asks for an
administrator's. What keeps other programs in is weaker for those ten minutes: one that runs as you and means to can
put itself beside the login window and get out as it does.

**Home.** A network named home lifts the block, but only while every wired and wireless connection you have is one you
named home, and only for the addresses it gave you.

**The way back** never needs a terminal or a network: **Turn the tunnel off** in the notice, the switch in the
Security app, or `ame security tunnel off`. It asks for an administrator's password.

What it does not hold: a program running as root that writes raw network frames, and what a virtual machine or a
container with its own network card sends on its own. A WireGuard connection needs a name server in its settings;
other kinds of VPN cannot be the tunnel.

## Lookalike sites

A site that imitates one of yours often differs by one letter. While the Vault is open, the computer can compare each
name it looks up with the sites you have logins for. The comparison happens inside the Vault: the list of your sites
never leaves it, and no name is written anywhere.

```bash
ame security lookalike say    # the network guard says when one was looked up
ame security lookalike hold   # and the lookup is refused before anything is sent
```

Held, a name that looks the same to the eye as one of your sites (`paypa1.com` for `paypal.com`) is refused before
anything is sent, and a notice says so. It does not name the site or what was looked up: your browser's address bar
shows the name. If it is one you want, press **Allow this name…** on the notice, or run the first command below. The
others take that back; turning the hold off forgets every allowed name too.

```bash
ame security lookalike allow NAME     # look this name up from now on
ame security lookalike forget NAME    # no longer
ame security lookalike forget all
```

A name one letter off, or with a word such as `login` beside yours, is only said, by the network guard's lookalike
detector, which holding turns on. So is a site's name written in front of another domain (`paypal.com.example.net`): it
is never held, since whoever owns that domain could otherwise learn from the refusal that you have a login for the site
in front. With the Vault closed, nothing is compared.

**What holding still tells others.** A refused lookup can be seen by whoever caused it. A web page, or a program of
yours, can make the computer look up `paypa1.com` and see that it was refused: it then knows that your open Vault has a
login for `paypal.com`. It has to try each site it wants to know about, but it needs no domain of its own. If that
matters more to you than being stopped, use `say`, which changes nothing a page could see. Nothing is held while more
than one person's account is logged in or kept running (lingering), so that no one can ask this about another's Vault.

See also: [The network guard](network-guard.md).
