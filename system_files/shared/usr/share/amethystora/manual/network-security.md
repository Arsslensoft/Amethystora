# On the network

What your browsers may install and send, who sees the names you look up, how networks tell this machine apart, and the
inspection of its connections. Each section says whether its part is on or off as the image ships it.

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
  short names.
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
- **Away from home**, the machine also stops asking networks about single-word names over LLMNR.
- **An address you set to Permanent by hand stays**: naming a network home, or taking it off the list, changes only the
  settings this command set.

### Networks that register devices

A network that lets in only devices it has registered, as some universities and offices do, then refuses the machine.
For that one network, open it in **Settings**, then **Identity**, and set **Cloned Address** to **Permanent**, or name it
home with `away`.

Avahi, which lets printers and other devices find this machine by name, still announces the machine's name on every
network, as it can be told about interfaces and not networks. `ame security network-daemons` turns it off
([Stricter settings](security-switches.md#stricter-settings)).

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
