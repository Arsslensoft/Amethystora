# Anti-fingerprinting

A site, a tracker or a network can recognise your computer without a cookie and without your name. It adds up small things the
computer says about itself: its fonts, its screens, its clock, its address. Anti-fingerprinting makes it say less, and blocks
the servers that only collect such things. It is **off by default**.

![Small details that no longer add up](media/fingerprint-parts.webm)

```bash
ame security anti-fingerprint            # the menu
ame security anti-fingerprint standard   # what costs little
ame security anti-fingerprint strict     # more, at a price
ame security anti-fingerprint off        # everything back as it was
ame security anti-fingerprint status     # the level, and whether trackers are blocked
```

It is in [Security](security.md) as well, under **Settings**, then **Kernel and boot**. No security profile turns it on.

## Choose a level

Start with `standard`. Sites, apps and calls go on as before, and you are unlikely to notice it. Take `strict` when being
recognised matters more to you than comfort, and go back with `standard` whenever something you need stops working.

| | `standard` | `strict` adds |
| --- | --- | --- |
| Networks | An address of its own on each, private IPv6 and Bluetooth addresses | |
| Browsers | Less said about fonts, screens and sensors | One time zone for everybody, no location, no casting |
| Trackers | 33 names blocked, with everything under them | |
| Developer tools | Asked to send no usage data | Claude Code asked to send nothing it does not need |
| Flatpak apps | No computer's name, place or neighbours | No list of disks or networks |
| This computer | | Location off, and [Fedora's count and the firmware catalogue](security-switches.md#what-the-image-enforces) off |

## When it takes effect

- **Trackers:** at once.
- **Networks:** the next time each one connects.
- **Browsers and apps:** when you next start them.
- **Developer tools:** at your next login.

An update of the system brings the files the switch writes up to date at the next start, but for one you have changed yourself.

## Networks

Each network sees another address, and none is told this computer's name, so a café and an airport cannot tell that it is the
same one. This is [the same switch as `ame security mac`](network-security.md#a-different-address-on-each-network): if you had
set that yourself, it stays as you set it.

![Each network sees another address](media/mac-each-network.webm)

A network that lets in only devices it has registered refuses the computer until you
[give that network its real address](network-security.md#networks-that-register-devices).

## Browsers

Firefox, Brave, Chrome, Chromium, ungoogled-chromium and Edge follow the level, as packages or Flatpaks, whether installed now
or later. You cannot change these settings in the browser while the switch is on.

| | `standard` | `strict` adds |
| --- | --- | --- |
| Firefox | Its protection against trackers and fingerprinting on every site, no battery level, and sites told not to sell or share your data | Every protection it has against fingerprinting, no location, no gamepads, and no address of your network in calls |
| The others | No list of your fonts or screens, no motion or light sensors, no word on when you are away | No location, no casting to a TV, and calls only through TCP or a relay |

### What you notice with strict

![The same clock for everybody, and no place](media/fingerprint-strict.webm)

- **Times on sites are UTC in Firefox**, so a calendar or a chat on the web can be hours off.
- **Maps and weather sites** cannot ask where you are. Type the place instead.
- **Browser games** in Firefox do not see a gamepad.
- **Calls in Chromium browsers** can be worse, or fail on a site that has no relay.
- **Casting a tab** to a TV is gone from Chromium browsers.

## Trackers

Some servers do nothing but receive: usage data, errors, visits. Their names no longer lead anywhere, for every program that
asks the system, not only for browsers. The sites and tools of the same companies go on working.

![The site opens, the tracker's name leads nowhere](media/fingerprint-trackers.webm)

```bash
ame security anti-fingerprint list    # every name blocked
```

- **Whose they are:** Sentry, Datadog, Segment, Amplitude, New Relic, Microsoft and nine others. Each is on the list because its
  owner's own page or program shows that it only receives. The list and the pages are in
  `/usr/share/amethystora/anti-fingerprint/blocklist.txt`.
- **Nothing is sent anywhere** to decide, and no other name is touched. It works beside
  [encrypted DNS](network-security.md#encrypted-dns).
- **Not stopped:** an app that looks names up over its own encrypted DNS, or connects to an address without a name.

### Allow a name, or block one more

```bash
ame security anti-fingerprint allow <name>   # let one through, with everything under it
ame security anti-fingerprint block <name>   # block one more, with everything under it
ame security anti-fingerprint reset <name>   # as the image has it
```

Your answers stay when you turn the switch off, and come back with it. Block a name only if nothing you use needs an answer from
it: a site under it stops too.

### Pause for ten minutes

If you make apps that report to one of these servers, such as Sentry or Datadog, your own test events are blocked too. Allow the
name for good, or pause.

![Open for ten minutes, then closed again](media/fingerprint-pause.webm)

```bash
ame security anti-fingerprint pause     # block nothing for ten minutes, or until the next restart
ame security anti-fingerprint resume    # end the pause now
```

Security has the same under the switch: **Pause for ten minutes** and **Block again**.

## Developer tools

Many tools read a variable that asks them to send no usage data. The switch sets `DO_NOT_TRACK`, and those of Homebrew, .NET,
PowerShell, Go, Next.js, Terraform, the Azure, AWS SAM and Stripe command lines and others, for every account. It is a request:
each tool decides whether to follow it.

## Flatpak apps

An app cannot ask the system for this computer's name, where it is or which devices are nearby. With `strict` it cannot list the
disks or read the networks you use either. What an app has of [its own permissions](app-permissions.md) does not change.

This covers apps installed for everyone, as the store installs them. One installed for your account alone, with
`flatpak install --user`, is not covered.

## Turn it off

```bash
ame security anti-fingerprint off
```

Everything the switch changed goes back to what it was before. What you changed yourself since then stays as you left it.

![Its own changes go back, yours stay](media/fingerprint-put-back.webm)

## What stays visible

- **An account you sign in to** knows you, wherever you sign in from.
- **Your internet address**, which only a [VPN](network-security.md#the-tunnel-away-from-home) hides, and the languages your
  browser asks for.
- **Your graphics card's brand**, and the size of your browser's window.
- **Programs outside Flatpak** read what they like about the computer.
- **Being unusual.** Few people use these settings, so a site that looks closely can see that they are on. For browsing that has
  to be anonymous, use the Tor Browser.

## When something stops working

Start with `ame security anti-fingerprint status`. It gives the level, and says of trackers:

| It says | What to do |
| --- | --- |
| Names are blocked | Working. Does a tool need one of them? `pause`, try again, and if that helps, `allow` the name |
| Paused | Wait, or `resume` |
| This image does not have the blocker yet | [Update](updates.md). Everything else of the switch works meanwhile |
| The blocker does not run | Turn the switch off and on again. `systemctl status amethystora-dns-block.service` says why it ended. Names never wait on it: while it does not run, they resolve as usual |

If a site is wrong only with `strict`, go back to `standard` and start the browser again.
