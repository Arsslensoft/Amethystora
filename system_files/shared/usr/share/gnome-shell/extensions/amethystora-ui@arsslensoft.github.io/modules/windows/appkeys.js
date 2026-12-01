// The shortcuts of the app in front, for the Super card (hold.js): the app's file from /usr/share/amethystora/shortcuts
// (or ~/.config/amethystora/shortcuts, which takes its place), and for kitty its config as kitty reads it, the image's
// /etc/xdg/kitty/kitty.conf, then the account's own, with what each includes, so that a key someone changed shows as
// they set it; for an app whose file names its settings (Ptyxis), the keys as those settings have them now.
// appkeysdata.js says what a file holds and how kitty's lines are read.
//
// Everything is read asynchronously, when Super alone is pressed, a second before the card can show, and never more
// than once in two seconds for one app: a file is only looked at (its time and size), and read and parsed again only
// when those changed. Nothing is watched in between. What is read is whatever a path leads to, so it is held to a
// regular file on a real file system, read in pieces up to a size, and a reading that takes too long is given up and that
// path left alone for the session: the shell must never wait for a pipe, nor take in /proc's endless files.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';
import Shell from 'gi://Shell';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';

import {MAX_BYTES, MAX_DEPTH, MAX_FILES, MAX_KITTY_BYTES, MAX_MAPS, candidateNames, includePath, isName, parseKittyConf,
    problems, rowsOf, settingsOf} from './appkeysdata.js';
import {caps} from './util.js';

Gio._promisify(Gio.File.prototype, 'query_info_async');
Gio._promisify(Gio.File.prototype, 'query_filesystem_info_async');
Gio._promisify(Gio.File.prototype, 'read_async');
Gio._promisify(Gio.FileInputStream.prototype, 'query_info_async');
Gio._promisify(Gio.InputStream.prototype, 'read_bytes_async');
Gio._promisify(Gio.InputStream.prototype, 'close_async');

const SYSTEM = '/usr/share/amethystora/shortcuts';
const KITTY_SYSTEM = '/etc/xdg/kitty/kitty.conf';
// An app's files are looked at again no sooner than this after the last time (ms)
const AGAIN = 2000;
// A lookup that takes longer is given up (ms), and that app is not looked up again for a minute
const TOO_LONG = 3000;
const BACK_OFF = 60000;
// A path whose reading timed out this many times is not read again this session; after this many such paths, which may
// each hold one of GIO's worker threads for good, the lookups stop for the session
const TIMEOUTS = 2;
const MAX_STUCK = 3;
// No more apps and files are remembered than these, the least recently used going first
const MAX_APPS = 32;
const MAX_KNOWN_FILES = 128;
const CHUNK = 64 * 1024;
const ATTRIBUTES = 'time::modified,time::modified-usec,standard::size,standard::type';
// The file systems the kernel makes up, whose files say nothing true of their size and may never end
const PSEUDO = new Set(['proc', 'sysfs', 'devtmpfs', 'devpts', 'debugfs', 'tracefs', 'securityfs', 'cgroup', 'cgroup2',
    'configfs', 'efivarfs', 'bpf', 'pstore', 'mqueue', 'fusectl', 'binfmt_misc', 'hugetlbfs', 'rpc_pipefs', 'nsfs',
    'autofs']);

const cancelled = e => e?.matches?.(Gio.IOErrorEnum, Gio.IOErrorEnum.CANCELLED);

export class AppKeys {
    constructor() {
        // path: {stamp, text, json, statements}, as last looked at
        this._files = new Map();
        // the window's names, joined: {checked, signature, result, pending}
        this._apps = new Map();
        // paths whose reading never ended: not touched again this session; and how often each timed out
        this._stuck = new Set();
        this._timeouts = new Map();
        this._loads = new Set();
        this._timers = new Set();
        this._decoder = new TextDecoder();
        this.reads = 0;
    }

    destroy() {
        this._destroyed = true;
        for (const cancellable of this._loads)
            cancellable.cancel();
        this._loads.clear();
        for (const id of this._timers)
            GLib.source_remove(id);
        this._timers.clear();
        this._files.clear();
        this._apps.clear();
    }

