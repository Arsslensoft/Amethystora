// No window steals your typing (R8-01, keep-typing-focus, on as shipped). A window nobody asked for that opens while the
// person is typing or clicking takes its place on the strip as any new window does, but the strip does not glide to it and
// the keyboard stays where it is; the pill says "Software update is waiting" with Show, which takes the person there.
//
// Asked for, and come forward as before: a window whose launch the shell saw in the last 15 seconds (a startup sequence
// with its startup id, or for its app: the dock, search, a launch, a link opened with an activation token, which Mutter
// turns into a sequence too), a window of the focused window's app or one transient for it (Ctrl+N, a dialog), and a
// window started from the focused window (a command typed in a terminal): its process descends from the focused one's.
// The window's own user time is not used: on Wayland Mutter fills it with the time the window was made
// (work/spikes.md, R8-01).
//
// "Typing" is the last input Mutter saw (Meta.Display.get_last_user_time: a key or a button, a time only, never which key)
// within HOLD_MS of the window being placed. Nothing runs while no window opens: no timer, no signal of its own; the
// ancestry is read asynchronously from /proc, only for a window that opens while the person is typing, and only until it
// reaches the focused window's process or the top. Nothing is written; the app's name is in the pill for a minute.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Shell from 'gi://Shell';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {config} from './config.js';

// How recent the last input must be for a new window to wait, in milliseconds (the board's 1.5 seconds)
export const HOLD_MS = 1500;
// How long a launch counts as asking for a window: Mutter's own startup timeout (core/startup-notification.c:39)
export const LAUNCH_MS = 15000;
// How long the pill keeps the window's line, in seconds
const WAITING_S = 60;
// How far up the process tree the ancestry looks
const DEPTH = 12;

// Milliseconds between two of Mutter's 32-bit times (both monotonic milliseconds on Wayland and Xwayland)
export function since(now, then) {
    return ((now >>> 0) - (then >>> 0)) >>> 0;
}

// Whether a launch the shell saw names this window: by its startup id, or by its app (the launch's desktop file, whose
// basename is the app's id) within LAUNCH_MS
export function launched(sequences, startupId, appId, now) {
    for (const seq of sequences) {
        if (since(now, seq.timestamp) > LAUNCH_MS)
            continue;
        if (startupId && seq.id === startupId)
            return true;
        if (appId && seq.app && seq.app.split('/').pop() === appId)
            return true;
    }
    return false;
}

// The parent's pid in a /proc/PID/stat line ("pid (name) state ppid ..."), or 0; the name may hold spaces and brackets
export function parentOf(stat) {
    const close = stat.lastIndexOf(')');
    if (close < 0)
        return 0;
    const fields = stat.slice(close + 2).split(' ');
    const ppid = Number.parseInt(fields[1], 10);
    return Number.isInteger(ppid) && ppid > 0 ? ppid : 0;
}

const now = () => Math.floor(GLib.get_monotonic_time() / 1000) >>> 0;

export class Arrivals {
    constructor(engine) {
        this._engine = engine;
    }

    // A tileable window was made: what is known now about whether it was asked for (the focused window, and whether
    // the person was typing), and, if they were, the ancestry read started
    noted(window, info) {
        if (!config.keepTyping)
            return;
        const focus = global.display.focus_window;
        info.arrival = {from: focus && focus !== window ? focus : null, held: false, decided: false, family: null};
        if (!info.arrival.from || !this._typing())
            return;
        const pids = new Set([info.arrival.from.get_pid(), ...appOf(info.arrival.from)?.get_pids() ?? []].filter(p => p > 0));
        const pid = window.get_pid();
        if (pid <= 0 || !pids.size)
            return;
        info.arrival.family = 'reading';
        this._climb(pid, pids, DEPTH, family => {
            if (this._engine._info?.get(window) !== info || !info.arrival)
                return;
            info.arrival.family = family;
            if (info.arrival.held && family)
                this.release(window, info);
            else if (info.arrival.held)
                this._tell(window, info);
        });
    }

    // Whether this window waits: decided once, the first time anything asks (its place on the strip, Mutter's focus on
    // map, its first frame)
    held(window, info) {
        const arrival = info.arrival;
        if (!arrival || !config.keepTyping)
            return false;
        if (arrival.decided)
            return arrival.held;
        arrival.decided = true;
        arrival.held = !!arrival.from && this._typing() && !this._asked(window, arrival);
        if (arrival.held && arrival.family !== 'reading')
            this._tell(window, info);
        return arrival.held;
    }

    // Mutter gave a waiting window the keyboard as it mapped (it focuses a window it knows nothing about): it goes back
    // to the window the person was in, before any key can reach the new one. True when it did.
    refocus(window, info) {
        const arrival = info.arrival;
        if (!this.held(window, info) || arrival.gaveBack)
            return false;
        arrival.gaveBack = true;
        const from = arrival.from;
        if (!from || !this._engine._info?.has(from) || from.minimized)
            return false;
        // Before the next event is handled: a key already on its way lands in the window it was meant for
        GLib.idle_add(GLib.PRIORITY_HIGH, () => {
            if (global.display.focus_window === window && this._engine._info?.get(window) === info && arrival.held)
                from.activate(now());
            return GLib.SOURCE_REMOVE;
        });
        return true;
    }

    // The window was asked for after all, or the person went to it: an ordinary window from now on
    release(window, info, {focus = true} = {}) {
        const arrival = info.arrival;
        if (!arrival?.held)
            return;
        arrival.held = false;
        if (focus && this._engine._info?.get(window) === info)
            Main.activateWindow(window);
    }

    _typing() {
        return since(now(), global.display.get_last_user_time()) < HOLD_MS;
    }

    _asked(window, arrival) {
        if (arrival.family === true)
            return true;
        const from = arrival.from;
        if (window.get_transient_for() === from)
            return true;
        const app = appOf(window);
        if (app && app === appOf(from))
            return true;
        const sequences = Shell.WindowTracker.get_default().get_startup_sequences().map(seq => ({
            id: seq.get_id(), app: seq.get_application_id(), timestamp: seq.get_timestamp(),
        }));
        return launched(sequences, window.get_startup_id(), app?.get_id() ?? null, now());
    }

    // The pill's line, once it is known the window waits; the keyboard's own way to it is the strip's
    _tell(window, info) {
        if (info.arrival.told)
            return;
        info.arrival.told = true;
        const name = appOf(window)?.get_name() || _('A window');
        const show = () => {
            if (this._engine._info?.get(window) === info)
                this.release(window, info);
        };
        const pill = this._engine.tiling._ext.modules?.get('pill');
        if (pill?.notice)
            pill.notice(_('%s is waiting').format(name), 'focus-windows-symbolic', WAITING_S, '', show, {label: _('Show'), run: show});
        else
            window.set_demands_attention();
    }

    // Up the process tree from `pid` until one of `pids`, the top or `depth` steps: done(true) when it met one
    _climb(pid, pids, depth, done) {
        if (pids.has(pid)) {
            done(true);
            return;
        }
        if (depth <= 0 || pid <= 1) {
            done(false);
            return;
        }
        Gio.File.new_for_path(`/proc/${pid}/stat`).load_contents_async(null, (file, result) => {
            let parent = 0;
            try {
                const [, bytes] = file.load_contents_finish(result);
                parent = parentOf(new TextDecoder().decode(bytes));
            } catch {
                parent = 0;
            }
            if (!parent)
                done(false);
            else
                this._climb(parent, pids, depth - 1, done);
        });
    }
}

function appOf(window) {
    return window ? Shell.WindowTracker.get_default().get_window_app(window) : null;
}
