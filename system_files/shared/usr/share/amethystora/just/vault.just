# vim: set ft=make :

set default-list

# What every recipe here says when the service says no, in one place: `run` is the command line with its refusal turned into a
# sentence, and the command line's own words come from here through its --say options
words := '''
    # On standard error, so that a recipe that leaves the program's own output out (open, protect) still says why it failed
    vault_says() {
        case "$1" in
            0) return 0 ;;
            1) gettext "No: that was refused, or it did not match."; echo ;;
            2) gettext "The vault is closed. Open it with: ame vault open"; echo ;;
            3) gettext "There is no vault on this account yet. Set one up with: ame vault setup"; echo ;;
            4) gettext "That is too large for the vault."; echo ;;
            5) gettext "The vault did not understand that."; echo ;;
            64) echo "usage: ame vault" ;;
            7) gettext "That was not typed the same both times, so nothing was kept."; echo ;;
            10) gettext "That is outside your home, through a link, or not a plain file or folder."; echo ;;
            11) gettext "Nothing is there."; echo ;;
            12) gettext "That holds no secret, and stays where it is."; echo ;;
            13) gettext "Something else is already there, and it was left as it is."; echo ;;
            14) gettext "Another command has that file open."; echo ;;
            15) gettext "It changed meanwhile, so nothing was removed."; echo ;;
            16) gettext "This system gives a command no namespace of its own, so the file stays sealed."; echo ;;
            17) gettext "That tool is not installed."; echo ;;
            18) gettext "That is protected already. Take it out of the vault first with: ame vault unprotect"; echo ;;
            19) gettext "That file has another name, which would keep its content in the open."; echo ;;
            20) gettext "Something above it cannot be changed, so nothing was moved."; echo ;;
            21) gettext "Something took the file's place away while the command ran, and nothing was sealed."; echo ;;
            22) gettext "That variable changes how programs start, so a secret is never put in it. Name another: VARIABLE=NAME"; echo ;;
            23) gettext "This computer's root certificate can no longer be opened, so nothing can be issued under it. Make a new one with: ame vault root rotate"; echo ;;
            24) gettext "The set-up was let go while the screen was locked or the computer slept, so nothing was kept. Start it again."; echo ;;
            *) gettext "The vault's service could not do that. Try again in a moment."; echo ;;
        esac >&2
        exit "$1"
    }
    run() {
        local code=0
        /usr/libexec/amethystora-vault-cli "$@" \
            --say-password="$(gettext 'Vault password or recovery key: ')" \
            --say-current="$(gettext 'Current vault password: ')" \
            --say-new="$(gettext 'New vault password: ')" \
            --say-again="$(gettext 'Once more: ')" \
            --say-name="$(gettext 'Name for the vault: ')" \
            --say-hidden="$(gettext 'To make it hidden, type: hidden ')" \
            --say-recovery="$(gettext 'Your recovery key. Write it down: it is the only way back if every other way in is lost.')" \
            --say-type-back="$(gettext 'Type the recovery key back: ')" \
            --say-this-password="$(gettext 'Password: ')" \
            --say-file-password="$(gettext 'Password of the file: ')" \
            --say-key-passphrase="$(gettext 'Passphrase of the key: ')" \
            --say-link="$(gettext 'The otpauth:// link: ')" \
            --say-codes-found="$(gettext 'Codes found: {count}. Keep them? y/n ')" \
            --say-restore-key="$(gettext 'Recovery key of the vault to bring back: ')" \
            --say-restored="$(gettext 'The vault is back. Choose how it opens now.')" \
            --say-codes-left-out="$(gettext 'Not kept: {dropped} too long or past what one text may hold, {repeats} already kept, {over_limit} past what one item holds.')" \
            --say-other-helper="$(gettext 'git already asks another credential helper, {helper}, and would hand it what the vault answers. Remove that one from git'\''s settings first, or keep the vault'\''s logins out of git.')" \
            || code=$?
        vault_says "$code"
    }
'''