    // What the shell knows of the app of a window, or of a dialog's window: the names to look for and the app; null for
    // anything else
    _about(window) {
        let target = window;
        for (let i = 0; target && target.get_window_type() !== Meta.WindowType.NORMAL && i < 4; i++)
            target = target.get_transient_for();
        if (!target || target.get_window_type() !== Meta.WindowType.NORMAL)
            return null;
        const app = Shell.WindowTracker.get_default().get_window_app(target);
        const names = candidateNames({
            app: app?.get_id(), sandboxed: target.get_sandboxed_app_id(), gtk: target.get_gtk_application_id(),
            wmClass: target.get_wm_class(), instance: target.get_wm_class_instance(),
        });
        return names.length ? {key: names.join('\n'), names, app} : null;
    }

    // An app's entry, as the most recently used
    _entry(key, make) {
        let entry = this._apps.get(key);
        if (entry)
            this._apps.delete(key);
        else if (!make)
            return null;
        entry ??= {checked: -Infinity, signature: null, result: null, pending: null};
        this._apps.set(key, entry);
        while (this._apps.size > MAX_APPS)
            this._apps.delete(this._apps.keys().next().value);
        return entry;
    }

    // What is known now of the window's app, without reading anything: {title, app, rows: [[label, caps]], note}, or
    // null when it has no shortcuts listed (or they are not read yet)
    known(window) {
        const about = this._about(window);
        return about ? this._entry(about.key, false)?.result ?? null : null;
    }

    // Brings what is known of the window's app up to date, and resolves to the same as known() then
    refresh(window) {
        const about = this._about(window);
        if (!about || this._destroyed || this._off)
            return Promise.resolve(null);
        const entry = this._entry(about.key, true);
        const now = GLib.get_monotonic_time() / 1000;
        if (entry.pending)
            return entry.pending;
        if (now - entry.checked < AGAIN)
            return Promise.resolve(entry.result);
        entry.checked = now;
        const cancellable = new Gio.Cancellable();
        const state = {current: null};
        this._loads.add(cancellable);
        entry.pending = this._timed(this._load(about, entry, cancellable, state), cancellable).catch(e => {
            if (this._destroyed || (cancelled(e) && !e.tooLong))
                return null;
            if (e.tooLong) {
                // The app is left alone for a while, and what was being read then for good if it timed out before too:
                // a slow home folder gets a second chance, a pipe does not hold a second thread
                const path = state.current;
                if (path) {
                    const times = (this._timeouts.get(path) ?? 0) + 1;
                    this._timeouts.set(path, times);
                    if (times >= TIMEOUTS)
                        this._stuck.add(path);
                }
                if (this._stuck.size >= MAX_STUCK && !this._off) {
                    this._off = true;
                    console.warn('Amethystora UI: files of shortcuts never finished reading; the card shows no app\'s ' +
                        'shortcuts until the next login');
                }
                entry.checked = now + BACK_OFF;
                entry.signature = null;
            }
            console.warn(`Amethystora UI: the shortcuts of ${about.names[0]}: ${e.message}`);
            return entry.result;
        }).finally(() => {
            entry.pending = null;
            this._loads.delete(cancellable);
        });
        return entry.pending;
    }

    // A lookup, given up after TOO_LONG: its own reads are cancelled, and one stuck in a worker thread (a pipe) is no
    // longer waited for
    _timed(promise, cancellable) {
        let id = 0;
        const timer = new Promise((resolve, reject) => {
            id = GLib.timeout_add(GLib.PRIORITY_DEFAULT, TOO_LONG, () => {
                this._timers.delete(id);
                id = 0;
                cancellable.cancel();
                reject(Object.assign(new Error('the files took too long to read'), {tooLong: true}));
                return GLib.SOURCE_REMOVE;
            });
            this._timers.add(id);
        });
        return Promise.race([promise, timer]).finally(() => {
            if (id) {
                GLib.source_remove(id);
                this._timers.delete(id);
            }
        });
    }

