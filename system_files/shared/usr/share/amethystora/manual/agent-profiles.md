# Several accounts of one agent

A profile is one more login of the same [agent](ai-agent.md), with its own history and settings: a work account of
Claude Code beside your own, say. Each folder can use its own profile, and any number of terminals can run
different ones at once. With no profile made, nothing changes.

## Making a profile

A profile has a name (lower-case letters, digits and `-`, at most 32 characters). Its folders are in
`~/.local/share/amethystora/agent-profiles/NAME/`, laid out like your home's. The home's own agent folders are the profile
`default`, which cannot be removed.

```bash
ame agent profile add work          # make the profile
ame agent profile login work claude # sign in to Claude Code on it, in a terminal
ame agent profile list              # the profiles, and what each one holds
```

`login` without an agent names the one you chose. Signing in is the agent's own, as it always was.

## Which profile a folder uses

Tell Amethystora once that a folder uses a profile. Every agent started in it, or in a folder below it, gets that
profile.

![Each folder has its own account](media/agent-profile-folder.webm)

```bash
ame agent profile use work ~/code/client   # this folder and everything under it
ame agent profile use default ~/code/client # take the folder off again
ame agent profile which ~/code/client       # which profile an agent started there would get
```

The choice is yours alone, kept in `~/.config/amethystora/agent-profiles.json`. **A project never picks its own
profile:** nothing is read from the repository, so a folder you cloned cannot send an agent to another account.

### How one is picked

A launch gets the first that applies: `--profile NAME` (`amethystora-agent --profile work`), then the profile this
terminal was pinned to, then the folder's, then `default`. Of several folders that match, the deepest wins.

A folder whose profile is no longer there starts no agent at all, rather than one on `default`: the message names the
folder, and `ame agent profile use default FOLDER` puts it back on the home's profile. Removing a profile with
`ame agent profile remove` does that for you.

### In an agent's container

An agent in [a container of its own](agent-container.md) signs in inside it, unless you give the folder's container a profile
with `ame agent sandbox profile FOLDER NAME`. It then starts on that one, whatever the folder's profile is, with the profile's memory or
one of its own, as you say ([Your account and its memory](agent-container.md#your-account-and-its-memory)).

### API keys in your shell

An agent reads a key such as `ANTHROPIC_API_KEY` before its own login, so a key exported in your shell would send a
launch on `work` to the account the key belongs to. On any profile but `default`, an agent is therefore started without
its own key variables, uses the profile's login, and says at its start which it left out:

- Claude Code: `ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN` and `CLAUDE_CODE_OAUTH_TOKEN`
- Codex: `OPENAI_API_KEY` and `CODEX_API_KEY`

To work with a key, start the agent on `default`, where your environment reaches it.

## Two at once

Two terminals can run two accounts at the same moment, and a running agent never changes account: a profile belongs to
one launch, and no file says which is "current".

![Two accounts side by side](media/agent-profile-two.webm)

```bash
ame agent profile terminal work ~/code/client   # a terminal in that folder, on that profile
ame agent profile running                       # the sessions running now, and the profile of each
```

- **Where it opens:** `ame agent profile terminal` splits the terminal you typed it in when that terminal can be asked
  for one (tmux, or kitty with remote control turned on in your own kitty.conf), and otherwise opens one of its own.
- **More on the same profile:** in a kitty one, `Ctrl+Shift+Return` splits it, `Ctrl+Shift+T` opens a tab and
  `Ctrl+Shift+N` a window, in the folder you are in now. In any other terminal those keys open a plain one.
- **Only the terminals follow.** The profile comes from how kitty started the window, never from what runs in it. A link
  you open from there, or another app it starts, is not on the profile.
- **If the profile was removed since,** nothing opens and kitty says why.
- **While a sandboxed agent works in its own `/tmp`,** the new terminal opens in the folder of the shell that started
  it.
- **Your own `kitty.desktop` launcher** (in `~/.local/share/applications`) is not used, so put its options in your
  kitty.conf.

### Switching a terminal in place

A terminal of `ame agent profile terminal` can move to another profile without opening a new one: type `agent-profile
NAME` in it, in bash, zsh or fish.

```bash
agent-profile personal   # this terminal on personal from now on
agent-profile default    # on the home's
agent-profile            # say which
```

- **Agents already running keep their account.** Those you start after it use the new profile, and the prompt says so.
- **Key variables go** on any profile but `default`, and going back to `default` does not bring them back: open a new
  terminal for a key.
- **`Ctrl+Shift+Return`, `T` and `N`** still open a terminal on the profile the window was started on, never the one it
  was switched to.

The [hook](#in-your-shell) can be on or off. The question you ask in the [pill](agent-desktop.md#asking-in-the-pill)
goes to `default`, or to the profile `ame agent profile ask NAME` names, never to the focused window's.

The terminal's title says which one it is, such as **Claude Code · work**. Started from the key or the menu, which have
no folder, the launcher asks which profile when you have more than one.

## What it reaches, agent by agent

| Agent | How a profile reaches it |
| --- | --- |
| Claude Code | `CLAUDE_CONFIG_DIR`, which moves `~/.claude` and `~/.claude.json` |
| Codex | `CODEX_HOME`, which moves `~/.codex` |
| Opencode, Cursor CLI, Antigravity CLI | The profile's folders are put over the home's for that launch alone |
| Copilot CLI | No profiles: its login is in the keyring, one for each computer account |

The last three run in a space of their own where nothing can become root, so the agent's root commands are not
available on a profile for them.

## In your shell

`ame agent profile hook on` makes your shell follow the folder, in bash, zsh and fish; it is off until you turn it on.
The prompt shows `agent work`, and `claude`, `codex` and the others you type there go through that folder's profile and
[sandbox](agent-sandbox.md). A profile or a sandbox you give the folder holds from the next command.

```bash
agent-profile work   # pin this shell to a profile
agent-profile off    # let the folder decide again
agent-profile        # say which
```

- **`agent ?` in the prompt** means the choice cannot be made: `~/.config/amethystora/agent-profiles.json` or
  `agent-sandbox.json` cannot be read, or the folder's profile is gone. The shell says why once, and an agent typed
  there does not start until it is fixed.
- **With the hook off,** `agent-profile` is there only in a terminal of `ame agent profile terminal`, and `off` is
  refused there: use `agent-profile default` instead. A key your own shell files set again is still seen by an agent you
  type there.
- **It is a convenience, not a lock:** `command claude` goes round it.

## What it does not do

- **A profile does not share one subscription between people.** Each is a login of its own, with whatever its maker's
  terms say about that. Use it for your own accounts.
- **An agent never changes account by itself.** It cannot make, pick or switch a profile (`agent-profile NAME`
  included), or set `CLAUDE_CONFIG_DIR` or `CODEX_HOME` for itself: Amethystora's tools refuse it. It may say which
  profile a folder uses (`ame agent profile which`).
- **A login protected in the [Vault](vault.md) is shared by the terminals that use it.** Each asks you, as the first
  did. The login stays open for as long as any of them runs, even after the first has its prompt back, and is sealed
  again when the last has ended. If the vault is closed by then, a notice says so and the login waits in memory until
  you open it.
- **Nothing of it is in the [setup file](setup.md):** a profile holds logins, which a shared file must not.

[Security](security.md) reads every profile's agent settings as it reads the home's, and a finding names the profile in
its path.

## Removing one

```bash
ame agent profile remove work
```

It asks first, and refuses while an agent runs on the profile. The folder goes to the trash, where you can still take it
back. The folders it covered follow `default` again.
