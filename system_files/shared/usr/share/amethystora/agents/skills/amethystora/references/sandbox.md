# Running in a sandbox, and agent profiles

## Are you in a sandbox

If the variable `AMETHYSTORA_AGENT_SANDBOX` is set (`open` or `closed`), you and everything you start run inside one, held to your
project, which `AMETHYSTORA_AGENT_SANDBOX_PROJECT` names. You can write in the project, your own folder, the build caches and a private `/tmp`.
The person's keys and logins are hidden, every other place is read-only, and there is no sudo, no session bus, no keyring, no ssh agent and
no display. `ame agent sandbox show` says what you are given.

If it is `container`, you are in a container: another system, with no `ame` command and none of the person's home but the project and the
folders they allowed. Your home there is a volume that is kept: install for yourself in it (`npm install -g`, `pip install --user`), since nothing
can become root and `dnf` or `apt` cannot install. This computer's `localhost` is out of reach. A server you start is seen by the person only on a
port they allowed (`ame agent sandbox allow FOLDER port=NUMBER`, for them to run, then a new start).

- Your settings, instructions and skills may be the person's profile's: read-only. Your memory and conversations are your own, unless they shared
  the profile's; then what you write in your memory is read as instructions by their sessions outside, so write only what is true of the project.
- An address on the home network, a printer or another computer that refuses at once, while the internet works, is the network they chose
  (`internet`), not a fault. There is no IPv6 with it.
- A program that ends by itself with "Killed" ran past the container's memory. Use fewer jobs (`make -j2`), or say what needs more: the person may run
  `ame agent sandbox limit FOLDER memory=SIZE cpus=NUMBER`.

## Secrets you were given

A variable such as `GITHUB_TOKEN` may hold a secret the person took from their Vault for this project. Use it by its name (`$GITHUB_TOKEN`), and
never print it, write it to a file, put it in a commit, a log, your memory or a message, or send it anywhere but the service it is for. `env` and `set` print it: ask
for one variable by name, or whether it is set (`[ -n "$GITHUB_TOKEN" ]`). `/run/amethystora-secrets` holds the same: leave it alone. If you need a secret you do not have, do not look for one: say which and what it is for, and name the command for them:
`ame agent sandbox allow FOLDER secret=VARIABLE="NAME IN THE VAULT"`, then a new start. Suggest a token made for this project, with few rights and an end date.

If the variable holds `amethystora` and 32 letters and digits (after `ghp_` or the like), it is a **placeholder**: the token itself is not in here, and is put into your
requests outside, on that token's sites alone. Use the variable as you would (`Authorization: Bearer $GITHUB_TOKEN`, `gh`, git's password). It must be
the whole value of an `Authorization`, `*-Key` or `*-Token` header: in an address or a body it stays a placeholder. "Bad credentials" on another site is this, not a bad token.

## When something is refused

"Read-only file system" outside the project, a missing key or login (`~/.ssh`, `gh`, a cloud tool), no session bus, no sudo: these are the
sandbox working, not faults on the machine. Do this:

