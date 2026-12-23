"""What NetworkManager knows, over D-Bus and as data: no program's text output is parsed, so a network's name, which
anyone nearby chooses, is only ever a string. Reading asks for no password, and secrets are never asked for."""

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib

NAME = "org.freedesktop.NetworkManager"
ROOT = "/org/freedesktop/NetworkManager"


class NetworkManager:
    def __init__(self):
        self.bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)

    def call(self, path, interface, method, args=None, reply=None):
        return self.bus.call_sync(NAME, path, interface, method, args, GLib.VariantType(reply) if reply else None,
                                  Gio.DBusCallFlags.NONE, 5000, None).unpack()

    def properties(self, path, interface):
        try:
            return self.call(path, "org.freedesktop.DBus.Properties", "GetAll", GLib.Variant("(s)", (interface,)), "(a{sv})")[0]
        except GLib.Error:
            return {}

    def profiles(self, limit=300):
        """Each saved profile's settings, as {setting: {name: value}}."""
        paths = self.call(f"{ROOT}/Settings", f"{NAME}.Settings", "ListConnections", reply="(ao)")[0]
        found = []
        for path in paths[:limit]:
            try:
                found.append(self.call(path, f"{NAME}.Settings.Connection", "GetSettings", reply="(a{sa{sv}})")[0])
            except GLib.Error:
                continue    # a profile of another account's, or one removed meanwhile
        return found

    def active(self):
        """Each active connection: its properties, its profile's settings and its device's path."""
        found = []
        for path in self.properties(ROOT, NAME).get("ActiveConnections", [])[:32]:
            info = self.properties(path, f"{NAME}.Connection.Active")
            if not info:
                continue
            try:
                info["settings"] = self.call(info["Connection"], f"{NAME}.Settings.Connection", "GetSettings",
                                             reply="(a{sa{sv}})")[0]
            except (GLib.Error, KeyError):
                info["settings"] = {}
            found.append(info)
        return found

    def options(self, path):
        """The DHCP lease's options."""
        return self.properties(path, f"{NAME}.DHCP4Config").get("Options", {}) if path and path != "/" else {}

    def device(self, path):
        return self.properties(path, f"{NAME}.Device")

    def wireless(self, path):
        """(the access point in use, every access point seen) of a Wi-Fi device; nothing is scanned."""
        info = self.properties(path, f"{NAME}.Device.Wireless")
        points = [self.properties(p, f"{NAME}.AccessPoint") for p in info.get("AllAccessPoints", [])[:200]]
        current = info.get("ActiveAccessPoint")
        return (self.properties(current, f"{NAME}.AccessPoint") if current and current != "/" else {}), points


def ssid(value):
    return bytes(value or []).decode("utf-8", "replace")
