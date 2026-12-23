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
the services on this computer. Closing the window ends everything that was started for it.

For Windows, bring the installer yourself; nothing is fetched from Microsoft:

```bash
ame dev vm new windows --iso ~/Downloads/Win11.iso
```

## What is fetched, and taking it away

What a feature needs and the image does not hold is downloaded the first time, only after you say yes, and checked
before it runs.

```bash
ame dev tools                # what may be fetched, and what is here
ame dev tools remove tools   # take one away
```

[What leaves this computer](what-leaves.md) lists where each one comes from.
