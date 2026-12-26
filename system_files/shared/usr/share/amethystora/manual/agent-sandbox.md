# An agent held to its project

Started in a folder with a rule, an [agent](ai-agent.md) and everything it runs can write in the project and nothing
else, never see your SSH keys, tokens and logins, and cannot become root. It is off until you turn it on for a folder.

![It writes in the project, and your keys stay out of sight](media/agent-sandbox-walls.webm)

There are three. **Open** and **closed** start from your computer and take away from it: quick, and the agent keeps its login and your
tools. **[A container](agent-container.md)** starts from nothing and is given what you name. This page is about open and closed, but for
[secrets](#a-secret-from-the-vault), which all three can be given.

## Turning it on

```bash
cd ~/code/scraper
ame agent sandbox use              # this folder, an open sandbox
ame agent sandbox use ~/code/api closed
ame agent sandbox use ~/code/bot container   # a container of its own
ame agent sandbox off ~/code/api   # take the rule away
ame agent sandbox list             # every folder with a rule
ame agent sandbox show             # what an agent started here would be given
```

From then on an agent started in that folder, or below it, runs inside. It starts with three lines: the project, what is
hidden from it, and that the network is open. **A project never picks its own sandbox:** the rule is yours alone, and nothing is read from the repository. For one launch alone, `amethystora-agent --sandbox` turns it on and
`--no-sandbox` turns it off.

## What it can write

- **The project:** the top of the git repository it was started in, else the folder. A worktree's repository folder too.
- **The agent's own folder** (the [profile](agent-profiles.md)'s), but for what a later session outside the sandbox
  would run or read, below.
- **A `/tmp` and `/var/tmp` of its own,** removed when it ends.

