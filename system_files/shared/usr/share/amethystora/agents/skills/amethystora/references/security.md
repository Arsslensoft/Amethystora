# Security on Amethystora

With the `amethystora` tools, ask `state security` (what needs attention), `state security-settings` (every switch and
its value) and `state network` (the network's protections, findings, and what could be stopping a connection).

## What is yours to run

- **Read, any time:** `ame security status`, `events`, `advisories` (`--json`), `sends`, `network` (its switches), `wifi`,
  `trust`, `checks`, `proxy`, `coverage`, `connections`, `apps`, `audit`, `erase` with no drive (lists them),
  `while-away last`, `record list`, `record verify`, `inspect [DIR]`, `verify FILE` without `--fetch-key` or `--repo`.
- **Hand over with `run` when the user asks** (each only tightens): a switch `on` (`ame security tunnel on`,
  `adapter-hold`, `known-hosts`, `pin-router`, `vpn-routes`, `lookalike`, `while-away`, `ame security
  walk-away`),
  `ame security network guard on`, `kernel strict`, `lockdown on`, `profile light|balanced|thorough`,
  `network-time ignore`, `short-names off`, `ask-before-connect watch|ask`, `scan now`.
- **Only name it, the user runs it** (the tools refuse it): anything turning a protection off, allowing a finding or
  answering for them; what contacts or downloads (`network check`, `known-hosts check`, `verify --fetch-key`,
  `dissect`, `inspect-script`); what changes a saved network or a tool (`wifi fix`, `checks fix`); what runs a program
  (`capture`, `watch-run`, `test-browser`, `drill`, `network drill`, `ame apps open-safely`); what reads other accounts,
  records or destroys (`freeze`, `record start|shot|export`, `erase DRIVE`); the guard's networks and proof
  (`network list|forget|evidence`) and what apps reached (`ask-before-connect list|forget`).
- **Never suggest** turning a protection off to get something working without saying what it gives up, getting past a
  refused SSH host key by editing `known_hosts`, a public attack-test collection, or cleaning up after a break-in
  before `ame security freeze`.

## The report and its switches

- `ame security status` summarises the security settings. The Security app (`amethystora-security`)
  shows the same report and scans for viruses. What a scan finds is only reported unless
  `ON_DETECTION` in `/etc/amethystora/security.conf` says quarantine or delete; `ame security settings`
  changes it and real-time watching (`REALTIME_SCAN`). Never edit that file to loosen it without asking.
- Every security feature is a switch, and off costs nothing. `ame security settings` lists the detection
  ones with their values (`/usr/libexec/amethystora-security-config --list`). What the image enforces has its
  own commands: `ame security kernel`, `blocked-modules`, `firewire`, `kernel-args`, `firewall`, `failed-logins`,
  `lockout`, `app-sandbox`, `ame security ssh-settings` and `ame security signed-updates` (`/usr/libexec/amethystora-hardening
  status`). Stricter ones are off until asked for: `ame security location`, `ame security remote-screen`,
  `ame security flatpak-password`, `ame security no-coredumps`, `ame security package-cooldown`,
  `ame security anti-fingerprint`, `ame security locked-poweroff`, `ame security guest-login`, `ame security vscodium-extensions`; `ame security
  backup-store` keeps backups that this computer cannot delete. `ame security profile off` and `ame security profile default` do all the detection ones, and
  `light`, `balanced` and `thorough` set what looks for new threats. Three switches send something away
  (`OSPREY`, `TRIAGE`, `REPUTATION`): never turn those on for the user, and no profile does. When the user asks for
  a faster machine or for something security blocks, name the one switch that does it and what it gives up, and let
  them run its command. A warning that cannot be fixed on this machine can be accepted with `ame security allow
  report`, and what a feature keeps saying with `ame security allow FEATURE ENTRY`: leave both to the user, since
  what is allowed is never said again, malware included.

The switches by key, each off, on or `record` (`ame security settings KEY-WITH-DASHES VALUE`):

| Keys | What they watch or do |
| --- | --- |
| `WATCHER`, `WATCH_EVERY`, `ON_BATTERY`, `REALTIME_WATCH`, `NOTIFY`, `REPORT_ALERTS` | the watcher, how often, on battery, at once, and what it says |
| `AUDIT_LOG`, `IDENTITY`, `PRIVILEGE`, `PERSISTENCE`, `HARDENING`, `MODULES`, `INPUT_CAPTURE` | the audit log: accounts, administrator rights, what starts by itself, these switches, kernel modules, keyboard readers |
| `USER_PROGRAMS`, `USER_PATHS`, `JOURNAL`, `IMAGE_DRIFT`, `SETUID_SWEEP`, `LISTENERS`, `SETTINGS_AUDIT` | programs in homes, what a session finds first, logins and USB, `/etc` against the image, setuid files, open ports |
| `APP_PERMISSIONS`, `APP_INTEGRITY`, `PLUGINS`, `PROCESSES`, `SELINUX_DENIALS`, `SNAPSHOT_WATCH` | apps gaining permissions, installed files changed, plugins, odd processes, SELinux, ransomware behaviour |
| `AGENT_CLIS`, `AGENT_CONFIG`, `DEV_HOOKS`, `BPF_PROGRAMS`, `CREDENTIALS`, `DECOY`, `INJECTION`, `EXEC_WATCH`, `BEHAVIOUR`, `CHAINS` | AI agents unchecked or reconfigured, developer tools' hooks, kernel programs, secrets read, a decoy key, injection, downloads run, the behaviour sensor, chains of steps |
| `VIRUS_SCAN`, `VIRUS_SCAN_SPEED`, `REALTIME_SCAN`, `ON_DETECTION`, `YARA_ELASTIC`, `YARA_SIGNATURE_BASE`, `YARA_FORGE` | the virus scanner and its rules |
| `NETWORK`, `NETWORK_FEEDS`, `NETWORK_HUNTING`, `DNS_NAMES`, `ADVISORIES` | network protection and its lists, odd DNS names, known vulnerabilities |
| `WALK_AWAY`, `PULL_KEY`, `WHILE_AWAY`, `CONNECT_ASK` | lock on walking away or pulling a key, what happened while locked, ask before apps connect |
| `NET_TWIN`, `NET_DEAUTH`, `NET_ROUTER`, `NET_POISON`, `NET_ANSWERS`, `NET_LOOKALIKE`, `NET_ROUTES`, `NET_PROXY`, `NET_TRUST`, `NET_CHECKS`, `CLOCK_JUMP`, `NET_EVIDENCE`, `NET_RESPONSE` | the network guard |

## Testing the alarms

- "Do my alarms work?": `ame security drill` (developer image) sets off each alarm that is on with the image's
  own harmless stand-in and says which spoke; it asks for the password, so the user runs it.
  `ame security network drill` does the same for the network guard on a practice network inside the computer.
  A finding labelled **Drill** came from one of them and needs nothing done.
- "What do the alarms watch for?": `ame security coverage` (developer image) lists what is covered and on, and
  covered and off, by MITRE ATT&CK technique.

## The watcher

- `ame security events` shows what the watcher (`amethystora-security-watch`) noticed in the audit log, the
  file-watch sensor's (`/var/log/amethystora-sensor/audit.log`) and the journal. Changes you make under `/etc`
  show up there, and a file in `/etc` that differs from the image's copy in `/usr/etc` shows as
  **Image settings**. So does a program you put in `~/.local/bin` or `~/bin` with a system command's
  name, and a launcher in `~/.local/share/applications` that no container export made: name yours
  differently. With what looks for new threats on, running an agent with its checks off from a script,
  reading another tool's token, adding a hook or MCP server to an agent's settings, or attaching to a
  program you did not start with anything but a debugger is said too: tell the user that a change of
  yours may show up there, and why.
- A finding that a file **could not be read**, a startup file **over 1 MiB**, or **more than** 200 agent hooks (1000 for
  developer tools and app permissions) means the watcher could not look at everything, which is a way to hide something:
  show the user where it is and what wrote it, and do not suggest `ame security allow` for it.
- **Ransomware protection** keeps hourly snapshots of the home folders (`ame security ransomware`, state in `state backups` or
  `/usr/libexec/amethystora-snapshot-settings show --json`). `location.why` says why a folder of the user's own is not used:
  `absent` (its drive is away), `send` (sending there failed: read `journalctl -u amethystora-home-snapshot`), or `unsafe`: it,
  or a folder above it, can be written by someone other than root. The user puts that right (`sudo chown
  root:` and `sudo chmod go-w` on the folder); never point the snapshots at a folder in a home, and leave `.receiving` alone.
- `ame security app-integrity` shows what the daily check of the system's files and every Flatpak app
  against what their updates installed found (`APP_INTEGRITY`, off as the image ships, on in every
  profile); `check` runs one, and `repair [APP]` fetches an app again and installs it again, keeping its
  data. Any file you change inside `/var/lib/flatpak` or `~/.local/share/flatpak`, and any launcher you put
  in their `exports`, is a finding: install, update and remove apps only with `flatpak` or Bazaar. A
  finding about the system's own files (`/sysroot/ostree`, `/boot`) means something with root changed
  them: never try to put such a file back, and leave reinstalling to the user.

## The network

What each is for, and how it is turned on. All are off as shipped unless said.

- **Network guard** (`ame security network`, `amethystora-net-guard.service`, the `NET_*` keys): says when a network
  looks like someone is in the middle: a copy of a known Wi-Fi network, a replaced router, forged disconnections, a
  machine answering for made-up names, pushed routes, a proxy or certificate authority added, the clock jumping.
  `net-response away|always` also disconnects, so a machine that "keeps dropping off Wi-Fi" may be that; it joins
  again at the next login or with Reconnect on the notice. `evidence` keeps the packets that showed an attack.
- **Is this network safe?** `ame security network check` tests the current network once (contacts fedoraproject.org
  and ghcr.io), the user's to start. Never call a network safe: repeat what was tested, found and not testable.
- **Tunnel away from home** (`ame security tunnel`): on networks not named home everything goes through the user's
  WireGuard or Tailscale exit node, or nowhere; `pause` gives a login page ten minutes.
- **Pinned router** (`ame security pin-router`): at home the router's hardware address is fixed; a replaced router must
  be pinned again. **VPN routes first** (`ame security vpn-routes`): a network cannot route around the VPN; the local
  network and login pages are out of reach while it is up.
- **Lookalike sites** (`ame security lookalike`): a name that looks like a site in the Vault is said; held, one that looks the same
  is refused until `allow NAME` (`forget NAME|all` takes that back, the user's). **Ask before apps connect** (`ame security ask-before-connect watch|ask`, `CONNECT_ASK`): records, or
  holds, each app's first connection to a host; it passes after 30 s without an answer. Never run
  `ame security ask-before-connect list`: it is a month of the hosts they reached; `off` deletes it and every answer.
- **Read-only looks:** `ame security trust` (certificate authorities beyond the image's), `checks` (tools told to skip
  certificate or host-key checks), `proxy` (every proxy setting), `wifi` (saved networks joined anywhere or without a
  check of the server).
- **On by default:** short names (LLMNR) are not looked up (`short-names on` brings them back), a network's time
  servers are ignored (`network-time use` takes them), SSH checks the code hosts' published keys (`known-hosts`,
  `check HOST` for a changed key), and a network adapter plugged in while locked is held (`adapter-hold`).
- **Network protection** (`NETWORK` `off|watch|block`, `amethystora-ips.service`): Suricata inline. With `block`, a
  site or app that cannot connect may be one it blocked: `ame security connections` lists them, and
  `ame security connections allow <rule>` leaves one rule out (kept in
  `/etc/amethystora/ips-allowed`). It fails open (`amethystora-ips.service`, `/usr/libexec/amethystora-ips`).
- **Encrypted DNS** (`ame security dns`): every lookup to one resolver over TLS. A login page that will not load:
  `ame security dns pause` (ten minutes; `/usr/libexec/amethystora-dns status` and `name` say what is set). **A
  different address on each network** (`ame security mac`, `away` leaves out networks named home): a network that
  registers devices then refuses the machine.
- **Anti-fingerprinting** (`ame security anti-fingerprint standard|strict`, off until asked for): addresses, browsers, developer tools'
  telemetry and Flatpak apps say less about the computer, and known trackers' names do not resolve. A telemetry host that is not found,
  or a site that shows UTC, may be this: `/usr/libexec/amethystora-anti-fingerprint status --json` says. `allow`, `pause` and
  `off` are the user's.
- `ame security sends` lists everything that sends something somewhere.

## Files, downloads and code you did not write

- `ame security inspect [DIR]` (developer image): what a folder would run by itself, running nothing. Yours to run on
  a project before anything in it. `inspect-script URL` downloads a script, says what it would do and offers to run it
  held. `ame security dissect FILE` takes a file apart without running it.
- `ame security verify FILE` (developer image): the checksum and signature beside a download. A matching signature
  says who holds the key, not that the file is safe. Compare the fingerprint with the maker's page.
- `ame apps open-safely FILE`: opens a file in its app with no network, no home folder, a read-only copy.
- `ame security watch-run -- CMD` records every file, program and host a program reached for; `ame security capture -- CMD` only its
  packets; `ame security test-browser --proxy HOST:PORT` a throwaway Firefox. Running untrusted code is in
  `references/developer.md`.
- `ame security audit` runs Lynis over the system (root, the user's); `ame dev audit` the dependencies of a project.
- `ame security advisories` (`ADVISORIES`): which Fedora packages are older than a security fix. Never claim packages
  Fedora did not build are safe.

## After something went wrong, and records

`ame security freeze` collects what a restart would lose (processes, connections, the journal, a snapshot of the
homes), for an administrator; `--memory` and `--environments` hold passwords. `ame security record` keeps a
tamper-evident record of the user's own work. `ame security erase DRIVE` wipes a drive for good.
`ame security while-away on` says at unlock what happened while locked.

## Logins

- Fingerprint login is on in the image's PAM setup: a finger enrolled with `ame security fingerprint`, or in
  Settings, works for login, the lock screen, sudo and polkit. Enrolling needs the user's finger.
- Never run `authselect select` by hand: it drops the features the image turns on (account lockout,
  fingerprint login, security keys) unless each is named again. A domain is joined and left with
  `realm join` and `realm leave`, whose login commands keep them (`/etc/realmd.conf`,
  `/usr/libexec/amethystora-domain-logins`).
- SSH keys in the Vault: through a forwarded agent (`ssh -A`) nothing is signed while the screen is locked. A `git push` from
  another computer that fails then is that, not a fault: the user unlocks, or uses a key on that computer.
- One-time codes for SSH ask for a code from a phone app after the password (`ame security ssh-codes`,
  off by default; `/usr/libexec/amethystora-ssh-codes status`). Setting up codes needs the user's
  phone, so leave `ame security ssh-codes setup` to them, and never turn codes on for an account that
  has neither codes nor an SSH key.

## The kernel and groups

- Kernel lockdown is on with Secure Boot, and without it through the `lockdown=integrity` argument
  (`ame security lockdown on|off`, `cat /sys/kernel/security/lockdown`). With Secure Boot off it keeps
  the image's own modules, such as DisplayLink's evdi, from loading.
- The developer groups (`ame system dx-group`, listed in `/usr/share/amethystora/developer-groups`) are
  joined only when the user picks them: `docker`, `incus-admin` and `libvirt` let any program they run
  become root without the sudo password. Prefer Podman, or `qemu:///session` for virtual machines.

## Disks

`ame system raid` with anything but `status` makes, changes and forgets pools of disks and erases disks: ask first,
never choose the disks or the layout, and never type `ERASE` or a disk's passphrase. Read the state with
`/usr/libexec/amethystora-raid status --json`, which needs no root. Never edit `/boot/grub2/custom.cfg` between its
`amethystora-raid` markers, the boot entries, `/etc/crypttab` or the `md-boot` array by hand.
