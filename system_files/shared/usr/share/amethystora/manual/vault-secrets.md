# Using a secret without handing it over

Most tools need a secret only for a moment. The ways below come in order of how little leaves the vault.

## The SSH agent

`ssh`, `git` and `ssh-keygen -Y` use your SSH keys **without them ever leaving the vault**: each signature asks as the
key's setting says, and the prompt names the program. Turn it on with `ame vault ssh on`, from your next login (`ame
vault ssh status` says how it is).

![The key stays, a signature comes out](media/vault-ssh-agent.webm)

- **A key set to While open** asks again after 15 minutes. A closed vault gives an empty list of keys, so a program
  moves on to its next way.
- **A message that is not a login** (`git` signing a commit, `ssh-keygen -Y`) always asks, and says what it signs for.
- **A forwarded agent** (`ssh -A`) always asks, names the other computer's host key, and shows no key names there. While
  the screen is locked it signs nothing for the other computer, whatever the key is set to.
- **What the Vault cannot tell**: OpenSSH before 8.9, some other SSH programs and a socket forwarded with `ssh -R` do not
  say that they are forwarded.
- `ssh-add -L` lists public keys only; `ssh-add` cannot add or delete anything.
- **A Flatpak** given `--socket=ssh-auth` reaches it like any program, and the prompt names the app.

## Tools' own helpers

`ame vault helpers` says which tools ask the vault for their logins. `ame vault helpers git on` (also `docker`, `aws`,
`kube` and `claude`) writes that tool's own settings, never over someone else's setting.

- **Git and Docker** ask through their credential helpers; `aws`, `kubectl` and Claude Code ask `ame vault get`.
- **Nothing is written to disk.** Git is not given the vault while another credential helper would keep what the vault
  answers.

## One command with a secret

`ame vault run NAME -- COMMAND` runs one command, after you approve, with a password as a variable or a protected file
at its path. It is the last resort for a tool with no helper.

**Every program the command starts inherits the variable, and other programs of your account can read it while it
runs.** A variable that changes how programs start (`LD_PRELOAD`, `PATH` and the like) is never given a secret.

## An agent that needs one for a project

`ame agent sandbox allow FOLDER secret=GITHUB_TOKEN="NAME"` gives an AI agent held to that folder one password or token, as a variable, and
the Vault asks you at each start. The agent can then read it and send it wherever its network reaches, so give a token made for that project
([An agent held to its project](agent-sandbox.md#a-secret-from-the-vault)).

In a container whose network is held to a list, `token=GITHUB_TOKEN="NAME"` in the place of `secret=` lets the agent use it and never have it: it
finds a placeholder, and the token is added outside the container, on that token's own sites
([A token it never has](agent-container.md#a-token-it-never-has)).

## Protected files

`ame vault protect PATH` takes a file or folder out of your home and seals it in the vault. `ame vault unprotect NAME`
puts one back.

![Out for one command, then sealed](media/vault-protect-file.webm)

`ame vault protected usual` lists the usual places not yet protected (`~/.ssh/id_*`, `~/.aws/credentials`, an AI
agent's login).

### Using a protected file

Run the tool with `ame vault run NAME -- COMMAND`. After you approve, the file appears at its path for that command
alone, and is sealed again when the command ends, with what the tool changed in it (an AI agent refreshing its token).
The window and the AI agent launcher do this for you.

A second command on the same file is told it is in use, unless both are started with `ame vault run --shared NAME --
COMMAND`, as the agent launcher does: then each is asked for, they share the file, and it is sealed once, when the
last has ended.

### Allowing a command

**File access**, in the Vault window's sidebar, lists every request for a protected file since the vault opened, newest first: which
file, which command and what started it, and how it ended. Closing the vault clears the list; it is never written to the disk.

**Allow program**, beside a run, trusts that command with that file. The Vault asks you first, every time. From then on `ame vault run`
gives it the file without a prompt, while the vault is open and your screen is unlocked (or locked, when the vault [stays open while the
screen is locked](vault.md#open-while-the-screen-is-locked)).

- **To be asked for everything else**, open the file's **Details** and choose **Ask every time**. With **While open**, the default, one
  yes lets any program have the file until the vault closes.
- **It gets the whole file, and what it changes in it is sealed back**, also without a prompt (an AI agent renewing its login). A program
  trusted with an SSH key gets only a login. **A name proves nothing**: any program of your
  account could call itself `aws`. Allow only what you run yourself.
- **Matched by name**, as [for an SSH key](vault.md#ssh-access). A shell (`bash`) or `env` cannot be allowed, since it says nothing of
  what runs.
- **Giving a file back, or reading it outside a command**, still asks as the file says.
- **To end it**, the file's **Details** has **Trusted programs**: **Remove** takes one away at once. Giving the file back removes its
  trust. Trust stays on this computer.

### What protecting does not do

- **While the command runs, other programs of your account can reach the file** through `/proc`, the command's
  namespace, its memory or by attaching to it. It is safe at rest, and open to your own programs while its tool runs.
- **Old copies survive.** The hourly snapshots keep the plain file up to 14 days and your backups as long as they
  last; nothing here deletes from them. The original is unlinked, not wiped, since the disk copies on write. **Replace
  the key or token after you protect it.** The window says so first.
- **No `sudo` or `pkexec` inside a run**: the namespace has no setuid programs. So an AI agent cannot use the agent's
  root mode this way; the launcher starts it without its protected login and says so.
- **A background program the command started ends with it** (`ssh -f`, a `gpg-agent` it started): start such a program
  outside it.

What happens to the files:

- **Files next to the protected one** can be changed, renamed and deleted as usual (`sed -i`, `git config`,
  `ssh-keygen -R`), and the change reaches your disk when the command ends. One changed on your disk meanwhile stays
  as it is there, with the command's version beside it.
- **A folder, or a file over 1 MiB,** next to it can be changed but not deleted or renamed: do that outside the
  command.
- **A file directly in your home** has no such room: a copy a tool leaves beside it, under a name that starts with the
  file's, is taken off the disk when the command ends, and named.
- **A command that is killed** never replaces the good copy: what it left is sealed beside it under its own name (`ame
  vault protected`).
- **One that fails after changing the file**, as a tool does when it renews its login, leaves the new one in place and
  the one from before beside it. An empty file never replaces anything.
- **Where the system gives a command no namespace of its own**, the file stays sealed and the command says so; nothing
  is lost.

## In your browser

The Vault has no browser extension of its own, and nothing is installed for you or written into your browser's
folders: **the image's Firefox stays exactly as it was built.** An earlier image could put a small file in your
browser's folders for an extension of the Vault's own; the next login takes it away.