    async _load(about, entry, cancellable, state) {
        const used = [];
        const look = name => this._data(name, used, cancellable, state);
        let file = null;
        let name = null;
        for (name of about.names) {
            file = await look(name);
            if (file)
                break;
        }
        if (file?.data['same-as']) {
            name = file.data['same-as'];
            file = await look(name);
        }
        let found = file?.data ?? null;
        if (found?.['same-as'])
            found = null;
        let statements = [];
        if (found?.config === 'kitty')
            statements = await this._kitty(used, cancellable, state);
        const schemaId = found ? settingsOf(found, file.system) : null;
        const settings = schemaId ? this._settings(schemaId, found) : {};
        used.push(JSON.stringify(settings));
        // Nothing changed since the last time: the same result, so that the card keeps what it made of it
        const signature = used.join('\n');
        if (signature === entry.signature)
            return entry.result;
        entry.signature = signature;
        const rows = found ? rowsOf(found, statements, settings) : [];
        const shown = rows.map(row => [_(row.label), caps(row.accelerator)]).filter(([, words]) => words);
        const note = rows.find(row => row.note)?.note;
        // The app's name only when it has a launcher: an app the shell made up for a window is named by its title,
        // which the window sets
        const named = about.app?.get_app_info?.() ? about.app.get_name() : null;
        entry.result = shown.length ? {
            title: found.name ?? named ?? name,
            app: about.app,
            rows: shown,
            note: note ? _(note) : null,
        } : null;
        return entry.result;
    }

    // An app's file, the account's in place of the image's (unless it is not right): {data, system (whether it is the
    // image's)}, or null for none
    async _data(name, used, cancellable, state) {
        if (!isName(name))
            return null;
        for (const dir of [GLib.build_filenamev([GLib.get_user_config_dir(), 'amethystora', 'shortcuts']), SYSTEM]) {
            const path = GLib.build_filenamev([dir, `${name}.json`]);
            const file = await this._read(path, used, MAX_BYTES, cancellable, state);
            if (!file)
                continue;
            if (file.json === undefined) {
                try {
                    const data = JSON.parse(file.text);
                    const wrong = problems(data);
                    if (wrong.length)
                        throw new Error(wrong.join('; '));
                    file.json = data;
                } catch (e) {
                    console.warn(`Amethystora UI: ${path} is not a list of shortcuts, so it is passed over: ${e.message}`);
                    file.json = null;
                }
            }
            if (file.json)
                return {data: file.json, system: dir === SYSTEM};
        }
        return null;
    }

    // An app's own accelerators from its settings schema, if the shell has that schema: {key: accelerator}. Read now,
    // which costs nothing (dconf is mapped in memory), and dropped at once
    _settings(schemaId, found) {
        // One of the few the image's files may name, and only as a schema with its own path: GLib aborts the shell for a
        // relocatable one opened without a path, or for a key read as a type it is not
        if (settingsOf(found, true) !== schemaId)
            return {};
        const schema = Gio.SettingsSchemaSource.get_default()?.lookup(schemaId, true);
        if (!schema || schema.get_path() === null)
            return {};
        const keys = found.shortcuts.map(row => row.key).filter(key => typeof key === 'string' && schema.has_key(key) &&
            ['s', 'as'].includes(schema.get_key(key).get_value_type().dup_string()));
        if (!keys.length)
            return {};
        const out = {};
        const settings = new Gio.Settings({settings_schema: schema});
        try {
            for (const key of keys) {
                const value = settings.get_value(key).recursiveUnpack();
                const first = Array.isArray(value) ? value[0] ?? '' : value;
                if (typeof first === 'string')
                    out[key] = first;
            }
        } finally {
            settings.run_dispose();
        }
        return out;
    }

