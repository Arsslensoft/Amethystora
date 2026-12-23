#!/usr/bin/bash
#
# Files' scripts menu on the developer image: Check this download, which checks the files picked against the checksum and
# signature beside them (/usr/libexec/amethystora-verify), in a terminal. A file of its own, so that an account that moves
# to the developer image gets the entry. As in 24-files-menu.sh: only a file carrying the marker is ever written over, and
# an entry the person deleted does not come back.

source /usr/lib/amethystora/setup-services/libsetup.sh

version-script files-menu-verify user 1 || exit 0

set -uo pipefail

export TEXTDOMAIN=amethystora
# shellcheck source=/dev/null
source gettext.sh

SCRIPTS="${XDG_DATA_HOME:-${HOME}/.local/share}/nautilus/scripts"
MARK='# amethystora-files-menu 1. Written by the image (user-setup.hooks.d/25-verify-download.sh); delete it to remove the entry.'

# Translators: an entry of Files' Scripts menu, which checks each download picked against its checksum and signature
name="$(gettext "Check this download" | tr -d '/\n')"
[[ -n "${name}" && "${name}" != .* ]] || name="Check this download"

mkdir -p -- "${SCRIPTS%/*/*}" || exit 0
for folder in "${SCRIPTS%/*}" "${SCRIPTS}"; do
    [[ -d "${folder}" ]] || mkdir -m 0700 -- "${folder}" || exit 0
done

path="${SCRIPTS}/${name}"
# A file or a link of the person's own under that name stays
if [[ -e "${path}" || -L "${path}" ]]; then
    [[ -f "${path}" && ! -L "${path}" && "$(sed -n 2p "${path}")" == "# amethystora-files-menu "* ]] || exit 0
fi
temporary="$(mktemp "${SCRIPTS}/.files-menu.XXXXXX")" || exit 0
# Each name made absolute, since the terminal does not start in the folder Files shows
{
    printf '#!/bin/sh\n%s\n' "${MARK}"
    printf '%s\n' '[ $# -gt 0 ] || exit 0'
    printf '%s\n' 'for f in "$@"; do set -- "$@" "$(realpath -s -- "$f")"; shift; done'
    printf '%s\n' 'exec /usr/libexec/amethystora-in-terminal /usr/libexec/amethystora-verify --fetch-key -- "$@"'
} >"${temporary}"
if ! chmod 0755 "${temporary}" || ! mv -f -- "${temporary}" "${path}"; then
    rm -f -- "${temporary}"
fi
exit 0
