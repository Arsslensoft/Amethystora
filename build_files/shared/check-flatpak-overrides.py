#!/usr/bin/python3
"""Flatpak overrides that a new account is given must not let an app write where programs start from: a launcher there takes the
place of the system's of the same name, and runs outside the sandbox (audit 2026-12-26, H-5).

    python3 check-flatpak-overrides.py FOLDER

It tries itself on samples first, as Flatpak 1.18 reads them, so that a check that sees nothing does not pass."""

import os
import sys

# Writable, with all above and below them. The list of `autostart` in amethystora-app-permissions, and the folders that hold it
STARTS = (".local/share/applications", ".local/share/systemd", ".local/share/dbus-1", ".local/share/nautilus", ".local/share/flatpak",
          ".local/bin", "bin", ".config/autostart", ".config/systemd", ".config/environment.d", ".config/kitty", ".config/fish",
          ".bashrc", ".bashrc.d", ".bash_profile", ".bash_login", ".profile", ".zshrc", ".zshenv", ".zprofile",
          ".config/zsh", ".config/git", ".gitconfig", ".ssh", ".local/share/gnome-shell", ".local/share/amethystora", ".config/amethystora", ".claude",
          ".codex", ".gemini", ".cursor", ".copilot")
WHOLE = ("home", "host", "host-root", "/", "/home", "/var", "/var/home", "/root", "/sysroot", "/run", "/run/host")


def writable(text):
    """The entries of a file's filesystems that let an app write where programs start from."""
    found = []
    for line in text.splitlines():
        key, equals, value = line.partition("=")
        # Flatpak's own name on the session bus starts any program outside the sandbox
        if equals and key.strip() in ("org.freedesktop.Flatpak", "org.freedesktop.*") and value.strip() in ("talk", "own"):
            found.append(line.strip())
        if not equals or key.strip() != "filesystems":
            continue
        for entry in (part.strip() for part in value.split(";")):
            if not entry or entry.startswith("!"):
                continue
            path, _, mode = entry.rpartition(":") if entry.endswith((":ro", ":rw", ":create")) else (entry, "", "")
            if mode == "ro":
                continue
            # normpath keeps two slashes at the start
            path = os.path.normpath(path)
            path = "/" + path.lstrip("/") if path.startswith("/") else path
            for short, place in (("xdg-config", "~/.config"), ("xdg-data", "~/.local/share"), ("home", "~")):
                if path == short or path.startswith(short + "/"):
                    path = place + path[len(short):]
            if path in WHOLE or path == "~" or path.startswith(("/home/", "/var/home/", "/root/", "/var/roothome", "/sysroot/", "/run/host/")):
                found.append(entry)
            elif path.startswith("~/"):
                below = path[2:]
                if any(below == start or start.startswith(below + "/") or below.startswith(start + "/") for start in STARTS):
                    found.append(entry)
    return found


BAD = ("home", "host", "host-root", "/", "/var/home", "/home/x", "~", "~/", "~/.config", "xdg-data", "xdg-config:rw", "~/.local/share/applications",
       "xdg-data/applications:create", "~/.local/share/applications/x", "~/.local", "xdg-config/systemd/user", "~/.bashrc", "home/.config",
       "//var//home", "/root", "/sysroot", "/run/host/home", "~/.ssh", "~/.gitconfig", "xdg-config/git", "xdg-data/gnome-shell/extensions")
# xdg-run/podman is a way out as well, which the image gives VS Code on purpose for its dev containers
GOOD = ("!home", "!host", "home:ro", "xdg-run/podman", "~/Documents", "xdg-data/icons", "xdg-config/gtk-4.0:ro", "~/.themes", "/srv", "host-etc:ro")


def main():
    for entry in BAD:
        for line in (f"filesystems={entry};", f" filesystems = xdg-run/podman; {entry}"):
            assert writable(line), f"not seen: {line}"
    assert writable("[Session Bus Policy]\norg.freedesktop.Flatpak=talk\n") and not writable("org.freedesktop.Flatpak=none\n")
    for entry in GOOD:
        assert not writable(f"filesystems={entry};"), f"wrongly refused: {entry}"
    bad = False
    for name in sorted(os.listdir(sys.argv[1])):
        with open(os.path.join(sys.argv[1], name), encoding="utf-8") as file:
            for entry in writable(file.read()):
                bad = True
                print(f"{name}: {entry} lets the app write where programs start from", file=sys.stderr)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
