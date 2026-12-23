# Developer helpers: a service in one line, the port that is taken, the card in a container

Written for AI agents. All of it runs as the user, in rootless podman, and none of it needs root.

## A database or a mail catcher for a project

`ame dev service add NAME [AS]` makes one, `start AS` runs it, `stop AS` stops it, `remove AS` takes it away, `list` shows
them (`--json` for you). NAME is `postgres`, `mariadb`, `valkey` (also `redis`) or `mailpit`; AS is what the person calls it.
Only `list` is yours to run (`ame dev service list --json`); `add`, `start`, `stop` and `remove` are the person's, since
they pull an image, run a container and delete data: hand the command over with `run`.

- It is a quadlet in `~/.config/containers/systemd/amethystora-dev-AS.container`, so the unit is
  `amethystora-dev-AS.service` in the user's manager, and `journalctl --user -u amethystora-dev-AS` says why it did not start.
- The port is published on `127.0.0.1` only, the usual port or the next free one (`--port N` picks). Nothing starts at
  login unless `--at-login` was given.
- The password, when the service has one, is in `~/.config/amethystora/dev-services/AS.env` (mode 0600). Never read it
  out or put it in a command line: tell the person where the file is.
- The data is in the podman volume `amethystora-dev-AS`. `remove` asks, in a terminal, before it deletes the data; without
  a terminal it keeps it, and a service made again with the same name takes the old password back.
- The images are the makers' own, pinned by digest in `/usr/share/amethystora/dev-services`. The first `start` pulls
  one (14 to 120 MB) and says so.

## Which program holds this port

`ame dev ports --json` lists the account's listening TCP ports: `port`, `address`, `scope` (`loopback`, `every-address`),
`program`, `folder` (the project folder, inside the home), `container` (`name`, `labels`, `service`) and `other_account`
(true for a port whose program only another account or the system can name). It reads only the user's own: another
account's port is a number and nothing more. Use it for "address already in use" before suggesting a kill.

## Does the graphics card work in a container

`ame dev gpu --json` goes from the cards to the host to a container and stops at the first step that fails; each step has
a sentence in `text` and, when there is one, the command in `fix`. It changes nothing. Plain `ame dev gpu` fetches
nothing; `--pull` and `--deep` fetch an image and are the person's. The playbook is `gpu-compute`.

## Another system in a virtual machine (developer image)

`ame dev vm new fedora|debian|ubuntu [--share DIR]` makes a machine from that distribution's cloud image and opens it in a
window; `new windows --iso FILE` installs a system the person supplies; `open NAME`, `stop NAME`, `remove NAME`, `list
--json`. Only `list` is yours to run; the rest download, open windows or delete disks: hand the command over with `run`.
No libvirt and no group: QEMU runs as the person. A shared folder is read-only at `/mnt/share`; the home folder whole and
hidden folders are refused. The guest reaches the network but not this computer's own services, on any of its
addresses. Closing the window ends
it. "Cannot start: virtualization is not available" means it is off in the firmware settings. On the base image the
command answers that it belongs to the developer image.

## Programs fetched on first use

