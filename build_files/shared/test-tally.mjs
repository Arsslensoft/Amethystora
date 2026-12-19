// The shared counter (modules/lib/tally.js, rounds 8 and 9's Performance rule): one object a module, kept in memory,
// written at most once an hour and when a module stops, to one file of version 1 (0600, replaced atomically, never a
// synchronous call), nothing at all done until something is counted, and only a type, an app id and a count kept,
// never a path or a title. GNOME Shell's modules are not run here: tally.js is loaded with stand-ins for GLib and Gio
// whose file calls are asynchronous, as Gio's are, and which record every call.
//   node build_files/shared/test-tally.mjs
// A failure throws, which makes node exit with an error.

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {pathToFileURL} from 'node:url';

const fail = what => { throw new Error(`test-tally: ${what}`); };
const check = (ok, what) => { if (!ok) fail(what); };
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'tally-'));
const source = fs.readFileSync(new URL('../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules/lib/tally.js', import.meta.url), 'utf8');

// Nothing in the file may wait for the disk or a process
const code = source.split('\n').filter(line => !/^\s*\/\//.test(line)).join('\n');
check(!/[a-z0-9]_sync\(|file_get_contents|file_set_contents|mkdir_with_parents|\.communicate|Gio\.Settings|spawn/.test(code),
    'tally.js waits for the disk, a process or makes settings');
check(source.includes("import Gio from 'gi://Gio';") && source.includes("import GLib from 'gi://GLib';"), 'the imports changed');

const calls = [];
const timers = new Map();
let nextTimer = 1;
let stateDir = null;
let failWrites = 0;

class IOError extends Error {
    constructor(code, message) {
        super(message);
        this.code = code;
    }
    matches(domain, code) {
        return domain === stand_ins.Gio.IOErrorEnum && code === this.code;
    }
}

const later = fn => setImmediate(fn);
const stand_ins = {
    GLib: {
        PRIORITY_LOW: 300,
        PRIORITY_DEFAULT: 0,
        SOURCE_REMOVE: false,
        get_user_state_dir: () => { calls.push(['get_user_state_dir']); return stateDir; },
        build_filenamev: parts => parts.join('/'),
        path_get_dirname: p => path.dirname(p),
        timeout_add_seconds: (priority, seconds, fn) => {
            calls.push(['timeout_add_seconds', priority, seconds]);
            const id = nextTimer++;
            timers.set(id, {priority, seconds, fn});
            return id;
        },
        source_remove: id => {
            calls.push(['source_remove', id]);
            if (!timers.delete(id))
                fail(`source_remove of a source that is not there (${id})`);
        },
        Bytes: class {
            constructor(data) { this.data = data; }
        },
    },
    Gio: {
        IOErrorEnum: {NOT_FOUND: 1, EXISTS: 2, PERMISSION_DENIED: 14},
        FileCreateFlags: {NONE: 0, PRIVATE: 1, REPLACE_DESTINATION: 2},
        File: {new_for_path: p => ({
            load_contents_async(cancellable, callback) {
                calls.push(['load', p]);
                later(() => callback(this, null));
            },
            load_contents_finish() {
                if (!fs.existsSync(p))
                    throw new IOError(1, 'No such file');
                // As GJS gives it: the boolean, then the contents and the etag
                return [true, new Uint8Array(fs.readFileSync(p)), null];
            },
            make_directory_async(priority, cancellable, callback) {
                calls.push(['mkdir', p]);
                later(() => callback(this, null));
            },
            make_directory_finish() {
                if (fs.existsSync(p))
                    throw new IOError(2, 'Exists');
                if (!fs.existsSync(path.dirname(p)))
                    throw new IOError(1, 'No parent');
                fs.mkdirSync(p, {mode: 0o700});
                return true;
            },
            replace_contents_bytes_async(bytes, etag, backup, flags, cancellable, callback) {
                calls.push(['replace', p, flags, backup]);
                this._bytes = bytes;
                this._flags = flags;
                later(() => callback(this, null));
            },
            replace_contents_finish() {
                if (failWrites > 0) {
                    failWrites--;
                    throw new IOError(14, 'Permission denied');
                }
                // As Gio does: a temporary file beside it (0600 with PRIVATE), then a rename over the old one
                const temp = `${p}.goutputstream-test`;
                fs.writeFileSync(temp, this._bytes.data, {mode: this._flags & 1 ? 0o600 : 0o644});
                fs.renameSync(temp, p);
                return [true, null];
            },
        })},
    },
};
globalThis.stand_ins = stand_ins;

const patched = source
    .replace("import Gio from 'gi://Gio';", 'const Gio = globalThis.stand_ins.Gio;')
    .replace("import GLib from 'gi://GLib';", 'const GLib = globalThis.stand_ins.GLib;');
let copies = 0;
// A fresh tally.js (its store is at module scope) over a fresh state folder
async function fresh(setup) {
    stateDir = path.join(root, `state-${++copies}`);
    fs.mkdirSync(stateDir);
    setup?.(path.join(stateDir, 'amethystora'));
    calls.length = 0;
    timers.clear();
    const file = path.join(root, `tally-${copies}.mjs`);
    fs.writeFileSync(file, patched);
    return import(pathToFileURL(file).href);
}
const settle = () => new Promise(resolve => setTimeout(resolve, 20));
const fire = () => {
    check(timers.size === 1, `one timer was expected, there are ${timers.size}`);
    const [[id, timer]] = timers;
    timers.delete(id);
    if (timer.fn() !== false)
        fail('the hour\'s timer asked to run again');
};
const fileOf = () => path.join(stateDir, 'amethystora', 'tally.json');
const readFile = () => JSON.parse(fs.readFileSync(fileOf(), 'utf8'));
const writes = () => calls.filter(c => c[0] === 'replace').length;
const warnings = [];
console.warn = message => warnings.push(message);

// 1. Off costs nothing: making the objects reads nothing, asks GLib nothing and starts no timer
{
    const T = await fresh();
    const strip = T.tally('strip');
    T.tally('notify');
    await settle();
    check(calls.length === 0, `tally() did something: ${JSON.stringify(calls)}`);
    check(T._storeState() === null, 'a store exists before any count');
    // ...and a stop with nothing counted does nothing either
    strip.stop();
    await settle();
    check(calls.length === 0 && timers.size === 0, 'a stop with nothing counted did something');
    // Bad module names are a programmer's error
    for (const bad of ['', 'Strip', 'a/b', '../x', 'a b', 'x'.repeat(41)]) {
        let threw = false;
        try {
            T.tally(bad);
        } catch {
            threw = true;
        }
        check(threw, `tally("${bad}") was accepted`);
    }
}

// 2. Counting: the file is read once, one hour's timer at low priority, and nothing is written before it fires
{
    const T = await fresh();
    const strip = T.tally('strip');
    check(strip.add('widths-given', 'org.gnome.Nautilus') === 1, 'the first count is not 1');
    check(strip.add('widths-given', 'org.gnome.Nautilus') === 2, 'the second count is not 2');
    check(strip.add('widths-given', 'kitty', 3) === 3, 'a step of 3 is not 3');
    await settle();
    check(calls.filter(c => c[0] === 'load').length === 1, 'the file was read more than once');
    const added = calls.filter(c => c[0] === 'timeout_add_seconds');
    check(added.length === 1 && added[0][1] === 300 && added[0][2] === 3600, `not one low hour timer: ${JSON.stringify(added)}`);
    check(writes() === 0, 'written before the hour');
    check(strip.get('widths-given', 'org.gnome.Nautilus') === 2, 'get() does not see the count');
    check(strip.get('widths-given', 'org.gnome.Files') === 0, 'an app never counted is not 0');
    // The hour comes: one write, version 1, 0600, replaced with PRIVATE | REPLACE_DESTINATION and no backup
    fire();
    await settle();
    check(writes() === 1, `${writes()} writes at the hour`);
    const replace = calls.find(c => c[0] === 'replace');
    check(replace[2] === 3 && replace[3] === false, 'the file is not written private, replacing, without a backup');
    check((fs.statSync(fileOf()).mode & 0o777) === 0o600, 'the file is not 0600');
    const data = readFile();
    check(data.version === 1, 'the file has no version 1');
    check(JSON.stringify(data.tallies) === JSON.stringify({strip: {'widths-given': {'org.gnome.Nautilus': 2, kitty: 3}}}),
        `the file holds something else: ${JSON.stringify(data)}`);
    check(fs.readdirSync(path.dirname(fileOf())).length === 1, 'a temporary file was left beside it');
    // After the write no timer is left, and nothing more is done until the next count
    check(timers.size === 0, 'a timer is left after the write');
    calls.length = 0;
    await settle();
    check(calls.length === 0, 'something ran with nothing counted');
    // The next count starts the hour again; a stop then writes at once and removes the timer
    strip.add('widths-given', 'kitty');
    check(timers.size === 1, 'the next count started no timer');
    strip.stop();
    check(timers.size === 0, 'the stop left the timer');
    await settle();
    check(writes() === 1 && readFile().tallies.strip['widths-given'].kitty === 4, 'the stop did not write the count');
    // The same object counts again after a stop (a lock, then the unlock)
    check(strip.add('widths-given', 'kitty') === 5, 'counting after a stop does not go on from the count');
    fire();
    await settle();
    check(readFile().tallies.strip['widths-given'].kitty === 5, 'the count after the unlock was not written');
}

// 3. Only a type, an app id and a count: a path, a title, a page, a home is refused and nothing is kept
{
    const T = await fresh();
    const notify = T.tally('notify');
    const refused = ['/home/someone/secret.txt', '~/Documents', 'file:///etc/passwd', 'https://example.com/page',
        'C:\\Users\\x', 'My Document - Editor', '..', '../etc', 'a..b', '.hidden', '', 'x'.repeat(129), 'tab\there',
        'line\nbreak', 'name/with/slash', 'quote"d'];
    for (const app of refused)
        check(notify.add('dismissed-unopened', app) === null, `"${app}" was counted`);
    for (const type of ['Dismissed', 'a/b', '', 'with space'])
        check(notify.add(type, 'org.gnome.Nautilus') === null, `the type "${type}" was accepted`);
    for (const step of [0, -1, 1.5, 1001, NaN, '2'])
        check(notify.add('dismissed-unopened', 'kitty', step) === null, `the step ${step} was accepted`);
    check(T._storeState() === null, 'a refused count made the store');
    check(calls.length === 0 && timers.size === 0, 'a refused count did something');
    check(warnings.length > 0, 'a refused count was not said');
    // What an app id may be: desktop ids, Flatpak ids, window classes
    for (const app of ['org.mozilla.firefox', 'org.gnome.Nautilus.desktop', 'kitty', 'steam_app_570', 'com.github.x-y+z',
        'Code', 'jetbrains-idea-ce'])
        check(notify.add('dismissed-unopened', app) === 1, `the app id "${app}" was refused`);
    notify.stop();
    await settle();
    const text = fs.readFileSync(fileOf(), 'utf8');
    for (const app of refused.filter(a => a.length > 2))
        check(!text.includes(app), `"${app}" reached the file`);
}

// 4. Two modules, one file and one writer; several stops at once make one write
{
    const T = await fresh();
    const a = T.tally('strip');
    const b = T.tally('notify');
    a.add('widths-given', 'kitty');
    b.add('dismissed-unopened', 'org.gnome.Nautilus', 20);
    check(timers.size === 1, 'two modules made two timers');
    // The extension's disable stops every module in one pass
    b.stop();
    a.stop();
    await settle();
    check(writes() === 1, `two stops at once wrote ${writes()} times`);
    const data = readFile();
    check(data.tallies.strip['widths-given'].kitty === 1 && data.tallies.notify['dismissed-unopened']['org.gnome.Nautilus'] === 20,
        `the two modules' counts are not in the one file: ${JSON.stringify(data)}`);
    check(timers.size === 0 && T._storeState().open.length === 0, 'something is left after both stopped');
    // forget: one app, then a whole type
    b.add('dismissed-unopened', 'kitty');
    b.forget('dismissed-unopened', 'org.gnome.Nautilus');
    check(b.get('dismissed-unopened', 'org.gnome.Nautilus') === 0, 'forget(app) kept the count');
    a.forget('widths-given');
    check(a.entries('widths-given').length === 0, 'forget(type) kept the type');
    b.stop();
    await settle();
    check(JSON.stringify(readFile().tallies) === JSON.stringify({notify: {'dismissed-unopened': {kitty: 1}}}),
        `forget did not reach the file: ${JSON.stringify(readFile())}`);
}

// 5. What the file holds is added to; counts made before it was read are not lost; what does not fit is dropped
{
    const T = await fresh(folder => {
        fs.mkdirSync(folder, {mode: 0o700});
        fs.writeFileSync(path.join(folder, 'tally.json'), JSON.stringify({version: 1, tallies: {
            strip: {'widths-given': {kitty: 4, '/etc/passwd': 3, 'org.x': -1, 'org.y': 2.5, 'org.z': 'many'}, 'Bad Type': {kitty: 1}},
            'Bad Owner': {x: {kitty: 1}},
            look: {'long-way': {'org.gnome.Nautilus': 2}, gone: {kitty: 9}},
        }}));
    });
    const strip = T.tally('strip');
    const look = T.tally('look');
    // Before the file is read: this session's count alone
    check(strip.add('widths-given', 'kitty') === 1, 'a count before the read is not this session\'s');
    look.forget('gone');
    await strip.ready();
    check(strip.get('widths-given', 'kitty') === 5, `the file's count was not added to: ${strip.get('widths-given', 'kitty')}`);
    check(look.get('long-way', 'org.gnome.Nautilus') === 2, 'another module\'s saved count was lost');
    check(look.get('gone', 'kitty') === 0, 'a type forgotten before the read came back');
    strip.stop();
    look.stop();
    await settle();
    const data = readFile();
    check(JSON.stringify(data.tallies) === JSON.stringify({strip: {'widths-given': {kitty: 5}}, look: {'long-way': {'org.gnome.Nautilus': 2}}}),
        `what did not fit was kept: ${JSON.stringify(data)}`);
}

// 6. A file of a newer version is read and never written over; a broken file starts again
{
    const newer = {version: 2, tallies: {strip: {'widths-given': {kitty: 7}}}, more: 'of version 2'};
    const T = await fresh(folder => {
        fs.mkdirSync(folder);
        fs.writeFileSync(path.join(folder, 'tally.json'), JSON.stringify(newer));
    });
    const strip = T.tally('strip');
    strip.add('widths-given', 'kitty');
    await strip.ready();
    check(strip.get('widths-given', 'kitty') === 8, 'a newer file\'s counts were not read');
    strip.stop();
    await settle();
    check(writes() === 0 && JSON.stringify(readFile()) === JSON.stringify(newer), 'a newer version was written over');
}
{
    const T = await fresh(folder => {
        fs.mkdirSync(folder);
        fs.writeFileSync(path.join(folder, 'tally.json'), '{not json');
    });
    const strip = T.tally('strip');
    strip.add('widths-given', 'kitty');
    strip.stop();
    await settle();
    check(readFile().version === 1 && readFile().tallies.strip['widths-given'].kitty === 1, 'a broken file was not started again');
}

// 7. The folder is made when it is not there (asynchronously, one level at a time); a failed write is tried at the next hour
{
    const T = await fresh();
    stateDir = path.join(stateDir, 'deeper', 'state');
    const strip = T.tally('strip');
    strip.add('widths-given', 'kitty');
    failWrites = 1;
    strip.stop();
    await settle();
    check(failWrites === 0 && !fs.existsSync(fileOf()), 'the failing write was not tried');
    check(timers.size === 1, 'a failed write was not tried again at the next hour');
    fire();
    await settle();
    check(readFile().tallies.strip['widths-given'].kitty === 1, 'the write after a failure did not happen');
    check(calls.filter(c => c[0] === 'mkdir').length >= 3, 'the folders were not made one level at a time');
}

// 8. A type keeps at most MAX_APPS apps, the smallest counts going first; a count stops at MAX_COUNT
{
    const T = await fresh();
    const apps = T.tally('apps');
    for (let i = 0; i < T.MAX_APPS; i++)
        apps.add('same-app-twice', `org.app.n${i}`, 2);
    apps.add('same-app-twice', 'org.app.new');
    check(apps.entries('same-app-twice').length === T.MAX_APPS, 'more than MAX_APPS apps kept');
    check(apps.get('same-app-twice', 'org.app.new') === 0, 'the smallest count was not the one to go');
    for (let i = 0; i < 1001; i++)
        apps.add('big', 'kitty', 1000);
    check(apps.get('big', 'kitty') === T.MAX_COUNT, 'a count passed MAX_COUNT');
    apps.stop();
    await settle();
    check(Object.keys(readFile().tallies.apps['same-app-twice']).length === T.MAX_APPS, 'the file holds more than MAX_APPS apps');
}

fs.rmSync(root, {recursive: true, force: true});
console.log('test-tally: ok');
