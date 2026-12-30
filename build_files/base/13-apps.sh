#!/usr/bin/bash

echo "::group:: ===$(basename "$0")==="

set -eoux pipefail

# The Amethystora apps: the Manual (Super+F1), Security, Updates, Notes, Logs, Backups, Control, Phone, the Shelf
# (a window the desktop opens while something is put down on it, round 4's R4-08) and Trim (R6-19), and the Vault (see below). They are
# one program, written in Rust with GTK 4 and libadwaita, which https://github.com/Arsslensoft/Amethystora-Apps built
# on this same base (the layer image-versions.yml pins, mounted at /apps-stage), and which picks the app by the name it is started as: each app's own path is a hard
# link to it, so that /usr/bin/amethystora-<app>, the process names and the launchers stay as they were.
# What else the apps need is in system_files already: each app's translations in
# /usr/lib/amethystora-<app>/resources/app/locale, where Weblate writes them (CONTRIBUTING.md), the manual's
# pages in /usr/share/amethystora/manual, and the launchers.
#
#   - Quicksand, the face of the Amethystora wordmark, which the windows draw it in. The image has no system
#     copy of it; the Containerfile brings branding/fonts into the build context.
#   - The licences of the Rust crates built into the program, beside the list of them (CRATES).

APPS_DIR=/usr/lib/amethystora-apps
LICENSE_DIR=/usr/share/licenses/amethystora-apps

install -Dpm0755 /apps-stage/out/amethystora-apps "${APPS_DIR}/amethystora-apps"
for app in manual security update notes logs backups control phone shelf trim help vault phone-setup; do
    install -d "/usr/lib/amethystora-${app}"
    ln -f "${APPS_DIR}/amethystora-apps" "/usr/lib/amethystora-${app}/amethystora-${app}"
done

# The file-watch sensor is a binary of its own (no GTK), not one of the windowed apps: it loads a BPF object
# and writes audit records for the security watcher (plans/done/PLAN-audit-cost.md). Its BPF object is
# Amethystora's own code, dual-licensed so it may use the kernel's GPL-only BPF helpers; the Rust crates
# built into it are listed with the apps' in ${LICENSE_DIR}/crates.
install -Dpm0755 /apps-stage/out/amethystora-sensor /usr/libexec/amethystora-sensor
install -Dpm0755 /apps-stage/out/amethystora-net-guard /usr/libexec/amethystora-net-guard
# What answers for the names `ame security anti-fingerprint` blocks. The layer image-versions.yml pins may be older than the program:
# the unit is then skipped, and the switch says that trackers are not blocked
if [[ -e /apps-stage/out/amethystora-dns-block ]]; then
    install -Dpm0755 /apps-stage/out/amethystora-dns-block /usr/libexec/amethystora-dns-block
else
    echo "::warning::The apps layer has no amethystora-dns-block yet: this image blocks no trackers"
fi
install -Dpm0644 /apps-stage/apps/sensor/src/bpf/COPYING /usr/share/licenses/amethystora-sensor/COPYING

# Ask before connect's daemon (amethystora-outbound.service), off until CONNECT_ASK is watch or ask: no GTK, its
# crates listed with the apps'
install -Dpm0755 /apps-stage/out/amethystora-outbound /usr/libexec/amethystora-outbound

# The AI agent's tools (no GTK either): the MCP server the launcher gives each agent, and the model its search
# ranks by meaning with, as downloaded and checked in the apps stage. The index itself is written once every
# name in the image is final (build-agent-index.sh). Off costs nothing: nothing here runs until an agent the
# user started starts it.
install -Dpm0755 /apps-stage/out/amethystora-agent-tools /usr/libexec/amethystora-agent-tools
# The helper that runs the agent's root commands, started with pkexec only (org.amethystora.agent.policy)
install -Dpm0755 /apps-stage/out/amethystora-agent-root /usr/libexec/amethystora-agent-root

# What Amethystora Clipboard, the GNOME Shell extension, seals its history with: a filter from stdin to stdout
# with no GTK, the key and the data never on its command line
install -Dpm0755 /apps-stage/out/amethystora-clipboard-seal /usr/libexec/amethystora-clipboard-seal

# The phone link's program (no GTK either), started by the user unit amethystora-connect.service, which nothing
# enables for anyone: `ame desktop phone on` does. The window it is paired and used from is amethystora-phone.
install -Dpm0755 /apps-stage/out/amethystora-connect /usr/libexec/amethystora-connect

# The freeze guard (`ame system freeze-guard`), a user service of every account (17-cleanup.sh): what keeps the desktop answering
# when a program takes all of the memory, and what the rescue key, Ctrl+Alt+Shift+Esc, asks
install -Dpm0755 /apps-stage/out/amethystora-freeze-guard /usr/libexec/amethystora-freeze-guard

# Move to this computer (R7-25, `ame system move`): the two ends of a move over a network named home, run in a terminal and gone with the move
install -Dpm0755 /apps-stage/out/amethystora-move /usr/libexec/amethystora-move

