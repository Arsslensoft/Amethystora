// Who is calling: what the bus and /proc say a sender is, for the shell's bus objects that do something for whoever calls (the share
// sheet's). Any program on the session bus may call a method of the shell's object, and a Flatpak app may reach it too: the bus proxy
// filters by the names an app may talk to, and a call goes by object path, so an app allowed to talk to any name the shell's
// connection holds (a browser's, for its idle monitor) reaches every object the extension exports. Such a method must say no to a
// sandboxed caller. Never blocks: the bus's and the file's async calls.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

import {flatpakOf} from './cgroup.js';

Gio._promisify(Gio.DBusConnection.prototype, 'call', 'call_finish');
Gio._promisify(Gio.File.prototype, 'load_contents_async', 'load_contents_finish');

// {pid, flatpak} (flatpak: the app id of its scope, or null for a program outside every sandbox), or null where either cannot be
// read: a caller that cannot be told is not one that may be let through
export async function callerOf(sender, cancellable = null) {
    if (typeof sender !== 'string' || sender === '')
        return null;
    try {
        const reply = await Gio.DBus.session.call('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus',
            'GetConnectionUnixProcessID', new GLib.Variant('(s)', [sender]), null, Gio.DBusCallFlags.NONE, 2000, cancellable);
        const pid = reply.deepUnpack()[0];
        const [bytes] = await Gio.File.new_for_path(`/proc/${pid}/cgroup`).load_contents_async(cancellable);
        return {pid, flatpak: flatpakOf(new TextDecoder().decode(bytes))};
    } catch {
        return null;
    }
}

