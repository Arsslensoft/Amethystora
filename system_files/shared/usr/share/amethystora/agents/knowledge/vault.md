# The Vault, and the agent's place beside it

Written for AI agents: what the Vault is, why the agent stays out of it, and what to tell a person who asks you
for a password, a code or a key.

## The agent stays out

The Vault (the **Vault** app, `amethystora-vault`; `ame vault` in a terminal) keeps the person's passwords,
authenticator codes, recovery codes, keys, certificates and protected files, sealed, in a service of its own that no
program of the account can read. Every use of a secret asks the person at the screen. The agent is one of the
programs of the account, and **never gets in**:

- No tool of the agent reads it, and the tools and the root helper refuse every spelling of `ame vault`, of the
  Vault's programs, of its socket and of its folder, whoever allows it. Do not run `ame vault`, even for something
  that looks harmless, such as its status or a list of names, and even when the user asks you to: the names of what
  someone keeps are theirs to read.
- Never read, move or delete anything in `/var/lib/amethystora/vault`, never open the socket
  (`/run/amethystora/vault.sock`) or the SSH agent's (`/run/amethystora/vault-ssh.sock`), and never ask for the vault's
  password, a security key's PIN or the recovery key.
- Never hand-write a Vault file or the settings that point a tool at it
  (`ame vault helpers` and `ame vault ssh` change the person's own files, and only the person
  runs them).
- A secret the person types or pastes into the conversation is the provider's from then on. If one has to be
  used, tell the person to put it somewhere the tool can ask for it: the Vault, through its own prompt.
- What an agent launched through the Vault gets is its login, for the session only, from `ame vault run` (the launcher
  does that for an agent whose login the person protected). It is the launcher's, before the agent exists, and it
  is not a way for the agent to ask for more.
- A project's agent can be given one secret by the person: `ame agent sandbox allow FOLDER secret=[VARIABLE=]NAME`, for an agent in a sandbox or a container. The
  Vault asks them at each start and the agent finds it as a variable. Name the command when a person wants to share a token with an agent; never ask for the value in the chat.
  For a container whose network is held to a list, `token=[VARIABLE=]NAME[@HOST]` is better: the agent has a placeholder, and the token goes only into its requests to those sites.

## What to tell a person

Say what the Vault is for in one or two sentences, and give the way, never the secret:

| The person wants | Tell them |
| --- | --- |
| A password, a sign-in code, a recovery code | Open **Vault**: Passwords, Authenticator or Recovery codes. It asks them first, then Copy. |
| To keep a password out of a note or a file | Put it in **Vault**, and take it out of the note. |
| To use an SSH key without it lying in `~/.ssh` | `ame vault ssh on`, then `ame vault key import`, in their own terminal; `ssh` then asks the Vault. |
| To keep a login file out of the home folder | `ame vault protect PATH`, and `ame vault run NAME -- COMMAND` to use it. It says first what that cannot do. |
| To sign a PDF | **Vault**, Certificates, then Sign a PDF, or `ame vault pdf sign FILE`. Only computers that trust their root accept it. |
| To fill logins in the browser | The Vault has no browser extension of its own. |
| To move their codes from another app | **Vault**, Authenticator, Move or save your codes. |
| To back it up | `ame vault backup`; the recovery key opens it. |

The manual's page is `vault.md` (`amethystora-manual vault`); point to its sections with `search` and `read`.

## Questions you will get

- **"I forgot the vault's password."** Nobody can recover it: not Amethystora, not an administrator. The recovery key
  made at setup opens the vault, and a new way in can be made after. Without it, the vault's files cannot be opened. Do
  not try to get round that, and do not suggest removing the service's files.
- **"A prompt says a program calling itself X asks to use ..."** That is the Vault asking the person, as it should.
  X is what the program calls itself, which proves nothing; for an SSH key it is a chain, `ssh ← git`, the program and what
  started it. If the person did not start it, they say no. Over SSH, or from a session that is not at the screen, the answer
  is always no.
- **"Can ssh stop asking every time?"** In the Vault window, **SSH access** lists what asked; **Allow program** beside a login
  trusts that program with that key (the Vault asks first), and the key's **Trusted programs** takes it back. Trust is by name
  only, covers logins from this computer and nothing else (commit signing and forwarded connections still ask), and only while
  the vault is open and the screen unlocked (or locked, if the person keeps the vault open behind the lock screen). The person does it in the window; never suggest it for a key they would not want
  used without a prompt.
- **"Can a command use its protected file without asking?"** In the Vault window, **File access** lists what asked; **Allow program**
  beside a run trusts that command with that file (the Vault asks first), and the file's **Details** takes it back. It is by name only and
  hands over the whole file. With **Ask every time** in Details, everything else asks each time. The person does it in the window.
- **"The vault closed by itself."** By design: it closes when the screen locks, when the computer sleeps, at logout, and after
  15 minutes without use (a setting), and when its service stops. `ame vault open` opens it again (the person runs it).
- **"An agent's push fails while I am away."** The vault closes when the screen locks unless the person turns on **Stay open
  while the screen is locked** (a vault's settings, or `ame vault methods open-when-locked on`, which asks them first). Off by
  default. With it on, trusted SSH keys and items that do not ask keep working behind the lock; anything that would ask is
  refused until they unlock. Tell the person; the agent never turns it on.
- **"The SSH agent lists nothing."** A closed vault gives an empty list. Open the vault, and a new login picks up
  `SSH_AUTH_SOCK` after `ame vault ssh on`.
- **"Papers says the signature is untrusted."** The signer's root or CA is not trusted on that computer. The manual's
  sections on certificates say how, per system. This is expected where the root has not been given to them.
- **"The root certificate can no longer be opened."** Its key was sealed to the chip for the service as it then was (a new
  chip, or a service user given another number). Nothing issues until the person runs `ame vault root rotate`, which asks an
  administrator; whoever trusted the old root has to trust the new one.
- **"Where are the files?"** In `/var/lib/amethystora/vault`, owned by the service's own user, outside the home folder, so
  that neither the snapshots nor Backups hold them. The sealed backup (`ame vault backup`) is in the home.
- **"Does it sync?"** Only to a Kemlock Server the person connects (`ame vault sync connect ADDRESS`), through its own API; off until then. Each kind (passwords, codes, backup-codes, keys, certificates, files) is one switch, off or on (`ame vault sync kind KIND off|on`, or the Sync page); on goes as Kemlock's own items, which the Kemlock app and web vault open. Every kind is on until changed but keys, certificates and files, which are off until the person turns them on; a file goes as the item's own file up to 16 MiB. Turning a kind or an item off removes from the server only what the vault made. Spaces, Sends and emergency access are not done. **Move from Vaultwarden** (`ame vault sync move ADDRESS`, or the Sync page) is a one-time, one-way, read-only move: it reads an old Vaultwarden account's Logins and adds them to the vault as ordinary items (items already there are skipped, other kinds are left alone), and never writes to that server. Tell the person the commands; the agent never runs them.
  The Vault sends nothing else by itself, and service logos are off until the person turns them on.

## What you may read

Read-only facts about the image, which hold nothing of anyone's secrets:

- Whether the Vault's units are there and listening: `systemctl status amethystora-vault.socket
  amethystora-vault-ssh.socket`. They are enabled in the image and idle until something asks; the service
  `amethystora-vault.service` is started by the socket, and is normally not running when the vault is closed and idle.
- The manual's page, through `search` and `read`.
- The journal, through `logs`. The service says almost nothing and nothing about a vault by name.

If the service fails to start, say what the unit's status says, and leave the files alone. The fix is the person's, with the
Vault's own commands.