# What polkit shows when the service asks you, each sentence as the service passes it, in the words it fills in itself
# N_ 'Set up Amethystora Vault. A program calling itself $(program) asks.'
# N_ 'Open Amethystora Vault. A program calling itself $(program) asks.'
# N_ 'Make a new vault. A program calling itself $(program) asks.'
# N_ 'Change how Amethystora Vault opens. A program calling itself $(program) asks.'
# N_ 'A program calling itself $(program) asks to use “$(item)” from Amethystora Vault.'
# N_ 'A program calling itself $(program) asks to change “$(item)” in Amethystora Vault.'
# N_ 'A program calling itself $(program) asks to remove “$(item)” from Amethystora Vault.'
# N_ 'A program calling itself $(program) asks to change how often “$(item)” asks you in Amethystora Vault.'
# N_ 'A program calling itself $(program) asks to change the name of the vault “$(item)”.'
# N_ 'A program calling itself $(program) asks to remove the vault “$(item)” and everything in it.'
# N_ 'A program calling itself $(program) asks to remove every vault of this account and everything in them.'
# N_ 'A program calling itself $(program) asks to keep Amethystora Vault open for longer before it closes by itself.'
# N_ 'A program calling itself $(program) asks to keep Amethystora Vault open while the screen is locked, so that what you allowed goes on working behind it.'
# N_ 'A program calling itself $(program) asks to take “$(item)” out of Amethystora Vault.'
# N_ 'A program calling itself $(program) asks to show the key of “$(item)”. Anyone who sees it can make your codes.'
# N_ 'A program calling itself $(program) asks to show every recovery code of “$(item)”.'
# N_ 'A program calling itself $(program) asks to take every authenticator account and recovery code out of Amethystora Vault.'
# N_ 'A program calling itself $(program) asks to replace your authenticator accounts in Amethystora Vault with an import.'
# N_ 'A program calling itself $(program) asks to add the logins your safe room read, $(item) in all, to Amethystora Vault.'
# N_ 'A program calling itself $(program) asks to add the logins your safe room read, $(item) in all, to “$(detail)” in Amethystora Vault.'
# N_ 'A program calling itself $(program) asks Amethystora Vault to issue the certificate “$(item)”.'
# N_ 'A program calling itself $(program) asks Amethystora Vault to issue the identity certificate of this machine, “$(item)”.'
# N_ 'A program calling itself $(program) asks to replace the root certificate of this machine. Everyone who trusted the old one has to stop by hand.'
# N_ 'A program calling itself $(program) asks to sign with “$(item)” from Amethystora Vault.'
# N_ 'A program calling itself $(program) asks to sign a message for “$(detail)”, not a login, with “$(item)” from Amethystora Vault.'
# N_ 'A program calling itself $(program) asks to sign something that is not a login with “$(item)” from Amethystora Vault.'
# N_ 'A program calling itself $(program) asks to let programs calling themselves $(detail) log in to servers with “$(item)” from Amethystora Vault without asking you.'
# N_ 'A program calling itself $(program) asks to let commands calling themselves $(detail) use the protected file “$(item)” from Amethystora Vault without asking you. They get everything in it, and what they change is kept.'
# N_ 'A program calling itself $(program), on a connection forwarded from another computer (host key $(detail)), asks to sign with “$(item)” from Amethystora Vault.'
# N_ 'A program calling itself $(program) asks to connect Amethystora Vault to the server and account “$(item)”. Whatever in the vault syncs is sent to that account, and whoever opens the vault can reach all of it.'
# N_ 'A program calling itself $(program) asks to connect Amethystora Vault to “$(item)”, trusting the certificate with that fingerprint for this connection. Whatever in the vault syncs is sent to that account, and whoever opens the vault can reach all of it.'
# N_ 'A program calling itself $(program) asks to connect Amethystora Vault to “$(item)”, which was restored from a backup, and to accept an older sign-in from it. Allow this only if you, or the person who runs this server, restored it. If someone is pretending to be your server, this makes your password easier to attack.'
# N_ 'A program calling itself $(program) asks to connect Amethystora Vault to “$(item)” and to forget which server that address was. Allow this only if you, or the person who runs this server, set it up again.'
# N_ 'A program calling itself $(program) asks to connect Amethystora Vault to “$(item)” and to accept older keys for this account than the vault has seen. Allow this only if you, or the person who runs this server, restored it from a backup. Keys that were replaced come back into use.'
# N_ 'A program calling itself $(program) asks to stop syncing Amethystora Vault with its server.'
# N_ 'A program calling itself $(program) asks to let Amethystora Vault take, on its next sync, the items that went from the server or came from it.'
# N_ 'A program calling itself $(program) asks to send “$(item)” to the Kemlock Server Amethystora Vault syncs with, as an item the Kemlock apps open, encrypted on this computer with the keys of the account.'
# N_ 'A program calling itself $(program) asks to stop syncing “$(item)”. Its copy on the Kemlock Server Amethystora Vault syncs with is removed if the vault made it, and stays there as it is if a Kemlock app made it.'
# N_ 'A program calling itself $(program) asks to send every one of your $(item) in Amethystora Vault, and every one added later, to the Kemlock Server it syncs with, as items the Kemlock apps open, encrypted on this computer with the keys of the account. Those set to ask every time are included.'
# N_ 'A program calling itself $(program) asks to move the items of the Vaultwarden account “$(item)” into Amethystora Vault. They are only read from that server and added to the vault as items; nothing is written there.'
# N_ 'A program calling itself $(program) asks to move the items of the Vaultwarden account “$(item)” into Amethystora Vault, trusting the certificate with that fingerprint for this connection. They are only read from that server and added to the vault as items; nothing is written there.'
# N_ 'A program calling itself $(program) asks to stop syncing every one of your $(item). Their copies on the Kemlock Server Amethystora Vault syncs with are removed where the vault made them, and stay there as they are where a Kemlock app made them.'
# N_ 'A program calling itself $(program) asks Amethystora Vault to check every password in it, to tell which are weak, used more than once or found in a data breach.'
# N_ 'A program calling itself $(program) asks to change what the security report of Amethystora Vault keeps: the findings you dismissed, and its settings.'
# N_ 'A program calling itself $(program) asks to let the security report of Amethystora Vault check your passwords against Pwned Passwords. The first five characters of the SHA-1 hash of each password, never the password itself, are sent to api.pwnedpasswords.com each time the report runs.'
# N_ 'A program calling itself $(program) asks to send the address “$(item)” to the Kemlock Server Amethystora Vault syncs with, which asks Have I Been Pwned whether it is in a data breach.'
# N_ 'A program calling itself $(program) asks the Kemlock Server Amethystora Vault syncs with to email a code to “$(item)”, to prove that the address is yours.'

# Set up a vault on this account: password, approval (fingerprint or account password) or no-prompt. It ends with a recovery key that you type back
[positional-arguments]
setup METHOD="password":
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    if [[ "$1" == no-prompt ]]; then
        gettext "No prompt stops a program that reads your files, a copied backup and a Flatpak with access to your home. It does not stop a program of this account that asks."; echo
        printf '%s ' "$(gettext 'To choose it, type: no prompt')"
        read -r answer
        [[ "$answer" == "no prompt" ]] || exit 1
    fi
    run setup "$1"
    gettext "The vault is set up and open."; echo

# Which vaults this account has, whether each is open, and how it opens. A closed vault's name is sealed with it
status:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    output=$(/usr/libexec/amethystora-vault-cli status) || vault_says $?
    while IFS=$'\t' read -r what id state first methods name; do
        case "$what" in
            set-up)
                if [[ "$id" == no ]]; then
                    gettext "There is no vault on this account yet. Set one up with: ame vault setup"; echo
                fi
                ;;
            vault)
                label=${name:-$(gettext 'A closed vault')}
                if [[ "$state" == open ]]; then
                    eval_gettext '${label}: open'; echo
                else
                    eval_gettext '${label}: closed'; echo
                fi
                ;;
        esac
    done <<<"$output"

