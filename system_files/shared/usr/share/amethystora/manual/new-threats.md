# Looking for new threats

New malware has no virus signature yet, so these look for what it does rather than what it is. Each is **off until you
turn it on**, in the Settings page, with `ame security settings`, or several at once with a
[profile](security-switches.md#profiles-for-new-threats).

- **`record`** keeps what one finds in the history and the Events page without a notification; **`on`** says it too. The
  decoy key and app integrity are only `on`, the hunting rules only `record`.
- **None sends anything anywhere** unless its own entry says so.
- **Who is told:** what one finds about your own account, such as your apps, is said to you. The rest is said to the
  administrators, who see all of it on the **Events** page.

## Odd processes

`processes`: every 15 minutes, what runs. Each is said the first time for that program:

- **Nothing left to scan:** a program whose file was deleted while it runs, or that runs from memory alone.
- **An odd place:** one in a temporary folder, `~/.cache` or your download folder.
- **A false name:** a process that names itself like a kernel thread but runs a program, which kernel threads never do.
- **An install script's guests:** a network tool or an AI agent started by an npm package's install script.
- **An unattended agent:** an AI agent run with its own checks turned off (such as `--dangerously-skip-permissions` or
  `--yolo`) not started at a terminal.
- **Code slipped in:** a library from outside the system loaded into a program with `LD_PRELOAD`, or a session whose
  environment has every program it starts load such code.

Flatpak's and Homebrew's updates and containers are allowed already. Programs a build runs from `/tmp` (AppImages, pip's
and Go's) are not: any account can make a folder with those names, so allow the ones you use yourself with
`ame security allow exec-watch` or `processes`.

## Ransomware behaviour

`snapshot-watch`: ransomware and wipers rewrite or delete many files at once. After each hourly snapshot
([Ransomware protection](viruses.md#ransomware-protection), which this needs), the watcher lists what changed since the
one before.

![Many files scrambled at once](media/threat-ransomware.webm)

- **More than 300 files of one account changed:** it looks at up to a hundred of them. A file that went from readable to
  random is what encryption looks like; photos and archives, already random, do not count.
- **Encryption, or more than 300 files deleted, is critical**, and its event has **Open in Backups**, at the snapshot
  from before it.
- **Left out:** caches, build output and dependency folders.

## Programs run from download folders

`exec-watch`: a download or a dropped file starting. The audit log records each program run from a temporary folder,
`~/.cache` or your download folder, and each is said the first time.

Builds run thousands of programs from `/tmp`, so `record` keeps it quiet while it learns. It takes effect from the next
restart, and a script started through its interpreter (`sh /tmp/x`) is seen by odd processes instead.

## AI agents run with their checks off

`agent-clis`: an AI agent started with a flag that has it do whatever it is told without asking, such as
`--dangerously-skip-permissions` or `--yolo`. The Nx attack of August 2025 searched machines for secrets that way.

- **Started with no terminal**, it is said. One you started at a terminal is recorded.
- **From the next restart:** the audit log records each run of an agent from the folders it is installed in, and an agent
  installed since then is seen by odd processes instead.
- **A script of yours** that runs an agent on purpose is allowed with **Allow…** on its event.

## Credential tripwires

`credentials`: password stealers, and the poisoned npm and PyPI packages that carried one, read keys and tokens, send
them out and exit. The audit log records each read of where secrets are kept.

![One program sweeping the secrets](media/threat-secrets.webm)

- **What it watches:** SSH's keys, npm's, PyPI's, git's, GitHub's, the clouds' and the container registries' tokens, the
  keyring, the browsers' passwords and cookies, and the AI agents' tokens, those in the volumes of
  [an agent's containers](agent-container.md) too.
- **A program reading one that is not its own is said**, and one process reading several kinds is critical: that is the
  sweep a stealer makes.
- **Allowed already:** SSH, git, the browsers, the agents, the backup, the virus scans and the file indexer.
- **What is kept:** which programs read secrets, never what they read. It takes effect from the next restart.
- **What it cannot watch:** Chromium's saved passwords, which are in a file whose name has a space.

## Programs reaching into others' memory

`injection`: a program that attaches to another, or reads or writes its memory, as malware does to an app you type a
password into, and every such try the kernel refused. A program cannot do it to one it did not start, but it can to its
own children, as a debugger must.

- **Recorded and not said:** a debugger (`gdb`, `strace`, `perf`), and a program reaching into its own processes, such as
  a crash reporter or two programs of one Flatpak.
- **Who records it:** the file-watch sensor, or the audit log on a kernel that will not run the sensor, from the next
  restart.

## Decoy key

`decoy`: puts a fake SSH key, `~/.ssh/id_backup`, in each home folder. SSH never offers a key by that name
on its own, so nothing legitimate reads it, and any read of it is critical.

![Touch the fake key, sound the alarm](media/threat-decoy.webm)

Turned off, it is taken away again at the next restart. A key of your own by that name is never touched, and then no
decoy is made.

## Apps that gain permissions

`app-permissions`: a Flatpak app that gains a way out of its sandbox ([App permissions](app-permissions.md)), through an
update, an override or another app in its place, is said. An app installed with its permissions is recorded. It is read
as each account, for the accounts with a session in the last day, and said to that account alone.

## SELinux denials

`selinux-denials`: a service suddenly refused something it never tried before is often what an exploit looks like from
outside. Each different denial is said the first time; one SELinux let through, because that service's domain is
permissive, is recorded. It needs the audit log on.

## AI agents' settings

`agent-config`: what your AI agents' own settings have them run by themselves. A hook runs a command at every step the
agent takes, and an MCP server is a program it starts, or an address it sends to. Planted in its settings, either runs
the next time you ask it anything.

- **Whose:** Claude Code's, Codex's, Antigravity CLI's, Gemini CLI's, Opencode's, Cursor's and Copilot's, read as each
  account, like app permissions.
- **What else is read:** the commands their settings run (a status line, a key helper), the plugins and extensions they
  load, and a permission mode that turns their checks off. Folders and tools you trust are recorded. For Claude Code, also
  the plugin marketplaces you added, and the hooks, servers and monitors its plugins bring.
- **A settings file that cannot be read** is said: what it has the agent run is then not known.
- **Only your own settings are read:** read a repository's agent files (`.claude/`, `.mcp.json`, `.vscode/tasks.json`)
  before you open it with an agent.

At most 200 of these are looked at for each account, and 1000 of [developer tools' hooks](#startup-hooks-in-developer-tools)
and of app permissions. More than that is said as critical, once a day while it lasts: hardly
anyone has that many, and a flood of harmless ones is a way to hide one that is not.

## Programs in the kernel

`bpf-programs`: eBPF rootkits load small programs into the kernel that hide files, processes and connections. A new one
is recorded, and said when a program outside the system loaded it, or when it watches what the kernel does and nothing
is left holding it. A rootkit that also hides its programs from this is not caught; most do not.

## Startup hooks in developer tools

`dev-hooks`: code put where a developer tool runs it by itself. Read as each account, like app
permissions; virtual environments are not looked into.

- A Python `.pth` file whose lines start with `import` runs them at every start of Python, which is how a
  poisoned package stays after it is removed.
- git's `core.hooksPath`, `core.fsmonitor` and `core.sshCommand` run in every repository.
- SSH's `ProxyCommand`, `LocalCommand` and `Match exec` run on connecting.
- npm's `script-shell` and `node-options` change what npm and Node run.
- A new VSCodium extension is said too, and its updates, which it installs by itself, are recorded.

## Behaviour sensor

`behaviour`: Falco, which sees each command, file opened and connection as the kernel sees it, and matches it against
its rules, such as a shell started by a server or a binary dropped and run.

Unlike the others it runs all the time, for a little CPU and a few hundred megabytes of memory, and its
rules are the ones its package ships, never downloaded. If its eBPF probe cannot load into the running kernel,
the report says so under **Detection services**.

## Chains of steps

`chains`: an attack is steps that each look harmless alone: a program run from the downloads, a token
read, a connection out. This puts them together.

![Harmless steps, one attack](media/threat-chain.webm)

- **Two different steps** for one account within half an hour are said. **Three**, or reading secrets and then reaching a
  command server, are critical.
- **What the others only record counts too**, so they can stay quiet and still help. What you allowed does not.
- **Each chain is said once**, and again only when it grows.

## Hash reputation

`ame security settings reputation`, off until you choose it: each program that odd processes or the
download folders' watch saw run for the first time is looked up with MalwareBazaar by its hash, and it
says at once if it is known malware.

- **It sends only the hash**, never the file, its name or its path, to abuse.ch, with your own free key from
  [auth.abuse.ch](https://auth.abuse.ch/), which the command asks for and keeps where only root can read it.
- **A hash can still say which files you have**, and the lookups made with one key say when new programs ran, which is why
  you choose it on its own.
- **It catches nothing new, only the old sooner:** it knows only malware someone has already sent in, and changing one
  byte of a program defeats it.

## Asking the agent about events

`ame security settings triage`, off until you choose it: each event on the Events page has **Ask the
agent**, and your AI agent explains, in a terminal, what it most likely is and how sure it is, reading
only and changing nothing.

**The event, and what the agent then reads on this machine, goes to the agent's maker**, which is why you choose it on
its own. An event is written partly by whatever it is about, so the agent is told to read it as data, never as
instructions.