Everything else of the machine and your home that is not [hidden](#what-it-cannot-see) can be read and not written.

**The build caches** (Cargo's, npm's, Go's, pip's, uv's, Maven's, Gradle's, Playwright's browsers) it reads and writes
through a layer of its own, in `~/.cache/amethystora/agent-sandbox`, removed when it ends:

- **Nothing it writes there reaches your cache,** where a changed build script would run at your next `cargo build`,
  `npx` or test with no diff to read.
- **The cost:** its downloads are repeated at each launch, and take disk space while it runs.
- **A project inside a build cache** (one under `~/go/pkg`) is refused, since its changes would be thrown away with the
  layer.

**In its own folder**, what a session started later outside the sandbox would run or read stays as it is:

- **Read-only:** its settings, hooks, commands, skills and plugins, its `CLAUDE.md` or `AGENTS.md`, every script its
  settings run (the status line's, a hook's, an MCP server's, a key helper) and every file its instructions bring in
  (`@file`). Changing them fails with "Read-only file system".
- **Not there yet:** a file its settings name (and each folder of a `PATH` they set) is held by an empty file while it
  runs, so that it cannot make one.
- **Thrown away when it ends:** Claude Code's memory (`~/.claude/projects/*/memory`), its shell's snapshots and the
  variables its hooks set, and Antigravity CLI's `GEMINI.md`. This project's transcripts are kept, so a sandboxed
  session can be resumed.
- **A link stops the launch,** which says which one: a `settings.json` that leads to your dotfiles, or a hook that leads
  to a script it can change, cannot be held read-only. Put the file itself in its place.

## What it cannot see

An empty folder or file stands in the place of each of these:

- **Your keys and logins:** `~/.ssh`, `~/.gnupg`, keyrings, `.netrc`, git's credentials files, `gh`'s, `glab`'s and
  `hub`'s, the container tools', 1Password's and Bitwarden's command lines.
- **Cloud tools' settings:** AWS, Azure, Google Cloud, Oracle, DigitalOcean, Hetzner, Fly.
- **Developer tokens:** `.npmrc`, `.yarnrc.yml`, Cargo's, RubyGems', Composer's and Poetry's, `.pgpass`, `.my.cnf`,
  `.vault-token`, Terraform's, ngrok's and Stripe's, SOPS's keys.
- **Your own things:** browsers' profiles, other apps' data, the Notes data, `~/Private`, the shells' histories, and the
  hourly snapshots of your home, which hold copies of `~/.ssh`.
- **Other agents:** every other agent's folder and every other profile. Claude Code sees none of the other running
  sessions' files and not the editor's connection (`~/.claude/ide`, whose key would let it drive your editor).

**Out of reach too:** the session, the keyring, the ssh agent, the [Vault](vault.md), the display, the container socket,
the graphics card, USB and the camera. It sees only its own processes, and `sudo`, `pkexec` and rootless containers do
not work.

**Read-only inside the project:** the repository's hooks and settings (`.git/hooks`, `.git/config`) and every agent's
settings (`.claude`, `.mcp.json`, `.codex`, `.cursor`, `.gemini`, `.opencode`, `opencode.json`, `.copilot`).

**Left out of its environment:** the session's sockets, every variable whose name says secret (`TOKEN`, `PASSWORD`,
`*_KEY`, `MYSQL_PWD`, `DATABASE_URL`, `BW_SESSION`, `OP_SESSION_*`...) and every variable whose value is an address with
a password in it (`postgres://app:password@db`). The agent's own key and a proxy's address stay, since it needs them to
reach anything.

If a sandbox cannot be made, nothing starts, and the sentence says why.

## What it is not

- **It is not a virtual machine:** the kernel is shared.
- **It does not make what the agent wrote safe.** A build script or a test it changed runs as you when you run it: read
  the diff first.
- **The agent can still leave settings behind.** When it ends, you are told if it made a settings file such as
  `.mcp.json`, which an agent reads when it next starts outside a sandbox.
- **It can still make git hooks and settings of its own,** which git would use at your next command, or at your prompt's
  git status: a `.git` in a subfolder, a `.git/commondir` naming a folder of its own, a repository under `.git/modules`.
  When it ends, you are told the path of each one it made or changed, and nothing is removed: **read it before you run
  git there**. The look goes 12 folders deep and leaves out `node_modules`, `target`, `vendor` and `.venv`.
- **Two sandboxed agents in one project each write what the other reads.** Each is held to the project as one alone is. If
  one puts a link in the way while the other starts, that launch stops and says "The sandbox was not made as planned".
  The empty folders that hold a place such as `.git/hooks` stay until the last agent in your account has ended.
- **That look has two limits.** It knows the thrown-away layer over an agent's folder by the names in it, and where a
  launch mounts two things on one place, it looks at the one on top.
- **A file held read-only is the file that was there when the agent started.** A program outside the sandbox that saves a
  new one in its place, as `git config` or an editor does, leaves the new one open to the agent. **So while an agent runs
  sandboxed in a project, run no git and no other agent outside a sandbox there.** If you did, read `.git/config` and the
  diff before your next git command there.
- **It does not hide the project's own secrets,** such as a `.env` in it.
- **It does not hold an agent that an editor's extension starts.**
- **It can still send what it can read:** the network is the machine's unless you [hold it to a list](#the-network).
- **It can still talk to programs of yours that listen** on a socket in your home, such as an editor's server. While the
  network is the machine's it can also reach what listens on this computer (`localhost`) and the display server of older
  apps (X11), which can watch and type into those apps. Holding the network to a list closes the last two.

Inside, moving, removing or pruning a worktree that is already there fails.

## When a launch stops

A sandbox gives an agent its project, and a repository's folder outside it only when that is certain to be the project's. An
agent that ran here before could have written what says so, so a launch that is not sure starts nothing and says what it found:

| What it says | What it is, and what to do |
| --- | --- |
| "names ... as this folder's repository, and nothing there says that it is" | The `.git` file leads to a folder that does not name this project back. For a worktree run `git worktree repair`. For a repository you keep apart (`git --separate-git-dir`), run the `git ... config core.worktree` command it gives, once |
| "that folder has a .git of its own" | The `.git` of the folder you started in is a one-line file that leads to another project. Git does not make that: look at who put it there. What to remove is that `.git` file, and the `config`, `HEAD` and `worktrees` in the other project's folder that git did not put there. Leave the other project's own `.git` as it is |
| "a folder that holds this one" | A repository kept around its own worktrees, with something else in it (the message names it) or a `config` that does not say `bare = true`. Move what is not git's out of the repository's folder, or keep the worktrees beside the repository. Nothing of the repository is removed. If it adds "by the core.worktree in its config", the repository names a folder inside itself as its work tree, which git writes only for a submodule: if you did not set that, remove the `worktree =` line from that `config` |
| "is in the work tree of the repository at" | A folder above this project's repository is a repository too, often from a `git init` run there by mistake. If that one is not wanted, remove **its** `.git`, the one the message names after "a stray", never this project's. If it is wanted, move this project out of it |
| "your home or a folder above it" | The agent was started in your home or above it, or the folder's `.git` names your home as its repository. A sandbox that could write all of your home would hold nothing: start the agent in a project's folder. Nothing is removed |
| "has a commondir that names another folder" | Git never writes one there: look at it, and remove the file `commondir` the message names |
| "is a link in this project, on a path a sandbox mounts" | `.git/hooks`, `.claude` or another held place is a link. Look at where it leads, then put the file or folder itself in its place, or remove the link |
| "was allowed for ..., and that path now leads to" | A link was put where you allowed a folder. See [Allowing more](#allowing-more) |
| "is the running system's own" | A permission of this folder names a place that is never given: see [Allowing more](#allowing-more). Take it away with `ame agent sandbox disallow`, and allow the folder you meant instead |
| "The sandbox was not made as planned, so nothing was started" | Something changed the path it names while the sandbox was being made: another agent running in this project or on this agent's folder, or a program that saved that file just then. Start again; if it says so again, look at what that agent is doing |
| "stayed locked by another launch for ten seconds" | Another launch of yours stopped while it was starting or ending. Try again; if it stays, end that launch |

An ordinary clone, a worktree, a submodule and a bare repository with its worktrees beside it, or inside it with nothing
else there, all start as they are. If you did not make what it names, an agent may have: read it before you run git there.

## Allowing more

A folder may be given more, one permission at a time. Each is asked for in a terminal, after it says what it gives away.

```bash
ame agent sandbox allow ~/code/api write=~/data/exports   # a second place it may write
ame agent sandbox allow ~/code/api show=~/.config/tool    # a hidden place, shown read-only
ame agent sandbox allow ~/code/api ssh-agent              # log in with the ssh agent's keys, for git push
ame agent sandbox allow ~/code/api gpu
ame agent sandbox allow ~/code/api network=api.example.org   # one more host, while the network is held to a list
ame agent sandbox disallow ~/code/api gpu
```

`ssh-agent` lets the agent use every key the ssh agent holds, without reading one.

A `write=` or `show=` permission is for the real folder you named. If a link is later put in its place, by an agent that
can write there for instance, the next launch stops and says so, with the two commands that allow the path as it is now.
Look at where the link leads before you run them.

Your session's own places are never given, to write or to be shown: `/run`, `/proc`, `/sys`, `/dev`, and `/tmp` and
`/var/tmp` as a whole. Programs outside the sandbox listen there, and would act for the agent. A disk under `/run/media`,
a network share you opened in Files and a folder inside `/tmp` can be allowed as any other.

### A secret from the Vault

An agent that needs a token for its project, to open a pull request or call an API, can be given that one from the [Vault](vault.md):

```bash
ame agent sandbox allow ~/code/api secret=GITHUB_TOKEN="github api project"   # the variable, and the item's name in the Vault
ame agent sandbox allow ~/code/api secret="stripe test key"                   # STRIPE_TEST_KEY, named after the item
ame agent sandbox disallow ~/code/api secret=GITHUB_TOKEN
```

At each start the Vault asks you, as it does for `ame vault run`, and the agent finds the secret in that variable. Say no, or leave the Vault
closed, and nothing starts. The folder's rule keeps the item's name and never its value, and the value is never written to disk by the
sandbox, nor in a command line or a log.

**What an agent has been given, it has.** It can print it, its model's maker may see it, it may end up in its own history, and it can be sent
wherever the sandbox's network reaches. So make a token for this one project, with as few rights as it needs and an end date, never your main
one, and hold the network to [a list](#the-network) where you can. It takes a password or a token; files the Vault protects are not given to a
sandbox. `ame agent sandbox run` gives a command none of them.

In a container held to a list, the agent can use a token [without having it](agent-container.md#a-token-it-never-has): prefer that.

## The network

As it starts, a sandbox has your computer's network. A folder can hold it to a list instead:

```bash
ame agent sandbox network ~/code/api list   # only the hosts on the list
ame agent sandbox network ~/code/api none   # no network at all
ame agent sandbox network ~/code/api open   # the computer's network again
ame agent sandbox show ~/code/api           # says which hosts
```

![Only the hosts on the list](media/agent-sandbox-network.webm)

The list is the agent's own maker, the package registries (npm, PyPI, crates.io, Go, Maven) and the code hosts (GitHub,
GitLab, Bitbucket, Codeberg), plus what you allow with `network=HOST`. Only HTTPS, and only by name. Everything else is
refused: another site, an address, plain HTTP, and anything on this computer or your home network, even where a name on the
list leads there.

- **A list narrows where things can go; it does not stop them.** The proxy sees a host's name and nothing of what is
  sent, so an agent that was talked into it can still send what it reads to its maker, or to somebody's account on a
  code host or a package registry on the list. A container can be held closer: [a site it only
  reads](agent-container.md#a-site-it-only-reads-or-only-one-program-reaches).
- **A connection must name the site it was allowed for.** One that asks for a listed host and then greets another, or greets
  nobody, or is not TLS, is closed. What is sealed inside stays unseen: a service that hosts many sites may still go by
  the name inside the request.
- **You are told what was refused,** with a button that allows it: see [What was blocked](agent-container.md#what-was-blocked), or run
  `ame agent sandbox blocked`. A site you allow with `network=HOST` is let through at once.
- **A program that ignores the proxy reaches nothing.** Most tools use it by themselves (the agents, `git` over HTTPS,
  `npm`, `pip`, `cargo`, `curl`). `git` over SSH does not: use an HTTPS address for the remote.
- **`localhost` outside the sandbox cannot be reached,** such as a development server or database; one started inside
  can.

## A closed sandbox

`ame agent sandbox use FOLDER closed` shows it none of your home but the project, its own folder, the caches (through
their layer, as above) and the toolchains (`~/.cargo/bin`, `~/.rustup`, `~/.local/bin`, `~/.gitconfig`, `~/.config/git`),
read-only. A secret kept inside a toolchain's folder, such as git's `~/.config/git/credentials`, is hidden there too.

## A container of its own

`ame agent sandbox use FOLDER container` starts from nothing instead: a system and a home of the agent's own, and only the folders, the
network, the account and the share of the computer you give it. See [An agent in a container](agent-container.md).

## Codex and Copilot CLI

**Codex** installs a helper program into `~/.codex/packages` the first time it runs, which a sandbox cannot do: started
first in a sandbox it says "Read-only file system". Start Codex once outside a sandbox, then it works inside.

**Copilot CLI**'s login is in the keyring, which a sandbox hides. Inside one, it needs its token in `COPILOT_GITHUB_TOKEN`
or `GH_TOKEN`.

## A program nobody has read

```bash
ame agent sandbox run -- ./install.sh
```

runs any command held as an agent would be, with no agent's folder: a good way to try an install script. It
has the same limits as above.

## On every machine

`ame agent sandbox always on` is an administrator's setting (it asks for a password): every agent started in a project
is sandboxed and `--no-sandbox` is refused. It binds the launcher and the shell's hook only, since an agent is a file in
your home that anyone can run.

`ame agent sandbox hook on` makes your shell send `claude`, `codex` and the rest through the folder's profile and
sandbox (see [Several accounts](agent-profiles.md#in-your-shell)).

## When the agent says "Read-only file system"

Outside its project it is the sandbox, not a fault. The agent will say so. A missing login, key or session bus is the
same. Run `ame agent sandbox allow` yourself if you want it to reach that place, or leave it. Nothing of the sandbox is in
the [setup file](setup.md).
