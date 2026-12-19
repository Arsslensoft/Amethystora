// The shared counter (plans PLAN-ui-ideas-r8-r9-build.md, Performance): the one place a module keeps "how many times"
// between sessions, such as widths given twice (R8-02), the long way taken three times (R8-12), the same app opened
// twice (R8-13), or a notification dismissed unopened twenty times (R8-14). One writer and one file for all of them:
// ~/.local/state/amethystora/tally.json (Plain, 0600). No module keeps a counter file of its own.
//
//   import {tally} from './lib/tally.js';            // from modules/X.js; '../lib/tally.js' from modules/X/Y.js
//   const counts = tally('strip');                     // one object a module (its name), kept for the module's life
//   const n = counts.add('widths-given', app.get_id()); // the count after this one, or null when refused
//   counts.get('widths-given', id);                    // what is known now (0 before the file has been read)
//   await counts.ready();                              // when a decision needs the counts of earlier sessions
//   counts.forget('widths-given', id);                 // one app's count; forget('widths-given') the whole type
//   counts.stop();                                     // in the module's disable(): writes now if anything changed
//
// The rules it keeps for every caller:
// - Off costs nothing: tally() itself does nothing. The file is read on the first add/get/ready, and the hour's timer
//   starts only with the first count that changes something; with no count pending there is no timer at all.
// - Kept in memory, written at most once an hour (one GLib timeout at PRIORITY_LOW, made again only by the next count
//   after a write) and when a module stops (a lock, a logout, the extension turned off). Several modules stopping at once
//   make one write: what the first one writes holds every module's counts.
// - Never a synchronous read or write in the shell: Gio's async calls, the file replaced atomically (Gio writes a
//   temporary file and renames it) with FileCreateFlags.PRIVATE, so a new file is 0600; its folder made asynchronously.
// - Only what the caller passes, and only what can be no one's secret: a module name and a type ([a-z][a-z0-9-]*), an app
//   id (a desktop file id, a Flatpak id, a window class: letters, digits and . _ + -), and a count. Never a title, a
//   file, a path or a page: a key that holds '/', '\', '~', ':', a space or '..', or starts with '.', is refused (null)
//   and nothing is kept. A type keeps at most MAX_APPS apps (the smallest count goes first), so the file stays small.
// - The file says its schema's version. A file of a newer version is read but never written over (a rollback keeps
//   the newer image's counts); anything that does not fit is dropped when the file is read.
// - The store lives at module scope, so a screen lock (which stops every module, then starts them again) keeps it.
//
// It needs no Gio.Settings, no signal and no process. Tested under node with stand-ins: build_files/shared/test-tally.mjs.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

export const VERSION = 1;
// At most one write an hour while counts come in
export const WRITE_EVERY_S = 3600;
export const MAX_APPS = 200;
export const MAX_COUNT = 1000000;
// What one add() may count at once
const MAX_STEP = 1000;

const NAME = /^[a-z][a-z0-9-]{0,39}$/;
const APP = /^[A-Za-z0-9_][A-Za-z0-9_.+-]{0,127}$/;

// A module's name or a type of count
export function validName(name) {
    return typeof name === 'string' && NAME.test(name);
}

// An app id; never anything that could be a path, a title or a page
export function validApp(app) {
    return typeof app === 'string' && APP.test(app) && !app.includes('..');
}

function validCount(count) {
    return Number.isInteger(count) && count > 0 && count <= MAX_COUNT;
}

// owner -> type -> app -> count, from what was read: anything that does not fit is left out
export function cleanTallies(tallies) {
    const clean = new Map();
    if (!tallies || typeof tallies !== 'object' || Array.isArray(tallies))
        return clean;
    for (const [owner, types] of Object.entries(tallies)) {
        if (!validName(owner) || !types || typeof types !== 'object' || Array.isArray(types))
            continue;
        for (const [type, apps] of Object.entries(types)) {
            if (!validName(type) || !apps || typeof apps !== 'object' || Array.isArray(apps))
                continue;
            for (const [app, count] of Object.entries(apps)) {
                if (!validApp(app) || !validCount(count))
                    continue;
                if (!clean.has(owner))
                    clean.set(owner, new Map());
                const byType = clean.get(owner);
                if (!byType.has(type))
                    byType.set(type, new Map());
                if (byType.get(type).size < MAX_APPS)
                    byType.get(type).set(app, count);
            }
        }
    }
    return clean;
}