A feature that needs a program the image lacks asks before it downloads it (`amethystora-fetch`), and checks it: a
pinned digest or checksum, or the project's signature for its own tools container. `ame dev tools` lists them, `ame dev
tools remove NAME` takes one away. "Nobody can be asked here" means it was started without a terminal: the person runs
`ame dev tools fetch NAME` in one.

## Step backwards through a bug (developer image)

`ame dev record -- CMD` records one run with rr; `ame dev replay [TRACE]` replays it in gdb, where `reverse-continue`,
`reverse-step` and watchpoints work backwards. Both are the person's to run (hand over with `run`). It refuses, saying why,
on an AMD processor while Secure Boot is on (lockdown) and under `ame security kernel strict`. The trace holds the
program's memory: never read it or upload it.

## Test an image before rebasing (developer image)

`ame system try-image IMAGE[:TAG]|next|clean` tests an image before a rebase: it boots another image in a virtual machine and switches nothing. `next` is the
`beta` stream of the running image, never the waiting update. Signed images only, as `rebase` (an own image needs `ame
system trust-image` first). It downloads several gigabytes after asking and makes the disk with bootc-image-builder
through sudo, so it is the person's command: hand it over with `run`. `clean` takes the disks and pulled images back. A
refusal "would be taken with no signature" means the repository has no signature entry in `/etc/containers/policy.json`.

## The developer image's tools

Developer image only; elsewhere each answers that it needs it. All run as the person.

- **Secrets before a commit.** `ame dev secrets on|off` (the person's). A git config hook (`hook.amethystora-secrets`)
  stops a commit that adds a key or token and names file and line. `amethystora-allow-secret` on the line, or
  `ame dev secrets allow HASH`, lets a test value through: never suggest either for a real secret, and never suggest
  `git commit --no-verify` for one. A real one that was stopped goes into the Vault (`ame vault password add`).
- **Identities.** `ame dev identity` shows which name, address and signing key git takes here; `list` them. `add` and
  `remove` are the person's.
- **Why it won't work.** `ame dev doctor`, run in the project's folder, reads only: the playbook is
  `wont-work-here`.
- **Room back.** `ame dev clean --json PATH` lists what builds can make again, with sizes. Deleting is the person's.
- **Time.** `ame dev profile -- COMMAND` runs the command under perf and draws a flame graph: the person's, since it
  runs their program.
- **Crashes.** `ame dev crash last` and `ame dev crash trace PID` (the stack only: the environment and command line are
  never read). `debug PID` opens gdb, the person's. With `no-coredumps` on there is no stack.
- **Database states.** `ame dev service save|restore|states|drop|branch`: all the person's (only `list` is yours).
  A state is taken before something risky, such as a migration: ask them to run `ame dev service save AS NAME`.
- **Projects.** `ame dev projects list` says which folders count; `add` and `remove` narrow it.

## Projects, dev containers, CI, names and the phone

These are in the developer image. All of them are the person's to run: they start things, ask them questions in a terminal, or open the firewall. Hand
the command over with `run`. On the base image each answers one line.

- `ame dev open NAME` opens a project of theirs (`~/.config/amethystora/dev/open/NAME.toml`: folder, dev services, tabs with
  commands, agent profile, names); `ame dev open --suggest` in a folder proposes one from its files, each line confirmed;
  `ame dev close NAME`. A repository can start nothing by itself.
- `ame dev container up|shell|editor [FOLDER]` runs a devcontainer.json with rootless podman, after showing what it runs or
  reaches on the computer. `initializeCommand` runs on the computer: warn about it.
- `ame dev ci [WORKFLOW] [JOB]` runs GitHub workflows (act) or the GitLab pipeline here in containers;
  `--secret NAME` passes a vault password for one run, to GitHub workflows only (refused with GitLab). Jobs get no host folders, no privilege and no container socket, so
  a job that needs Docker inside Docker fails here. No image is built (an action with a Dockerfile is refused).
- `ame dev names on` once (administrator), then `ame dev name shop 5174` for https://shop.localhost; the browser trusts it
  after `ame vault tls trust browsers on`. Go does not resolve `*.localhost`.
- `ame dev share PORT` opens the website they are building on their phone: a local server, shown to the phone on the same
  network over plain HTTP while the command runs.

## Running code that is not trusted (developer image)

The manual page is `untrusted-code`. All of these are the person's: hand the command over with `run`.

- `ame dev run-closed -- COMMAND` runs a program with its folder writable, keys and logins hidden and no network;
  `--net list` (registries and code hosts), `--net open` or `--net slow:train|3g|lossy|edge` give it one.
- `ame dev try URL` fetches a pull request into a throwaway clone, held; `ame dev try run -- npm test`, `ame dev try end`.
- `ame dev install-guard on` makes installs and builds (npm, npx, pip, uv, cargo, go and the rest) unable to read the
  keys, in new terminals. A refused host is why a held install fails: it names the host and offers to allow it once.
  Other subcommands run unheld and say so; `cargo run` builds held, then runs unheld. `--with-token VARIABLE=NAME`
  holds that command and passes one vault secret. `ame dev install-guard clear` deletes the per-project downloads.
- `ame security inspect`, `inspect-script URL` and `dissect FILE` read without running. `watch-run -- COMMAND` records
  the files, programs and hosts a held program reached for, `capture -- COMMAND` its packets only.
- `ame dev https -- COMMAND` reads that program's own HTTPS; `ame dev slow 3g -- COMMAND` puts it behind a bad network.
  These two and `capture` hold the program with the home closed; `--open-home` when it needs a file there.
- No held program, the agent sandbox included, can read `~/Captures` or the watch-run reports, or reach what this
  computer serves (but a port named with `--local`).
- "Read-only file system" or "No such file" for something in the home, inside one of these, is the hold working.
