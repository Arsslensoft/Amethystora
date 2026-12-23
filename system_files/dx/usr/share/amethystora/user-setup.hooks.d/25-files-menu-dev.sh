#!/usr/bin/bash
#
# Files' scripts menu on the developer image: Check this download (the files picked against the checksum and signature beside
# them, in a terminal), Open in its container (the folder picked, in the devcontainer its files describe; what it would run is
# shown and asked first) and What would this run? (what the folder picked would run by itself, without running any of it).
# A hook of its own, so that an account that moves to the developer image gets the entries. As in 24-files-menu.sh: only a file
# carrying the marker is ever written over, and an entry the person deleted does not come back.

source /usr/lib/amethystora/setup-services/libsetup.sh

version-script files-menu-dev user 1 || exit 0

set -uo pipefail

export TEXTDOMAIN=amethystora
# shellcheck source=/dev/null
source gettext.sh

SCRIPTS="${XDG_DATA_HOME:-${HOME}/.local/share}/nautilus/scripts"
MARK='# amethystora-files-menu 1. Written by the image (user-setup.hooks.d/25-files-menu-dev.sh); delete it to remove the entry.'

mkdir -p -- "${SCRIPTS%/*/*}" || exit 0
for folder in "${SCRIPTS%/*}" "${SCRIPTS}"; do
    [[ -d "${folder}" ]] || mkdir -m 0700 -- "${folder}" || exit 0
done

# Writes one entry, its lines from standard input. A file or a link of the person's own under that name stays
entry() { # TRANSLATED ENGLISH
    local name path temporary
    name="$(printf '%s' "$1" | tr -d '/\n')"
    [[ -n "${name}" && "${name}" != .* ]] || name="$2"
    path="${SCRIPTS}/${name}"
    if [[ -e "${path}" || -L "${path}" ]]; then
        [[ -f "${path}" && ! -L "${path}" && "$(sed -n 2p "${path}")" == "# amethystora-files-menu "* ]] || return 0
    fi
    temporary="$(mktemp "${SCRIPTS}/.files-menu.XXXXXX")" || return 0
    {
        printf '#!/bin/sh\n%s\n' "${MARK}"
        cat
    } >"${temporary}"
    if ! chmod 0755 "${temporary}" || ! mv -f -- "${temporary}" "${path}"; then
        rm -f -- "${temporary}"
    fi
}

# Each name made absolute, since the terminal does not start in the folder Files shows
# Translators: an entry of Files' Scripts menu, which checks each download picked against its checksum and signature
entry "$(gettext "Check this download")" "Check this download" <<'END'
[ $# -gt 0 ] || exit 0
for f in "$@"; do set -- "$@" "$(realpath -s -- "$f")"; shift; done
exec /usr/libexec/amethystora-in-terminal /usr/libexec/amethystora-verify --fetch-key -- "$@"
END

# Translators: an entry of Files' Scripts menu (developer image), which starts the dev container a folder describes and opens a terminal in it
entry "$(gettext "Open in its container")" "Open in its container" <<'END'
exec /usr/libexec/amethystora-dev-container-open -- "$@"
END

# Translators: an entry of Files' Scripts menu (developer image), which lists what the folder picked would run by itself,
# without running any of it
entry "$(gettext "What would this run?")" "What would this run?" <<'END'
exec /usr/libexec/amethystora-sec-inspect files -- "$@"
END
exit 0
