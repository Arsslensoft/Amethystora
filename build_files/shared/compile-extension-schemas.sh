#!/usr/bin/bash
# GNOME Shell's getSettings() reads an extension's own compiled schemas before the system's, and the overrides in
# /usr/share/glib-2.0/schemas never reach those: without this, every extension ran on its own defaults. So each one's
# schemas are compiled again with its sections of the image's overrides (zz0- and zz1-amethystora-modifications, and
# zz2-amethystora-dx on the developer image), strictly, so that a key it no longer has fails the build rather than being
# dropped without a word. Then the system's. For build-gnome-extensions.sh, and build-dx.sh after its own override.

set -euo pipefail

for schemas in /usr/share/gnome-shell/extensions/*/schemas; do
    # Some schema files spread a tag over several lines
    ids="$(cat "${schemas}"/*.gschema.xml | tr -s '[:space:]' ' ' | grep -oE '<schema [^>]*id="[^"]+"' |
        sed -E 's/.*id="([^"]+)".*/\1/' | tr '\n' ' ')"
    awk -v ids="${ids}" 'BEGIN { n = split(ids, list, " "); for (i = 1; i <= n; i++) own["[" list[i] "]"] = 1 }
        /^\[/ { keep = ($0 in own) } keep' \
        /usr/share/glib-2.0/schemas/zz[0-9]-amethystora-*.gschema.override \
        >"${schemas}/zz-amethystora-modifications.gschema.override"
    glib-compile-schemas --strict "${schemas}"
    rm "${schemas}/zz-amethystora-modifications.gschema.override"
done

rm -f /usr/share/glib-2.0/schemas/gschemas.compiled
glib-compile-schemas /usr/share/glib-2.0/schemas
