// Come back to this (R8-03, the key come-back, on): the window menu's Remind me offers In an hour, Tonight and Tomorrow
// morning. At that time the window is brought back (the strip glides to it as it does to any window that takes the
// focus) and a notification says why, with Done and Later; while you are typing elsewhere it only offers Go there, so
// that nothing takes your typing. A window closed meanwhile is offered as its app, to open again.
//
// What waits is at module scope, so that the lock (which stops the extension) keeps it, and one timeout exists while
// something waits, for the next one due, at most a quarter of an hour, with logind's word that the machine woke up to look
// again. "Tonight" and "tomorrow morning" are Later's own times (the pill's later-times). Each reminder keeps the window,
// its app's id and the time; never a title.
//
// Kept across a restart as the app and the time (Plain): ~/.local/state/amethystora/comeback.json, 0600,
// {"version":1,"items":[{"app":"org.gnome.TextEditor.desktop","at":1797000000000}]}, at most twenty, only of apps the
// shell knows by a desktop id. Read once, without blocking, on the session's first start; written the same way only when a
// reminder is set, cancelled or comes; taken away when the key is turned off. A reminder read from it has no window: it
// offers its app, and one that came due while the machine was off comes at login when it is no older than a day and a
// half (older ones are dropped).
//
// Cost: off or with nothing waiting, nothing. Waiting: one timeout and one signal on the system bus.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';
import Shell from 'gi://Shell';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as MessageTray from 'resource:///org/gnome/shell/ui/messageTray.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';

import {timeOfDay} from '../pill/text.js';
import {QUARTER_S, choices, dueAt, readSaved, savedText} from './comebackrules.js';

const PILL = 'org.gnome.shell.extensions.amethystora-ui.pill';
// Typing within this long (ms) counts as busy: the window is offered, not brought
const BUSY_MS = 2000;

// What waits: {window (null once it closed, or read from the file), app (its id), name (the app's name), at (ms since the
// epoch), kept (whether the file holds it), restored (read from the file)}
let waiting = [];
let notices = new Set();
// The running part, for the notifications' buttons, which outlive a lock: null while it is stopped
let current = null;
// Whether this session read the file
let loaded = false;
// The writes, one after the other
let writing = Promise.resolve();

function savedFile() {
    return Gio.File.new_for_path(GLib.build_filenamev([GLib.get_user_state_dir(), 'amethystora', 'comeback.json']));
}

function notFound(e) {
    return !!e?.matches?.(Gio.IOErrorEnum, Gio.IOErrorEnum.NOT_FOUND);
}

function readFile() {
    return new Promise(resolve => {
        savedFile().load_contents_async(null, (file, result) => {
            try {
                resolve(new TextDecoder().decode(file.load_contents_finish(result)[1]));
            } catch (e) {
                if (!notFound(e))
                    console.warn(`Amethystora UI: the reminders could not be read: ${e.message}`);
                resolve(null);
            }
        });
    });
}

// The folder, one level at a time, without blocking the shell
function makeFolder(file) {
    return new Promise((resolve, reject) => {
        file.make_directory_async(GLib.PRIORITY_DEFAULT, null, (made, result) => {
            try {
                made.make_directory_finish(result);
                resolve();
            } catch (e) {
                if (e.matches?.(Gio.IOErrorEnum, Gio.IOErrorEnum.EXISTS))
                    resolve();
                else if (notFound(e))
                    makeFolder(file.get_parent()).then(() => makeFolder(file)).then(resolve, reject);
                else
                    reject(e);
            }
        });
    });
}

