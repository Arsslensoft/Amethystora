# Sync and backups

Sync keeps a copy of the vault in an account of yours on a Kemlock Server; the sealed backup keeps one that only the recovery key opens.
**Move from Vaultwarden** brings the items of an old Vaultwarden account into the vault, once.

## Sync

`ame vault sync connect ADDRESS` (or **Sync** in the window) connects one account on a Kemlock Server. From then on what the vault holds
that syncs becomes items in that account, and the account's changes come back. It is **off** until you connect, and
from then on the address is on *What this machine sends* (`ame security sends`).

![The vault and your server](media/vault-sync-server.webm)

`ame vault sync status`, `now`, `off`, `kind KIND off|on` and `choose KIND ID on|off` do the rest.

### Kemlock Server

The vault asks the server what it is, and connects only to one that answers like a Kemlock Server, through its own API.

- **What syncs.** Every kind, plain, as Kemlock's own items (a login, a code, recovery codes, an SSH key, a key, a certificate, a note),
  so the Kemlock app and web vault open what the vault wrote, and the vault opens what they wrote. **Every kind starts On but keys,
  certificates and protected files**: connecting an account is no yes to sending a
  private key. Turn them On, and it asks first; turn any kind off the same way. A file goes as the item's own file, up to 16 MiB; a
  larger one stays here, with the reason on its page.
- **Signing in.** The master password makes a key with Argon2id and proves itself with OPAQUE, so the server never sees it. A key made
  with less work than Kemlock's default (64 MiB, three passes) is shown to you and asked about; far less is refused. Every second step a Kemlock Server has is done: an authenticator
  code, an email code (sent when asked for, and again when you type resend), a security key or passkey (it is touched, with its PIN asked on
  the terminal if it wants one, which needs `fido2-tools`). You choose among those the account has; the recovery code is the last choice and never the
  one Enter picks, since it turns the account's second steps off, so it says so first. A second step the vault does not know is named, never taken for another. Single sign-on is not done.
- **Not done:** spaces, Sends, emergency access and live updates (the vault looks every 15 minutes, as it always does).

### What goes, and how

Each kind is one switch, **Off** or **On**, one click each on the **Sync** page or
`ame vault sync kind KIND off|on` (`KIND` is `passwords`, `codes`, `backup-codes`, `keys`, `certificates` or `files`). Everything
goes as Kemlock's own item. You are asked once for a kind, and its choice covers every item of it, those set to **Ask every time** and those added
later included. An item's own choice (its page, or `ame vault sync choose`) wins; choosing on an item's page what its kind does
takes the item's own away.

| In the vault | What the Kemlock apps open | Until you choose |
|---|---|---|
| Password | A login | On |
| Authenticator code | A one-time code | On |
| Recovery codes | Recovery codes | On |
| Key | An SSH key, a key or a note | Off |
| Certificate | A certificate | Off |
| Protected file | A note with the file as its attachment (a folder as a `.tar` of what it holds) | Off |

- **Never sent**, whatever is chosen: non-exportable keys, the root, your CA's key, the recovery key and a hidden vault. This
  computer's identity certificate is not covered by the Certificates switch; only its own choice sends it.
- **Switching a kind or item** off removes from the server only the copies the vault made; what a Kemlock app made stays there.

### What On means

- **On** is the account's own encryption alone: every client of the account opens it, which is the point, and the account's
  encryption is all that protects it. An item changed in another app comes back; changed on both
  sides, both are kept. A key or certificate that no longer reads as one is left as it is here
  and said, never deleted.

### Files

Files (anything larger than a field, and every protected file) are kept by the Kemlock Server itself, up to 16 MiB each, and go only to the
server you connected, never to a storage address a server names. If a server does not take files, the vault says so, asks once and stays quiet until `ame vault sync now`.

### When it syncs, and what the server learns

- **Only while the vault is open**: on opening, a little after a change, and every 15 minutes. It waits on a metered connection.
  The vault is the source and the server a copy: a server that is down stops nothing.
- **Whoever opens the vault can reach that whole account**, because its key is kept in the vault. Use an account of its own for the
  vault. The password never leaves this computer.
- **The server learns** how many items there are, of which kind, how long each is and when it changed, not what is in them. Keep your most
  sensitive items **Off**, and use a server you trust.
- **A server with its own certificate authority** is trusted for this connection alone, by a fingerprint you compare first.

### When it stops and asks

- When many items go or come at once (five in one run, or a few a day for a week), or an account asks for more than 256 MiB of
  memory to make its key. Nothing is written until `ame vault sync now accept`.
- **Conflicts never lose anything.** Changed on both sides, both are kept, the server's marked. A deletion goes to each side's
  trash for 30 days. If many items vanish from the server at once, it stops and asks.

### Behind it

- **A service in between.** The service holding your keys has no network. A second one, `amethystora-vault-net`, has the network and
  no key, sees only what the server sees, and reaches no host but yours.

## Move from Vaultwarden

`ame vault sync move ADDRESS` (or **Move from Vaultwarden** on the **Sync** page) brings the items of an old Vaultwarden account into the
vault, once. It asks for the account's email and master password, and the same second step, new-device code and certificate questions as connecting do.

- **One way, read only.** The vault signs in, reads the account's items and decrypts them here. Nothing is ever written to the Vaultwarden
  server, and the email and password are used once and not kept.
- **What comes.** Logins become password items, and a Login's authenticator code an authenticator account. Items the vault already holds are skipped, so
  moving twice adds nothing twice. Cards, identities, notes, SSH keys and items of organizations are counted and left alone.
- **Afterwards** the items are ordinary items of the vault: if a Kemlock Server is connected, they sync there like any other. The terminal
  prints `added`, `skipped` and `left-alone` counts.
- A vault that was synced with such a server before has no sync now, and keeps its items as they are: **Move from Vaultwarden** is the way to bring in what the server holds that the vault does not.

## Backing up and moving

The vault's files are in `/var/lib/amethystora/vault`, not your home, so neither the hourly snapshots nor the Backups app hold them,
and nothing of your account can delete or swap them.

- **A sealed backup.** `ame vault backup` (or **Back up now**) writes `~/.local/share/amethystora/vault-backup/vault-DATE.avb`:
  everything the vault holds, sealed so that **only the recovery key opens it**. A stolen backup has no password to guess, and
  writing one needs no open vault. The daily backup runs it before each run and keeps seven. It holds every vault, hidden ones too.
- **Restoring.** `ame vault restore FILE` asks for the recovery key, then for a new way to open the vault.
- **This computer's root and its CAs are in no backup.** A reinstalled computer has a new root, which whoever trusted the old one
  must be given. A restored vault keeps its old certificates and chain, still valid for whoever trusts the old root.
- `ame vault forget` removes every vault of your account, after you type `FORGET`.
- Your setup file and its backup never name the Vault, and an image's policy has nothing about it.
