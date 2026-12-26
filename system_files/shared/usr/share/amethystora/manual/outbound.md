# Ask before apps connect

Know which hosts your apps reach, or be asked before an app's first connection. It is off as the image ships it, and no
security profile turns it on.

```bash
ame security ask-before-connect watch    # record, ask nothing
ame security ask-before-connect ask      # ask the first time
ame security ask-before-connect off
ame security ask-before-connect list     # what each app reached, and your answers
ame security ask-before-connect forget KEY
```

The key is `CONNECT_ASK` in `/etc/amethystora/security.conf`. Off, nothing runs: no service, no firewall rule.

## Watch

The first time each app or program reaches each host is recorded, and **Network** in [Security](security.md) lists it.
Nothing waits and nothing is blocked. Start with this.

## What is kept

- A record of each first connection, 30 days, also while the service does not run.
- Your answers, until you take them back.
- Both in a folder only an administrator can read, outside your home folder, and in no log.

**Turning it off deletes every record and every answer.** A deleted account's are deleted too. The AI agent may not read
the list: it names the hosts you visit.

## Ask

When an app makes its first connection, it waits while the live pill says **Firefox wants to connect**. Open the pill to
answer:

- **Allow once** lets it reach that host until the service restarts.
- **Always** lets the app reach anything.
- **Block** refuses its connections.

When another app's question takes the place of the one you answered, only **Block** works in its first moment.

Without an answer it connects after 30 seconds, and you are asked again later. It also connects whenever nobody can be
asked: the screen is locked (the question waits for the unlock), the live pill is off, or you are not signed in to the
desktop. A connection already open is never slowed: only the first packet of a new one is looked at.

A **program in a terminal is recorded and never asked about**, except a Flatpak app, whose answers hold wherever it was
started. Neither are services of the system or of your session.

## What the name on the card is worth

A Flatpak app is told apart by its sandbox, so it cannot pretend to be another. Any other app is named after how it
was started, and the card says so and shows the program file; **Always** holds for that one program file. A program
running as you outside a sandbox can imitate either kind.

This is a question to you, not a wall. A program already running as you can use an app you allowed, start itself in a
terminal, or pose as the desktop and answer in your place. It does stop an app from going somewhere without you
knowing.

## Limits

- Only TCP and UDP are asked about.
- A program that sends one datagram and closes at once cannot be named: it passes, and is recorded as a program that
  had already closed. So is one that could not be found within a fraction of a second on a very busy computer.
- Host names are the ones your computer looked up while the service ran. An app that looks them up itself, such as a
  browser with its own encrypted DNS, shows an address.
- Host names are shown only while one person is signed in. With a second, or with root signed in, you see addresses, so
  that nobody reads what another account looked up.
- A service that hangs is ended after 10 seconds and started again; what waited for it then connects.
- If the service stops unexpectedly, nothing is blocked. A connection that was waiting at that moment tries again by
  itself; a single datagram that was waiting is lost.

See also: [The network guard](network-guard.md), [On the network](network-security.md).