function replaceFile(text) {
    return new Promise((resolve, reject) => {
        const bytes = new GLib.Bytes(new TextEncoder().encode(text));
        savedFile().replace_contents_bytes_async(bytes, null, false,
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

function deleteFile() {
    return new Promise(resolve => {
        savedFile().delete_async(GLib.PRIORITY_DEFAULT, null, (file, result) => {
            try {
                file.delete_finish(result);
            } catch (e) {
                if (!notFound(e))
                    console.warn(`Amethystora UI: the reminders could not be taken away: ${e.message}`);
            }
            resolve();
        });
    });
}

// What the file should hold now, written after any write before it
function save() {
    const text = savedText(waiting.filter(each => each.kept));
    writing = writing.then(async () => {
        try {
            await makeFolder(savedFile().get_parent());
            await replaceFile(text);
        } catch (e) {
            console.warn(`Amethystora UI: the reminders could not be kept: ${e.message}`);
        }
    });
}

function forget() {
    writing = writing.then(deleteFile);
}

// An app the file may hold: one the shell knows by its desktop id, not a window of its own
function keepable(app) {
    return !!app && !app.is_window_backed() && !!Shell.AppSystem.get_default().lookup_app(app.get_id());
}

// To the window, while it is still there
function go(window) {
    if (window.get_compositor_private() && window.get_workspace())
        Main.activateWindow(window);
}

export class ComeBack {
    constructor(module) {
        this._module = module;
    }

    enable() {
        current = this;
        // Back from the lock: a window closed meanwhile is its app; what came due meanwhile comes now
        for (const item of waiting) {
            if (!item.window?.get_compositor_private())
                item.window = null;
            this._follow(item);
        }
        if (!loaded) {
            loaded = true;
            this._load().catch(logError);
        }
        this._tick();
    }

    disable() {
        this._disarm();
        for (const item of waiting)
            item.window?.disconnectObject(this);
        current = null;
        if (Main.sessionMode.isLocked)
            return;
        // Turned off, or the extension stopped: what waits in memory goes; the file goes with the key only
        waiting = [];
        for (const notice of [...notices])
            notice.destroy();
        notices = new Set();
        loaded = false;
        if (this._module.settings && !this._module.settings.get_boolean('come-back'))
            forget();
    }

    // The file's reminders, each without its window, beside what this session set
    async _load() {
        // After any write or delete before it: a key turned off and on again does not read what it just took away
        const read = writing.then(readFile);
        writing = read.then(() => {});
        const text = await read;
        if (text === null)
            return;
        // Stopped meanwhile: read again at the next start
        if (current !== this) {
            loaded = false;
            return;
        }
        const apps = Shell.AppSystem.get_default();
        for (const {app: id, at} of readSaved(text, Date.now())) {
            const app = apps.lookup_app(id);
            if (!app || waiting.some(each => each.app === id && each.at === at))
                continue;
            waiting.push({window: null, app: id, name: app.get_name(), at, kept: true, restored: true});
        }
        this._tick();
    }

    // Later's evening and morning, read when the menu opens
    _times() {
        let settings = null;
        try {
            settings = new Gio.Settings({schema_id: PILL});
            const [evening, morning] = settings.get_strv('later-times');
            return {evening, morning};
        } catch {
            return {};
        } finally {
            settings?.run_dispose();
        }
    }

    _app(window) {
        return Shell.WindowTracker.get_default().get_window_app(window);
    }

    // A window's own: the menu's Remind me, or what waits for it with Cancel
    menuItems(menu, window) {
        if (window.get_window_type() !== Meta.WindowType.NORMAL || window.skip_taskbar || !this._app(window))
            return null;
        // The window's own reminder, or one kept across a restart for its app (it has no window), which this window may cancel
        const item = waiting.find(each => each.window === window) ??
            waiting.find(each => !each.window && each.app === this._app(window).get_id());
        if (item) {
            const line = new PopupMenu.PopupMenuItem(_('Reminder at %s · Cancel').format(timeOfDay(new Date(item.at))));
            line.connect('activate', () => current?.cancel(window, true, item));
            menu.addMenuItem(line);
            return line;
        }
        const words = {hour: _('In an hour'), evening: _('Tonight'), morning: _('Tomorrow morning')};
        const sub = new PopupMenu.PopupSubMenuMenuItem(_('Remind me'));
        menu.addMenuItem(sub);
        const times = this._times();
        for (const kind of choices(Date.now(), times))
            sub.menu.addAction(words[kind], () => current?.remind(window, kind, times));
        return sub;
    }

    // Brings the window back at the time a choice names; whether it was set
    remind(window, kind, times = this._times()) {
        const at = dueAt(kind, Date.now(), times);
        const app = this._app(window);
        if (at === null || !app || !window.get_compositor_private())
            return false;
        this.cancel(window, false);
        const item = {window, app: app.get_id(), name: app.get_name(), at, kept: keepable(app)};
        waiting.push(item);
        this._follow(item);
        if (item.kept)
            save();
        this._tick();
        return true;
    }

    // The window's reminders, or only one given (a reminder kept across a restart has no window)
    cancel(window, write = true, only = null) {
        const gone = only ? waiting.filter(each => each === only) : waiting.filter(each => each.window === window);
        if (gone.length === 0)
            return;
        waiting = waiting.filter(each => !gone.includes(each));
        window.disconnectObject(this);
        if (write && gone.some(each => each.kept))
            save();
        this._tick();
    }

    // A window that closes leaves its app to be opened again
    _follow(item) {
        item.window?.connectObject('unmanaged', () => {
            item.window.disconnectObject(this);
            item.window = null;
        }, this);
    }

    // Everything due comes back, and the one timeout is armed for the next
    _tick() {
        this._disarm(false);
        const now = Date.now();
        const due = waiting.filter(each => each.at <= now);
        if (due.length > 0) {
            waiting = waiting.filter(each => each.at > now);
            for (const item of due) {
                item.window?.disconnectObject(this);
                try {
                    this._comeBack(item);
                } catch (e) {
                    console.error(`Amethystora UI: a reminder could not come back: ${e.message}\n${e.stack}`);
                }
            }
            if (due.some(each => each.kept))
                save();
        }
        if (waiting.length === 0) {
            this._disarm();
            return;
        }
        let next = Infinity;
        for (const each of waiting)
            next = Math.min(next, each.at);
        const seconds = Math.min(QUARTER_S, Math.max(1, Math.ceil((next - now) / 1000)));
        this._timer = GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, seconds, () => {
            this._timer = 0;
            this._tick();
            return GLib.SOURCE_REMOVE;
        });
        // A sleep stops GLib's clock: the times are looked at again on waking. One subscription while anything waits
        this._sleep ||= Gio.DBus.system.signal_subscribe('org.freedesktop.login1', 'org.freedesktop.login1.Manager',
            'PrepareForSleep', '/org/freedesktop/login1', null, Gio.DBusSignalFlags.NONE,
            (connection, sender, path, iface, signal, params) => {
                if (!params.deepUnpack()[0])
                    this._tick();
            });
    }

    // The timeout, and (unless it is kept for the next arm) the signal on the bus
    _disarm(all = true) {
        if (this._timer)
            GLib.source_remove(this._timer);
        this._timer = 0;
        if (all && this._sleep)
            Gio.DBus.system.signal_unsubscribe(this._sleep);
        if (all)
            this._sleep = 0;
    }

    // Whether the person typed or moved just now
    _busy() {
        try {
            return global.backend.get_core_idle_monitor().get_idletime() < BUSY_MS;
        } catch {
            return false;
        }
    }

    _comeBack(item) {
        // A window gone without a word (closed under the lock) is its app
        const window = item.window?.get_compositor_private() && item.window.get_workspace() ? item.window : null;
        const brought = !!window && !this._busy();
        if (brought)
            Main.activateWindow(window);
        const source = new MessageTray.Source({title: item.name, iconName: 'alarm-symbolic'});
        Main.messageTray.add(source);
        const notification = new MessageTray.Notification({
            source,
            title: window ? _('You asked to come back to this') : _('You asked to come back to %s').format(item.name),
            body: window ? item.name : item.restored ? _('Set before the last restart.') : _('Its window was closed.'),
            isTransient: false,
        });
        if (window) {
            if (!brought)
                notification.addAction(_('Go there'), () => go(window));
            // The part that runs when it is pressed, not this one: a lock between stops this one
            notification.addAction(_('Later'), () => current?.remind(window, 'hour'));
            notification.addAction(_('Done'), () => {});
            // A click on it goes to the window too
            notification.connect('activated', () => go(window));
        } else {
            const app = Shell.AppSystem.get_default().lookup_app(item.app);
            if (app)
                notification.addAction(_('Open %s').format(item.name), () => app.activate());
        }
        notification.connect('destroy', () => notices.delete(notification));
        notices.add(notification);
        source.addNotification(notification);
    }

    // For the suites: what waits, by app, and when (ms from now)
    get waiting() {
        return waiting.map(each => ({app: each.app, open: !!each.window, kept: each.kept, in: each.at - Date.now()}));
    }

    // For the suites: make what waits for a window due now
    dueNow(window) {
        for (const each of waiting.filter(item => item.window === window || window === undefined))
            each.at = Date.now();
        this._tick();
    }
}
