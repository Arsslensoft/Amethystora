// Rest what you're not looking at (R8-19, rest-hidden, offered and off; the apps in rest-apps). On battery, an app chosen
// for it (the window menu's "Rest this app while off the screen") is paused once every window of it has been off the
// screen for AFTER_S: scrolled wholly off the visible part of the strip, minimized, or on a workspace no screen shows.
// It is resumed the moment the strip glides towards one of its windows, one of them is focused (the dock, the overview,
// Alt+Tab, a notification's window), the calendar's notifications open, a search starts (for an app that answers
// searches), the computer goes on mains, or the switch goes off.
//
// A paused app is its own scope's processes frozen by the kernel (cgroup.freeze of the app-….scope systemd gave it,
// which the account owns, and the sibling scopes of the same Flatpak): it uses no processor and sends nothing,
// notifications included, until it is resumed. Never an app that may be making or taking sound, a picture or the screen:
// while the microphone or the camera is in use or the screen is shared or recorded, nothing rests (and when the shell
// cannot tell, nothing rests); an app playing sound does not, nor one a media player of its own says is playing, nor
// one that holds an inhibitor (a download, a backup); when a sound playing cannot be told to be another app's, nothing
// rests either. Never a scope that is not an app's own, nor the shell's, nor one that holds a window of another app
// (an app another app started shares its scope), nor one that holds a window on the screen.
//
// A scope frozen is written to $XDG_RUNTIME_DIR/amethystora/resting first, and that list is thawed at the next start of
// the shell: a frozen process ignores SIGTERM, and a single-instance app could not be started again after a crash. The
// writes of one scope are made one after the other, so a thaw never lands before the freeze it follows.
//
// Nothing runs while the switch is off or the computer is on mains: on, three signals that only look at what is resting;
// one check when the strip comes to rest, one timer per app waiting to rest, and the files written are the kernel's own
// and the list above. Nothing else is stored.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Gvc from 'gi://Gvc';
import Shell from 'gi://Shell';

import {InjectionManager} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as Volume from 'resource:///org/gnome/shell/ui/status/volume.js';

import {config} from './config.js';

// How long every window of an app is off the screen before it rests
export const AFTER_S = 300;
// The most processes a scope may hold for each to be looked at (a session each, once, when it rests)
const MOST_PIDS = 256;
// The sound of these is never an app's own
const NOT_APPS = ['org.gnome.Shell', 'org.gnome.VolumeControl', 'org.PulseAudio.pavucontrol'];
const LEVEL_METERS = ['org.gnome.VolumeControl', 'org.PulseAudio.pavucontrol'];

const decoder = new TextDecoder();
const encoder = new TextEncoder();
// Where the scopes frozen are written, for the next start of the shell
const RESTING = GLib.build_filenamev([GLib.get_user_runtime_dir(), 'amethystora', 'resting']);

// The scope a /proc/PID/cgroup names, when it is an app's own of this account (/user.slice/user-N.slice/user@N.service/
// …/app.slice/app-….scope), else null
const APP_SCOPE = /^\/user\.slice\/user-\d+\.slice\/user@\d+\.service\/(?:[A-Za-z0-9._-]+\/)*app\.slice\/app-[A-Za-z0-9._\\-]+\.scope$/;
export function scopeOf(cgroup) {
    const line = (cgroup ?? '').split('\n').find(l => l.startsWith('0::')) ?? '';
    const path = line.slice(3).trim();
    return APP_SCOPE.test(path) && !path.includes('..') ? path : null;
}

// The session in a /proc/PID/stat line ("pid (name) state ppid pgrp session ..."), or 0
export function sessionOf(stat) {
    const close = (stat ?? '').lastIndexOf(')');
    if (close < 0)
        return 0;
    const session = Number.parseInt(stat.slice(close + 2).split(' ')[3], 10);
    return Number.isInteger(session) && session > 0 ? session : 0;
}

// Whether a sound's own names (its application id and name, as the sound server has them) are an app's (its id
// without .desktop, the last part of that id, its name): any case
export function soundOf(stream, app) {
    const said = [stream.id, stream.name].filter(Boolean).map(s => s.toLowerCase());
    const id = (app.id ?? '').replace(/\.desktop$/, '').toLowerCase();
    const names = [id, id.split('.').pop(), (app.name ?? '').toLowerCase()].filter(Boolean);
    return said.some(s => names.includes(s));
}