# The same as status: every vault you can see from here
vaults:
    @ame vault status

# Open the vault: approval, no-prompt, security-key or password. Typing a password or a recovery key is also how a hidden vault opens
[positional-arguments]
open *METHOD:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    run open "$@" >/dev/null
    gettext "Open."; echo

# Close every open vault of this account now
lock:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    run lock

# How each vault opens, as JSON. add approval, no-prompt, security-key or password; remove SLOT; background on or off (a key for unattended work, on the TPM); idle MINUTES; open-when-locked on or off (it stays open while the screen is locked)
[positional-arguments]
methods *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    if [[ "${1:-} ${2:-}" == "add no-prompt" ]] || [[ "${1:-} ${2:-}" == "background on" ]]; then
        gettext "This stops a program that reads your files, a copied backup and a Flatpak with access to your home. It does not stop a program of this account that asks."; echo
        printf '%s ' "$(gettext 'To choose it, type: no prompt')"
        read -r answer
        [[ "$answer" == "no prompt" ]] || exit 1
    fi
    if [[ "${1:-} ${2:-}" == "open-when-locked on" ]]; then
        gettext "The vault then stays open while the screen is locked: what you allowed goes on working behind it, an agent pushing code among it, for anyone at this account. It still closes when the computer sleeps, when you log out and after its minutes without use."; echo
    fi
    run methods "$@"

# Change the password of the vault that is open
change-password:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    run change-password
    gettext "The password is changed."; echo

# A new vault with its own password and recovery key, opened by its own password. It asks its name and whether it is hidden (in no list, opening only when its password is typed): typed, never part of the command
new:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    run new
    gettext "The vault is made and open."; echo

# Call the vault that is open something else; the name is typed, never part of the command
rename:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    run rename

# Remove the vault that is open, and everything in it. Not the first: forget removes that
remove-this:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    run remove-this

# Remove every vault here, including any you cannot see, and everything in them, for good
forget:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    gettext "This removes every vault here, including any you cannot see, and everything in them, for good. Nothing can bring them back but a backup and its recovery key."; echo
    printf '%s ' "$(gettext 'To go on, type: FORGET')"
    read -r answer
    [[ "$answer" == "FORGET" ]] || exit 1
    run forget
    gettext "Every vault here is gone."; echo

# Items by kind and id: put KIND NAME [ID] (the value as JSON on standard input, or plain text with --text), get KIND ID, list [KIND], remove KIND ID, approval KIND ID ask|while-open|never
[positional-arguments]
item *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    run item "$@"

# Passwords: generate [LENGTH|words], add NAME [USER] [ADDRESS] (asks for it), new NAME [USER] [ADDRESS] (makes one), list, get NAME (to standard output, after you approve), remove NAME
[positional-arguments]
password *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    run password "$@"

# Backup codes: add SERVICE [FILE] (a text file or a PDF, or standard input), list, next SERVICE, used SERVICE CODE-NUMBER (with --undo to take it back), remove SERVICE
[no-cd]
[positional-arguments]
codes *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    run codes "$@"

# Authenticator codes: add [FILE] (a file from another app, or asks for a link), list, code NAME (with --step for the next code of a counter-based account), qr NAME, remove NAME
[no-cd]
[positional-arguments]
auth *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    if [[ "${1:-}" == qr ]]; then
        gettext "Anyone who sees this code or the key under it can make your codes."; echo
    fi
    run auth "$@"

# Keys: new NAME [TYPE] (--kind=ssh, signing, exchange or symmetric, and --not-exportable, for good), import NAME FILE, list, public NAME, export NAME (--plain for no passphrase, --out=FILE), remove NAME
[no-cd]
[positional-arguments]
key *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    if [[ "${1:-}" == export ]]; then
        gettext "A key taken out of the vault lives outside it from now on."; echo
    fi
    run key "$@"
    [[ "${1:-}" == import ]] || exit 0
    file="${!#}"
    printf '%s ' "$(gettext 'The key is in the vault. Take the file out of your home as well? To do so, type: yes')"
    read -r answer
    [[ "$answer" == yes ]] || exit 0
    ame vault protect "$file"

# Certificates: new NAME pdf|code|mail|tls|device|login [HOST...] (--name=NAME, --email=ADDRESS, --web=ADDRESS, --org=ORGANIZATION, --country=CC, --key=TYPE, --digest=DIGEST), list, show NAME, chain NAME, export NAME [pem] (--out=FILE), renew NAME, ca [account|device|local|root], remove NAME
[no-cd]
[positional-arguments]
cert *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    if [[ "${1:-}" == new ]]; then
        gettext "Only computers that trust this machine's root, or your CA, accept this. Other computers call the signer unknown until then."; echo
    fi
    run cert "$@"

# Sign a PDF with a certificate of yours: pdf sign FILE [CERT]. The signed copy goes beside it, and the key never leaves the vault
[no-cd]
[positional-arguments]
pdf *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    gettext "Only computers that trust this machine's root, or your CA, accept this. Other computers call the signer unknown until then."; echo
    run pdf "$@"

# This machine's root certificate, to give to whoever should trust everything it issues. root rotate makes a new one, for a stolen key: everyone who trusted the old one has to stop by hand
[positional-arguments]
root *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    run root "$@"

# The sealed backup: every vault of this account, hidden ones too, as they lie sealed, in ~/.local/share/amethystora/vault-backup (seven kept). It needs no open vault, and only the recovery keys open what is in it. The daily backup runs it first
backup:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    run backup