function folderOf() {
    return GLib.build_filenamev([GLib.get_user_state_dir(), 'amethystora']);
}

// The file's path, worked out when it is first needed (so that nothing is asked of GLib before a count)
export function tallyFile() {
    return GLib.build_filenamev([folderOf(), 'tally.json']);
}

function matches(e, code) {
    return !!e?.matches?.(Gio.IOErrorEnum, code);
}

function loadFile(path) {
    return new Promise(resolve => {
        Gio.File.new_for_path(path).load_contents_async(null, (file, result) => {
            try {
                const [, bytes] = file.load_contents_finish(result);
                resolve(new TextDecoder().decode(bytes));
            } catch (e) {
                if (!matches(e, Gio.IOErrorEnum.NOT_FOUND))
                    console.warn(`Amethystora UI: the counts could not be read: ${e.message}`);
                resolve(null);
            }
        });
    });
}

// The folder, one level at a time, without blocking the shell
function makeFolder(path) {
    return new Promise((resolve, reject) => {
        Gio.File.new_for_path(path).make_directory_async(GLib.PRIORITY_DEFAULT, null, (file, result) => {
            try {
                file.make_directory_finish(result);
                resolve();
            } catch (e) {
                if (matches(e, Gio.IOErrorEnum.EXISTS)) {
                    resolve();
                } else if (matches(e, Gio.IOErrorEnum.NOT_FOUND)) {
                    makeFolder(GLib.path_get_dirname(path)).then(() => makeFolder(path)).then(resolve, reject);
                } else {
                    reject(e);
                }
            }
        });
    });
}

function replaceFile(path, text) {
    return new Promise((resolve, reject) => {
        const bytes = new GLib.Bytes(new TextEncoder().encode(text));
        Gio.File.new_for_path(path).replace_contents_bytes_async(bytes, null, false,
            Gio.FileCreateFlags.REPLACE_DESTINATION | Gio.FileCreateFlags.PRIVATE, null, (file, result) => {
                try {
                    file.replace_contents_finish(result);
                    resolve();
                } catch (e) {
                    reject(e);
                }
            });
    });
}

class Store {
    constructor() {
        // owner -> type -> app -> count. Before the file is read these are only this session's counts, added to the
        // file's when it comes
        this._counts = new Map();
        // What was forgotten before the file was read: "owner\ttype" or "owner\ttype\tapp"
        this._forgotten = new Set();
        this._loaded = false;
        this._loading = null;
        // A file of a newer version: read, never written over
        this._readOnly = false;
        this._dirty = false;
        this._timerId = 0;
        this._writing = false;
        this._again = false;
        this._open = new Set();
    }

    load() {
        this._loading ??= loadFile(tallyFile()).then(text => {
            let data = null;
            try {
                data = text === null ? null : JSON.parse(text);
            } catch {
                console.warn('Amethystora UI: the counts were not readable, and start again');
            }
            if (data && Number.isInteger(data.version) && data.version > VERSION)
                this._readOnly = true;
            const saved = data && (data.version === VERSION || this._readOnly) ? cleanTallies(data.tallies) : new Map();
            for (const [owner, types] of saved) {
                for (const [type, apps] of types) {
                    if (this._forgotten.has(`${owner}\t${type}`))
                        continue;
                    for (const [app, count] of apps) {
                        if (this._forgotten.has(`${owner}\t${type}\t${app}`))
                            continue;
                        const here = this._apps(owner, type, true);
                        here.set(app, Math.min(MAX_COUNT, count + (here.get(app) ?? 0)));
                    }
                    this._trim(this._apps(owner, type, true));
                }
            }
            this._forgotten.clear();
            this._loaded = true;
        });
        return this._loading;
    }

    _apps(owner, type, make = false) {
        let types = this._counts.get(owner);
        if (!types && make)
            this._counts.set(owner, types = new Map());
        let apps = types?.get(type);
        if (!apps && make)
            types.set(type, apps = new Map());
        return apps ?? null;
    }

    // A type keeps the MAX_APPS largest counts
    _trim(apps) {
        while (apps.size > MAX_APPS) {
            let smallest = null;
            for (const [app, count] of apps) {
                if (smallest === null || count < apps.get(smallest))
                    smallest = app;
            }
            apps.delete(smallest);
        }
    }

    open(owner) {
        this._open.add(owner);
    }

    add(owner, type, app, step) {
        this.open(owner);
        this.load();
        const apps = this._apps(owner, type, true);
        apps.set(app, Math.min(MAX_COUNT, (apps.get(app) ?? 0) + step));
        const count = apps.get(app);
        this._trim(apps);
        this._changed();
        return count;
    }