// What keeps each app awake: {all: true} when nothing may rest, else the apps (by id) a sound belongs to
export function awake(sounds, apps, {recording = false, camera = false, screen = false} = {}) {
    if (recording || camera || screen)
        return {all: true, apps: new Set()};
    const kept = new Set();
    for (const sound of sounds) {
        const owner = apps.find(app => soundOf(sound, app));
        if (!owner)
            return {all: true, apps: new Set()};
        kept.add(owner.id);
    }
    return {all: false, apps: kept};
}

// The pids a cgroup.procs holds
export function pidsOf(text) {
    return new Set((text ?? '').split('\n').map(n => Number.parseInt(n, 10)).filter(n => Number.isInteger(n) && n > 0));
}

// The scopes of the same Flatpak as this one (app-flatpak-ID-N.scope), from the names in its slice; none for any other scope
export function siblingsOf(scope, names) {
    const dir = scope.slice(0, scope.lastIndexOf('/'));
    const match = /^app-flatpak-(.+)-\d+\.scope$/.exec(scope.slice(scope.lastIndexOf('/') + 1));
    if (!match)
        return [];
    const own = new RegExp(`^app-flatpak-${match[1].replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}-\\d+\\.scope$`);
    return names.filter(n => own.test(n) && `${dir}/${n}` !== scope && scopeOf(`0::${dir}/${n}`)).map(n => `${dir}/${n}`);
}

// Whether a media player (its bus name and process) is this app's, or cannot be told not to be: its process is one of
// the scope's, its name names the app, or its process is unknown
export function playerOwns(player, app, procs) {
    if (!player.pid || procs.has(player.pid))
        return true;
    const tail = player.name.replace(/^org\.mpris\.MediaPlayer2\./, '').replace(/\.instance.*$/, '');
    return soundOf({id: tail, name: tail}, app);
}

// Whether an inhibitor's app id (a desktop file id or a Flatpak's) is this app's
export function inhibitorOwns(appId, app) {
    return !!appId && soundOf({id: appId.replace(/\.desktop$/, ''), name: null}, app);
}

function readLater(path) {
    return new Promise(resolve => {
        Gio.File.new_for_path(path).load_contents_async(null, (file, result) => {
            try {
                resolve(decoder.decode(file.load_contents_finish(result)[1]));
            } catch {
                resolve(null);
            }
        });
    });
}

// The names in a folder, none when it cannot be read
function namesIn(path) {
    return new Promise(resolve => {
        Gio.File.new_for_path(path).enumerate_children_async('standard::name', Gio.FileQueryInfoFlags.NONE, GLib.PRIORITY_LOW, null, (dir, result) => {
            let children;
            try {
                children = dir.enumerate_children_finish(result);
            } catch {
                resolve([]);
                return;
            }
            children.next_files_async(1000, GLib.PRIORITY_LOW, null, (list, done) => {
                let infos = [];
                try {
                    infos = list.next_files_finish(done);
                } catch {}
                children.close_async(GLib.PRIORITY_LOW, null, () => {});
                resolve(infos.map(i => i.get_name()));
            });
        });
    });
}

// A D-Bus call on the session bus, without waiting: the reply's value, or a rejection (a timeout is 2 s)
function ask(name, path, iface, method, args, type) {
    return new Promise((resolve, reject) => {
        Gio.DBus.session.call(name, path, iface, method, args, GLib.VariantType.new(type), Gio.DBusCallFlags.NONE, 2000, null, (bus, result) => {
            try {
                resolve(bus.call_finish(result).deepUnpack());
            } catch (e) {
                reject(e);
            }
        });
    });
}

