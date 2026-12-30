// No window steals your typing (R8-01, keep-typing-focus, on as shipped). A window nobody asked for that opens while the
// person is typing or clicking takes its place on the strip as any new window does, but the strip does not glide to it and
// the keyboard stays where it is; the pill says "Software update is waiting" with Show, which takes the person there.
//
// Asked for, and come forward as before: a window whose launch the shell saw in the last 15 seconds (a startup sequence
// with its startup id, or for its app: the dock, search, a launch of the shell's; one of the shell's own that began at
// or after the last input, whatever its app), a window that opens right after a shortcut of the person's that starts
// things (gsd-media-keys starts what a custom shortcut runs as a child of its own service, with no startup sequence at
// all: the display's accelerator-activated says the person pressed one; the first window to open in five seconds takes
// it), a window of the focused window's app or one transient for it (Ctrl+N, a dialog), a
// window started from the focused window (a command typed in a terminal): its process descends from the focused
// one's, a window a rule of the person's gives the keyboard, and a prompt (a keyring, a password, an askpass:
// isPrompt) which a person waits for, and a portal's dialog (what to share, a file to choose: isPortal), which opens on an
// app's behalf in a process of its own, so nothing else here knows it for that app's: a click on Share hid the very list
// it opened. A window with a parent from another app, a portal's too, and a dialog, are held like any other.
// Never held either: the window of a clipboard tool (wl-copy and wl-paste: isClipboardTool), which is no window to a person.
//
// An activation token of Wayland (id <uuid>_TIME<n>) says nothing: every gtk_window_present() makes one, and Mutter
// itself honours only the ones backed by the keyboard focus. So a window with one is held like the rest. If Mutter
// activates the held window through a valid token (its user time changes: notify::user-time) it is let be, and the
// keyboard is given back with the time of the last input, so that Mutter's later activations by token still pass.
// This stops careless apps, not hostile ones: a client can name any app in a token it makes.
// The window's own user time is not used to judge it: on Wayland Mutter fills it with the time the window was made
// (work/spikes.md, R8-01).
//
// "Typing" is the last input Mutter saw (Meta.Display.get_last_user_time: a key or a button, a time only, never which key)
// within HOLD_MS of the window being placed. Off, nothing is connected. On, two signals only note a time or a launch
// (the display's accelerator-activated, the window tracker's startup-sequence-changed): no timer, no polling; the
// ancestry is read asynchronously from /proc, only for a window that opens while the person is typing, and only until it
// reaches the focused window's process or the top. Nothing is written; the app's name is in the pill for a minute.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Shell from 'gi://Shell';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {config, ruleFor} from './config.js';

// How recent the last input must be for a new window to wait, in milliseconds (the board's 1.5 seconds)
export const HOLD_MS = 1500;
// How long a launch counts as asking for a window: Mutter's own startup timeout (core/startup-notification.c:39)
export const LAUNCH_MS = 15000;
// How long the pill keeps the window's line, in seconds
const WAITING_S = 60;
// How long a shortcut of the person's counts as asking for the window it starts (a cold browser takes seconds); the first
// window to open takes it
export const SHORTCUT_MS = 5000;
// How many launches are remembered (each is a few words, and none for longer than LAUNCH_MS)
const REMEMBERED = 8;
// How far up the process tree the ancestry looks
const DEPTH = 12;

// Milliseconds between two of Mutter's 32-bit times (both monotonic milliseconds on Wayland and Xwayland)
export function since(now, then) {
    return ((now >>> 0) - (then >>> 0)) >>> 0;
}

// Whether `a` is not before `b` among Mutter's 32-bit times
const notBefore = (a, b) => since(a, b) < 0x80000000;

// Whether a launch the shell saw asks for this window, within LAUNCH_MS: it names it (by its startup id, or by its app,
// the launch's desktop file, whose basename is the app's id), or it is one of the shell's own (id gnome-shell/...) that
// began at or after the last input, whatever its app. Never an activation token of Wayland (<uuid>_TIME<n>) by its time:
// any app makes them for itself
export function launched(sequences, startupId, appId, now, lastInput = null) {
    for (const seq of sequences) {
        if (since(now, seq.timestamp) > LAUNCH_MS)
            continue;
        if (startupId && seq.id === startupId)
            return true;
        if (appId && seq.app && seq.app.split('/').pop() === appId)
            return true;
        if (lastInput !== null && seq.id.startsWith('gnome-shell/') && notBefore(seq.timestamp, lastInput))
            return true;
    }
    return false;
}

