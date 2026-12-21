// Nothing unsaved at shutdown (R8-21): the read of the session's inhibitors, apart from unsaved.js so that
// build_files/shared/test-unsaved-dbus.mjs can run it under gjs against a stand-in session manager on a private connection
// (nothing here imports the shell). Read only: GetInhibitors, and for each inhibitor its app id, flags and reason, the only
// three questions GNOME 51's Inhibitor interface still answers (`GetToplevelXid` is gone: work/spikes.md). Every call is
// asynchronous, ends within TIMEOUT and ends with its cancellable; the calls of the inhibitors go out together, so the
// whole read is over in two timeouts at the worst, however many there are and whatever the session manager does.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

import {MOST_INHIBITORS, validPath} from './unsavedlogic.js';

const NAME = 'org.gnome.SessionManager';
const PATH = '/org/gnome/SessionManager';
const INHIBITOR = 'org.gnome.SessionManager.Inhibitor';
// A call that is not answered in this many milliseconds is given up
export const TIMEOUT = 1500;

function call(path, iface, method, replyType, cancellable, {connection = Gio.DBus.session, name = NAME} = {}) {
    return new Promise((resolve, reject) => {
        connection.call(name, path, iface, method, null, new GLib.VariantType(replyType), Gio.DBusCallFlags.NONE, TIMEOUT,
            cancellable, (source, result) => {
                try {
                    resolve(source.call_finish(result).deepUnpack());
                } catch (e) {
                    reject(e);
                }
            });
    });
}

// [{path, appId, flags, reason}] for the inhibitors there are; one that cannot be read (gnome-session removes its own
// short-lived ones as soon as they are made) is left out. Rejects when the list itself cannot be read.
export async function readInhibitors(cancellable, options) {
    const [paths] = await call(PATH, NAME, 'GetInhibitors', '(ao)', cancellable, options);
    const wanted = paths.filter(validPath).slice(0, MOST_INHIBITORS);
    const read = await Promise.all(wanted.map(async path => {
        try {
            const [[appId], [flags], [reason]] = await Promise.all([
                call(path, INHIBITOR, 'GetAppId', '(s)', cancellable, options),
                call(path, INHIBITOR, 'GetFlags', '(u)', cancellable, options),
                call(path, INHIBITOR, 'GetReason', '(s)', cancellable, options),
            ]);
            return {path, appId, flags, reason};
        } catch (e) {
            if (e?.matches?.(Gio.IOErrorEnum, Gio.IOErrorEnum.CANCELLED))
                throw e;
            return null;
        }
    }));
    return read.filter(Boolean);
}
