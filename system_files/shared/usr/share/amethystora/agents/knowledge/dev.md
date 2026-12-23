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
hidden folders are refused. The guest reaches the network but not this computer's own services. Closing the window ends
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

## Running code that is not trusted (developer image)

The manual page is `untrusted-code`. All of these are the person's: hand the command over with `run`.

- `ame dev run-closed -- COMMAND` runs a program with its folder writable, keys and logins hidden and no network;
  `--net list` (registries and code hosts), `--net open` or `--net slow:train|3g|lossy|edge` give it one.
- `ame dev try URL` fetches a pull request into a throwaway clone, held; `ame dev try run -- npm test`, `ame dev try end`.
- `ame dev install-guard on` makes installs and builds (npm, pip, cargo, go and the rest) unable to read the keys, in
  new terminals. A refused host is why a held install fails: it names the host and offers to allow it once.
- `ame security inspect`, `inspect-script URL` and `dissect FILE` read without running. `watch-run -- COMMAND` records
  the files, programs and hosts a held program reached for, `capture -- COMMAND` its packets only.
- `ame dev https -- COMMAND` reads that program's own HTTPS; `ame dev slow 3g -- COMMAND` puts it behind a bad network.
- "Read-only file system" or "No such file" for something in the home, inside one of these, is the hold working.
