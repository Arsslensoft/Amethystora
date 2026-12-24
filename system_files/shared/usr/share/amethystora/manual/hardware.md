# Hardware

Amethystora runs best on hardware Linux supports well: Intel and AMD graphics, and laptops their makers certify for
Linux. Most things work the moment they are plugged in; this page is about the ones that need a step from you.

## Secure Boot

Leave Secure Boot on. With it, the machine only boots a kernel it has checked, and the kernel's
[lockdown](security.md) has something to stand on.

Some kernel modules in the image are signed with the image's own keys, which the firmware has to be told to trust
once: those for DisplayLink docks, virtual cameras, Xbox controllers over Bluetooth or Microsoft's wireless adapter,
and NVIDIA's driver on the NVIDIA images.

```bash
ame security secure-boot
```

### The blue screen

Restart, and a blue screen appears before the system starts: the MOK manager.

![Enroll the key, once](media/hardware-enroll-key.webm)

1. Choose **Enroll MOK**, then **Continue**, then **Yes**.
2. Type the password `amethystora`. The screen uses a US (QWERTY) layout whatever your own is.

`ame security status` tells you whether the keys are enrolled. If Secure Boot is off, a notification says so once:
turn it on in the firmware settings (`ame system bios` restarts into them), then run the command above.

On a [sealed image](streams.md#sealed-images), and on an NVIDIA image installed from its ISO with Secure Boot on, the
blue screen comes at the first start, with the same password: neither works without its key.

## Graphics

**Intel and AMD** work out of the box; the developer image adds ROCm for GPU compute on AMD. **NVIDIA** needs one of
the NVIDIA images ([Installing](choosing.md#pick-an-image)), which carry NVIDIA's driver. Which one depends on the card:

| Card | Image |
| --- | --- |
| GeForce 16 and RTX 20 series and newer (Turing on) | `-nvidia-open`, NVIDIA's open driver |
| GeForce 900 and 10 series, the GTX 750, Titan V (Maxwell, Pascal, Volta) | `-nvidia-lts`, NVIDIA's closed driver of its 580 branch, the last that drives them |
| Older (Kepler and before) | none: the image without NVIDIA's driver, whose open driver nouveau draws on them |

### NVIDIA and Secure Boot

With Secure Boot on, enroll the keys ([above](#secure-boot)) before switching to an NVIDIA image: `ame system rebase`
offers to, and switches only once they are, since the screen would otherwise stay black.

The NVIDIA images turn kernel lockdown on only with Secure Boot, since the kernel trusts the driver's signature only
then.

### The wrong image for the card

A few minutes after the first boot, a notification offers **Switch images…** when the image's driver does not drive
the card. It opens `ame system rebase` on the image that does:

- **a machine with an NVIDIA card**: `-nvidia-open` or `-nvidia-lts`;
- **an NVIDIA image with no card NVIDIA's driver drives**: the image without it, which keeps lockdown on.

It takes signed images only and asks before it switches. Nothing switches by itself, it is said once per machine, and
**Don't ask again** stops it for good.

### A graphics card in a container

`ame dev gpu` answers whether CUDA, ROCm or the render node work in a container here. It goes from the machine to the
container and stops at the first step that fails, with what is wrong and the command that fixes it. It changes nothing
and runs as you, never as root.

![Checked step by step](media/hardware-gpu-container.webm)

```bash
ame dev gpu               # the cards, their drivers, the host, and the container if its image is here
ame dev gpu --pull        # also fetch the small image the container step runs, by its digest
ame dev gpu --deep        # also a short computation on an NVIDIA card (fetches the image too)
ame dev gpu --json        # the same, for a program
```

| Step | What it looks at |
| --- | --- |
| **The cards** | Who made them. A virtual display has nothing to compute on |
| **The driver** | NVIDIA's driver not loaded: Secure Boot's key not enrolled, or the wrong image |
| **The host** | NVIDIA: `nvidia-smi`, and the CDI description written for podman at every start (`nvidia-cdi-refresh.service`). AMD: `/dev/kfd` and the render node. Intel: the render node. Every account may use these (group `render`, mode 0666), so no group is needed |
| **A container** | Rootless podman with the card passed through: `nvidia-smi -L` on NVIDIA (through `--device nvidia.com/gpu=all`), `rocminfo` on AMD, opening the render node on Intel |
| **`--deep`** | NVIDIA only: two lists of numbers added on the card. AMD and Intel have no such test, and say so |

- **What it fetches**: a 44 MB Python image for NVIDIA and Intel, or ROCm's for AMD, about 1.2 GB, both pinned by
  digest. The size is said first, and nothing is fetched unless you pass `--pull` or `--deep`; in a terminal it asks
  first.
- **A fault of the image**, such as a missing CDI description after a restart: `ame report` says it.

## Memory

When RAM runs short, what programs are not using is squeezed into compressed memory (zram) rather than moved to the
disk, and comes back when a program needs it. What stays unused is repacked smaller every hour on mains power.

![Unused memory squeezed small](media/hardware-memory-squeeze.webm)

On a 4 GB machine holding 3 GB of program data, that took about 420 MB of RAM per GB moved out, against 540 MB with
quick compression alone, and brought it back sooner than compressing small from the start.

When a program takes all of it, the freeze guard pauses that program before the desktop stops answering:
[The computer freezes](common-problems.md#the-computer-freezes).

### The kernel's memory settings

They are left as they are. The values often suggested for zram (`vm.swappiness` at 180, `vm.page-cluster` at 0, and
the two watermark settings) were measured on 4 GB and 8 GB machines: none made the desktop quicker, and a swappiness
of 180 made it slower. Performance mode in the quick settings swaps less (a swappiness of 10), which did no harm.

`ame system zram`, or **Swapped-out memory** on [Control](control.md)'s **System** page, asks which you want, from the
next restart:

| Choice | Does |
| --- | --- |
| `default` | Quick, then repacked smaller |
| `fast` | No repacking, Fedora's own |
| `compact` | Small from the start, slower to come back |

## How long it takes to start

This computer replaces its system whole with every update, so the system itself cannot wear out, and it keeps the
numbers to show it: one per start, by date, on **Control › System**, with a graph.

![Every start, side by side](media/hardware-start-times.webm)

```bash
ame system start-times      # what it measured
ame system start-times why  # when it got slower: what changed
ame system start-times off  # stop measuring; what was measured is kept
```

### What is measured

The time from the kernel starting to the system having started, login screen included. Unlocking the disk is left out
(the time you take to type a password is not the computer being slow), and so are the firmware and the boot menu. A
[soft reboot](restarting.md#restarting-in-seconds) after an update is not a start.

### What it says

| It says | When |
| --- | --- |
| "Still as fast as day one" | Not slower enough to count (below), and measured since the computer's first days |
| "Still as fast as when it began to be measured" | The same, on a computer updated into this later. It says since when |
| "A little more slowly" | A tenth longer than in the first week, and at least a second |
| "More slowly" | A quarter longer, and at least three seconds. `ame system doctor` and Something's wrong say it too |

**What changed** (a button on the card, or `ame system start-times why`) names the update it got slower with, if any,
and what took longest in this start, leaving out the disk's unlock. It takes a moment.

### Where it is kept

In `/var/lib/amethystora/start-times/seconds.tsv`: a date and a number per line, no time of day, kept on this computer
and never sent. Only administrators can read it, since a calendar of starts shows when somebody was away: other
accounts get no card. It holds the first week and the latest starts, never more than 1000 lines.

## When a device does not work

A few minutes after each start, the machine looks for devices whose driver is missing, refused or without its firmware,
and says each once, with what fixes it where something does.

```bash
ame system drivers          # as the last check found it
sudo ame system drivers     # looked at now
```

A module refused while Secure Boot is on means its key is not enrolled ([Secure Boot](#secure-boot)). Missing firmware
is often a device too new for the image's kernel, which a later update may bring. `ame report` puts what the check
found in a bug report.

### Machine details and a stress test

- `ame system bios-info` prints the board's maker and model and the firmware's version and date, which a question about
  a device often needs.
- `ame system benchmark` keeps every processor busy for a minute with stress-ng's matrix test and prints what it got
  through, to compare machines or check one stays stable under load; it offers to install stress-ng from Homebrew first.