# Bring a vault back from a sealed backup: it asks the vault's recovery key, then a new way to open it
[no-cd]
[positional-arguments]
restore FILE:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    run restore "$1"
    gettext "The vault is open."; echo

# Whether the Vault looks up a logo for each authenticator account by asking its own website. logos on says what that tells the site, and asks first
[positional-arguments]
logos STATE="":
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    marker="${XDG_CONFIG_HOME:-$HOME/.config}/amethystora/vault-logos"
    case "${1:-}" in
        on)
            gettext "A logo is fetched from the account's own website, which learns that someone at your address has an account there. Nothing else is sent, and no vault you cannot see is ever looked up."; echo
            printf '%s ' "$(gettext 'To turn it on, type: logos')"
            read -r answer
            [[ "$answer" == "logos" ]] || exit 1
            mkdir -p "$(dirname "$marker")"
            : >"$marker"
            gettext "Logos are on."; echo ;;
        off)
            rm -f "$marker"
            gettext "Logos are off."; echo ;;
        "")
            if [[ -e "$marker" ]]; then gettext "Logos are on."; else gettext "Logos are off."; fi; echo ;;
        *) echo "usage: ame vault logos on|off"; exit 64 ;;
    esac

# Let your browsers trust the certificates this machine makes for your local services (a printer, a NAS): tls trust browsers on adds the Local Services CA for websites, off takes it away. Firefox keeps its own store: import the CA there by hand
[positional-arguments]
tls *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    if [[ "${1:-}" == trust && "${2:-}" == browsers && "${3:-}" == on ]]; then
        gettext "Browsers that read your own certificate database will accept a certificate this machine made for a local name, such as printer.local, and nothing for a public website."; echo
    fi
    # Only a change to what browsers trust is told to the watcher's check of certificate authorities, or untold (which asks
    # an administrator)
    if [[ "${1:-}" == trust && "${2:-}" == browsers && "${3:-}" == @(on|off) ]]; then
        before="$(/usr/libexec/amethystora-local-ca list)" || before=
        run tls "$@"
        # shellcheck disable=SC2086
        exec /usr/libexec/amethystora-local-ca declare ${before}
    fi
    run tls "$@"

# The SSH agent: on points this account's programs at the keys in the vault from your next login, off takes that back, status says how it is
[positional-arguments]
ssh ARG="status":
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    case "$1" in
        on)
            run ssh on
            gettext "Programs you start after your next login use the keys in the vault. The vault has to be open for them to."; echo
            ;;
        off)
            run ssh off
            gettext "From your next login, programs no longer use the keys in the vault."; echo
            ;;
        status)
            output=$(/usr/libexec/amethystora-vault-cli ssh status) || vault_says $?
            while IFS=$'\t' read -r what value; do
                case "$what:$value" in
                    ssh:on) gettext "The SSH agent is on for this account."; echo ;;
                    ssh:off) gettext "The SSH agent is off for this account."; echo ;;
                    keys:-) gettext "It does not answer now."; echo ;;
                    keys:*) count="$value"; eval_ngettext 'It lists $count key.' 'It lists $count keys.' "$count"; echo ;;
                    this-session:yes) gettext "This session uses it."; echo ;;
                    this-session:no) gettext "This session does not use it. A new login would."; echo ;;
                esac
            done <<<"$output"
            ;;
        *) echo "usage: ame vault ssh on|off|status"; exit 64 ;;
    esac

# A password on standard output, after approval, for a script or a tool's own settings: NAME, or NAME aws for AWS's credential_process, or NAME kube for kubectl's exec
[no-cd]
[positional-arguments]
get *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    /usr/libexec/amethystora-vault-cli get "$@" || vault_says $? >&2

# One command with a secret: NAME -- COMMAND. A protected file appears at its path for that command alone, and is sealed again when it ends. Anything else is a variable, NAME's in capitals or the one you give as VARIABLE=NAME
[no-cd]
[positional-arguments]
run *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    # The command's own exit status is this one's, so nothing comes after it. Words go first, since all that follows -- is the command's.
    exec /usr/libexec/amethystora-vault-cli \
        --say-inherit="$(gettext 'The secret is in {variable} for this command. Every program it starts inherits it, and other programs of this account can read it while it runs.')" \
        --say-exposed="$(gettext 'While this command runs, other programs of this account can read this file and the command'\''s memory.')" \
        --say-unsealable="$(gettext 'What the command left cannot be sealed again, so the file stays as it was before it ran.')" \
        --say-killed="$(gettext 'The command did not end well after changing the file. What it left is sealed beside the old copy, under its own name. See: ame vault protected')" \
        --say-kept-before="$(gettext 'The command did not end well, but it changed the file first, as a tool does when it renews its login. What it left is in place, and the copy from before is sealed beside it, under its own name. See: ame vault protected')" \
        --say-emptied="$(gettext 'The command left the file empty, so the sealed copy was kept as it was.')" \
        --say-detached="$(gettext 'Something took the file'\''s place away while the command ran, so what it wrote went to your disk, not into the vault, and nothing was sealed. The old copy is still sealed.')" \
        --say-detached-gone="$(gettext 'Something took the file'\''s place away while the command ran, so nothing it wrote after that was kept, and nothing was sealed. The old copy is still sealed.')" \
        --say-copy-left="$(gettext 'Not kept, since it may be a copy of the protected file, or half of one: its name has the file'\''s in it, it holds its content, or the command did not end well ({count} in all): {names}')" \
        --say-not-kept="$(gettext 'These could not be kept, and are gone with the command'\''s private space ({count} in all, and any with names that cannot be shown): {names}')" \
        --say-changed-outside="$(gettext 'Something else changed these files on your disk while the command changed them too. Yours stay as they are, and what the command made of them is beside each: {names}')" \
        --say-variable="$(gettext 'That variable changes how programs start, so a secret is never put in it. Name another: VARIABLE=NAME')" \
        --say-reopen="$(gettext 'The vault closed while the command ran, and what it left is only here. Open the vault, then press Enter to seal it, or type no to lose it: ')" \
        --say-again="$(gettext 'That was refused, and what the command left is only here. Press Enter to be asked again, or type no to lose it: ')" \
        --say-lost="$(gettext 'What the command left is gone. The file is as it was before it ran.')" \
        --say-refused="$(gettext 'No: that was refused, or it did not match.')" \
        --say-closed="$(gettext 'The vault is closed. Open it with: ame vault open')" \
        --say-not-set-up="$(gettext 'There is no vault on this account yet. Set one up with: ame vault setup')" \
        --say-file-there="$(gettext 'Something else is already there, and it was left as it is.')" \
        --say-in-use="$(gettext 'Another command has that file open.')" \
        --say-no-namespace="$(gettext 'This system gives a command no namespace of its own, so the file stays sealed.')" \
        --say-shared-open="$(gettext 'Another command of yours on this file shares it, and it is sealed again when the last has ended.')" \
        --say-joined="$(gettext 'This file is open for another command too, and this one shares it: other programs of this account can read it and the memory of each command while any of them runs, and it is sealed again when the last has ended.')" \
        --say-shared-closed="$(gettext 'A protected file is waiting to be sealed again, and the vault is closed. Open it with: ame vault open')" \
        --say-shared-refused="$(gettext 'Sealing a protected file again was refused, and what was left of it is only in memory. You will be asked again.')" \
        run "$@"

