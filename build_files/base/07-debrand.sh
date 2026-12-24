#!/usr/bin/bash

echo "::group:: ===$(basename "$0")==="

set -eoux pipefail

# Rename everything the upstream layers (the ublue-os base image, ublue-os/brew and the ublue COPR
# packages) ship as Universal Blue to Amethystora: paths, commands, services, settings and text.
# Amethystora's own files in system_files already use the final names and win over upstream ones. The packages
# layers read every file of the packages once (Amethystora-Layers' own debrand.py): this reads only what came after them,
# system_files and brew's files among it, though it renames and retargets every name. Their stamp says which rules they
# went by: when this repository's have changed since, every file is read again, and the image is right either way
stamp=/usr/lib/amethystora-build/debranded
if [[ "$(cat "${stamp}")" == "$(sha256sum </ctx/build_files/shared/debrand.py | cut -d' ' -f1)" ]]; then
    python3 /ctx/build_files/shared/debrand.py --newer "${stamp}"
else
    # Slower, not wrong: the two copies are meant to be the same file
    echo "::warning::debrand.py differs from Amethystora-Layers' copy: every file is read again. Make the two the same"
    python3 /ctx/build_files/shared/debrand.py
fi

# Rebuild the compiled settings and caches from the renamed sources
glib-compile-schemas /usr/share/glib-2.0/schemas
if command -v dconf >/dev/null; then
    dconf update
fi
if command -v gtk-update-icon-cache >/dev/null; then
    gtk-update-icon-cache -f /usr/share/icons/hicolor
fi

echo "::endgroup::"
