// Rest what you're not looking at (R8-19, rest-hidden, offered and off; the apps in rest-apps). On battery, an app chosen
// for it (the window menu's "Rest this app while off the screen") is paused once every window of it has been off the
// screen for AFTER_S: scrolled wholly off the visible part of the strip, minimized, or on a workspace no screen shows.
// It is resumed the moment the strip glides towards one of its windows, one of them is focused (the dock, the overview,
// Alt+Tab, a notification's window), the calendar's notifications open, the computer goes on mains, or the switch goes off.
//
// A paused app is its own scope's processes frozen by the kernel (cgroup.freeze of the app-….scope systemd gave it,
// which the account owns): it uses no processor and sends nothing, notifications included, until it is resumed. Never
// an app that may be making or taking sound, a picture or the screen: while the microphone or the camera is in use or the
// screen is shared or recorded, nothing rests; an app playing sound does not, and when a sound playing cannot be told
// to be another app's, nothing rests either. Never a scope that is not an app's own, nor the shell's.
//
// Nothing runs while the switch is off or the computer is on mains: one check when the strip comes to rest, one timer
// per app waiting to rest, and the files written are the kernel's own. Nothing is stored.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Gvc from 'gi://Gvc';
import Shell from 'gi://Shell';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as Volume from 'resource:///org/gnome/shell/ui/status/volume.js';

import {config} from './config.js';

// How long every window of an app is off the screen before it rests
export const AFTER_S = 300;
// The sound of these is never an app's own
const NOT_APPS = ['org.gnome.Shell', 'org.gnome.VolumeControl', 'org.PulseAudio.pavucontrol'];
const LEVEL_METERS = ['org.gnome.VolumeControl', 'org.PulseAudio.pavucontrol'];

const decoder = new TextDecoder();

