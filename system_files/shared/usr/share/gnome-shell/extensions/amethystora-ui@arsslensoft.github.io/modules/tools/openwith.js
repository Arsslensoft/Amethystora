// Open with what you chose (R8-13, the key open-with-ask, on): after you open the same kind of file with the same other
// app twice from Files, Files' choice is offered once, in a notification: "Always open Markdown documents with Text
// Editor?" Yes makes it the default (`gio mime`, as Files' own Properties does), No (or the notification dismissed)
// forgets the count, Don't ask never asks about that kind again.
//
// What Files opened is read from GTK's list of recent files, which Files writes for each file it opens with the app it
// used (tools/openwithrules.js says what is taken from it: a kind, a command line and a time, never a file's name). A
// file monitor says when the list changes, only while the key is on; it is read then, after a pause, in the
// background. The counts are one per kind of file and app, in the shared tally (modules/lib/tally.js, Plain); nothing
// else is kept, and the newest time seen only in memory.
//
// Cost: off, nothing. On and idle: one file monitor. In use: a read of the list (some 100 KB) when it changes.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as MessageTray from 'resource:///org/gnome/shell/ui/messageTray.js';

import {tally} from '../lib/tally.js';
import {ASK_AFTER, MAX_BYTES, NEVER, appKey, appOfCommand, kindKey, newest, readLimited, readOpens} from './openwithrules.js';
import {run} from './run.js';

const KEY = 'open-with-ask';
// The list changes in bursts (an app writes it two or three times for one file): read this long after the last (ms)
const SETTLE_MS = 1500;

const DECODER = new TextDecoder();
// The list is read this many bytes at a time
const CHUNK = 64 * 1024;

// The newest time read, kept across the lock (which stops the module): what came before it was counted, or was before
let seen = null;
// Whether a list over the size limit was said so already
let toldBig = false;

export class OpenWith {
    constructor(settings) {
        this._settings = settings;
        this._counts = tally('tools');
    }

    enable() {
        this._settings.connectObject(`changed::${KEY}`, () => this._sync(), this);
        this._sync();
    }

    disable() {
        this._settings.disconnectObject(this);
        this._stop();
        this._notice?.destroy();
        this._notice = null;
        this._counts.stop();
    }

    _sync() {
        if (this._settings.get_boolean(KEY))
            this._start();
        else
            this._stop();
    }

    _start() {
        if (this._monitor)
            return;
        this._file = Gio.File.new_for_path(GLib.build_filenamev([GLib.get_user_data_dir(), 'recently-used.xbel']));
        this._cancellable = new Gio.Cancellable();
        try {
            this._monitor = this._file.monitor_file(Gio.FileMonitorFlags.WATCH_MOVES, this._cancellable);
        } catch (e) {
            console.warn(`Amethystora UI: the list of recent files cannot be followed: ${e.message}`);
            return;
        }
        this._monitor.connect('changed', () => this._soon());
        // The first read only learns the newest time, so that nothing opened before counts
        if (seen === null)
            this._soon(0);
    }

    _stop() {
        this._cancellable?.cancel();
        this._cancellable = null;
        this._monitor?.cancel();
        this._monitor = null;
        if (this._settleId)
            GLib.source_remove(this._settleId);
        this._settleId = 0;
        // A read that never ends (it waits on a blocked open) is let go of: the next start reads afresh
        this._reading = null;
        // Turned off: what is opened meanwhile is not counted when it is turned on again (a lock keeps the place)
        if (!Main.sessionMode.isLocked)
            seen = null;
    }

    _soon(delay = SETTLE_MS) {
        if (this._settleId)
            GLib.source_remove(this._settleId);
        this._settleId = GLib.timeout_add(GLib.PRIORITY_LOW, delay, () => {
            this._settleId = 0;
            // One read at a time: a change that comes while one is running is read after it
            this._reading = (this._reading ?? Promise.resolve()).then(() => this.read())
                .catch(e => console.warn(`Amethystora UI: open with what you chose: ${e.message}`));
            return GLib.SOURCE_REMOVE;
        });
    }

    // The list's text; '' when there is none yet, null when it cannot be read or is not fit to read on the main thread: not a
    // plain file (a link, a device, a pipe), or more than MAX_BYTES. The bytes are read through a stream that stops at the
    // limit, whatever the file has become since it was looked at
    async _load() {
        const cancellable = this._cancellable;
        let stream = null;
        try {
            const info = await new Promise((resolve, reject) => this._file.query_info_async('standard::type,standard::size',
                Gio.FileQueryInfoFlags.NOFOLLOW_SYMLINKS, GLib.PRIORITY_LOW, cancellable, (file, result) => {
                    try {
                        resolve(file.query_info_finish(result));
                    } catch (e) {
                        reject(e);
                    }
                }));
            if (info.get_file_type() !== Gio.FileType.REGULAR || info.get_size() > MAX_BYTES) {
                this._tell('is not a plain file, or is over');
                return null;
            }
            stream = await this._open(cancellable);
            const bytes = await readLimited(() => new Promise((resolve, reject) => stream.read_bytes_async(CHUNK, GLib.PRIORITY_LOW,
                cancellable, (source, result) => {
                    try {
                        const chunk = source.read_bytes_finish(result);
                        resolve(chunk.get_size() === 0 ? null : chunk.toArray());
                    } catch (e) {
                        reject(e);
                    }
                })));
            if (bytes === null) {
                this._tell('is not a plain file, or is over');
                return null;
            }
            return DECODER.decode(bytes);
        } catch (e) {
            // No list yet: everything in the one to come is new
            return e.matches?.(Gio.IOErrorEnum, Gio.IOErrorEnum.NOT_FOUND) ? '' : null;
        } finally {
            stream?.close_async(GLib.PRIORITY_LOW, null, (s, result) => {
                try {
                    s.close_finish(result);
                } catch {}
            });
        }
    }

