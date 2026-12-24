# An agent in a container

A container is the strictest of the [sandboxes](agent-sandbox.md): the agent starts from nothing and is given what you name. That is the
project, a home of its own that is kept, and the folders, the network, the account and the [secrets](agent-sandbox.md#a-secret-from-the-vault)
you allow.

## Turning it on

```bash
ame agent sandbox use ~/code/bot container
cd ~/code/bot && ame agent        # the agent starts in it, and signs in there once
```

The agent gets a system of its own (Fedora, with git, compilers, Python and Node) and sees of your computer the project and nothing else.
Not your home, not a list of your files, not the other programs that run. The first start builds that system on your computer, which takes
a minute or two and about 750 MB of disk; `ame agent sandbox image build` does it ahead.

## Its home

Its home is a volume, one for each folder with a rule. The agent's login, its history and what it installs for itself (`npm install -g`,
`pip install --user`, a Rust toolchain) stay there from one start to the next, and nothing on your computer reads them. So it signs in once
in each volume, and your own login, settings, skills and memory for that agent are not in it, unless you [give it a profile](#your-account-and-its-memory).
Another profile has another volume.

```bash
ame agent sandbox shell ~/code/bot                 # your own shell in it: look around, add a toolchain
ame agent sandbox volume list
ame agent sandbox volume share ~/code/bot bots     # one home for several folders: sign in once for all of them
ame agent sandbox volume own ~/code/bot            # its own again
ame agent sandbox volume remove bots               # asks first: its login and history go with it
```

Folders that share a volume trust each other: what one project's agent leaves in that home, another's runs.

## The folders it gets

The ones you allow, each at the path it has on your computer:

```bash
ame agent sandbox allow ~/code/bot write=~/data/exports   # one more folder it reads and writes
ame agent sandbox allow ~/code/bot show=~/reference       # one it only reads
```

A login or key inside a folder you allow is hidden, and a folder of logins is never made writable. SELinux keeps your SSH and GPG keys and
your browser's profile from a container even where you show them: the launch stops and says so. Use `ssh-agent` for `git push`.

## Your account and its memory

Rather than sign in inside, the agent can use one of your [profiles](agent-profiles.md), `default` being the account in your home:

```bash
ame agent sandbox profile ~/code/bot work       # its login, settings, instructions and skills
ame agent sandbox memory ~/code/bot shared      # and its memory and conversations
ame agent sandbox memory ~/code/bot isolated    # a memory of its own again: how it starts
ame agent sandbox profile ~/code/bot none       # none of it: it signs in inside
```

The first two say what they give away and ask. Agents in that folder then start on that profile.

- **The login** is the profile's own file. The agent can read it and renew it, as it does anywhere, and could send it where the network reaches.
- **Settings, instructions, skills, hooks and plugins** are there to read and cannot be changed.
- **Isolated**, its conversations and what it remembers are kept in its volume. The profile's are not shown to it, nor is what you typed in other
  projects.
- **Shared**, the agent inside and your sessions outside have one memory of this project and can resume each other's conversations. What the agent
  in the container writes there, your next session outside reads as instructions: share it only where you trust what the agent works on.
  Claude Code shares this project's alone. The other agents keep every project's conversations together, so they share them all.

Started with another profile (`amethystora-agent --profile NAME`), the agent is not given that one: it signs in inside. Copilot CLI keeps its
login in the keyring, so it cannot be given a profile. A login that [the Vault protects](vault-secrets.md) cannot be given either: the launch
stops and says so. Let the agent sign in inside, or take the login out of the Vault.

## The network

A container's network is one of four:

| | What it reaches |
|---|---|
| `ame agent sandbox network FOLDER open` | The internet and your local network, but nothing that listens on this computer's `localhost`. How it starts |
| `ame agent sandbox network FOLDER internet` | The internet, and nothing near you: not your router, a NAS, a printer, another computer at home or a network your VPN leads to |
| `ame agent sandbox network FOLDER list` | The hosts on [the list](agent-sandbox.md#the-network), over HTTPS, and nothing else |
| `ame agent sandbox network FOLDER none` | Nothing. An agent whose model is elsewhere cannot answer |

`internet` uses IPv4 only, and only a container can have it. It holds the private addresses and the networks this computer was on when the agent started. What answers on your home's public
address, such as a router with its settings page open to the internet, is on the internet and stays in reach.

To open the development server it runs in your browser, allow its port: `ame agent sandbox allow ~/code/bot port=5173` makes
`http://localhost:5173` on this computer lead to it. Only this computer reaches it, and only while the network is `open` or `internet`.

## How much of the computer it may use

Half the memory and all but two of the processors (one, on a computer with four or fewer), so that a build or a test run in there never freezes your desktop:

```bash
ame agent sandbox limit ~/code/bot memory=8G cpus=4
ame agent sandbox limit ~/code/bot memory=none   # as much as there is
ame agent sandbox limit ~/code/bot default
```

Past its memory, a program inside is ended, and nothing of yours. If that was the agent itself, the launch says so as it ends.

## Its system and its end

**Another system**: `ame agent sandbox image ~/code/bot docker.io/library/node:22` gives it any image, and `default` the first one again.
The agent's program is your computer's, mounted read-only, so the image needs glibc (Debian, Ubuntu and Fedora have it, Alpine does not). Nothing
in a container can become root, so `dnf install` does not work inside: put what you need in an image of your own.

The container is removed when the agent ends, however it ends, and the volume and the project stay. `ame agent sandbox run -- COMMAND` in such
a folder gives the command a container with an empty home, thrown away after it. What [the other sandboxes](agent-sandbox.md#what-it-can-write)
hold in the project is held here too: its hooks and every agent's settings are read-only, you are told of a new `.git`, and what the agent wrote is yours to read before you run it. It is still
not a virtual machine. The agent has none of Amethystora's own tools in there, and no graphics card unless you allow `gpu`.

If something swaps one of its folders for another while the container is being made, as an agent already at work in the same project could, nothing starts
and the sentence names the folder.

Your session's own folder (`/run/user/` and your number), where your keyring, your ssh agent and your programs answer, is never given to a container,
nor is `/run` around it: a rule that allows either stops the launch.

The [security watcher](security-watcher.md) can tell you when a program reads the logins kept in these volumes, as it does for the ones in your home. The
agent's own reading of its login is left out.