// The scope a /proc/PID/cgroup names, when it is an app's own (…/app.slice/app-….scope), else null
export function scopeOf(cgroup) {
    const line = (cgroup ?? '').split('\n').find(l => l.startsWith('0::')) ?? '';
    const path = line.slice(3).trim();
    const parts = path.split('/');
    const name = parts[parts.length - 1] ?? '';
    if (!/^app-[A-Za-z0-9._\\-]+\.scope$/.test(name) || parts[parts.length - 2] !== 'app.slice' || path.includes('..'))
        return null;
    return path;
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

// Writes "1" or "0" into a scope's cgroup.freeze, without waiting; done(ok) when the kernel has it
function freezeFile(scope, on, done = () => {}) {
    const file = Gio.File.new_for_path(`/sys/fs/cgroup${scope}/cgroup.freeze`);
    file.append_to_async(Gio.FileCreateFlags.NONE, GLib.PRIORITY_DEFAULT, null, (f, result) => {
        let stream;
        try {
            stream = f.append_to_finish(result);
        } catch (e) {
            done(false, e);
            return;
        }
        stream.write_bytes_async(new GLib.Bytes(new TextEncoder().encode(on ? '1\n' : '0\n')), GLib.PRIORITY_DEFAULT,
            null, (s, written) => {
                let ok = true, error = null;
                try {
                    s.write_bytes_finish(written);
                } catch (e) {
                    ok = false;
                    error = e;
                }
                s.close_async(GLib.PRIORITY_DEFAULT, null, (c, closed) => {
                    try {
                        c.close_finish(closed);
                    } catch {}
                    done(ok, error);
                });
            });
    });
}

export class Naps {
    constructor(engine) {
        this._engine = engine;
        // app id -> timeout, for the apps waiting to rest
        this._waiting = new Map();
        // app id -> the scopes frozen
        this._resting = new Map();
        // For a test: the battery as it would be
        this.battery = null;
        const comfort = engine.tiling._ext.modules?.get('comfort');
        this._comfort = comfort ?? null;
        this._unlisten = comfort?.listen?.(() => this.check()) ?? null;
        Shell.WindowTracker.get_default().connectObject('notify::focus-app', () => {
            const app = Shell.WindowTracker.get_default().focus_app;
            if (app)
                this._wake(app.get_id());
        }, this);
        Main.panel.statusArea.dateMenu?.menu?.connectObject('open-state-changed', (menu, open) => {
            if (open)
                this.wakeAll();
        }, this);
        this._shellScope = null;
        readLater('/proc/self/cgroup').then(text => {
            const line = (text ?? '').split('\n').find(l => l.startsWith('0::')) ?? '';
            this._shellScope = line.slice(3).trim() || null;
        });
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
        if (!this._on) {
            this.wakeAll();
            return;
        }
        const system = Shell.AppSystem.get_default();
        for (const id of config.restApps) {
            const app = system.lookup_app(id);
            const windows = app?.get_windows() ?? [];
            const away = windows.length > 0 && windows.every(w => this._offScreen(w));
            if (!away) {
                this._wake(id);
                continue;
            }
            if (this._resting.has(id) || this._waiting.has(id))
                continue;
            this._waiting.set(id, GLib.timeout_add_seconds(GLib.PRIORITY_LOW, AFTER_S, () => {
                this._waiting.delete(id);
                this._rest(id);
                return GLib.SOURCE_REMOVE;
            }));
        }
        for (const id of [...this._resting.keys(), ...this._waiting.keys()]) {
            if (!config.restApps.includes(id))
                this._wake(id);
        }
    }

    // A glide begins: an app with a window that will be on the screen wakes now, before the window is
    glide(strip, geo) {
        if (!this._resting.size && !this._waiting.size)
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

    // Whether anything keeps this app (or every app) awake now
    _keptAwake(id) {
        const mixer = Volume.getMixerControl();
        const sounds = (mixer?.get_sink_inputs?.() ?? [])
            .filter(s => s instanceof Gvc.MixerSinkInput && !s.is_event_stream && !s.is_virtual &&
                !NOT_APPS.includes(s.get_application_id() ?? '') &&
                ![Gvc.MixerStreamState.IDLE, Gvc.MixerStreamState.SUSPENDED].includes(s.state))
            .map(s => ({id: s.get_application_id(), name: s.get_name()}));
        const recording = (mixer?.get_source_outputs?.() ?? [])
            .some(o => !LEVEL_METERS.includes(o.get_application_id() ?? ''));
        const quick = Main.panel.statusArea.quickSettings;
        const camera = !!quick?._camera?._cameraMonitor?.cameras_in_use;
        const screen = !!Main.screenshotUI?.screencast_in_progress ||
            (quick?._remoteAccess?._handles?.size ?? quick?._remoteAccess?._handles?.length ?? 0) > 0 ||
            (Main.panel.statusArea.screenSharing?._handles?.size ?? 0) > 0;
        const system = Shell.AppSystem.get_default();
        const apps = config.restApps.map(a => system.lookup_app(a)).filter(Boolean)
            .map(app => ({id: app.get_id(), name: app.get_name()}));
        const state = awake(sounds, apps, {recording, camera, screen});
        return state.all || state.apps.has(id);
    }

    async _rest(id) {
        if (!this._on || this._resting.has(id) || this._keptAwake(id))
            return;
        const app = Shell.AppSystem.get_default().lookup_app(id);
        const windows = app?.get_windows() ?? [];
        if (!windows.length || !windows.every(w => this._offScreen(w)))
            return;
        const pids = [...new Set(windows.map(w => w.get_pid()).filter(pid => pid > 0))];
        const scopes = new Set();
        for (const pid of pids) {
            const scope = scopeOf(await readLater(`/proc/${pid}/cgroup`));
            if (scope && scope !== this._shellScope)
                scopes.add(scope);
        }
        // Woken, or the battery or the switch changed, while the scopes were being read
        if (!scopes.size || !this._on || this._resting.has(id) || !windows.every(w => this._offScreen(w)))
            return;
        this._resting.set(id, scopes);
        for (const scope of scopes) {
            freezeFile(scope, true, (ok, error) => {
                if (!ok)
                    console.warn(`Amethystora UI: ${id} could not rest: ${error?.message ?? 'refused'}`);
            });
        }
    }

    _wake(id) {
        const timer = this._waiting.get(id);
        if (timer)
            GLib.source_remove(timer);
        this._waiting.delete(id);
        const scopes = this._resting.get(id);
        if (!scopes)
            return;
        this._resting.delete(id);
        for (const scope of scopes)
            freezeFile(scope, false);
    }

    wakeAll() {
        for (const id of [...this._waiting.keys(), ...this._resting.keys()])
            this._wake(id);
    }

    disable() {
        this._unlisten?.();
        this._unlisten = null;
        Shell.WindowTracker.get_default().disconnectObject(this);
        Main.panel.statusArea.dateMenu?.menu?.disconnectObject(this);
        this.wakeAll();
    }
}