// Whether a window is a prompt a person waits for (a keyring or a password asked for, an askpass), by its class and its
// sandboxed app id: it comes forward whoever asked. A portal's dialog is not: isPortal
const PROMPTS = /^(?:gcr-prompter|gcr-viewer|org\.gnome\.keyring\.[a-z.]*|gnome-keyring[a-z-]*|pinentry[a-z0-9-]*|[a-z0-9-]*ssh-askpass[a-z0-9-]*|polkit[a-z0-9-]*|org\.freedesktop\.policykit1[a-z.0-9-]*|org\.kde\.polkit[a-z.0-9-]*|org\.gnome\.seahorse[a-z.]*)$/i;
export function isPrompt(wmClass, appId) {
    return [wmClass, appId].some(name => !!name && PROMPTS.test(name.replace(/\.desktop$/, '')));
}

// Whether a window is a portal's dialog, by the names its backends give theirs (GNOME's and GTK's). Many apps, Chromium's
// kind among them, do not tell the portal which window of theirs asked, so that the dialog has no parent
const PORTALS = /^(?:xdg-desktop-portal-(?:gnome|gtk)|org\.freedesktop\.impl\.portal\.desktop\.(?:gnome|gtk))$/i;
export function isPortal(wmClass, appId) {
    return [wmClass, appId].some(name => !!name && PORTALS.test(name.replace(/\.desktop$/, '')));
}