// The media players saying they are playing now, each with its bus name and process (0 when it cannot be told)
async function playersPlaying() {
    const [names] = await ask('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus', 'ListNames', null, '(as)');
    const playing = [];
    await Promise.all(names.filter(n => n.startsWith('org.mpris.MediaPlayer2.')).map(async name => {
        try {
            const [status] = await ask(name, '/org/mpris/MediaPlayer2', 'org.freedesktop.DBus.Properties', 'Get',
                new GLib.Variant('(ss)', ['org.mpris.MediaPlayer2.Player', 'PlaybackStatus']), '(v)');
            if (status?.deepUnpack?.() !== 'Playing')
                return;
        } catch {
            // One that does not answer is not making sound
            return;
        }
        let pid = 0;
        try {
            [pid] = await ask('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus', 'GetConnectionUnixProcessID',
                new GLib.Variant('(s)', [name]), '(u)');
        } catch {}
        playing.push({name, pid});
    }));
    return playing;
}

// The app ids that hold an inhibitor (a download, a backup, a video's wake lock)
async function inhibiting() {
    const [paths] = await ask('org.gnome.SessionManager', '/org/gnome/SessionManager', 'org.gnome.SessionManager', 'GetInhibitors', null, '(ao)');
    const ids = [];
    await Promise.all(paths.map(async path => {
        try {
            const [id] = await ask('org.gnome.SessionManager', path, 'org.gnome.SessionManager.Inhibitor', 'GetAppId', null, '(s)');
            ids.push(id);
        } catch {}
    }));
    return ids;
}

// What the scopes are frozen for: writes "1" or "0" into a scope's cgroup.freeze; true when the kernel has it
function writeFreeze(scope, on) {
    return new Promise(resolve => {
        Gio.File.new_for_path(`/sys/fs/cgroup${scope}/cgroup.freeze`).append_to_async(Gio.FileCreateFlags.NONE, GLib.PRIORITY_DEFAULT, null, (f, result) => {
            let stream;
            try {
                stream = f.append_to_finish(result);
            } catch (e) {
                resolve(e);
                return;
            }
            stream.write_bytes_async(new GLib.Bytes(encoder.encode(on ? '1\n' : '0\n')), GLib.PRIORITY_DEFAULT, null, (s, written) => {
                let error = true;
                try {
                    s.write_bytes_finish(written);
                    error = null;
                } catch (e) {
                    error = e;
                }
                s.close_async(GLib.PRIORITY_DEFAULT, null, (c, closed) => {
                    try {
                        c.close_finish(closed);
                    } catch {}
                    resolve(error);
                });
            });
        });
    });
}

// ---- The freezer, kept outside the class: a lock stops the extension, and its thaws must still land in order ----

// scope -> the end of the writes made to it so far
const lines = new Map();
// The scopes frozen now, and the end of the writes of the list of them
export const frozen = new Set();
let listed = Promise.resolve();
let recovered = false;
// The shell is going away: nothing freezes from then on
let closing = false;

function queued(scope, job) {
    const run = (lines.get(scope) ?? Promise.resolve()).then(job);
    const end = run.catch(() => {});
    lines.set(scope, end);
    end.then(() => {
        if (lines.get(scope) === end)
            lines.delete(scope);
    });
    return run;
}

// The list of scopes frozen: written whole, or removed when empty; true when it is as it should be
function writeList() {
    const job = listed.then(() => new Promise(resolve => {
        const file = Gio.File.new_for_path(RESTING);
        if (!frozen.size) {
            file.delete_async(GLib.PRIORITY_DEFAULT, null, (f, result) => {
                try {
                    f.delete_finish(result);
                } catch {}
                resolve(true);
            });
            return;
        }
        const write = () => file.replace_contents_bytes_async(new GLib.Bytes(encoder.encode(`${[...frozen].join('\n')}\n`)), null, false,
            Gio.FileCreateFlags.PRIVATE | Gio.FileCreateFlags.REPLACE_DESTINATION, null, (f, result) => {
                try {
                    f.replace_contents_finish(result);
                    resolve(true);
                } catch {
                    resolve(false);
                }
            });
        file.get_parent().make_directory_async(GLib.PRIORITY_DEFAULT, null, (dir, result) => {
            try {
                dir.make_directory_finish(result);
            } catch {}
            write();
        });
    }));
    listed = job.then(() => {});
    return job;
}

