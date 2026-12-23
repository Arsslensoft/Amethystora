# Logins

The ways to sign in besides your password, the switches that guard a login, and the screen lock that follows your phone.

## Passwords, codes and keys

**Vault** keeps your passwords, authenticator codes, recovery codes, keys and certificates where the programs you run
cannot read them, and asks you before each use ([Vault](vault.md)). It has its own window, and no switch here.

## Security keys

A FIDO2 security key (YubiKey, Thetis, or a fingerprint model such as the YubiKey Bio) can sign you in, unlock the
screen and approve `sudo` and administrator prompts instead of your password. The key or the password, either one alone,
is enough: the key is never a second step after the password.

![Enter, then a touch](media/security-key-touch.webm)

- **At the login and lock screens**, press Enter with the password box empty: *Touch your security key* appears, and a
  touch signs you in. The same line follows a wrong password while a registered key is plugged in. A right password still
  signs you in at once.
- **`sudo` and the text consoles** ask for the key first: they show *Touch your security key* and wait for the touch, or
  for the key to give up, before the password.
- **With no registered key plugged in**, nothing waits for one.

```bash
ame security key                  # the menu
ame security key add              # add a key
ame security key add-fingerprint  # add a fingerprint model
ame security key remove           # forget every key at once, without asking
```

- **First,** the key needs a PIN, and a fingerprint model an enrolled finger: set them in Firefox at `about:webauthn`, or
  with `ykman fido fingerprints add` on a YubiKey Bio.
- **For a fingerprint model** choose **Add a fingerprint key**, so that the key checks your finger.
- **Register a second key** as a spare.

## Fingerprint login

On a machine with a fingerprint reader, a finger can sign you in, unlock the screen and approve `sudo` and
administrator prompts, and your password keeps working beside it.

```bash
ame security fingerprint          # the menu
ame security fingerprint add      # Add a finger: enrol one; enrol a second as a spare
ame security fingerprint test     # Test a finger: check that the reader knows it
ame security fingerprint remove   # Remove all fingers: forget every one
```