# The plugin system (plans/done/PLAN-plugins.md): the host, a user service nobody has enabled (amethystora-plugin-host.service) that
# runs each plugin in a sandbox; the root helper, started only through pkexec (org.amethystora.plugins.policy), the one writer of
# /var/lib/amethystora/plugins; and the sandbox's seccomp filter, which Amethystora-Apps' build wrote with libseccomp
install -Dpm0755 /apps-stage/out/amethystora-plugin-host /usr/libexec/amethystora-plugin-host
install -Dpm0755 /apps-stage/out/amethystora-plugin-root /usr/libexec/amethystora-plugin-root
install -Dpm0644 /apps-stage/out/seccomp.bpf /usr/share/amethystora/plugins/seccomp.bpf
# An AI agent's sandbox's filter (plans/done/PLAN-agent-sandbox.md), which amethystora-agent-tools hands bubblewrap
install -Dpm0644 /apps-stage/out/agent-sandbox.bpf /usr/share/amethystora/agent-sandbox.bpf

# Amethystora Vault (plans/done/PLAN-vault.md; the window is the app above). The service holds the keys, started by
# amethystora-vault.socket as its own user; the command line is what `ame vault` runs; the work child is the only one of
# them that loads libcrypto (keys and certificates), one job at a time; the PKCS#11 module is what pdfsig loads to sign through
# the service (the key never leaves it); and the network service is the only thing sync reaches a server through (a user of its own, no key, no state).
for program in service cli work net; do
    install -Dpm0755 "/apps-stage/out/amethystora-vault-${program}" "/usr/libexec/amethystora-vault-${program}"
done
install -Dpm0755 /apps-stage/out/libamethystora_vault_pkcs11.so /usr/lib64/amethystora-vault/libamethystora_vault_pkcs11.so
# The glass's paint in native code, which Amethystora UI loads through its typelib (modules/glass/native.js); the typelib
# names the library by this path
install -Dpm0755 /apps-stage/out/libamethystora_glass.so /usr/lib64/amethystora/libamethystora_glass.so
install -Dpm0644 /apps-stage/out/AmethystoraGlass-1.typelib /usr/lib64/girepository-1.0/AmethystoraGlass-1.typelib
# polkit's prompt takes the fingerprint, a security key or the password at the same time: the PAM module that
# etc/pam.d/polkit-1 names, and etc/pam.d/gdm-password-auth-substack for the password before the key at the login and
# lock screens, beside the system's own modules (AGENTS.md, Logins)
install -Dpm0755 /apps-stage/out/pam_amethystora_any.so /usr/lib64/security/pam_amethystora_any.so
# What git and docker look for on their PATH, under the names they look for, to have a login from the vault (ame vault helpers)
install -Dpm0755 /apps-stage/out/git-credential-amethystora /usr/bin/git-credential-amethystora
install -Dpm0755 /apps-stage/out/docker-credential-amethystora /usr/bin/docker-credential-amethystora
install -d /usr/share/amethystora/agents/knowledge/model
install -pm0644 -t /usr/share/amethystora/agents/knowledge/model /apps-stage/out/model/*

# The safe room (ame security safe-room): the service that opens one, what clears its memory afterwards, the layout its compositor loads,
# and its window, one of the apps. Its account is made here, with a number of its own that moves nobody else's. The layer
# image-versions.yml pins may be older than all this: the socket is then skipped and the launcher says so.
systemd-sysusers /usr/lib/sysusers.d/amethystora-safe-room.conf
if [[ -e /apps-stage/out/amethystora-safe-room-service ]]; then
    install -Dpm0755 /apps-stage/out/amethystora-safe-room-service /usr/libexec/amethystora-safe-room-service
    install -Dpm0755 /apps-stage/out/amethystora-safe-room-clear /usr/libexec/amethystora-safe-room-clear
    install -Dpm0755 /apps-stage/out/libamethystora_safe_room.so /usr/lib64/amethystora/libamethystora_safe_room.so
    install -d /usr/lib/amethystora-safe-room
    ln -f "${APPS_DIR}/amethystora-apps" /usr/lib/amethystora-safe-room/amethystora-safe-room
else
    echo "::warning::The apps layer has no amethystora-safe-room-service yet: this image opens no safe room"
    rm -f /usr/share/applications/amethystora-safe-room.desktop
fi

install -Dpm0644 /ctx/branding/fonts/QuicksandVariable.ttf "${APPS_DIR}/fonts/QuicksandVariable.ttf"
install -Dpm0644 /ctx/branding/fonts/Quicksand-OFL.txt "${LICENSE_DIR}/Quicksand-OFL.txt"
install -d "${LICENSE_DIR}/crates"
cp -a /apps-stage/out/licenses/. "${LICENSE_DIR}/crates/"

# The apps' launchers in the languages the apps are translated into: their names, what they are and what
# to find them by, from the same catalogs as the windows' own words
python3 /ctx/build_files/shared/translate-desktop.py /

echo "::endgroup::"
