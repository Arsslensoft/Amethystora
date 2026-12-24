# Developer tools on demand

Developer image.

A few tools of the developer image start something bigger than a command: another system in a window, or a program
that is not in the image until you first need it.

## Another system in one line

```bash
ame dev vm new fedora        # or debian, or ubuntu: a window opens with that system
ame dev vm open fedora       # start it again
ame dev vm list
ame dev vm remove fedora     # takes its disk away
```

The first time, the distribution's own cloud image is downloaded (600 to 850 MB), after asking, and checked against its
published checksum. Every machine is a thin copy of it, so a second one takes little room. The window shows a login: the
name `dev` and a password made for that machine. It has four gigabytes of memory and two processors, and needs no
libvirt group and no password of yours.

`--share DIR` gives the machine a folder to read, at `/mnt/share` inside. It cannot write there, and your home folder as
a whole, or a hidden folder such as `~/.ssh`, is never shared. The machine reaches the internet and your network, not
the services on this computer: every address this computer has is closed to it, also one it gets while the machine
runs. Closing the window ends everything that was started for it.

For Windows, bring the installer yourself; nothing is fetched from Microsoft:

```bash
ame dev vm new windows --iso ~/Downloads/Win11.iso
```

## Step backwards through a bug

`ame dev record` runs a program once and keeps everything that happened; `ame dev replay` plays that same run again in
gdb, forwards and backwards (`reverse-continue`, `reverse-step`), as often as you like. A bug that happens one time in a
hundred only has to happen once.

```bash
ame dev record -- ./app input.txt
ame dev replay
```

It uses [rr](https://rr-project.org). It does not work everywhere, and the command says so before it starts:

- **An AMD processor with Secure Boot on**: rr needs a processor feature turned off, which the locked-down kernel refuses.
- **The strict kernel settings** (`ame security kernel strict`): they refuse debuggers.

A recording holds the program's memory and everything it read, passwords and keys included. It stays in
`~/.local/share/rr`, readable by you; delete it when you are done.

## What is fetched, and taking it away

What a feature needs and the image does not hold is downloaded the first time, only after you say yes, and checked
before it runs.

```bash
ame dev tools                # what may be fetched, and what is here
ame dev tools remove tools   # take one away
```

`ame security sends` lists where each one comes from. [What leaves this computer](what-leaves.md) explains that list.

See also: [Developer mode](developer.md), [Running code you do not trust](untrusted-code.md).