// Whether a window is wl-clipboard's: a see-through pixel that wl-copy and wl-paste open for a moment, since Mutter lets
// only the window with the keyboard reach the clipboard. Held, it cannot do its work, and the pill named a program nobody
// opened (a terminal program copying what was selected starts it apart from itself, so the ancestry does not know it).
// Before 2.3 it had a title and no app id
const CLIPBOARD_TOOL = 'io.github.bugaevc.wl-clipboard';
export function isClipboardTool(window) {
    const wmClass = window.get_wm_class();
    return wmClass === CLIPBOARD_TOOL || (!wmClass && window.get_title() === 'wl-clipboard');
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
        // The launches the shell saw lately: {id, app, timestamp}, newest last
        this._launches = [];
        // When the person last pressed a shortcut of their own (Mutter's time), none yet
        this._shortcutAt = null;
        this._listening = false;
        this.sync();
    }

    // The key was read, or changed: what is listened to follows it. Off, nothing is connected and nothing kept
    sync() {
        const on = config.keepTyping;
        if (on === this._listening)
            return;
        this._listening = on;
        if (on) {
            // Any grabbed accelerator: the shell does not say which key it is (its table holds the grabbing service, not the
            // key), and which key was pressed is not read. A volume key too gives the allowance; it is five seconds and
            // the first window to open takes it
            global.display.connectObject('accelerator-activated', () => {
                this._shortcutAt = now();
            }, this);
            Shell.WindowTracker.get_default().connectObject('startup-sequence-changed', (tracker, sequence) => {
                this._launch(sequence);
            }, this);
        } else {
            this.disable();
        }
    }

    disable() {
        this._listening = false;
        global.display.disconnectObject(this);
        Shell.WindowTracker.get_default().disconnectObject(this);
        this._launches = [];
        this._shortcutAt = null;
        for (const [window, info] of this._engine._info ?? []) {
            if (info.arrival?.held)
                window.disconnectObject(info.arrival);
            this._endNotice(info.arrival);
        }
    }

    // A launch began or finished: it is kept for LAUNCH_MS, after the shell has forgotten it (Mutter drops a sequence the
    // moment its window maps, a moment before the engine hears of the window)
    _launch(sequence) {
        const id = sequence.get_id();
        const stamp = now();
        const list = this._launches.filter(l => l.id !== id && since(stamp, l.timestamp) <= LAUNCH_MS);
        list.push({id, app: sequence.get_application_id(), timestamp: sequence.get_timestamp()});
        this._launches = list.length > REMEMBERED ? list.slice(-REMEMBERED) : list;
    }

    // A window was made: what is known now about whether it was asked for (the focused window, and whether
    // the person was typing), and, if they were, the ancestry read started
    // `lazy`: it is judged when Mutter gives it the keyboard, for it is not placed on the strip to be judged there
    noted(window, info, {lazy = false} = {}) {
        if (!config.keepTyping)
            return;
        const focus = global.display.focus_window;
        info.arrival = {from: focus && focus !== window ? focus : null, held: false, decided: false, family: null, at: now(), lazy,
            shortcut: false};
        // A shortcut of the person's asks for one window: the first to open
        if (this._shortcutAt !== null) {
            info.arrival.shortcut = since(info.arrival.at, this._shortcutAt) <= SHORTCUT_MS;
            this._shortcutAt = null;
        }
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

    // A window the strip took for one to tile turned out to be a dialog (it has its parent now): judged when Mutter
    // gives it the keyboard
    lazily(info) {
        if (info.arrival && !info.arrival.decided) {
            info.arrival.lazy = true;
            info.arrival.at = now();
        }
    }

    // Whether a window waits and the pill has said so (the pill holds one line at a time: others leave it be)
    anyTold() {
        for (const info of this._engine._info?.values() ?? []) {
            if (info.arrival?.held && info.arrival.told)
                return true;
        }
        return false;
    }

    // Whether Mutter's give of the keyboard to this window, as it maps, is still to be judged or undone: it waits, or it
    // is new and nothing has judged it yet
    waiting(info) {
        const arrival = info?.arrival;
        return !!arrival && (arrival.held || (!arrival.decided &&
            (info.fresh || (arrival.lazy && since(now(), arrival.at) < HOLD_MS))));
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
        if (arrival.held) {
            // Mutter activating it through a valid token moves its user time: then the person asked after all
            // Mutter's activation by a token sets the window's user time to the token's own time; a key or a button on the
            // window, or an X11 app writing its time, moves it too, and is not that
            window.connectObject('notify::user-time', () => {
                const time = window.get_user_time();
                if (!this._launches.some(launch => launch.timestamp === time))
                    return;
                arrival.activated = true;
                this.release(window, info, {focus: false});
            }, arrival);
            if (arrival.family !== 'reading')
                this._tell(window, info);
        }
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
        // With the time of the last input, not now: Mutter takes a later activation by a valid token for older than a
        // newer user time, and would only ask for attention
        GLib.idle_add(GLib.PRIORITY_HIGH, () => {
            if (global.display.focus_window === window && this._engine._info?.get(window) === info && arrival.held &&
                !arrival.activated)
                from.activate(global.display.get_last_user_time());
            return GLib.SOURCE_REMOVE;
        });
        return true;
    }

    // The window is closing: a line in the pill that says it waits would lead nowhere
    forget(info) {
        this._endNotice(info?.arrival);
    }

    _endNotice(arrival) {
        if (arrival?.notice)
            this._engine.tiling._ext.modules?.get('pill')?.endNotice?.(arrival.notice);
        if (arrival)
            arrival.notice = null;
    }

    // The window was asked for after all, or the person went to it: an ordinary window from now on
    release(window, info, {focus = true} = {}) {
        const arrival = info.arrival;
        if (!arrival?.held)
            return;
        arrival.held = false;
        window.disconnectObject(arrival);
        this._endNotice(arrival);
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
        const parent = window.get_transient_for();
        if (parent === from)
            return true;
        // A portal's dialog that says no parent, or one of the app the person is in
        if (isPortal(window.get_wm_class(), window.get_sandboxed_app_id()) && (!parent || (appOf(parent) && appOf(parent) === appOf(from))))
            return true;
        const app = appOf(window);
        if (app && app === appOf(from))
            return true;
        const stamp = now();
        // The first window after a shortcut of the person's
        if (arrival.shortcut)
            return true;
        if (isClipboardTool(window))
            return true;
        // A prompt
        if (isPrompt(window.get_wm_class(), window.get_sandboxed_app_id()))
            return true;
        // A rule of the person's that says the window takes the keyboard
        if (ruleFor(window)?.rule?.focus)
            return true;
        return launched(this._launches, window.get_startup_id(), app?.get_id() ?? null, stamp, global.display.get_last_user_time());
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
            info.arrival.notice = pill.notice(_('%s is waiting').format(name), 'focus-windows-symbolic', WAITING_S, '', show, {label: _('Show'), run: show});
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