    get(owner, type, app) {
        this.open(owner);
        this.load();
        return this._apps(owner, type)?.get(app) ?? 0;
    }

    entries(owner, type) {
        this.open(owner);
        this.load();
        return [...this._apps(owner, type)?.entries() ?? []];
    }

    forget(owner, type, app) {
        this.open(owner);
        this.load();
        const apps = this._apps(owner, type);
        if (!this._loaded)
            this._forgotten.add(app === undefined ? `${owner}\t${type}` : `${owner}\t${type}\t${app}`);
        if (!apps)
            return;
        if (app === undefined)
            this._counts.get(owner).delete(type);
        else
            apps.delete(app);
        this._changed();
    }

    _changed() {
        this._dirty = true;
        if (this._timerId)
            return;
        this._timerId = GLib.timeout_add_seconds(GLib.PRIORITY_LOW, WRITE_EVERY_S, () => {
            this._timerId = 0;
            this._write();
            return GLib.SOURCE_REMOVE;
        });
    }

    stop(owner) {
        this._open.delete(owner);
        if (this._dirty)
            this._write();
        // What is pending is taken by the write above: the next count starts the hour again
        if (this._timerId) {
            GLib.source_remove(this._timerId);
            this._timerId = 0;
        }
    }

    // One write at a time; a write asked for while one runs follows it, with what changed meanwhile
    async _write() {
        if (this._writing) {
            this._again = true;
            return;
        }
        this._writing = true;
        try {
            await this.load();
            // Nothing changed since the last write (a stop's write took it)
            if (!this._dirty)
                return;
            if (this._readOnly) {
                this._dirty = false;
                return;
            }
            const tallies = {};
            for (const [owner, types] of this._counts) {
                for (const [type, apps] of types) {
                    if (!apps.size)
                        continue;
                    tallies[owner] ??= {};
                    tallies[owner][type] = Object.fromEntries(apps);
                }
            }
            // Taken now: a count that comes while the file is written makes the next write
            this._dirty = false;
            const text = `${JSON.stringify({version: VERSION, tallies})}\n`;
            await makeFolder(folderOf());
            await replaceFile(tallyFile(), text);
        } catch (e) {
            console.warn(`Amethystora UI: the counts could not be kept: ${e.message}`);
            this._changed();
        } finally {
            this._writing = false;
            if (this._again) {
                this._again = false;
                if (this._dirty)
                    this._write();
            }
        }
    }

    // For the test: what is pending (a timer, a write) and what is known
    get _state() {
        return {loaded: this._loaded, dirty: this._dirty, timer: this._timerId !== 0, writing: this._writing,
            readOnly: this._readOnly, open: [...this._open]};
    }
}

// At module scope, so that a screen lock, which stops every module and starts them again, keeps what was counted
let store = null;

class Tally {
    constructor(owner) {
        this._owner = owner;
    }

    get _store() {
        store ??= new Store();
        return store;
    }

    // Counts STEP (1 by default) more of TYPE for APP; the count after it, or null when what was passed is refused
    add(type, app, step = 1) {
        if (!validName(type) || !validApp(app) || !Number.isInteger(step) || step < 1 || step > MAX_STEP) {
            console.warn(`Amethystora UI: ${this._owner} counted something that is not a type and an app id`);
            return null;
        }
        return this._store.add(this._owner, type, app, step);
    }

    get(type, app) {
        if (!validName(type) || !validApp(app))
            return 0;
        return this._store.get(this._owner, type, app);
    }

    // [[app, count], ...] of one type
    entries(type) {
        return validName(type) ? this._store.entries(this._owner, type) : [];
    }

    forget(type, app) {
        if (!validName(type) || (app !== undefined && !validApp(app)))
            return;
        this._store.forget(this._owner, type, app);
    }

    // Resolves once the file has been read (at once after the first time)
    ready() {
        return this._store.load();
    }

    // The module stops: what changed is written now. The object may count again after (an unlock)
    stop() {
        store?.stop(this._owner);
    }
}

// One object a module: OWNER is the module's name ([a-z][a-z0-9-]*). Making it does nothing at all
export function tally(owner) {
    if (!validName(owner))
        throw new TypeError(`tally: "${owner}" is not a module's name`);
    return new Tally(owner);
}

// For the test alone
export function _storeState() {
    return store?._state ?? null;
}