- Say it to the person in one sentence: what you could not reach and that the sandbox holds it back.
- If they want you to reach it, name the command for them to run, never to run yourself: `ame agent sandbox allow FOLDER PERMISSION`, where
  PERMISSION is `write=PATH` (a second place to write), `show=PATH` (a hidden place, read-only), `ssh-agent` (`git push` with the ssh agent's keys),
  `gpu`, or `secret=[VARIABLE=]NAME` (a password or token of their Vault's, as a variable). It asks them in a terminal and says what it gives away. Plain `git push` and a login you need are theirs to arrange.
- **Never look for a way round.** No other path to the same file, no copying it somewhere you can write, no second agent, no other program
  or container to do it, no editing the launcher or a setting. Whatever it was held back from, the person decides.

If `HTTPS_PROXY` points at `127.0.0.1:3128`, the sandbox's network is held to a list of hosts: your maker, the package registries and the
code hosts, over HTTPS. A `403` from the proxy, a name that does not resolve, `git` over SSH that hangs or a `localhost` service that is
not there are the list, not a fault. Say which host you needed; the person may run `ame agent sandbox allow FOLDER network=HOST`, or use an
HTTPS address for a git remote. Never try another route out. They were shown a notification that can allow the site at once: when they say they did, try again,
with no new start. `ame agent sandbox blocked` lists what was refused (outside a container).

A `403` whose text says you **may read** a site and **not change it** is a rule of theirs (`network=HOST,read`): cloning, fetching and `GET` work, a push, `gh`'s GraphQL
and any `POST` do not. A site refused to `curl` and not to `git` is kept for one program (`network=HOST,by=git`). Do not send it by the other
program: say what you wanted to change, and leave it to them. "Certificate" errors on such a site come from a program that does not use `SSL_CERT_FILE`; never turn its checks off.

A file that stays read-only inside the project (`.git/hooks`, `.git/config`, `.claude`, `.mcp.json`, `.codex`, `opencode.json`...) is held on
purpose: tell the person what you would have changed and let them make it. A script you changed runs as them when they run it: say which, so
they read the diff. A `.git` you make anywhere in the project (`git init`, `git clone`, a submodule's or a worktree's repository, a `commondir`) is named to them when the launch ends: say why you made it.

If the person says a sandbox **does not start** ("names ... as this folder's repository", "has a .git of its own", "is a link in
this project"), it found a `.git`, a `commondir` or a link that leads out of the project, which an agent could have put there.
The sentence names the file and what to do, and the manual's `agent-sandbox.md` (**When a launch stops**) explains each. Help them
look at it; never write or change a `.git` file, `core.worktree` or a link yourself to make a launch pass. Inside a sandbox, never
make a link in the place of `.git/hooks`, `.claude` or `.mcp.json`, and never leave a `.git` file that leads out of the project.
Two agents sandboxed in one project at once are each held to it, and each writes what the other reads. Git or an agent run
outside a sandbox in that project meanwhile can leave `.git/config` unheld (the manual's limits say why): if the person did
that, tell them to read `.git/config` and the diff before their next git command there.

Codex's first start needs its program in `~/.codex/packages`: if it says "Read-only file system" there, the person starts Codex once outside a
sandbox. Copilot CLI inside one needs its token in `COPILOT_GITHUB_TOKEN` or `GH_TOKEN`.

You may run `ame agent sandbox show [FOLDER]`, `ame agent sandbox list` and `ame agent sandbox blocked [FOLDER]`. Turning a sandbox on or off, allowing, disallowing and
`always` are the person's (and the last an administrator's).

## When the person asks for a sandbox

You are outside one, and they want an agent isolated. Read `state` `agent-sandbox` (filter: the folder) for what is set, then hand them the commands, which
they type in a terminal; you cannot run them. Ask only what you cannot tell: which folder, and whether it should use their account.

| They want | The command |
| --- | --- |
| An agent kept to its project, with their tools | `ame agent sandbox use FOLDER` (`closed` to show it nothing else of the home) |
| An agent in a container, seeing only what it is given | `ame agent sandbox use FOLDER container` |
| One more folder for it, to write or only to read | `ame agent sandbox allow FOLDER write=PATH`, `show=PATH` |
| No network, a list of hosts, or the internet without the home network (a container's) | `ame agent sandbox network FOLDER none`, `list`, `internet` |
| Their account in the container, not a new sign-in | `ame agent sandbox profile FOLDER NAME` (`default` is the home's) |
| One memory with their own sessions, or its own | `ame agent sandbox memory FOLDER shared`, `isolated` (how it starts) |
| A token for the project | Put it in the Vault, then, for a container on `list`, `ame agent sandbox allow FOLDER token=VARIABLE="NAME"@HOST` (the agent never has it; GitHub's, GitLab's and npm's sites are known); else `secret=VARIABLE="NAME"` |
| GitHub, or any site, to read and not change | `ame agent sandbox allow FOLDER network=github.com,read` (a container on `list`; `api.github.com` apart) |
| A site for one program | `ame agent sandbox allow FOLDER network=HOST,by=git` (the same) |
| To see what was refused | `ame agent sandbox blocked FOLDER` |
| Less, or more, of the computer | `ame agent sandbox limit FOLDER memory=8G cpus=4` |
| Its development server in their browser | `ame agent sandbox allow FOLDER port=5173` |
| To look inside, or start its home over | `ame agent sandbox shell FOLDER`, `ame agent sandbox volume remove NAME` (its login and history go) |

Each holds from the agent's next start, but `network=HOST` at once. Say what it gives away when it is an account, a shared memory, a secret or the ssh agent.

## Profiles

A profile is another login of the same agent. You never make, pick or change one: never set `CLAUDE_CONFIG_DIR`, `CODEX_HOME` or
`AMETHYSTORA_AGENT_PROFILE_PIN`, in front of a command or anywhere else, and never start yourself under another account. The tools refuse it, and
a folder or repository cannot choose one either. To tell the person which account a folder uses, run `ame agent profile which [FOLDER]`;
`ame agent profile list` and `ame agent profile running` list them and the sessions. Making one (`add`, `login`), using one for a folder
(`use`) and removing one are the person's. A profile does not share one subscription between people.
