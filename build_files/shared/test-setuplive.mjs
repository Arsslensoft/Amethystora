// Edit it as text, see it at once (R9-11, modules/setuplive.js and setuplive/outcome.js): off watches nothing; on, one file
// monitor on the one file and nothing else until it changes; a save's steps make one run, half a second after the last,
// of `ame setup apply --live` as the setup file, never two at once; a mistake is one notification with what is wrong and
// nothing logged; turned off, the monitor, the wait and the run's answer go. GNOME Shell is not run here: the module is
// loaded with stand-ins for Gio, GLib, Main and MessageTray, which record every call.
//   node build_files/shared/test-setuplive.mjs
// A failure throws, which makes node exit with an error.

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {pathToFileURL} from 'node:url';

const fail = what => { throw new Error(`test-setuplive: ${what}`); };
const check = (ok, what) => { if (!ok) fail(what); };
const UI = new URL('../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/', import.meta.url);
const source = fs.readFileSync(new URL('modules/setuplive.js', UI), 'utf8');
const outcomeSource = fs.readFileSync(new URL('modules/setuplive/outcome.js', UI), 'utf8');

// Nothing in the files may wait for the disk or a process, log what the file said, or reach the network
for (const [name, text] of [['setuplive.js', source], ['outcome.js', outcomeSource]]) {
    const code = text.split('\n').filter(line => !/^\s*\/\//.test(line)).join('\n');
    check(!/[a-z0-9]_sync\(|file_get_contents|file_set_contents|console\.(log|warn|error|debug)|\blog\(|spawn_command_line/.test(code),
        `${name} waits, logs or spawns through a shell`);
}
check(!/^import /m.test(outcomeSource), 'outcome.js imports something, so Node cannot run it');

String.prototype.format = function (...args) {
    let i = 0;
    return this.replace(/%[sd]/g, () => String(args[i++]));
};
const _ = s => s;
const ngettext = (one, many, n) => (n === 1 ? one : many);

const calls = [];
const timers = new Map();
let nextTimer = 1;
const processes = [];
const notifications = [];

class Signals {
    constructor() { this._handlers = []; }
    connectObject(signal, handler, owner) { this._handlers.push({signal, handler, owner}); }
    connect(signal, handler) { this._handlers.push({signal, handler}); return this._handlers.length; }
    disconnectObject(owner) { this._handlers = this._handlers.filter(h => h.owner !== owner); }
    emit(signal, ...args) { for (const h of [...this._handlers]) if (h.signal === signal) h.handler(this, ...args); }
}

const Event = {CHANGED: 0, CHANGES_DONE_HINT: 1, DELETED: 2, CREATED: 3, ATTRIBUTE_CHANGED: 4, MOVED_IN: 9, RENAMED: 8};
const stand_ins = {
    Gio: {
        FileMonitorEvent: Event,
        FileMonitorFlags: {NONE: 0, WATCH_MOVES: 8},
        SubprocessFlags: {NONE: 0, STDOUT_PIPE: 2, STDERR_PIPE: 8},
        File: {
            new_for_path(p) {
                return {
                    monitor_file(flags) {
                        const monitor = new Signals();
                        monitor.path = p;
                        monitor.flags = flags;
                        monitor.cancelled = false;
                        monitor.cancel = () => { monitor.cancelled = true; calls.push(['cancel-monitor']); };
                        calls.push(['monitor', p, flags]);
                        stand_ins.monitors.push(monitor);
                        return monitor;
                    },
                };
            },
        },
        Cancellable: class {
            constructor() { this.cancelled = false; }
            cancel() { this.cancelled = true; }
            is_cancelled() { return this.cancelled; }
        },
        Subprocess: {
            new(argv, flags) {
                calls.push(['run', argv.join(' '), flags]);
                const process = {argv, ok: true, stdout: '', stderr: '', read: null, exited: null, alive: true};
                // The answer is read, and the process ends: done() does both, in that order; exit() and answered() one each
                process.communicate_utf8_async = (input, cancellable, callback) => { process.read = () => callback(process, null); process.cancellable = cancellable; };
                process.wait_async = (cancellable, callback) => { check(cancellable === null, 'the wait for the end can be cancelled'); process.exited = callback; };
                process.exit = () => { process.alive = false; process.exited(process, null); };
                process.answered = () => process.read();
                process.done = () => { process.answered(); process.exit(); };
                process.communicate_utf8_finish = () => [true, process.stdout, process.stderr];
                process.get_successful = () => process.ok;
                processes.push(process);
                return process;
            },
        },
    },
    GLib: {
        PRIORITY_DEFAULT: 0,
        SOURCE_REMOVE: false,
        build_filenamev: parts => parts.join('/'),
        get_user_config_dir: () => '/home/a/.config',
        timeout_add(priority, ms, callback) {
            const id = nextTimer++;
            timers.set(id, {ms, callback});
            calls.push(['timeout', ms]);
            return id;
        },
        source_remove(id) {
            check(timers.has(id), 'removed a wait that is not there');
            timers.delete(id);
        },
    },
    Main: {messageTray: {add() { calls.push(['source']); }}},
    MessageTray: {
        Source: class extends Signals {
            constructor(props) { super(); this.props = props; }
            addNotification(n) { notifications.push(n); }
            destroy() { this.emit('destroy'); }
        },
        Notification: class extends Signals {
            constructor(props) { super(); Object.assign(this, props); this.actions = []; this.destroyed = false; }
            addAction(label, callback) { this.actions.push([label, callback]); }
            destroy() { this.destroyed = true; this.emit('destroy'); }
        },
    },
    monitors: [],
};
globalThis.stand_ins = stand_ins;

const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'setuplive-'));
fs.mkdirSync(path.join(dir, 'setuplive'));
fs.writeFileSync(path.join(dir, 'setuplive', 'outcome.js'), outcomeSource);
const patched = source
    .replace("import Gio from 'gi://Gio';", 'const Gio = globalThis.stand_ins.Gio;')
    .replace("import GLib from 'gi://GLib';", 'const GLib = globalThis.stand_ins.GLib;')
    .replace("import {gettext as _, ngettext} from 'resource:///org/gnome/shell/extensions/extension.js';",
        'const _ = s => s; const ngettext = (a, b, n) => (n === 1 ? a : b);')
    .replace("import * as Main from 'resource:///org/gnome/shell/ui/main.js';", 'const Main = globalThis.stand_ins.Main;')
    .replace("import * as MessageTray from 'resource:///org/gnome/shell/ui/messageTray.js';", 'const MessageTray = globalThis.stand_ins.MessageTray;');
check(!/^import .*(gi|resource):/m.test(patched), 'the imports changed');
fs.writeFileSync(path.join(dir, 'setuplive.js'), patched);
const {SetupLive} = await import(pathToFileURL(path.join(dir, 'setuplive.js')).href);
const {outcome} = await import(pathToFileURL(path.join(dir, 'setuplive', 'outcome.js')).href);

class Settings extends Signals {
    constructor(live) { super(); this.live = live; this.disposed = false; }
    get_boolean(key) { check(key === 'live', `read ${key}`); return this.live; }
    set(live) { this.live = live; this.emit('changed::live'); }
    run_dispose() { this.disposed = true; }
}
let settings;
const ext = {getSettings(schema) { check(schema === 'org.gnome.shell.extensions.amethystora-ui.setup', schema); settings = new Settings(false); return settings; }};
const fire = () => { const [id, timer] = [...timers.entries()].at(-1); timers.delete(id); timer.callback(); };

// Off: nothing watched, nothing waits, nothing runs
const module = new SetupLive(ext);
module.enable();
check(calls.length === 0 && timers.size === 0, `off did ${JSON.stringify(calls)}`);

// On: one monitor on the one file, watching moves (an editor's save is often a copy moved over it)
settings.set(true);
check(calls.length === 1 && calls[0][0] === 'monitor' && calls[0][1] === '/home/a/.config/amethystora/setup.json' && calls[0][2] === 8,
    `on did ${JSON.stringify(calls)}`);
settings.set(true);
check(calls.length === 1, 'a second monitor');
const monitor = stand_ins.monitors[0];

// A save in several steps: one wait of half a second after the last, then one run as the setup file
for (const event of [Event.CREATED, Event.CHANGED, Event.CHANGED, Event.CHANGES_DONE_HINT])
    monitor.emit('changed', null, null, event);
monitor.emit('changed', null, null, Event.DELETED);
monitor.emit('changed', null, null, Event.ATTRIBUTE_CHANGED);
check(timers.size === 1 && [...timers.values()][0].ms === 500, 'the steps of a save did not make one wait');
check(!calls.some(c => c[0] === 'run'), 'ran before the wait');
fire();
const runs = () => calls.filter(c => c[0] === 'run');
check(runs().length === 1 && runs()[0][1] === 'env AMETHYSTORA_BY=setup-file ame setup apply --live', `ran ${JSON.stringify(runs())}`);
check(runs()[0][2] === 10, 'its output and errors are not read apart');

// Saved again while it runs: not a second run at once, one more after it
monitor.emit('changed', null, null, Event.MOVED_IN);
fire();
check(runs().length === 1, 'two runs at once');
const CANARY = 'CANARY-R9-11';
processes[0].ok = false;
processes[0].stderr = `/home/a/.config/amethystora/setup.json is not a setup file this version of Amethystora reads:\n  settings.dock.magnify is one of lift, off (${CANARY})\n`;
processes[0].done();
check(notifications.length === 1 && notifications[0].title === 'setup.json not applied', 'a mistake was not said');
check(notifications[0].body.includes('settings.dock.magnify') && notifications[0].body.includes('Nothing was changed'), 'the mistake is not in its words');
check(notifications[0].actions.length === 0, 'a mistake offers a terminal');
check(runs().length === 2, 'the save made meanwhile was not applied after');

// Right this time, with apps waiting: the last notification only, offering the terminal
processes[1].stdout = '{"set":2,"waiting":1,"failed":[]}\n';
processes[1].done();
check(notifications[0].destroyed && notifications.length === 2 && notifications[1].actions.length === 1, 'the waiting apps');
check(notifications[1].body.startsWith('1 app or package waits'), notifications[1].body);
notifications[1].actions[0][1]();
check(runs().at(-1)[1] === '/usr/libexec/amethystora-in-terminal ame setup apply', 'the terminal');

// All set, nothing waits: nothing to say, and the last notification goes
monitor.emit('changed', null, null, Event.CHANGES_DONE_HINT);
fire();
processes.at(-1).stdout = '{"set":3,"waiting":0,"failed":[]}';
processes.at(-1).done();
check(notifications.length === 2 && notifications[1].destroyed, 'said something about a good save');

// Off while it runs: the monitor and the wait go, and its answer is not said
monitor.emit('changed', null, null, Event.CHANGED);
fire();
monitor.emit('changed', null, null, Event.CHANGED);
const running = processes.at(-1);
settings.set(false);
check(monitor.cancelled && timers.size === 0, 'off left the monitor or the wait');
check(running.cancellable.is_cancelled(), 'off left the run being read');
// On again before that run has ended: a save waits for it, never two at once, and runs once it has
settings.set(true);
const monitor2 = stand_ins.monitors.at(-1);
check(monitor2 !== monitor, 'on again did not watch again');
monitor2.emit('changed', null, null, Event.CHANGED);
fire();
const before = runs().length;
check(processes.at(-1) === running, 'ran again while the run turned off still runs');
running.ok = false;
running.stderr = 'late';
running.answered();
check(notifications.length === 2, 'said a run after it was turned off');
check(runs().length === before, 'ran again before the earlier run ended');
running.exit();
check(runs().length === before + 1, 'the save made while the earlier run ended was not applied');
processes.at(-1).done();

// A run whose process ends before its answer is read: free only once both are done
monitor2.emit('changed', null, null, Event.CHANGED);
fire();
const early = processes.at(-1);
early.exit();
monitor2.emit('changed', null, null, Event.CHANGED);
fire();
check(processes.at(-1) === early, 'ran again before the answer was read');
early.stdout = '{"set":1,"waiting":0,"failed":[]}';
early.answered();
check(processes.at(-1) !== early, 'the save made meanwhile was not applied');
processes.at(-1).done();

// disable while a run runs, enable again (a lock and an unlock): the new one waits for the old run too
monitor2.emit('changed', null, null, Event.CHANGED);
fire();
const old = processes.at(-1);
module.disable();
module.enable();
settings.set(true);
stand_ins.monitors.at(-1).emit('changed', null, null, Event.CHANGED);
fire();
check(processes.at(-1) === old, 'a new enable ran beside the old run');
old.done();
check(processes.at(-1) !== old, 'the new enable\'s save was not applied after the old run');
processes.at(-1).done();

// disable: settings disposed, twice is harmless
module.disable();
module.disable();
check(settings.disposed, 'the settings were not disposed');

// outcome: the JSON line, the reasons kept short, a part that failed
const long = Array.from({length: 40}, (_, i) => `line ${i} ${'x'.repeat(40)}`).join('\n');
const said = outcome({ok: false, stdout: '', stderr: long}, _, ngettext);
check(said.body.split('\n').length <= 9 && said.body.length < 700, 'a long reason is not shortened');
check(outcome({ok: false, stdout: '{"set":1,"waiting":0,"failed":["the theme"]}', stderr: ''}, _, ngettext).title === 'setup.json applied, except a part', 'a failed part');
check(outcome({ok: true, stdout: 'garbage', stderr: ''}, _, ngettext) === null, 'garbage said something');
check(outcome({ok: false, stdout: '', stderr: ''}, _, ngettext).body.startsWith('It could not be read.'), 'an empty reason');
const justSaid = outcome({ok: false, stdout: '', stderr: 'setup.json is not JSON: line 3\nerror: Recipe `apply` failed on line 24 with exit code 1\n'}, _, ngettext);
check(justSaid.body.startsWith('setup.json is not JSON: line 3\nNothing was changed'), `just's own line was said: ${justSaid.body}`);
check(outcome({ok: false, stdout: '', stderr: 'error: Recipe `apply` failed on line 24 with exit code 1'}, _, ngettext).body.startsWith('It could not be read.'), 'only just\'s line');

fs.rmSync(dir, {recursive: true, force: true});
console.log('setuplive: ok');