// Freeze a scope, after it is on the list; false (and off the list) when the list could not be written or the kernel refused
export function freeze(scope) {
    return queued(scope, async () => {
        if (closing)
            return false;
        frozen.add(scope);
        if (!await writeList()) {
            // Nothing frozen is left unrecorded: a crash could not thaw it
            frozen.delete(scope);
            await writeList();
            console.warn('Amethystora UI: a scope could not rest: its list could not be written');
            return false;
        }
        const error = await writeFreeze(scope, true);
        if (error) {
            frozen.delete(scope);
            await writeList();
            console.warn(`Amethystora UI: a scope could not rest: ${error?.message ?? 'refused'}`);
        }
        return !error;
    });
}

// Thaw a scope, then take it off the list (a scope that is gone has nothing to thaw)
export function thaw(scope) {
    return queued(scope, async () => {
        await writeFreeze(scope, false);
        if (frozen.delete(scope))
            await writeList();
    });
}

// The shell is going away: every scope frozen is thawed at once, writing before it returns (a few bytes into the
// kernel's own files; the only blocking write here, and only at the end). systemd thaws a unit it froze itself before
// stopping it; whether it does for a scope frozen by a write to cgroup.freeze is not known, so this does not rely on it
export function thawNow() {
    closing = true;
    for (const scope of [...frozen]) {
        try {
            const stream = Gio.File.new_for_path(`/sys/fs/cgroup${scope}/cgroup.freeze`).append_to(Gio.FileCreateFlags.NONE, null);
            stream.write_bytes(new GLib.Bytes(encoder.encode('0\n')), null);
            stream.close(null);
        } catch {}
        frozen.delete(scope);
    }
    try {
        Gio.File.new_for_path(RESTING).delete(null);
    } catch {}
}

// The start of the shell: scopes an earlier shell left frozen (it was killed or crashed while they rested) are thawed, once
export async function recover() {
    if (recovered)
        return;
    recovered = true;
    const text = await readLater(RESTING);
    if (text === null)
        return;
    const thaws = [];
    for (const line of text.split('\n')) {
        const scope = scopeOf(`0::${line.trim()}`);
        if (scope && !frozen.has(scope)) {
            console.warn('Amethystora UI: an app left resting by an earlier shell is resumed');
            thaws.push(thaw(scope));
        }
    }
    // The list goes once what it names is thawed
    await Promise.all(thaws);
    if (!frozen.size)
        await writeList();
}

export class Naps {
    constructor(engine) {
        this._engine = engine;
        this._disabled = false;
        // app id -> timeout, for the apps waiting to rest
        this._waiting = new Map();
        // app id -> the scopes frozen
        this._resting = new Map();
        // app id -> what a rest being prepared is: gone when the app is woken or this is disabled
        this._pending = new Map();
        // For a test: the battery as it would be
        this.battery = null;
        this._injections = null;
        this._listening = false;
        this._unlisten = null;
        this._listened = null;
        this._shellScope = null;
        recover().catch(e => console.warn(`Amethystora UI: resting apps were not looked for: ${e.message}`));
        // What an earlier Naps froze and never thawed (it was stopped part way) is thawed now
        for (const scope of [...frozen])
            thaw(scope);
        this._sync();
    }

    // Only while the switch is on and apps are chosen is anything listened to
    _sync() {
        const wanted = !this._disabled && config.restHidden && config.restApps.length > 0;
        if (wanted === this._listening)
            return;
        this._listening = wanted;
        if (!wanted) {
            this._unlistenAll();
            return;
        }
        const tracker = Shell.WindowTracker.get_default();
        tracker.connectObject('notify::focus-app', () => {
            const app = tracker.focus_app;
            if (app)
                this._wake(app.get_id());
        }, 'startup-sequence-changed', (t, sequence) => {
            // Something is starting that app (the dock's New Window, a link, a file): it must answer
            // One that names no app (a link from an app that makes no launch of its own) may be for any of them
            const launch = sequence.get_application_id();
            if (launch)
                this._wake(launch.split('/').pop());
            else
                this._wakeResting();
        }, this);
        global.display.connectObject('window-created', (d, window) => {
            const app = tracker.get_window_app(window);
            if (app)
                this._wake(app.get_id());
        }, this);
        // The overview shows every window: none is off the screen, and a close from it must be answered
        Main.overview.connectObject('showing', () => this._wakeResting(), this);
        // The dock's and the overview's Quit asks every window of the app to close: it must answer
        const naps = this;
        this._injections = new InjectionManager();
        this._injections.overrideMethod(Shell.App.prototype, 'request_quit', original => function (...args) {
            naps._wake(this.get_id());
            return original.apply(this, args);
        });
        global.connectObject('shutdown', () => thawNow(), this);
        Main.panel.statusArea.dateMenu?.menu?.connectObject('open-state-changed', (menu, open) => {
            if (open)
                this.wakeAll();
        }, this);
        Main.overview.searchController?.connectObject('notify::search-active', () => {
            if (Main.overview.searchController.searchActive)
                this._wakeSearched();
        }, this);
        this._listen();
    }

