#!/usr/bin/bash
# What the image's backup-excludes leaves out of a home, for 20-tests.sh and CI: the games and not their saves
# (Steam's, Heroic's and Lutris's), read out of a restic snapshot of a planted tree, and that an account's old
# copy of the list is brought up to it. Run with nothing changed outside a temporary folder.
#
#   test-backup-excludes.sh [EXCLUDE-LIST [amethystora-backup-exclude]]
set -euo pipefail

LIST="${1:-/usr/share/amethystora/backup-excludes}"
EXCLUDE="${2:-/usr/libexec/amethystora-backup-exclude}"
T="$(realpath "$(mktemp -d)")"
trap 'rm -rf "${T}"' EXIT
fail() { echo "test-backup-excludes: $*" >&2; exit 1; }

export HOME="${T}/home" RESTIC_PASSWORD=test RESTIC_REPOSITORY="${T}/repo" RESTIC_CACHE_DIR="${T}/cache"
unset XDG_CONFIG_HOME
plant() { mkdir -p "$(dirname "${HOME}/$1")" && echo x >"${HOME}/$1"; }

KEPT=() LEFT=()
keep() { plant "$1"; KEPT+=("$1"); }
leave() { plant "$1"; LEFT+=("$1"); }
for steam in .local/share/Steam .var/app/com.valvesoftware.Steam/.local/share/Steam; do
    keep "${steam}/userdata/12/440/remote/save.sav"
    keep "${steam}/steamapps/compatdata/440/pfx/drive_c/users/steamuser/AppData/Local/g/save.dat"
    leave "${steam}/steamapps/common/Game/big.bin"
    leave "${steam}/steamapps/compatdata/440/pfx/drive_c/windows/system32/a.dll"
    leave "${steam}/steamapps/compatdata/440/pfx/system.reg"
    leave "${steam}/steamapps/compatdata/440/version"
    leave "${steam}/config/config.vdf"
    leave "${steam}/ubuntu12_32/steam"
done
leave .steam/steam.pid
# Lutris, its own prefix and a Proton one
keep Games/witcher/drive_c/users/u/Documents/save.sav
leave "Games/witcher/drive_c/Program Files/g/big.bin"
leave Games/witcher/game.exe
keep Games/umu/pfx/drive_c/users/u/save.sav
leave Games/umu/pfx/drive_c/windows/a.dll
# Heroic, each of the places it makes a prefix
leave Games/Heroic/SomeGame/big.pak
for prefix in Games/Heroic/Prefixes/g1 Games/Heroic/Prefixes/g2/pfx Games/Heroic/Prefixes/default/g3 Games/Heroic/Prefixes/default/g4/pfx; do
    keep "${prefix}/drive_c/users/u/save.sav"
    leave "${prefix}/drive_c/windows/a.dll"
done
# Nobody else's folder of that name, and a file lying in ~/Games itself
keep Documents/Games/project/src/main.c
keep Games/notes.txt
keep Documents/notes.txt
leave .cache/x

restic init --quiet >/dev/null
restic backup --quiet --exclude-file="${LIST}" "${HOME}" >/dev/null
SNAPSHOT="$(restic ls latest)"
for path in "${KEPT[@]}"; do
    grep -qxF -- "${HOME}/${path}" <<<"${SNAPSHOT}" || fail "not in the backup: ${path}"
done
for path in "${LEFT[@]}"; do
    if grep -qxF -- "${HOME}/${path}" <<<"${SNAPSHOT}"; then fail "in the backup: ${path}"; fi
done

# --- An account's list, copied from an image before -------------------------------------------------------
OWN="${HOME}/.config/amethystora/backup-excludes"
mkdir -p "${OWN%/*}"
printf '%s\n' '# Build output and mounted remote filesystems' '**/.steam' '**/.local/share/Steam' '**/.gvfs' \
    "${HOME}/VMs" >"${OWN}"
AMETHYSTORA_BACKUP_EXCLUDES_SHIPPED="${LIST}" "${EXCLUDE}" upgrade >/dev/null || fail "the upgrade of an old list failed"
grep -qxF '**/.local/share/Steam' "${OWN}" && fail "an old list still leaves out all of Steam"
grep -qxF '!**/.local/share/Steam/userdata' "${OWN}" || fail "an old list was not given the saves"
grep -qxF "${HOME}/VMs" "${OWN}" && grep -qxF '**/.steam' "${OWN}" && grep -qxF '**/.gvfs' "${OWN}" ||
    fail "the upgrade lost a line of the account's"
before="$(sha256sum "${OWN}")"
AMETHYSTORA_BACKUP_EXCLUDES_SHIPPED="${LIST}" "${EXCLUDE}" upgrade >/dev/null
[[ "$(sha256sum "${OWN}")" == "${before}" ]] || fail "the upgrade changed an upgraded list again"
# The snapshot of it keeps the saves
restic backup --quiet --exclude-file="${OWN}" "${HOME}" >/dev/null
grep -qxF -- "${HOME}/.local/share/Steam/userdata/12/440/remote/save.sav" <<<"$(restic ls latest)" ||
    fail "the upgraded list leaves a save out"
# A line the account put there itself, away from the image's neighbours, is its own
printf '%s\n' '**/.local/share/Steam' '**/node_modules' >"${OWN}"
AMETHYSTORA_BACKUP_EXCLUDES_SHIPPED="${LIST}" "${EXCLUDE}" upgrade >/dev/null
[[ "$(cat "${OWN}")" == $'**/.local/share/Steam\n**/node_modules' ]] || fail "the upgrade changed a line the account wrote"

echo "test-backup-excludes: game saves are backed up, game files are not"