    // The file's stream. An open that blocks (a pipe put in the file's place after it was looked at) does not answer a
    // cancel: the promise ends with it all the same, so that no read waits behind it, and a stream that comes later is closed
    _open(cancellable) {
        return new Promise((resolve, reject) => {
            let over = false;
            const id = cancellable.connect(() => {
                over = true;
                reject(new Error('cancelled'));
            });
            this._file.read_async(GLib.PRIORITY_LOW, cancellable, (file, result) => {
                if (!over)
                    cancellable.disconnect(id);
                try {
                    const stream = file.read_finish(result);
                    if (over)
                        stream.close_async(GLib.PRIORITY_LOW, null, null);
                    else
                        resolve(stream);
                } catch (e) {
                    if (!over)
                        reject(e);
                }
            });
            // Cancelled already: the handler has run
            if (cancellable.is_cancelled() && !over)
                reject(new Error('cancelled'));
        });
    }

    // Said once a session: the list was not read (no path, no content)
    _tell(why) {
        if (toldBig)
            return;
        toldBig = true;
        console.warn(`Amethystora UI: the list of recent files ${why} ${MAX_BYTES} bytes and is not read`);
    }

    // Reads the list and counts what Files opened since the last read; returns those opens
    async read() {
        const cancellable = this._cancellable;
        if (!cancellable)
            return [];
        const text = await this._load();
        if (text === null || cancellable.is_cancelled())
            return [];
        const first = seen === null;
        const {latest, opens} = readOpens(text, seen ?? '');
        seen = latest;
        if (first)
            return [];
        await this._counts.ready();
        if (cancellable.is_cancelled())
            return [];
        // The apps of a kind are looked at once for the whole read, and only the newest opens are counted
        const known = new Map();
        const counted = [];
        for (const open of newest(opens)) {
            const result = this._count(open, known);
            if (result)
                counted.push(result);
        }
        return counted;
    }

    // What the apps of a kind are, and which is the default: looked at once a kind in a read (both are synchronous GIO)
    _apps(mime, known) {
        let apps = known.get(mime);
        if (!apps) {
            apps = {
                candidates: Gio.AppInfo.get_all_for_type(mime).map(info => ({
                    id: info.get_id(), commandline: info.get_commandline(), executable: info.get_executable(), info,
                })),
                defaultId: Gio.AppInfo.get_default_for_type(mime, false)?.get_id() ?? null,
            };
            known.set(mime, apps);
        }
        return apps;
    }

    // One open: counted when it was with an app other than the kind's default
    _count({mime, command}, known = new Map()) {
        const kind = kindKey(mime);
        if (!kind || this._counts.get(NEVER, kind) > 0)
            return null;
        const {candidates, defaultId} = this._apps(mime, known);
        const app = appOfCommand(command, candidates);
        const key = appKey(app?.id);
        if (!app || !key)
            return null;
        if (defaultId === app.id)
            return null;
        const count = this._counts.add(kind, key);
        if (count !== null && count >= ASK_AFTER && !this._notice)
            this._ask(mime, kind, key, app.info);
        return {kind, app: key, count};
    }

    _ask(mime, kind, key, info) {
        // "Plain text document" in the middle of a sentence is "plain text document"; "PDF document" stays as it is
        let what = Gio.content_type_get_description(mime) || mime;
        if (/^\p{Lu}\p{Ll}/u.test(what))
            what = what[0].toLocaleLowerCase() + what.slice(1);
        const name = info.get_name();
        const source = new MessageTray.Source({title: _('Files'), iconName: 'system-file-manager-symbolic'});
        Main.messageTray.add(source);
        const notification = new MessageTray.Notification({
            source,
            // Translators: "Always open Markdown documents with Text Editor?": a kind of file, then an app
            title: _('Always open %s with %s?').format(what, name),
            body: _('You opened them with %s twice from Files.').format(name),
            isTransient: false,
        });
        let answered = false;
        notification.addAction(_('Yes'), () => {
            answered = true;
            this._counts.forget(kind);
            run(['/usr/bin/gio', 'mime', mime, info.get_id()]).then(({ok}) => {
                if (!ok)
                    console.warn(`Amethystora UI: the default app for ${mime} was not set: gio mime failed`);
            }).catch(e => console.warn(`Amethystora UI: the default app was not set: ${e.message}`));
        });
        notification.addAction(_('No'), () => {
            answered = true;
            this._counts.forget(kind, key);
        });
        notification.addAction(_('Don\'t ask'), () => {
            answered = true;
            this._counts.forget(kind);
            this._counts.add(NEVER, kind);
        });
        notification.connect('destroy', () => {
            // Asked once: dismissed unanswered is a No; taken away by the lock it is no answer, and asks again
            if (!answered && !Main.sessionMode.isLocked)
                this._counts.forget(kind, key);
            if (this._notice === notification)
                this._notice = null;
        });
        this._notice = notification;
        source.addNotification(notification);
    }

    state() {
        return {
            on: !!this._monitor, seen,
            notice: this._notice ? {title: this._notice.title, actions: (this._notice.actions ?? []).map(a => a.label)} : null,
        };
    }
}
