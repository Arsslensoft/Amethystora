// A list of recent files read safely (see lib/recentscan.js for why): the text of the file, or '' when there is none, or null
// when it is not fit to read on the main thread. Never a synchronous call, and never more than MAX_BYTES taken in, whatever the
// file is or has become:
//   - looked at first, without following a link: it must be a plain file of at most MAX_BYTES (a link to a device, a pipe, a
//     directory or a huge file is refused before it is opened);
//   - the stream that was opened is looked at again (what was opened, not what was looked at, since the file can be swapped
//     between the two) and must be a plain file as well;
//   - read in chunks that stop when they pass the limit, so that a file that grows, or one with no end, is never loaded whole.
// An open that blocks (a pipe put in the file's place after it was looked at) does not answer a cancel: the promise ends with
// the cancel all the same, so that no read waits behind it, and a stream that comes later is closed.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

import {MAX_BYTES, readLimited} from './recentscan.js';

const DECODER = new TextDecoder();
// The list is read this many bytes at a time
const CHUNK = 64 * 1024;
const ATTRIBUTES = 'standard::type,standard::size';

function fit(info) {
    return info.get_file_type() === Gio.FileType.REGULAR && info.get_size() <= MAX_BYTES;
}

export class RecentList {
    // file: the list's Gio.File; unfit(): told when the list is not read for being no plain file, or over the limit
    constructor(file, unfit = null) {
        this._file = file;
        this._unfit = unfit;
    }

    async load(cancellable) {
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
            if (!fit(info)) {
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
            if (!fit(opened)) {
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
                })));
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
            const id = cancellable.connect(() => {
                over = true;
                reject(new Error('cancelled'));
            });
            this._file.read_async(GLib.PRIORITY_LOW, cancellable, (file, result) => {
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
            if (cancellable.is_cancelled() && !over)
                reject(new Error('cancelled'));
        });
    }
}