# Take a file or folder out of your home and into the vault, sealed. It says first what that cannot do
[no-cd]
[positional-arguments]
protect PATH:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    gettext "Old copies survive this. The hourly snapshots keep the plain file for up to 14 days, backups for as long as they last, and nothing here deletes from them."; echo
    gettext "So replace this key or login once it is protected: whatever could read the old file may have kept it."; echo
    gettext "The file is unlinked, not wiped, since the disk copies on write. The disk's encryption covers what is left of it."; echo
    gettext "It stays sealed until a command is given it, and while that command runs, other programs of this account can read it."; echo
    printf '%s ' "$(gettext 'To go on, type: yes')"
    read -r answer
    [[ "$answer" == yes ]] || exit 1
    run protect "$1" >/dev/null
    gettext "It is out of your home and sealed. A command reaches it through: ame vault run"; echo

# What is protected: name, path, file or folder, and size. With usual, what is at the usual places for credentials and is not protected
[positional-arguments]
protected *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    run protected "$@"

# Put a protected file back in your home as an ordinary file, and take it out of the vault
[no-cd]
[positional-arguments]
unprotect NAME:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    run unprotect "$1"
    gettext "It is back in your home, as an ordinary file."; echo

# Which tools ask the vault for their logins. git, docker, aws, kube or claude with on or off writes that tool's settings: aws on ITEM [PROFILE], kube on ITEM [USER], kube off USER, claude on ITEM
[positional-arguments]
helpers *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    if (( $# > 0 )); then
        run helpers "$@"
        exit 0
    fi
    output=$(/usr/libexec/amethystora-vault-cli helpers) || vault_says $?
    while IFS=$'\t' read -r tool installed state; do
        if [[ "$state" == on ]]; then
            eval_gettext '${tool}: asks the vault'; echo
        elif [[ "$installed" == installed ]]; then
            eval_gettext '${tool}: does not ask the vault'; echo
        else
            eval_gettext '${tool}: not installed'; echo
        fi
    done <<<"$output"

# Sync with a Kemlock Server. connect ADDRESS, now [accept], status, off, kind KIND off|on (KIND: passwords, codes, backup-codes, keys, certificates, files), choose KIND ID on|off (one item), move ADDRESS (Move from Vaultwarden: a one-time, read-only move of an old Vaultwarden account's items into the vault)
[positional-arguments]
sync *ARGS:
    #!/usr/bin/bash
    set -euo pipefail
    # shellcheck source=/dev/null
    source gettext.sh
    {{ words }}
    options=(
        --say-sync-intro="$(gettext "What this vault holds that syncs becomes items in that account on the Kemlock Server, encrypted with the account's own key, and the account's changes come back. Every kind goes as the Kemlock apps' own items, keys, certificates and protected files included, unless you turn a kind off. The server learns how many items there are, of which kind, how long each is and when it changed. The account's key is kept in this vault, so whoever opens this vault can reach that whole account. A dedicated account for the vault is the better choice.")"
        --say-sync-move-intro="$(gettext "This reads the items of an account on an old Vaultwarden server and adds them to this vault, once. Nothing is written to that server, and the email and master password are not kept.")"
        --say-sync-email="$(gettext 'Email address of the account: ')"
        --say-sync-password="$(gettext "Master password (it opens the account's key here and is not kept): ")"
        --say-sync-trust="$(gettext "The server's certificate is not one this machine knows. To trust it for this connection only, give the fingerprint of it that the server's owner gave you:")"
        --say-sync-subject="$(gettext 'Subject:')"
        --say-sync-issuer="$(gettext 'Issuer:')"
        --say-sync-fingerprint="$(gettext 'SHA-256:')"
        --say-sync-trust-type="$(gettext "SHA-256 fingerprint from the server's owner: ")"
        --say-sync-trust-mismatch="$(gettext "That is not this certificate's fingerprint. Nothing was trusted.")"
        --say-sync-kdf-memory="$(n='{n}' eval_gettext "This account's key takes \${n} MiB of memory to make, which is a lot, and it is made in a program of its own that is gone afterwards. Type yes to go on: ")"
        --say-sync-kdf="$(n='{n}' eval_gettext "This account's key is made with only \${n} rounds, which is far fewer than is usual, and makes the master password easier to guess. Type yes to go on: ")"
        --say-sync-kdf-weak="$(m='{m}' n='{n}' eval_gettext "This account's key is made with \${m} MiB and \${n} passes, which is less than Kemlock's own 64 MiB and 3, and makes the master password easier to guess. Type yes to go on: ")"
        --say-sync-provider="$(gettext 'Which one? Type its number or name, or press Enter for the first: ')"
        --say-sync-provider-intro="$(gettext 'Second steps this account has:')"
        --say-sync-provider-app="$(gettext 'Authenticator app')"
        --say-sync-provider-email="$(gettext 'Code sent by email')"
        --say-sync-provider-key="$(gettext 'Security key or passkey')"
        --say-sync-provider-recovery="$(gettext "Recovery code (a last resort: it turns off all of the account's second steps)")"
        --say-sync-provider-bad="$(gettext 'That is not one of the choices.')"
        --say-sync-unsupported="$(names='{names}' eval_gettext "This account also has second steps the vault cannot do: \${names}.")"
        --say-sync-only-recovery="$(gettext "None of this account's second steps is one the vault can do. The only way in from here is the recovery code, which turns off all of the account's second steps. Type recovery to use it, or press Enter to stop: ")"
        --say-sync-email-sent="$(gettext "A code was sent to the account's email.")"
        --say-sync-key-touch="$(gettext 'Plug in the security key and touch it when it blinks. If it asks for its PIN, type it here.')"
        --say-sync-key-tools="$(gettext "The security key's tools (fido2-tools) are not installed.")"
        --say-sync-key-none="$(gettext 'No security key is plugged in.')"
        --say-sync-key-many="$(gettext 'More than one security key is plugged in. Leave only the one you mean.')"
        --say-sync-key-wrong="$(gettext "This security key is not one of the account's.")"
        --say-sync-key-timeout="$(gettext 'The security key was not touched in time.')"
        --say-sync-key-pin="$(gettext 'That is not the PIN of this security key, or it is blocked.')"
        --say-sync-key-failed="$(gettext 'The security key could not do that.')"
        --say-sync-code-recovery="$(gettext "Recovery code (it turns off the account's second steps): ")"
        --say-sync-kemlock="$(gettext 'This is a Kemlock Server, and the vault synced with its own API: every kind of item goes, and the Kemlock apps open them.')"
        --say-sync-code-app="$(gettext 'Code from your authenticator app: ')"
        --say-sync-code-email="$(gettext 'Code sent to your email, or type resend to send it again: ')"
        --say-sync-device="$(gettext "This server checks new devices, and sent a code to the account's email. Code, or type resend: ")"
        --say-sync-other-account="$(gettext 'This vault is connected to {account}. For another account, disconnect first.')"
        --say-sync-secret-key-refused="$(gettext 'The Secret Key may be the wrong one, or may have been replaced on another device.')"
        --say-sync-secret-key-maybe="$(gettext 'If your account has a Secret Key, it is needed too.')"
        --say-sync-secret-key-kept="$(gettext 'Leave empty to use the one this vault keeps.')"
        --say-sync-secret-key="$(gettext "Secret Key, if your account has one. It's in your Recovery Kit or in Klavidor on another device: ")"
        --say-sync-secret-key-service-old="$(gettext 'The vault service that is running is older than this command and would leave the Secret Key out, so nothing was sent. Restart the computer and try again.')"
        --say-sync-set-up-again="$(gettext 'This server was set up again: type yes if you, or the person who runs it, did that, or press Enter to stop: ')"
        --say-sync-restored-warning="$(gettext 'Only continue if you, or the person who runs this server, restored it. If someone is pretending to be your server, continuing makes your password easier to attack.')"
        --say-sync-restored="$(gettext 'Server was restored: type yes if it was, or press Enter to stop: ')"
        --say-sync-older-keys-warning="$(gettext 'Only continue if you know this server was restored from a backup: ask whoever runs it. Going on trusts the older keys again, also ones that were replaced because somebody else got them.')"
        --say-sync-older-keys="$(gettext 'Go on with the older keys: type yes to do that, or press Enter to stop: ')"
        --say-sync-done="$(gettext 'Connected. While the vault is open, it and the account keep each other up to date.')"
        --say-problem-not-an-address="$(gettext 'That is not an address of a server.')"
        --say-problem-not-https="$(gettext 'Only a server on this machine may be reached without https.')"
        --say-problem-already-connected="$(gettext 'A server is connected already. Reconnect it, or turn sync off first.')"
        --say-problem-other-account="$(gettext 'That is another account than the one connected. Turn sync off first.')"
        --say-problem-not-connected="$(gettext 'No server is connected. Connect one with: ame vault sync connect ADDRESS')"
        --say-problem-not-syncable="$(gettext 'That kind of item does not sync.')"
        --say-problem-not-exportable="$(gettext 'That key was made so that it cannot leave the vault.')"
        --say-problem-bad-request="$(gettext 'That was not understood.')"
        --say-problem-unreachable="$(gettext 'The server could not be reached.')"
        --say-problem-untrusted="$(gettext "The server's certificate is not trusted.")"
        --say-problem-timeout="$(gettext 'The server took too long to answer.')"
        --say-problem-too-large="$(gettext 'The server sent more than the vault will take.')"
        --say-problem-not-allowed="$(gettext 'The vault would not go where the server pointed it.')"
        --say-problem-server-down="$(gettext 'The server is not answering right now. The vault goes on, and tries again later.')"
        --say-problem-rate-limited="$(gettext 'The server asks for fewer tries. Wait a while.')"
        --say-problem-server-refused="$(gettext 'The server refused the connection itself.')"
        --say-problem-server-said="$(gettext 'The server said:')"
        --say-problem-two-factor-unoffered="$(gettext 'This account asks for a second step the vault cannot do.')"
        --say-problem-kdf-unknown="$(gettext 'The server asked for a kind of key stretching the vault does not know.')"
        --say-problem-kdf-too-weak="$(gettext 'The server asks for far too little work to make the key. The vault will not log in.')"
        --say-problem-kdf-too-strong="$(gettext 'The server asks for more work than the vault will do.')"
        --say-problem-kdf-lowered="$(gettext 'The server now asks for less work to make the key than when this was connected. That is what a server would do to make a master password easier to guess, so nothing was sent. To accept it, turn sync off and connect again.')"
        --say-problem-salt-changed="$(gettext "The server gave another salt than the account's email. Something is wrong.")"
        --say-problem-unsupported="$(gettext 'This account logs in in a way the vault does not support (single sign-on, a key connector, or no master password).')"
        --say-problem-password-reset="$(gettext 'The account must change its master password first. Do that in its web vault.')"
        --say-problem-newer-encryption="$(gettext "This account uses a newer encryption, which the vault cannot read yet. Nothing was changed.")"
        --say-problem-cannot-open="$(gettext "The account's key did not open. The master password may be wrong.")"
        --say-problem-no-key="$(gettext 'The server sent no usable key for this account. Nothing was changed.')"
        --say-problem-keys-changed="$(gettext "The account's key changed on the server, as it does when the master password is changed elsewhere. Connect again to prove the new one.")"
        --say-problem-identity-changed="$(gettext 'Another account than the connected one answered.')"
        --say-problem-login-expired="$(gettext 'The login ran out. Connect again.')"
        --say-problem-client-version="$(gettext 'The server will not talk to this version of the vault.')"
        --say-problem-bad-response="$(gettext 'The server answered in a way the protocol does not allow.')"
        --say-problem-many-gone="$(n='{n}' eval_gettext 'Items have gone from the server, or been put in its trash, at once or over the last days: ${n}. If you removed them there, accept it with: ame vault sync now accept')"
        --say-problem-many-new="$(n='{n}' eval_gettext 'Items have come from the server at once or over the last days: ${n}. If you added them there, accept it with: ame vault sync now accept')"
        --say-problem-local-unreadable="$(n='{n}' eval_gettext 'Items of the vault did not read: ${n}. Nothing is sent to the server while that is so, since an item that is not there looks removed. Restore the vault from a backup, or remove the damaged items.')"
        --say-problem-not-kemlock="$(gettext "The server did not answer like a Kemlock Server.")"
        --say-problem-server-too-old="$(gettext "This Kemlock Server is too old for the vault: it lacks what signing in needs.")"
        --say-problem-domain-differs="$(gettext "The server is set up under another address than the one given, so it would refuse every request. Give it the address it was set up with.")"
        --say-problem-session-ended="$(gettext "The server ended this sign-in. Connect again.")"
        --say-problem-dpop-refused="$(gettext "The server refused the vault's proof of who is asking. Check this computer's clock, and that the address is the one the server is set up under.")"
        --say-problem-dpop-nonce="$(gettext "The server kept refusing the request's nonce. Try again later.")"
        --say-problem-sso-only="$(gettext "This account signs in with single sign-on, which the vault does not do.")"
        --say-problem-account-refused="$(gettext "The server refused this account: it may be disabled, or being deleted.")"
        --say-problem-wrong-password-or-server="$(gettext "The master password is wrong, or this is not the server the account was set up on.")"
        --say-problem-keys-invalid="$(gettext "The account's keys on the server do not check out. Nothing was kept.")"
        --say-problem-manifest-invalid="$(gettext "The server's signed list of items does not verify. Nothing was changed.")"
        --say-problem-manifest-rolled-back="$(gettext "The server's signed list of items is older than one the vault saw. A server giving an old copy back is what that is, so nothing was changed.")"
        --say-problem-item-missing="$(gettext "The server's signed list names an item that the server no longer has. Nothing was changed.")"
        --say-problem-item-rolled-back="$(gettext "The server gave back an older copy of an item than the vault knew. Nothing was changed.")"
        --say-problem-item-resurrected="$(gettext "An item that was deleted came back with no signed list naming it. Nothing was changed.")"
        --say-problem-items-unlisted="$(gettext "Items that no signed list names have waited for a day. If they are yours, accept them with: ame vault sync now accept")"
        --say-problem-files-bucket="$(gettext "This server keeps files in a storage bucket, which the vault does not use.")"
        --say-problem-second-step-refused="$(gettext "The second step was refused. The code may be wrong or already used.")"
        --say-problem-second-step-unavailable="$(gettext "The server would not start that second step. The account may not have it set up, or the service behind it may be down.")"
        --say-problem-key-request-refused="$(gettext "The server asked the security key to sign for another site than itself, so nothing was sent to the key.")"
        --say-problem-bad-answer="$(gettext "The server answered in a way the protocol does not allow.")"
        --say-problem-siblings="$(gettext "This vault was changed on two servers at once. Open it in the Kemlock app to settle it.")"
        --say-problem-kdf-weak-confirm="$(m='{m}' n='{n}' eval_gettext "This account's key is made with only \${m} MiB and \${n} passes, which is less than Kemlock's default.")"
        --say-problem-secret-key-invalid="$(gettext 'That is not a Secret Key. Check it against your Recovery Kit and type it again.')"
        --say-problem-move-secret-key-account="$(gettext 'This is a Klavidor account that uses a Secret Key, not an old Vaultwarden server. Nothing was sent.')"
        --say-problem-secret-key-needed="$(gettext "This vault has used a Secret Key for this account, so it is needed again. It's in your Recovery Kit or in Klavidor on another device. Run this again in a terminal and type it when asked. If the account no longer has one, add one in the web vault first.")"
        --say-problem-server-changed="$(gettext 'This server is not the one this vault signed in to before: its identity has changed, so the vault stopped. If you, or the person who runs it, set it up again, choose This server was set up again.')"
        --say-problem-sign-in-downgrade="$(gettext 'This server offers only an older sign-in than this vault used for this account. If it was just restored from a backup, choose Server was restored.')"
        --say-problem-wrong-password-pinned="$(gettext 'Wrong email or password. If your server was just restored from a backup, choose Server was restored.')"
        --say-problem-sign-in-keys-changed="$(gettext "The server's sign-in keys changed. Try again in a few minutes.")"
        --say-problem-device-proof-refused="$(gettext "The server refused this computer's second key. Connect to the server again to sign in with new keys.")"
        --say-problem-keys-older="$(gettext 'The server handed out older keys for this account than this vault has seen, so nothing was opened. Check with whoever runs the server.')"
        --say-problem-signature-required="$(gettext "The server takes only signed changes, and refused one of the vault's. Ask whoever runs the server.")"
        --say-problem-links-unreadable="$(gettext 'What the vault keeps of its sync did not read. Turn sync off and connect again.')"
    )
    case "${1:-}" in
        status)
            output=$(/usr/libexec/amethystora-vault-cli sync "$@" "${options[@]}") || vault_says $?
            while IFS=$'\t' read -r what a; do
                case "$what" in
                    note) [[ "$a" != legacy-removed ]] || { gettext "The old sync of this vault was removed. Every item is still here. To bring items over from an old Vaultwarden server, use: ame vault sync move ADDRESS"; echo; } ;;
                    connected) [[ "$a" == yes ]] || { gettext "No server is connected."; echo; } ;;
                    address) eval_gettext 'Server: ${a}'; echo ;;
                    email) eval_gettext 'Account: ${a}'; echo ;;
                    linked) eval_gettext 'Items linked with the server: ${a}'; echo ;;
                    running) [[ "$a" != yes ]] || { gettext "A sync is running now."; echo; } ;;
                    kind) what=${a%%$'\t'*}; how=${a#*$'\t'}
                        case "$what" in
                            passwords) what=$(gettext 'passwords') ;;
                            codes) what=$(gettext 'authenticator codes') ;;
                            backup-codes) what=$(gettext 'recovery codes') ;;
                            keys) what=$(gettext 'keys') ;;
                            certificates) what=$(gettext 'certificates') ;;
                            files) what=$(gettext 'protected files') ;;
                        esac
                        case "$how" in
                            on) eval_gettext "Sent: \${what}"; echo ;;
                            *) eval_gettext "Not sent: \${what}"; echo ;;
                        esac
                        ;;
                    last) when=$(date -d "@${a}" '+%Y-%m-%d %H:%M'); eval_gettext 'Last synced: ${when}'; echo ;;
                    problem) eval_gettext 'Stopped: ${a}'; echo ;;
                esac
            done <<<"$output"
            ;;
        now)
            code=0
            output=$(/usr/libexec/amethystora-vault-cli sync "$@" "${options[@]}") || code=$?
            while IFS=$'\t' read -r what a; do
                case "$what" in
                    sent) eval_gettext 'Sent to the server: ${a}'; echo ;;
                    received) eval_gettext 'Taken from the server: ${a}'; echo ;;
                    conflicts) [[ "$a" == 0 ]] || { eval_gettext 'Changed on both sides, both kept: ${a}'; echo; } ;;
                    refused)
                        case "$a" in
                            file-too-large) gettext "Not synced: an item is larger than the vault sends."; echo ;;
                            files-refused) gettext "Not synced: the server does not take files, or the account's room for them is spent. This item stays on this computer."; echo ;;
                            files-bucket) gettext "Not synced: this server keeps files in a storage bucket, which the vault never contacts. This item stays on this computer."; echo ;;
                            too-large) gettext "Not synced: an item is larger than the server takes for one item. It stays on this computer."; echo ;;
                            kind-changed) gettext "Not synced: the server holds an item as another kind of item than the vault does. The vault kept its own."; echo ;;
                            unreadable) gettext "Not synced: something in an item cannot be written the way the server holds it. It stays on this computer."; echo ;;
                            *) eval_gettext 'Not synced: ${a}'; echo ;;
                        esac
                        ;;
                esac
            done <<<"$output"
            [[ $code -eq 1 ]] && exit 1
            vault_says "$code"
            ;;
        move)
            code=0
            output=$(/usr/libexec/amethystora-vault-cli sync "$@" "${options[@]}") || code=$?
            while IFS=$'\t' read -r what a; do
                case "$what" in
                    added) eval_gettext 'Added to the vault: ${a}'; echo ;;
                    skipped) eval_gettext 'Already in the vault, skipped: ${a}'; echo ;;
                    full) eval_gettext 'Not added, the vault has no more room: ${a}'; echo ;;
                    left-alone) eval_gettext 'Left alone (cards, identities, notes, SSH keys, empty logins): ${a}'; echo ;;
                    organization) eval_gettext 'Items of an organization, left alone: ${a}'; echo ;;
                    trashed) eval_gettext "In the old server's trash, left alone: \${a}"; echo ;;
                    unreadable) eval_gettext 'Not read, so not added: ${a}'; echo ;;
                esac
            done <<<"$output"
            [[ $code -eq 1 ]] && exit 1
            vault_says "$code"
            ;;
        connect | off | choose | kind)
            code=0
            /usr/libexec/amethystora-vault-cli sync "$@" "${options[@]}" || code=$?
            [[ $code -eq 1 ]] && exit 1
            vault_says "$code"
            if [[ "$1" == off ]]; then gettext "Sync is off. The vault and the account keep what they have."; echo; fi
            ;;
        *)
            echo "usage: ame vault sync connect ADDRESS | move ADDRESS | now [accept] | status | off | kind KIND off|on | choose KIND ID on|off (KIND of kind is passwords, codes, backup-codes, keys, certificates or files)"
            exit 64
            ;;
    esac