    _unlistenAll() {
        this._unlisten?.();
        this._unlisten = null;
        this._listened = null;
        Shell.WindowTracker.get_default().disconnectObject(this);
        global.display.disconnectObject(this);
        global.disconnectObject(this);
        this._injections?.clear();
        this._injections = null;
        Main.overview.disconnectObject(this);
        Main.panel.statusArea.dateMenu?.menu?.disconnectObject(this);
        Main.overview.searchController?.disconnectObject(this);
    }

    // The battery as Comfort has it, looked up each time: Comfort may be stopped and started on its own
    get _comfort() {
        return this._engine.tiling._ext.modules?.get('comfort') ?? null;
    }

    _listen() {
        const comfort = this._comfort;
        if (this._listened === comfort)
            return;
        this._unlisten?.();
        this._listened = comfort;
        this._unlisten = comfort?.listen?.(() => this.check()) ?? null;
    }

    get _on() {
        return config.restHidden && config.restApps.length > 0 && (this.battery ?? this._comfort?.onBattery ?? false);
    }

    // The apps resting now, by id (for the tests and the window menu)
    get resting() {
        return [...this._resting.keys()];
    }

    isChosen(app) {
        return !!app && config.restApps.includes(app.get_id());
    }

    // The window menu: rest this app or not
    choose(app, on) {
        const settings = this._engine.tiling.settings;
        if (!app || !settings)
            return;
        const id = app.get_id();
        const list = config.restApps.filter(a => a !== id);
        if (on)
            list.push(id);
        settings.set_strv('rest-apps', list);
        if (!on)
            this._wake(id);
    }

    // The strip came to rest, the battery or the settings changed: which apps wait to rest, which wake
    check() {
        if (this._disabled)
            return;
        this._sync();
        if (!this._on) {
            if (this._resting.size || this._waiting.size || this._pending.size)
                this.wakeAll();
            return;
        }
        this._listen();
        const system = Shell.AppSystem.get_default();
        for (const id of config.restApps) {
            const app = system.lookup_app(id);
            const windows = app?.get_windows() ?? [];
            const away = windows.length > 0 && windows.every(w => this._offScreen(w));
            if (!away) {
                this._wake(id);
                continue;
            }
            if (this._resting.has(id) || this._waiting.has(id) || this._pending.has(id))
                continue;
            this._waiting.set(id, GLib.timeout_add_seconds(GLib.PRIORITY_LOW, AFTER_S, () => {
                this._waiting.delete(id);
                this._rest(id).catch(e => console.warn(`Amethystora UI: ${id} did not rest: ${e.message}`));
                return GLib.SOURCE_REMOVE;
            }));
        }
        for (const id of [...this._resting.keys(), ...this._waiting.keys(), ...this._pending.keys()]) {
            if (!config.restApps.includes(id))
                this._wake(id);
        }
    }

    // A glide begins: an app with a window that will be on the screen wakes now, before the window is
    glide(strip, geo) {
        if (!this._resting.size && !this._waiting.size && !this._pending.size)
            return;
        const area = geo.area;
        for (const [window, rect] of geo.rects) {
            if (rect.x + rect.width <= area.x || rect.x >= area.x + area.width)
                continue;
            const app = Shell.WindowTracker.get_default().get_window_app(window);
            if (app)
                this._wake(app.get_id());
        }
    }

    _offScreen(window) {
        if (window.minimized)
            return true;
        const info = this._engine.info(window);
        const workspace = window.get_workspace();
        const shown = Main.layoutManager.monitors.some((m, i) =>
            (this._engine.screens?.shownOn(i) ?? global.workspace_manager.get_active_workspace()) === workspace);
        if (!window.is_on_all_workspaces() && workspace && !shown)
            return true;
        return !!info?.strip && !!info.hidden;
    }

