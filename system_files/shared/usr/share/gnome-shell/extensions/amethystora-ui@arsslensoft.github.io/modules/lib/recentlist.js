// A list of recent files read safely (see lib/recentscan.js for why): the text of the file, or '' when there is none, or null
// when it is not fit to read on the main thread. Never a synchronous call, and never more than MAX_BYTES taken in, whatever the
// file is or has become:
//   - looked at first, without following a link: it must be a plain file of at most MAX_BYTES (a link to a device, a pipe, a
//     directory or a huge file is refused before it is opened);
//   - the stream that was opened is looked at again (what was opened, not what was looked at, since the file can be swapped
//     between the two) and must be a plain file as well;
//   - read in chunks that stop when they pass the limit, so that a file that grows, or one with no end, is never loaded whole.
// An open that blocks (a pipe put in the file's place after it was looked at) does not answer a cancel, and holds a thread of
// GLib's pool until something opens the pipe: the promise ends with the cancel all the same, so that no read waits behind it, and
// a stream that comes later is closed; but the open counts as still going until its callback really comes, and no second open
// is started on that path meanwhile (a file swapped for a pipe again and again could otherwise block a thread a read, for good).
// One load at a time a list: a load asked for while one runs waits for it and is run once more after it.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

import {MAX_BYTES, readLimited} from './recentscan.js';

const DECODER = new TextDecoder();
// The list is read this many bytes at a time
const CHUNK = 64 * 1024;
const ATTRIBUTES = 'standard::type,standard::size';
// The paths with an open that was let go of on a cancel and has not come back (module scope: a lock makes new lists of the same
// files, and another reader of the same path must not wait behind an open that is merely running)
const stuck = new Set();

function fit(info, limit) {
    return info.get_file_type() === Gio.FileType.REGULAR && info.get_size() <= limit;
}

export class RecentList {
    // file: the list's Gio.File; unfit(): told when the list is not read for being no plain file, or over the limit; limit: the
    // most bytes read (a small file of our own, that another process of the account could still write, is read with a
    // small one: R8-07's)
    constructor(file, unfit = null, limit = MAX_BYTES) {
        this._file = file;
        this._unfit = unfit;
        this._limit = Number.isFinite(limit) && limit > 0 ? Math.min(limit, MAX_BYTES) : MAX_BYTES;
    }

    // The list's text (see above); one load runs at a time, and a call while it runs marks it to run again and gets the answer
    // of that run
    load(cancellable) {
        if (this._pending) {
            this._dirty = true;
            return this._pending;
        }
        const run = (async () => {
            let text = await this._once(cancellable);
            // A load asked for during a run is run once more after it, so that it never gets an answer older than its request (the
            // callers are timers that wait seconds between reads, so this ends)
            while (this._dirty) {
                this._dirty = false;
                text = await this._once(cancellable);
            }
            return text;
        })();
        this._pending = run;
        const done = () => {
            this._dirty = false;
            if (this._pending === run)
                this._pending = null;
        };
        run.then(done, done);
        return run;
    }

    async _once(cancellable) {
        // An open of this list is still stuck: nothing is started on it
        if (stuck.has(this._file.get_path()))
            return null;
        let stream = null;
        try {
            const info = await new Promise((resolve, reject) => this._file.query_info_async(ATTRIBUTES,
                Gio.FileQueryInfoFlags.NOFOLLOW_SYMLINKS, GLib.PRIORITY_LOW, cancellable, (file, result) => {
                    try {
                        resolve(file.query_info_finish(result));
                    } catch (e) {
                        reject(e);
                    }
                }));
            if (!fit(info, this._limit)) {
                this._unfit?.();
                return null;
            }
            stream = await this._open(cancellable);
            const opened = await new Promise((resolve, reject) => stream.query_info_async(ATTRIBUTES, GLib.PRIORITY_LOW,
                cancellable, (source, result) => {
                    try {
                        resolve(source.query_info_finish(result));
                    } catch (e) {
                        reject(e);
                    }
                }));
            if (!fit(opened, this._limit)) {
                this._unfit?.();
                return null;
            }
            const bytes = await readLimited(() => new Promise((resolve, reject) => stream.read_bytes_async(CHUNK,
                GLib.PRIORITY_LOW, cancellable, (source, result) => {
                    try {
                        const chunk = source.read_bytes_finish(result);
                        resolve(chunk.get_size() === 0 ? null : chunk.toArray());
                    } catch (e) {
                        reject(e);
                    }
                })), this._limit);
            if (bytes === null) {
                this._unfit?.();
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
                } catch {
                    // Nothing waits on a close
                }
            });
        }
    }

    _open(cancellable) {
        return new Promise((resolve, reject) => {
            let over = false;
            const path = this._file.get_path();
            const id = cancellable.connect(() => {
                over = true;
                // From now on this open is let go of and still holds a thread: no other is started on the path until it comes back
                stuck.add(path);
                reject(new Error('cancelled'));
            });
            // No cancellable for the open itself: it cannot interrupt a blocked open, and a stream that comes after a cancel is
            // then delivered, and closed here, and not left open until the collector comes
            this._file.read_async(GLib.PRIORITY_LOW, null, (file, result) => {
                stuck.delete(path);
                if (!over)
                    cancellable.disconnect(id);
                try {
                    const opened = file.read_finish(result);
                    if (over)
                        opened.close_async(GLib.PRIORITY_LOW, null, null);
                    else
                        resolve(opened);
                } catch (e) {
                    if (!over)
                        reject(e);
                }
            });
            // Cancelled already: the handler has run
            if (cancellable.is_cancelled() && !over) {
                over = true;
                stuck.add(path);
                reject(new Error('cancelled'));
            }
        });
    }
}
