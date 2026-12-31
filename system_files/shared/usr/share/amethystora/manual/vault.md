# Vault

**Vault** in the app grid keeps your passwords, authenticator codes, recovery codes, keys, certificates and secret files away
from the programs on your computer. It takes the place of a password manager, an authenticator app and a folder of key files.

Nothing leaves this computer unless you connect a server of your own ([Sync](vault-sync.md#sync)) or turn on
[service logos](vault-items.md#service-logos). Both are off until you turn them on.

## What it is, and what it protects you from

A program running as you can normally read everything you can, so the Vault keeps nothing in your home folder: a small
service, under an account of its own and with no network, holds it. Your files, your programs and a Flatpak with
access to your home cannot read its files or its memory.

It starts when something asks, and goes when the Vault is closed and idle.

### Every use is approved

A program running as you can still *ask* the service. So every use of a secret goes through GNOME's own prompt, which
the program cannot answer for itself: you do, with your fingerprint or your account's password.

![Approve, then fill](media/vault-approve-fill.webm)

> A program calling itself ssh ← git ← code asks to sign with "work server" from Amethystora Vault.

- **The name proves nothing.** It is what the program calls itself and, for an SSH key or a protected file, what started
  it. It skips a question only if you trusted that program with that key or file yourself ([SSH access](#ssh-access),
  [protected files](vault-secrets.md#allowing-a-command)). If something you did
  not start asks, say no.
- **The prompt is yours.** Over SSH, or from a session not at the screen, the answer is always no. Say no three times
  in a minute to one program and it is not asked again for a minute.
- **How often an item asks** is its own setting ([How each item asks](#how-each-item-asks)).
- **The AI agent never gets in.** Its tools refuse everything of the Vault and the commands that reach it ([AI
  agent](ai-agent.md)). Other programs that run as you are what the approvals are for.

### How it is sealed

Each item is one sealed file, encrypted with AES-256-GCM under one random key, which is itself sealed once for each way of
opening. Without one of those ways, **nobody can open it: not Amethystora, not an administrator**
([The recovery key](#the-recovery-key)).

## Setting it up

Open **Vault**, or run `ame vault setup`, and it asks how it should open. Setup ends with your **recovery key**, which
you type back before it finishes. Until you set one up, nothing runs and nothing is kept.

## How it opens

Add more than one way, and take one away again, with `ame vault methods`.

| Way | You do | It stops a program that asks | It needs |
| --- | --- | --- | --- |
| **Vault password** | Type it | Yes | Nothing |
| **Security key** | Touch it, with its PIN or fingerprint | Yes | A FIDO2 security key |
| **Fingerprint or account password** | Touch the reader, or type your account's password, when GNOME asks | Yes | A TPM, or see below |
| **No prompt** | Nothing | **No** | A TPM, and your say-so |
| **Recovery key** | Type it | Yes | Always made at setup |

- **Vault password** and security key: the service cannot open the vault without them, even as root. The password has
  at least 8 characters and is stretched with scrypt (128 MiB of memory per guess, as the [Notes](notes.md)
  passphrase).
- **A security key** works as for Notes ([Passkeys](notes-encryption.md#passkeys)): FIDO2 with `credProtect`, never a
  touch alone.
- **Fingerprint or account password** seals the key to this computer's TPM(the default where there is one). Without a
  TPM it is still offered, and says so: **then only the disk's encryption protects the key while the computer is
  off.** Changing the vault password changes nothing here.
- **No prompt** stops a program that reads your files, a copied backup and a Flatpak with access to your home, **and
  it does not stop a program of your account that asks**, which then gets whatever the open vault holds. Setup has you
  type what you give up. Never offered without a TPM.
- **The recovery key** is the way back if every other way is lost.

### When it closes

The vault wipes its key from memory:

![Lock the screen, the vault closes](media/vault-closes.webm)

- when you lock the screen, log out, or the computer sleeps (the sleep waits for the wipe). The lock is the one you
  can change: see [Open while the screen is locked](#open-while-the-screen-is-locked);
- after 15 minutes without use (`ame vault methods idle MINUTES`, or in the window);
- on **Lock now** or `ame vault lock`;
- when the service stops, however it stops.

Only you put that off: opening a vault, or saying yes to one of its questions, starts the minutes again. Using an item you
allowed while the vault is open does too, the Authenticator page's codes among them, but never past four times those minutes
after your last answer, since a program could use it as well. New items count the same way. Nothing else that asks you nothing
does: items set to never ask, reports, syncing, sites' logos. Choosing fewer minutes never makes it close later. A vault that failed to close counts as
closed: it fails closed.

### Open while the screen is locked

For work that goes on while you are away, such as an AI agent pushing code: **Stay open while the screen is locked**
in a vault's settings, or `ame vault methods open-when-locked on`. It is off unless you turn it on, and turning it on
asks you first.

- **What you allowed goes on working**: a program you trusted with an SSH key logs in, a command you trusted with a
  protected file gets it, and items that never ask, or
  that you allowed while the vault was open, are given.
- **Anything that would ask you is refused** until you unlock, since its question would show over the lock screen. A
  question that is up when the screen locks is taken back and refused. This keeps a question off your lock screen; it does not
  stop a program running as you, which can tell the system that the screen is unlocked. Such a question still needs an answer.
- **It still closes** when the computer sleeps, when you log out and after its minutes without use.
- **Anyone who can use this account while you are away can use what you allowed**, as you could.

### The window

**Hide window** (or Ctrl+H) takes the window off the screen and leaves the vault as it is: open Vault again to bring it back.
Closing the window does not close the vault either; only the ways above do.

### How each item asks

| Setting | The vault asks | The default for |
| --- | --- | --- |
| **Ask every time** | At every use | Private keys of keys and certificates |
| **While open** | The first time, then not until the vault closes (15 minutes for an SSH key) | Passwords, codes and SSH keys |
| **Never ask** | Not at all while the vault is open | Nothing |

- **Never ask** is chosen in the window, after it says what you give up: any program of your account can then take
  that item unasked.
- **Taking a secret *out*** (a key, a PFX file, every recovery code, a QR code) always asks every time, whatever the
  setting.
- **Recovery codes** come one at a time, and the next one asks again once you have marked one used.
- **The list of names** needs an open vault and no approval.

### SSH access

**SSH access**, in the sidebar, lists every use of your SSH keys since the vault opened, newest first: which key,
which program and what started it, what for (a login, a signed commit or message, a connection forwarded from another
computer), and how it ended. Closing the vault clears the list; it is never written to the disk.

**Allow program**, beside a login from this computer, trusts that program with that key. The Vault asks you first,
every time. From then on it logs in with that key without a prompt, while the vault is open and your screen is
unlocked (or locked, when the vault [stays open while the screen is locked](#open-while-the-screen-is-locked)).

![Allowed once, then no prompt](media/vault-ssh-trust.webm)

- **Matched by name**: the program, and what started it unless that was a shell. `ssh` started by `git` is trusted as
  `ssh ← git`; `ssh` typed in a terminal, as `ssh`.
- **A name proves nothing.** Any program of your account could call itself `ssh` and start itself from something
  called `git`. Trust only what you run yourself, on a key you would not mind being used for logins while the vault is
  open.
- **Trust covers logins and nothing else.** Signing a commit or a message, and a connection forwarded from another
  computer, still ask every time.
- **To end it**, the key's own view has **Trusted programs**: **Remove** takes one away at once, without a question.
  Removing the key removes its trust. Trust stays on this computer: sync never carries it.

### The recovery key

Setup shows a 256-bit key in groups of letters and numbers. **Write it down or print it, and keep it away from this computer.**
You type it back before setup finishes.

- It opens the vault if you lose the password, security key or TPM; then make a new way in under **Your vaults**.
- **Nobody can make you a new one, and nobody can recover a forgotten password**: not Amethystora, not an administrator.
- It opens a [backup](vault-sync.md#backing-up-and-moving) on a computer that has never seen this vault.
- One recovery key per vault, never split into shares.

### Security

The **Security** page works out, on this computer, which logins have a problem:

- a password found in a data breach, used on more than one login, or weak;
- a site breached since you set the password, or with an `http://` address;
- a site that offers a one-time code where none is kept with the login.

![Weak logins found and marked](media/vault-check-passwords.webm)

It asks you first each time you press **Check passwords**, so that no program learns the answer for nothing.

- **Dismiss** hides a finding until the password changes (or, for a breach, a newer one comes); **Take back** shows it
  again. Dismissals sync with the Kemlock apps. **Switch to https** changes a login's address and asks like any change
  to it.
- **Pwned Passwords** is off until you turn it on, and each computer asks you once. Only the first five characters of
  a password's SHA-1 hash are sent, with padding, to api.pwnedpasswords.com, and never on a connection that counts
  what it carries.
- **Data breach by email** appears with a connected Kemlock Server whose administrator turned it on. The server asks
  Have I Been Pwned and does not keep the address.
- **Only the first vault is reported**, and a hidden vault never is.

The breach lists are Have I Been Pwned's (CC BY 4.0) and 2FA Directory's.

## Several vaults, and hidden ones

An account can have several vaults (Work, Personal), each with its own password, recovery key and items: `ame vault
new` or **Make a vault**. The first is the one the window opens to, and the only one with your certificates.

A **hidden** vault is listed nowhere: not in the window, `ame vault status`, the journal or the report. Type its
password on the closed screen to open it.

![Its password brings it up](media/vault-hidden.webm)

Only its password opens it, never a fingerprint, security key or no prompt, since each of those would have to say
which vault to offer.

### What a hidden vault does not do

It hides a vault from someone looking at the window, and no more:

- **Not from someone who reads this computer's storage as an administrator**, who can count the folders. A sealed
  backup holds every vault, and its size can say as much.
- **Not from a program**, which can type a password too.
- **It never fetches a service logo** and is never offered sync, since both would show.
- **Removing it** needs it open. The question says when a vault was made before its name. A new name for a vault is asked about
  too, with the old one beside it, so that no program swaps two names first. `ame vault forget` removes **every** vault of your account and always says "including
  any you cannot see", so the question never tells whether there is one.

Locking closes them all. The SSH agent, `ame vault run` and the AI agent see only what is open.

## What it does not do

- **While a vault is open with *While open*, a program of your account can ask without a prompt.** Use short times and
  *Ask every time*.
- **A secret handed to a program is that program's.** The Vault cannot take it back.
- **A program can draw a fake prompt** and ask for the password. A security key or fingerprint resists that; a typed
  password does not.
- **Root can reach everything** not sealed under a password, security key or recovery key, and those too while the
  vault is open.
- **A whole older copy of the vault put back is not noticed**, such as a folder restored from a disk backup: it opens
  as it was. One item put back is noticed.
- **A program that keeps asking keeps the vault open** and makes prompts appear. Three noes a minute quiet it for a
  minute, and a program can change its name.
- **No certificate the world trusts**, no revocation, and no timestamp of what you signed (a signature may be called
  expired after its certificate). See [Certificates and signing](vault-certificates.md).
- **No sharing**, no organizations' collections, no passkeys for websites, no backup of the machine's root, no hosted
  authority. Nothing is imported from other password managers beyond what sync brings in and an existing SSH key.

## Commands

A command takes its words as arguments and never a secret. `ame vault` lists them; those that ask open a terminal from the
window.

| Command | Does |
| --- | --- |
| `ame vault setup`, `open`, `lock`, `status`, `vaults` | Make, open, close and list vaults |
| `ame vault methods` | Ways it opens: `add`, `remove`, `idle MINUTES`, `background on|off` |
| `ame vault change-password`, `new`, `rename`, `remove-this`, `forget` | Passwords and vaults |
| `ame vault item` | Items by kind and id, for scripts: `put`, `get`, `list`, `remove`, `approval` |
| `ame vault password`, `codes`, `auth`, `key`, `cert` | Passwords, recovery codes, authenticator codes, keys, certificates |
| `ame vault pdf sign FILE`, `root`, `root rotate` | Signing and the machine's root |
| `ame vault ssh on|off|status`, `helpers`, `get`, `run`, `protect`, `protected`, `unprotect` | Using a secret without handing it over |
| `ame vault sync`, `logos`, `tls` | Sync, service logos, trusting the local CA |
| `ame vault backup`, `restore FILE` | The sealed backup |
