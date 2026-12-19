// Who is calling: what the bus and /proc say a sender is, for the shell's bus objects that do something for whoever calls (the share
// sheet's, Plugged's Forget). Any program on the session bus may call a method of the shell's object, and a Flatpak app may reach it
// too: the bus proxy filters by the names an app may talk to, and a call goes by object path, so an app allowed to talk to any name
// the shell's connection holds (a browser's, for its idle monitor) reaches every object the extension exports. Such a method must say
// no to a sandboxed caller. Never blocks: the bus's and the files' async calls.
//
// A sandbox is told three ways, any of which is enough: the process runs in a Flatpak's scope (app-flatpak-ID-N.scope, which the app
// cannot make name another app), in a Snap's scope (snap.NAME.…), or its root has /.flatpak-info (how xdg-desktop-portal tells a
// Flatpak, whatever started it). The process is the bus's own answer for the connection, asked again after /proc was read: if the
// connection is still there, the process is still the one it was (a process id is not given to another while its socket lives).

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

import {flatpakOf, snapOf} from './cgroup.js';

Gio._promisify(Gio.DBusConnection.prototype, 'call', 'call_finish');
Gio._promisify(Gio.File.prototype, 'load_contents_async', 'load_contents_finish');
Gio._promisify(Gio.File.prototype, 'query_info_async');

async function processOf(sender, cancellable) {
    const reply = await Gio.DBus.session.call('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus',
        'GetConnectionUnixProcessID', new GLib.Variant('(s)', [sender]), null, Gio.DBusCallFlags.NONE, 2000, cancellable);
    return reply.deepUnpack()[0];
}

// {pid, flatpak, sandboxed}: flatpak the app id of its scope or null, sandboxed whether any of the three says so; or null where
// something cannot be read: a caller that cannot be told is not one that may be let through
export async function callerOf(sender, cancellable = null) {
    if (typeof sender !== 'string' || sender === '')
        return null;
    try {
        const pid = await processOf(sender, cancellable);
        const [bytes] = await Gio.File.new_for_path(`/proc/${pid}/cgroup`).load_contents_async(cancellable);
        const cgroup = new TextDecoder().decode(bytes);
        let flatpakInfo = false;
        try {
            await Gio.File.new_for_path(`/proc/${pid}/root/.flatpak-info`).query_info_async('standard::type',
                Gio.FileQueryInfoFlags.NONE, GLib.PRIORITY_DEFAULT, cancellable);
            flatpakInfo = true;
        } catch (e) {
            if (e.matches?.(Gio.IOErrorEnum, Gio.IOErrorEnum.CANCELLED))
                throw e;
        }
        // Still the same process: the connection was there for the whole look
        if (await processOf(sender, cancellable) !== pid)
            return null;
        const flatpak = flatpakOf(cgroup);
        return {pid, flatpak, sandboxed: flatpak !== null || snapOf(cgroup) !== null || flatpakInfo};
    } catch {
        return null;
    }
}

// The verdicts on senders, kept for their connection's life (a bus name is not given to another connection), at most so many: a
// caller that calls over and over is looked up once
export class Callers {
    constructor(most = 64) {
        this._most = most;
        this._verdicts = new Map();
    }

    // Whether the sender may not be let through: sandboxed, or not to be told
    async refused(sender, cancellable = null) {
        if (this._verdicts.has(sender))
            return this._verdicts.get(sender);
        const who = await callerOf(sender, cancellable);
        const refused = !who || who.sandboxed;
        // A caller that could not be told is not kept: it may be told next time
        if (who) {
            if (this._verdicts.size >= this._most)
                this._verdicts.delete(this._verdicts.keys().next().value);
            this._verdicts.set(sender, refused);
        }
        return refused;
    }
}