    // Whether the shell can say, and says, that the camera or the screen is in use now: true or false, or null when it
    // cannot tell (GNOME moved the indicators it is read from), which counts as in use
    _seen() {
        const quick = Main.panel.statusArea.quickSettings;
        const areas = Main.panel.statusArea;
        const camera = quick?._camera;
        const remote = quick?._remoteAccess;
        let cameraUse = null, screenUse = null;
        if (camera && (camera._cameraMonitor || camera._indicator))
            cameraUse = !!camera._cameraMonitor?.cameras_in_use || !!camera._indicator?.visible;
        if (remote || areas.screenRecording || areas.screenSharing) {
            screenUse = !!Main.screenshotUI?.screencast_in_progress || !!remote?.visible || (remote?._handles?.size ?? 0) > 0 ||
                !!areas.screenRecording?.visible || !!areas.screenSharing?.visible;
        }
        return {camera: cameraUse ?? true, screen: screenUse ?? true};
    }

    // Whether anything keeps this app (or every app) awake now
    _keptAwake(id) {
        const mixer = Volume.getMixerControl();
        // Streams count while a sink is not idle: the sound server says a stream is corked or paused only by its sink
        // going idle, and a stream's own state is never filled in
        const idle = [Gvc.MixerStreamState.IDLE, Gvc.MixerStreamState.SUSPENDED];
        const sinks = mixer?.get_sinks?.() ?? [];
        const sounding = sinks.length > 0 && sinks.some(sink => !idle.includes(sink.state));
        const sounds = !sounding ? [] : (mixer?.get_sink_inputs?.() ?? [])
            .filter(s => s instanceof Gvc.MixerSinkInput && !s.is_event_stream && !s.is_virtual &&
                !NOT_APPS.includes(s.get_application_id() ?? ''))
            .map(s => ({id: s.get_application_id(), name: s.get_name()}));
        const recording = (mixer?.get_source_outputs?.() ?? [])
            .some(o => !LEVEL_METERS.includes(o.get_application_id() ?? ''));
        // Every app running, chosen or not: a sound of one nobody chose keeps that one awake, and no other
        const apps = Shell.AppSystem.get_default().get_running().map(app => ({id: app.get_id(), name: app.get_name()}));
        const state = awake(sounds, apps, {recording, ...this._seen()});
        return state.all || state.apps.has(id);
    }

    // Still wanted: not woken, not disabled, the switch still on
    _wanted(id, ticket) {
        return !closing && !this._disabled && this._pending.get(id) === ticket && this._on;
    }

    // Every window of the app is still off the screen, and the app is not the one in front
    _away(app) {
        const windows = app.get_windows();
        return windows.length > 0 && Shell.WindowTracker.get_default().focus_app !== app && windows.every(w => this._offScreen(w));
    }

    async _rest(id) {
        if (!this._on || this._resting.has(id) || this._pending.has(id) || this._keptAwake(id))
            return;
        const system = Shell.AppSystem.get_default();
        const app = system.lookup_app(id);
        if (!app || !this._away(app))
            return;
        const ticket = {};
        this._pending.set(id, ticket);
        try {
            await this._restWith(id, app, ticket);
        } finally {
            if (this._pending.get(id) === ticket)
                this._pending.delete(id);
        }
    }