    // kitty's lines about its keys, in the order kitty reads them: the image's file, then the account's (or the one in
    // KITTY_CONFIG_DIRECTORY), each include in its place, a file included twice into one of them read once
    async _kitty(used, cancellable, state) {
        const out = [];
        const home = GLib.get_home_dir();
        const own = GLib.getenv('KITTY_CONFIG_DIRECTORY') ||
            GLib.build_filenamev([GLib.get_user_config_dir(), 'kitty']);
        let budget = MAX_FILES;
        const walk = async (path, depth, seen) => {
            if (depth > MAX_DEPTH || budget <= 0 || seen.has(path) || out.length >= MAX_MAPS)
                return;
            budget--;
            seen.add(path);
            const file = await this._read(path, used, MAX_KITTY_BYTES, cancellable, state);
            if (!file)
                return;
            file.statements ??= parseKittyConf(file.text);
            for (const statement of file.statements) {
                if (out.length >= MAX_MAPS)
                    return;
                if (statement.kind !== 'include') {
                    out.push(statement);
                    continue;
                }
                const next = includePath(statement.path, path, home, variable => GLib.getenv(variable));
                if (next)
                    await walk(next, depth + 1, seen);
            }
        };
        await walk(KITTY_SYSTEM, 0, new Set());
        await walk(GLib.build_filenamev([own, 'kitty.conf']), 0, new Set());
        return out;
    }

    // A file as it is now: read again only when its time or size changed; null for one that is missing, not a regular
    // file on a real file system, or larger than max. Each path looked at goes into used, with what was found
    async _read(path, used, max, cancellable, state) {
        if (this._stuck.has(path)) {
            used.push(`${path} stuck`);
            return null;
        }
        state.current = path;
        const file = Gio.File.new_for_path(path);
        let info = null;
        try {
            info = await file.query_info_async(ATTRIBUTES, Gio.FileQueryInfoFlags.NONE, GLib.PRIORITY_LOW, cancellable);
        } catch (e) {
            if (cancelled(e))
                throw e;
        }
        if (!info || info.get_file_type() !== Gio.FileType.REGULAR || info.get_size() > max) {
            used.push(`${path} -`);
            this._files.delete(path);
            return null;
        }
        const stamp = `${info.get_attribute_uint64('time::modified')}.${info.get_attribute_uint32('time::modified-usec')} ` +
            `${info.get_size()}`;
        used.push(`${path} ${stamp}`);
        const known = this._files.get(path);
        if (known?.stamp === stamp)
            return known;
        this._files.delete(path);
        const text = await this._contents(file, max, cancellable);
        if (text === null) {
            used.push(`${path} refused`);
            return null;
        }
        this.reads++;
        const entry = {stamp, text};
        this._files.set(path, entry);
        while (this._files.size > MAX_KNOWN_FILES)
            this._files.delete(this._files.keys().next().value);
        return entry;
    }

    // What a file holds, if it is a regular file on a real file system and no larger than max; null otherwise. Read in
    // pieces, so that a file that grows, or one that says it is empty and is not, stops at max
    async _contents(file, max, cancellable) {
        try {
            const system = await file.query_filesystem_info_async('filesystem::type', GLib.PRIORITY_LOW, cancellable);
            if (PSEUDO.has(system.get_attribute_string('filesystem::type')))
                return null;
        } catch (e) {
            if (cancelled(e))
                throw e;
            return null;
        }
        const stream = await file.read_async(GLib.PRIORITY_LOW, cancellable);
        try {
            // What was opened, which may not be what was looked at a moment before
            const opened = await stream.query_info_async('standard::type', GLib.PRIORITY_LOW, cancellable);
            if (opened.get_file_type() !== Gio.FileType.REGULAR)
                return null;
            const pieces = [];
            let size = 0;
            for (;;) {
                const bytes = await stream.read_bytes_async(CHUNK, GLib.PRIORITY_LOW, cancellable);
                const length = bytes.get_size();
                if (!length)
                    break;
                size += length;
                if (size > max)
                    return null;
                pieces.push(bytes.toArray());
            }
            const all = new Uint8Array(size);
            let at = 0;
            for (const piece of pieces) {
                all.set(piece, at);
                at += piece.length;
            }
            return this._decoder.decode(all);
        } finally {
            stream.close_async(GLib.PRIORITY_LOW, null).catch(() => {});
        }
    }
}
