# shellcheck shell=bash
# Sourced by every suite (run.mjs runs each as root in the VM, beside this file). A suite says one line per
# check, as TAP does, and ends with `finish`:
#
#   ok - what held
#   not ok - what did not
#     indented lines after it say why
#   skip - what could not be checked here, and why
#
# `reboot_and_continue` asks run.mjs to reboot the VM and run the suite again with SUITE_PHASE one higher.

TEST_USER=tester
SUITE_PHASE="${SUITE_PHASE:-1}"
FAILED=0

ok() { echo "ok - $*"; }
not_ok() {
    echo "not ok - $1"
    shift
    [[ $# -eq 0 ]] || printf '%s\n' "$@" | head -n 40 | sed 's/^/  /'
    FAILED=1
}
skip() { echo "skip - $*"; }
# Whatever else a suite checks, it ends here: while it ran, nothing of ours threw in the shell, and no stylesheet left out
# a colour the shell asked for. Both can be invisible on the screen, and no suite's own check has to think of them. A suite
# that makes the shell fail on purpose says SHELL_FAULTS_EXPECTED=1 first. An error, or a disposed object reached, counts
# when its stack passes through our files, and is said with the first of our frames on it
SUITE_BEGAN="$(date '+%Y-%m-%d %H:%M:%S')"
shell_faults() {
    journalctl -b --since "${SUITE_BEGAN}" _COMM=gnome-shell --no-pager -o cat 2>/dev/null |
        awk 'function flush() { if (block ~ /amethystora-|Gjs_[A-Za-z_]*Amethystora/) print (ours ? head " | " ours : block); block = ours = "" }
            /JS ERROR|has been already disposed/ { flush(); block = $0; head = substr($0, 1, 110)
                gsub(/ \(0x[0-9a-f]+\)/, "", head); next }
            block && (/@(resource|file):\/\// || /^(== Stack trace|#[0-9]+ )/) { block = block " | " $0
                if (!ours && /amethystora-/) { ours = $0; gsub(/^#[0-9]+ +[0-9a-f]+ [a-z] +| \([0-9a-f]+ @ [0-9]+\)/, "", ours) }
                next }
            block { flush() }
            /Did not find color property/ { print }
            /Amethystora UI: .*(failed|threw|did not (start|stop cleanly))/ { print }
            END { flush() }' | sort | uniq -c | sort -rn | head -n 15
}
finish() {
    local faults
    if [[ -z "${SHELL_FAULTS_EXPECTED:-}" ]]; then
        faults="$(shell_faults)"
        [[ -z "${faults}" ]] || not_ok "the shell logged faults of ours while this suite ran" "${faults}"
    fi
    exit "${FAILED}"
}
reboot_and_continue() { exit 100; }
# The next phase in this same boot, for what outlasts one phase's 30 minutes
continue_phase() { exit 101; }
# usb_next JSON: before that next phase, USB devices plugged out and then in, as a person would, by name
# (run.mjs's USB_DEVICES: stick, stick2, keyboard, serial, nic): {"unplug": ["stick"], "plug": ["stick", "keyboard"]}
usb_next() {
    install -d -m 0700 /var/lib/vmlab-tests
    printf '%s\n' "$1" >/var/lib/vmlab-tests/usb.json
}
# screen_next: before that next phase, the screen as QEMU scans it out, which the next phase finds in
# /var/lib/vmlab-tests/screen.png (run.mjs): what a person sees, not what the shell paints for a screenshot
screen_next() {
    install -d -m 0700 /var/lib/vmlab-tests
    rm -f /var/lib/vmlab-tests/screen.png
    : >/var/lib/vmlab-tests/screen-next
}
# next_boot JSON: the restart reboot_and_continue asks for is a power cycle, the machine started again with what
# JSON says (run.mjs): {"absent": [N]} leaves SPARE-N unplugged, {"faulty": {"N": [sector, ...]}} gives SPARE-N
# sectors that fail every read, {"system_absent": true} leaves the VM's own disk unplugged, {"credentials":
# {"cryptsetup.passphrase": null}} leaves a credential out, {"menu_last": true} chooses the boot menu's last entry
# (End, Enter) as it shows, {"menu_edit": true} presses e on its default entry and then starts it, the next phase
# finding in VMLAB_MENU_EDIT what GRUB did (asked for a user, opened its editor, or nothing),
# {"type_passphrase": true} has the disk's passphrase
# typed at its prompt, which the next phase finds counted in VMLAB_PROMPTS. A later plain restart keeps the
# machine as that start left it. {"itself": true} is no power cycle: run.mjs restarts nothing and waits for the
# restart the phase left to happen after it, a soft reboot too; {"powers_off": true} waits for the machine to
# power itself off, then starts it (USB devices a usb_next asked to unplug are unplugged first, for a power off that pulling one makes).
next_boot() {
    install -d -m 0700 /var/lib/vmlab-tests
    printf '%s\n' "$1" >/var/lib/vmlab-tests/next-boot.json
}

# check WHAT COMMAND...: ok when the command succeeds, not ok with the end of its output when it does not
check() {
    local what="$1" out
    shift
    if out="$("$@" 2>&1)"; then ok "${what}"; else not_ok "${what}" "$(tail -n 20 <<<"${out}")"; fi
}

# wait_for SECONDS COMMAND...: until the command succeeds, or false after SECONDS
wait_for() {
    local deadline=$((SECONDS + $1))
    shift
    until "$@" >/dev/null 2>&1; do
        ((SECONDS < deadline)) || return 1
        sleep 2
    done
}

# The test account's login shell, and its graphical session as its own terminal would be: the account on its
# user manager's bus (systemctl -M and systemd-run --machine lose their connection when a system service
# starts them)
as_user() { runuser -l "${TEST_USER}" -c "$*"; }
user_bus() {
    local uid
    uid="$(id -u "${TEST_USER}")"
    runuser -u "${TEST_USER}" -- env XDG_RUNTIME_DIR="/run/user/${uid}" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${uid}/bus" "$@"
}
user_systemctl() { user_bus systemctl --user "$@"; }
# in_terminal SECONDS [EXPECT SEND]... -- COMMAND...: COMMAND on a terminal of its own, for what asks a person;
# each EXPECT (a Python regular expression) waited for, then SEND typed (term.py)
in_terminal() { python3 "$(dirname "${BASH_SOURCE[0]}")/term.py" "$@"; }
in_session() { user_bus systemd-run --user --pipe --wait --quiet --collect -- /usr/bin/bash -lc "$*"; }
# security_on KEY...: the security watcher (WATCHER), the audit log (AUDIT_LOG), the virus scanner (VIRUS_SCAN, to
# weekly) and the settings audit (SETTINGS_AUDIT) ship off. A suite that needs one turns it on first, as
# `ame security settings` does: the helper sets it and each unit the setting names is restarted. It stays on after
# the suite. False when a key needs a restart to apply (the audit log's rules load at boot): the suite then
# restarts (reboot_and_continue) before it relies on it.
security_on() {
    local config=/usr/libexec/amethystora-security-config key value step restart=false
    for key in "$@"; do
        value=on
        [[ "${key}" == VIRUS_SCAN ]] && value=weekly
        "${config}" --is "${key}" "${value}" && continue
        if ! "${config}" set "${key}" "${value}" >/dev/null 2>&1; then
            not_ok "${key} could not be turned on"
            continue
        fi
        for step in $("${config}" --list --json | jq -r --arg key "${key}" '.settings[] | select(.key == $key) | .applies[]'); do
            case "${step}" in
                reload) systemctl daemon-reload >/dev/null 2>&1 || true ;;
                restart:*) systemctl restart "${step#restart:}" >/dev/null 2>&1 || true ;;
                reboot) restart=true ;;
            esac
        done
    done
    [[ "${restart}" == false ]]
}
has_session() { [[ "$(loginctl show-user "${TEST_USER}" -p State --value 2>/dev/null)" == active ]]; }

# Whether the home folders are a btrfs subvolume of their own, as the installer makes them and the hourly
# snapshots need: the root of a subvolume is always inode 256
home_subvolume() { [[ "$(stat -f -c %T /var/home)" == btrfs && "$(stat -c %i /var/home)" == 256 ]]; }
# What `bootc install to-disk` leaves out: the subvolume "home" at the top of the system's btrfs, mounted on
# /var/home as Anaconda writes it, with what is there now copied in while nobody is signed in. It takes
# effect at the next boot (reboot_and_continue).
make_home_subvolume() {
    local device uuid
    device="$(findmnt -no SOURCE -T /var/home | sed 's/\[.*//')"
    uuid="$(blkid -s UUID -o value "${device}")"
    systemctl stop gdm
    loginctl terminate-user "${TEST_USER}" 2>/dev/null
    wait_for 60 sh -c "! pgrep -u ${TEST_USER} >/dev/null"
    mkdir -p /run/vmlab-top
    mount -o subvolid=5 "${device}" /run/vmlab-top
    [[ -d /run/vmlab-top/home ]] || btrfs subvolume create /run/vmlab-top/home >/dev/null
    chown --reference=/var/home /run/vmlab-top/home
    chmod --reference=/var/home /run/vmlab-top/home
    chcon --reference=/var/home /run/vmlab-top/home
    cp -a --reflink=auto /var/home/. /run/vmlab-top/home/
    umount /run/vmlab-top
    grep -qs ' /var/home btrfs ' /etc/fstab || echo "UUID=${uuid} /var/home btrfs subvol=home,compress=zstd:1 0 0" >>/etc/fstab
}

# The core dumps since a time `date '+%F %T'` gave, of what MATCHES says (COREDUMP_UID=1000), after giving
# systemd-coredump a moment to file them
crashes_since() {
    sleep 10
    coredumpctl list --since "$1" --no-legend --no-pager "${@:2}" 2>/dev/null
}

# The lab's account signs in by GDM's automatic login, which leaves the login keyring locked (gnome-keyring's on Fedora
# 44 too, after any start that was not a restore of a signed-in VM): the first Flatpak to ask the Secret portal then
# brings up GNOME Shell's unlock dialog, which takes every click until it is answered. A suite unlocks it once a boot
# with the account's password, as pam_oo7 or pam_gnome_keyring does at a password login, through gnome-keyring's own
# interface, which oo7 keeps and which asks nothing (while no dialog is up: one waiting holds the call until it is
# answered); 91-clipboard.sh handles the keyring itself
unlock_login_keyring() {
    user_bus python3 - "${TEST_USER}" <<'PY' >/dev/null 2>&1
import sys
from gi.repository import Gio, GLib

bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
SERVICE = "/org/freedesktop/secrets"


def call(interface, method, args, reply=None):
    return bus.call_sync("org.freedesktop.secrets", SERVICE, interface, method, args,
                         GLib.VariantType(reply) if reply else None, Gio.DBusCallFlags.NONE, -1, None)


session = call("org.freedesktop.Secret.Service", "OpenSession",
               GLib.Variant("(sv)", ("plain", GLib.Variant("s", ""))), "(vo)").unpack()[1]
keyring = call("org.freedesktop.Secret.Service", "ReadAlias", GLib.Variant("(s)", ("default",)), "(o)").unpack()[0]
if keyring != "/":
    call("org.gnome.keyring.InternalUnsupportedGuiltRiddenInterface", "UnlockWithMasterPassword",
         GLib.Variant("(o(oayays))", (keyring, (session, b"", sys.argv[1].encode(), "text/plain"))))
PY
}
if [[ "$(basename "$0")" != 91-clipboard.sh && ! -e /run/vmlab-keyring ]] && rpm -q oo7-daemon gnome-keyring 2>/dev/null | grep -qv 'not installed' &&
    has_session; then
    unlock_login_keyring && touch /run/vmlab-keyring
fi