    async _restWith(id, app, ticket) {
        if (closing)
            return;
        this._shellScope ??= (await readLater('/proc/self/cgroup') ?? '').split('\n').find(l => l.startsWith('0::'))?.slice(3).trim() ?? '';
        const pids = [...new Set(app.get_windows().map(w => w.get_pid()).filter(pid => pid > 0))];
        const scopes = new Set(), sessions = new Set();
        for (const pid of pids) {
            const [cgroup, stat] = await Promise.all([readLater(`/proc/${pid}/cgroup`), readLater(`/proc/${pid}/stat`)]);
            const scope = scopeOf(cgroup);
            // A window of a process that is no app's own scope: the app does not rest
            if (!scope || scope === this._shellScope)
                return;
            scopes.add(scope);
            if (sessionOf(stat))
                sessions.add(sessionOf(stat));
        }
        if (!scopes.size || !sessions.size || !this._wanted(id, ticket))
            return;
        const mains = new Set(scopes);
        // The sibling scopes of a Flatpak
        for (const scope of [...scopes]) {
            if (/\/app-flatpak-/.test(scope)) {
                for (const sibling of siblingsOf(scope, await namesIn(`/sys/fs/cgroup${scope.slice(0, scope.lastIndexOf('/'))}`)))
                    scopes.add(sibling);
            }
        }
        // What each scope holds, once: a scope that cannot be read is no scope to freeze (the window's own: no rest);
        // one holding a process in a session of its own (a terminal's shell and what it runs, a dev server, a
        // download) or more processes than can be looked at, is left alone
        const procs = new Map();
        for (const scope of scopes) {
            const text = await readLater(`/sys/fs/cgroup${scope}/cgroup.procs`);
            const set = pidsOf(text);
            if (!set.size) {
                if (mains.has(scope))
                    return;
                continue;
            }
            procs.set(scope, set);
        }
        const strangers = new Set();
        for (const [scope, set] of procs) {
            if (set.size > MOST_PIDS) {
                strangers.add(scope);
                continue;
            }
            const stats = await Promise.all([...set].map(pid => readLater(`/proc/${pid}/stat`)));
            // A process that has gone since is nothing to freeze
            if (stats.some(text => text !== null && !sessions.has(sessionOf(text))))
                strangers.add(scope);
        }
        const [players, inhibited] = await Promise.all([playersPlaying(), inhibiting()]);
        if (!this._wanted(id, ticket) || !this._away(app))
            return;
        const appInfo = {id: app.get_id(), name: app.get_name()};
        // An inhibitor that is this app's, or that nobody can name (the compositor's own for a window that keeps the
        // screen awake, a portal's with no id): nothing rests
        if (inhibited.some(a => !a || a === 'mutter' || inhibitorOwns(a, appInfo)))
            return;
        const owned = new Set(app.get_windows());
        const windows = global.display.list_all_windows();
        const own = [];
        for (const [scope, pidSet] of procs) {
            if (players.some(p => playerOwns(p, appInfo, pidSet)) || strangers.has(scope))
                continue;
            // Another app's window in the scope: the scope is left alone
            if (windows.some(w => pidSet.has(w.get_pid()) && !owned.has(w)))
                continue;
            own.push(scope);
        }
        // The scope of every window's own process must be among them, or nothing rests
        if (!own.length || [...mains].some(scope => !own.includes(scope)))
            return;
        this._resting.set(id, new Set(own));
        Promise.all(own.map(freeze)).then(done => {
            // One that could not be frozen: the others are thawed again
            if (done.some(ok => !ok))
                this._wake(id);
        });
    }

    _wake(id) {
        const timer = this._waiting.get(id);
        if (timer)
            GLib.source_remove(timer);
        this._waiting.delete(id);
        this._pending.delete(id);
        const scopes = this._resting.get(id);
        if (!scopes)
            return;
        this._resting.delete(id);
        for (const scope of scopes)
            thaw(scope);
    }

    // A search began: the apps that answer searches wake, as a frozen one would hold the search up
    _wakeSearched() {
        if (!this._resting.size && !this._waiting.size && !this._pending.size)
            return;
        const providers = Main.overview.searchController?._searchResults?._providers;
        const ids = Array.isArray(providers) ? new Set(providers.map(p => p.appInfo?.get_id?.()).filter(Boolean)) : null;
        for (const id of [...this._resting.keys(), ...this._waiting.keys(), ...this._pending.keys()]) {
            if (!ids || ids.has(id))
                this._wake(id);
        }
    }

    // Those frozen or about to be (not the ones still counting down: their time is not lost)
    _wakeResting() {
        for (const id of [...this._resting.keys(), ...this._pending.keys()])
            this._wake(id);
    }

    wakeAll() {
        for (const id of [...this._waiting.keys(), ...this._resting.keys(), ...this._pending.keys()])
            this._wake(id);
    }

    disable() {
        this._disabled = true;
        this._listening = false;
        this._unlistenAll();
        this.wakeAll();
    }
}