**Settings › System › Users** does the same under **Fingerprint Login**. The readers that work are listed at
[fprint.freedesktop.org](https://fprint.freedesktop.org/supported-devices.html).

- **Still by typing:** the disk passphrase at boot, and the password of the keyring, which a sign-in by finger leaves
  locked until an app needs it.
- **An administrator prompt** (the dialog that asks for your password to change a setting or install something) takes your
  finger, a security key or your password at the same time: use whichever you have, without waiting. A key that needs its
  PIN typed does not work there; type your password instead.
- **`sudo` and the text consoles** ask for the finger, then the key, then the password.

## A duress password

A duress password is a second way to unlock the machine, for when someone makes you unlock it in front of them. An action
you chose beforehand runs as root, once until the next start.

![The screen opens, an alert goes out](media/duress-password.webm)

- **At the login screen and the lock screen** it unlocks the machine like your usual password, so nothing looks
  different.
- **At `sudo`, administrator prompts, the text consoles and over SSH** it is refused, as a password that did not match,
  so it never hands over administrator rights. The action runs there too.

Set it up in the Security app, **Settings**, **Under duress**, whose every step opens in a terminal, or:

```bash
ame security duress
```

### Setting it up

- **Set up a duress password** asks for a second password, only yours and different from the one you log in with, and
  asks what its action should be. Change it later with **Change the duress password's action**.
- **Remove my duress password** forgets yours. **Turn off for everyone** forgets every account's and the action.

| Action | What it does |
| --- | --- |
| **An alert** | Sent to an address of yours, for example an [ntfy.sh](https://ntfy.sh) topic only you know |
| **The disk's key** | Taken out of the TPM, so that the next start asks for the passphrase ([Unlock the disk with the TPM](disk-encryption.md#unlock-the-disk-with-the-tpm)) |
| **Power off** | Ten minutes later |
| **A script of your own** | Shown to you before it is kept |

None of the examples erases anything, but a script of your own can do whatever root can. An action that holds
characters which could hide a part of it on the screen is refused, so that what you read is what runs.

### What it needs and what it cannot do

- **It is quiet while it works:** nothing about it reaches the journal or the Security report, and the setup lives
  in a folder only root can read.
- **A changed action does not run:** when it changes other than through `ame security duress`, it no longer runs. The
  [security watcher](security-watcher.md), once you turn it on, says so in the report and a notification.
- **A finger is never a duress credential.** Fingerprint login works as before, and a machine that had a duress finger
  forgets it after the update, the finger kept as an ordinary one.
- **It cannot** stop anyone asking for your usual password instead, help against a copy of the disk made before, or hide
  from someone who already has root on this machine.

**In many places, destroying data while compelled by the authorities is an offence of its own**; what the action does is
yours to decide.

## One-time codes for SSH

With one-time codes on, a password login over SSH also asks for a six-digit code from an authenticator app on your phone,
such as Aegis or FreeOTP, so a stolen password alone is not enough to get in. A login with an SSH key works as before, and
nothing changes at the machine itself.

![The password, then the phone's code](media/ssh-code.webm)

Set up your own codes first, then turn them on:

```bash
ame security ssh-codes setup
ame security ssh-codes on
```

- `setup` shows a picture to scan with the app, then asks for the code it shows. Keep the emergency scratch codes it
  prints somewhere safe and away from this machine: each one logs in once without the phone.
- `on` refuses until the account running it has codes or an SSH key in `~/.ssh/authorized_keys`, so that it cannot lock
  you out, and keeps the change only if the SSH server accepts it.
- Each account that logs in over SSH with a password sets up its own; an account without codes can then log in over SSH
  only with a key.
- `ame security ssh-codes off` turns them off and keeps everyone's codes.

With a FIDO2 security key, nothing is needed on this machine: make an SSH key that lives on it with
`ssh-keygen -t ed25519-sk` on the computer you connect from, and it asks for a touch of the key at each login.

## Parental controls

**Parental Controls** decides which installed apps a child's account may open, whether it may install apps and up to which
age rating, and, from GNOME 50, how long a day it may use the computer and from what time in the evening it may not.

1. Make it a standard account, not an administrator, in **Settings › System › Users**.
2. Open **Parental Controls** from the app grid, or from that account's page in Settings.

- **When the time is up**, the screen locks, and that account cannot unlock it until its time comes round again.
- **The text consoles (`Ctrl+Alt+F3`) and SSH** have no lock screen: the account cannot log in there outside its hours,
  and a session there is closed when its time runs out, **with anything unsaved in it**. There the daily limit counts each
  session afresh, and no session runs past midnight while a limit is set.

## Guest login

The login screen lists **Guest**, who logs in without a password, into a home folder kept in memory. Everything a guest
does is gone when they log out: their files, their browser's history and passwords, the apps they installed for
themselves. They see none of your files, since every account's home folder is closed to the others.

![Gone when the guest logs out](media/guest-login.webm)

It is **off** until you turn it on:

```bash
ame security guest-login on
```

or **Guest login** on Security's **Settings** page, under Logins. It says what it does and asks first.

- Guest is a standard account: it cannot install apps for the machine or change its settings. Parental controls can be
  set on it like on any account.
- Only the login screen lets Guest in without a password. The text consoles, SSH, `sudo` and `su` refuse it.
- When a guest logs out, and again before the next one logs in if the computer lost power meanwhile, what Guest left
  behind is removed: files in the shared temporary folders, its name and picture on the login screen, its print jobs,
  the Wi-Fi networks it saved for itself and the Bluetooth devices it paired.
- What a guest does online is done from your network and your address.
- Turned off, a guest still logged in is logged out, and the account is deleted.
- Security's report lists it while it is on, and warns if part of it is missing.

## Walk-away lock

The screen locks when your paired phone has left for a minute (it left the home network, or the computer did) and
nobody has touched the computer for a minute: a short card says *Your phone left · locking*, then GNOME's own lock comes
down. It is off as the image ships, and in no profile.

![The phone leaves, the screen locks](media/walk-away-lock.webm)

```bash
ame security walk-away on    # or Security › Settings › Logins
ame security walk-away off
```

- It never unlocks anything, and it locks once each time the phone leaves: after you unlock, it waits for the phone to
  come back and leave again.
- It needs the [phone link](phone.md) on and the phone paired; turning the phone link off is not the phone leaving.
- It does not lock while something keeps the screen awake (a video playing, a presentation). A phone that puts its Wi-Fi
  to sleep only makes it lock a little sooner.
