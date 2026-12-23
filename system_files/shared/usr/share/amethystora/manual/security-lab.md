# The security lab

Developer image

Tools for testing what you have the right to test, in containers and virtual machines of their own, run as you, with no
administrator's rights. Nothing of them is installed in the system.

## The container

The lab runs Kali Linux's official image, pinned by its digest in this system. It is on Docker Hub only and carries no
signature a computer can check, so the digest is what you rely on: you get exactly the image this version of Amethystora
names. KALI LINUX ™ is a trademark of OffSec.

The first box or room fetches it (54 MB) and installs a small set of tools from Kali Linux's package mirrors (network
scanning, web testing, passwords, wireless, a debugger, a disassembler and Python tools: about 1.2 GB on disk). It asks
before each download. `ame lab box add` and `ame lab room add` install more.

## Challenge boxes

For puzzles, capture-the-flag challenges and files you want to take apart.

```bash
ame lab box new pwn       # a box with its folder, ~/Lab/boxes/pwn, seen inside as /box
ame lab box enter pwn
ame lab box add pwn ropper
ame lab box remove pwn    # deletes the box and its folder, after asking
```

A lab device on a serial port (a Proxmark3, a Flipper Zero, a development board) is passed in for one run, once
[lab devices](devices.md#lab-devices) are on. The Proxmark client is in Kali Linux's packages:

```bash
ame lab box add pwn proxmark3
ame lab box enter pwn --device /dev/ttyACM0 -- proxmark3 /dev/ttyACM0
```

A box reaches **no network**: its network, `ame lab network`, is internal, and boxes on it see each other. It sees
nothing of your home but its own folder. A debugger works inside it. Adding a package builds the box again: what is in
`/box` stays, anything else changed inside is reset.

## Engagement rooms

For a test you were asked to do, with a written scope. A room's tools reach only the addresses you list, only between the
two dates, and nothing inside the room can change that.

```bash
printf '10.20.0.0/24\nportal.client.example\n' > targets.txt
ame lab room new acme --client "Acme" --from 2027-01-10 --until 2027-01-14 --targets targets.txt
ame lab room open acme     # shows the scope and asks whether it is the one you were given
ame lab room enter acme
ame lab room close acme
```

- The room's folder is `~/Engagements/acme`, with a copy of the scope and your notes. Only its `work` folder is inside
  the room, as `/room`. Backups leave the folder out, as it may hold the client's secrets.
- Targets are single addresses, networks (at most a /16, or a /48 for IPv6) or names. A name is looked up when the room
  opens and shown; if its address changes, open the room again. Your computer's own addresses, local and special ones are
  refused.
- The dates are whole days, both included, by this computer's clock. After the last day the room reaches nothing, a
  connection already open included. Before the first it reaches nothing.
- The scope lives in the lab's own record: editing the copy in the folder changes nothing.
- `--vpn client.conf` (a WireGuard file with one peer) sends everything in the scope through that tunnel, and nothing
  any other way. Commands in the file (`PostUp` and the like) are not run.
- A program that listens inside the room can be reached only by answers to what the room sent: a target cannot open a
  connection to it.

Two containers make a room: one runs your tools and has no network of its own; the other holds the rules and is the only
way out. The rules are loaded before the cable between them is, so if anything goes wrong the room reaches nothing.

`ame lab room remove acme` removes the room and keeps its folder.

The room protects the scope, not your computer's secrets from the tools: what you put in `/room` is theirs. It does not
prove to anyone what you did; keep your notes.

## A machine with no network

```bash
ame lab vm sample.qcow2                    # the disk is left as it was; the changes are thrown away
ame lab vm sample.qcow2 --keep             # keep them for next time
ame lab vm sample.qcow2 --files ./samples  # a folder it can read, not write
ame lab vm live.iso
```

The machine has no network card at all, and nothing comes out of it but what you read off its window. It runs with
[`ame dev vm`](developer.md), in your account.

Samples can go in `~/Lab/samples`, which backups leave out. The virus scans still act on a sample there that they know:
keep it in an archive with a password (`zip -e`), and unpack it inside the lab only. The lab never tells a scanner to
leave a folder alone.

## What the protections see

The tools in a lab container are what the [security features](security.md) look for, and they may say so. Quieten what
you know with `ame security allow` rather than switch a feature off.

## Removing it

`ame lab remove` deletes the lab's images. Boxes, rooms and their folders stay until you remove them; the next use
downloads the image again. `ame lab network remove` removes the boxes' network.

## Questions

**nmap, tcpdump or a ping does not reach something.** In a room, check the target is in the scope (`ame lab room status
NAME`) and the dates. In a box there is no network but the other boxes.

**Can a room reach a server on my own computer?** No. Test it from a box, or from a second machine.

See also: [Running code you do not trust](untrusted-code.md).
