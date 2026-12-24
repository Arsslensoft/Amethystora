# Settings

The **Settings** page of the Security app has a tile for each kind of switch, which says how many of its switches are on:
the security watcher, the audit log, looking for new threats, virus scans, the network, logins, devices, apps and
updates, the kernel and boot, what is said, and what leaves this machine. **Open** shows them, with what each does and,
while it runs, what it costs.

![Turn a switch on](media/security-switch-on.webm)

Every change there opens in a terminal that says what it changes. They are kept in
`/etc/amethystora/security.conf`, and apply at once, apart from the audit log, which follows at the next
restart.

```bash
ame security settings                        # every setting, its value and its name
ame security settings virus-scan manual      # change one: its name, then the value
```

## What happens to what a scan finds

`on-detection` decides, for the weekly scan, the scans you start in the app and real-time scanning:

- **`report`** (the default) leaves the file where it is.
- **`quarantine`** moves it to `/var/lib/amethystora/quarantine`, where nothing can open or run it. It stays there until it
  is put back or deleted for good.
- **`delete`** deletes it.

Each file is checked again before anything is done to it.

![Quarantined, then put back](media/quarantine-restore.webm)

```bash
ame security scan quarantine   # what is in quarantine
ame security scan restore      # put a file back, and optionally have the scanner leave it alone
ame security scan delete       # delete it for good
```

## The virus scanner

`virus-scan` says when it scans:

- **`off`** (the default) runs nothing and downloads nothing.
- **`manual`** scans only when you start a scan.
- **`weekly`** scans on Sunday night as well.

The scanner, clamd, holds the virus signatures in memory (over a gigabyte), so it runs only while something scans: it
takes a moment to start and stops five minutes after the last scan. Real-time scanning keeps it running. The signatures
are downloaded a quarter of an hour after the computer starts and every six hours, but not on a metered connection once
there are some.

`virus-scan-speed` says how much of the processor and the disk a scan may take. No profile changes it.

| Speed | What a scan gets |
| --- | --- |
| `background` | A small share, at most half of one core: the slowest |
| `normal` (the default) | The processor shared evenly with the desktop, the disk only when nothing else uses it |
| `fast` | A large share, and the disk as anything else has it: installing a package or starting a Windows program waits least on its scan |

## Real-time watching

`realtime`: `off` (the default) or `on`, for both halves at once; each can also be set on its own.

- **`realtime-watch`** has the security watcher read each change as the audit log records it.
- **`realtime-scan`** scans every file written in a home folder as it is closed: it costs some CPU while files are being
  written, and starts once the first virus signatures have downloaded.

## YARA rules

Three sources, each `off` (the default) or `on`, which ClamAV then matches files against by their
structure, where a hash signature misses a variant:

- `yara-elastic`: Elastic's rules for Linux malware.
- `yara-signature-base`: Florian Roth's, mostly about Windows malware and attack tools, some of which a
  security professional runs on purpose.
- `yara-forge`: YARA Forge's core set from many authors, only the rules whose licence asks nothing but
  their author's name.

**A file only a YARA rule matched is always just reported**, whatever you chose for acting on what scans find: the rules
come from places that change, so they never quarantine or delete anything. A match names the rule and its author.

They are downloaded on this machine daily, not on a metered connection, and each rule ClamAV cannot load is left out. The
weekly scan, with them or not, waits for mains power on a laptop; a scan you start does not.

## Network protection, audits and the audit log

- `network`: `off` (the default), `watch` or `block` ([Network protection](network-security.md#network-protection)).
- `settings-audit`: Lynis every month, `on` or `off` (the default). `ame security audit` runs one whenever
  you ask.
- `audit-log`: `on` or `off` (the default), from the next restart.

## The watcher's parts

`watcher`: `off` (the default) or `on`, and each part of what it reads on its own. Each of these is `off`, `record` (kept
in the history without a notification) or `on`. While the watcher runs they are on by default, apart from
`user-programs`, which is recorded:

- The audit log's kinds of change: accounts (`identity`), `sudo` (`privilege`), what starts by itself
  (`persistence`), the security settings (`hardening`), kernel modules (`modules`), keyboard readers
  (`input-capture`) and programs in home folders (`user-programs`).
- The journal (`journal`), open ports (`listeners`) and the commands a session finds first (`user-paths`).

The image's settings (`image-drift`), the daily setuid search (`setuid-sweep`) and the report's alerts
(`report-alerts`) are `on` or `off`. The setuid search leaves out the caches and dependency folders of the
home folders (`.cache`, `node_modules`, `.git` and the like), where a setuid file never runs as anybody else.

`watch-every` is how often the watcher runs: `15min` (the default, counted from its last run), or `hourly`, `6h` or
`daily` (by the clock, and made up when the computer was off). Less often costs less, and says what changed later. It
does not slow real-time watching, `on-battery` still decides whether a run on battery waits for mains power, and no
profile changes it.

## Notifications

`notify`: `all` (the default), `critical`, or `none`. Whatever is not said is still in the report and in
`ame security events`.
