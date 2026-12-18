// Come back to this (R8-03, the key come-back, on): the window menu's Remind me offers In an hour, Tonight and Tomorrow
// morning. At that time the window is brought back (the strip glides to it as it does to any window that takes the
// focus) and a notification says why, with Done and Later; while you are typing elsewhere it only offers Go there, so
// that nothing takes your typing. A window closed meanwhile is offered as its app, to open again.
//
// No store of its own, and no second timer store beside round 7's reminders: as Later (pill/later.js) does for
// notifications, what waits is in memory at module scope (the lock, which stops the extension, keeps it; a session that
// ends forgets it, as it ends the windows), and one timeout exists while something waits, for the next one due, at most a
// quarter of an hour, with logind's word that the machine woke up to look again. "Tonight" and "tomorrow morning" are
// Later's own times (the pill's later-times). Each reminder keeps the window, its app's id and the time; never a title.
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
import {QUARTER_S, choices, dueAt} from './comebackrules.js';

const PILL = 'org.gnome.shell.extensions.amethystora-ui.pill';
// Typing within this long (ms) counts as busy: the window is offered, not brought
const BUSY_MS = 2000;

// What waits: {window (null once it closed), app (its id), name (the app's name), at (ms since the epoch)}
let waiting = [];
let notices = new Set();
// The running part, for the notifications' buttons, which outlive a lock: null while it is stopped
let current = null;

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
        this._tick();
    }

    disable() {
        this._disarm();
        for (const item of waiting)
            item.window?.disconnectObject(this);
        current = null;
        // Kept across the lock only; turned off, or the session ending, forgets it
        if (!Main.sessionMode.isLocked) {
            waiting = [];
            for (const notice of [...notices])
                notice.destroy();
            notices = new Set();
        }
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
        const item = waiting.find(each => each.window === window);
        if (item) {
            const line = new PopupMenu.PopupMenuItem(_('Reminder at %s · Cancel').format(timeOfDay(new Date(item.at))));
            line.connect('activate', () => this.cancel(window));
            menu.addMenuItem(line);
            return line;
        }
        const words = {hour: _('In an hour'), evening: _('Tonight'), morning: _('Tomorrow morning')};
        const sub = new PopupMenu.PopupSubMenuMenuItem(_('Remind me'));
        menu.addMenuItem(sub);
        const times = this._times();
        for (const kind of choices(Date.now(), times))
            sub.menu.addAction(words[kind], () => this.remind(window, kind, times));
        return sub;
    }

    // Brings the window back at the time a choice names; whether it was set
    remind(window, kind, times = this._times()) {
        const at = dueAt(kind, Date.now(), times);
        const app = this._app(window);
        if (at === null || !app || !window.get_compositor_private())
            return false;
        this.cancel(window);
        const item = {window, app: app.get_id(), name: app.get_name(), at};
        waiting.push(item);
        this._follow(item);
        this._tick();
        return true;
    }

    cancel(window) {
        const before = waiting.length;
        waiting = waiting.filter(each => {
            if (each.window !== window)
                return true;
            window.disconnectObject(this);
            return false;
        });
        if (waiting.length !== before)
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
        this._disarm();
        const now = Date.now();
        const due = waiting.filter(each => each.at <= now);
        waiting = waiting.filter(each => each.at > now);
        for (const item of due) {
            item.window?.disconnectObject(this);
            try {
                this._comeBack(item);
            } catch (e) {
                console.error(`Amethystora UI: a reminder could not come back: ${e.message}\n${e.stack}`);
            }
        }
        if (waiting.length === 0)
            return;
        const next = Math.min(...waiting.map(each => each.at));
        const seconds = Math.min(QUARTER_S, Math.max(1, Math.ceil((next - now) / 1000)));
        this._timer = GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, seconds, () => {
            this._timer = 0;
            this._tick();
            return GLib.SOURCE_REMOVE;
        });
        // A sleep stops GLib's clock: the times are looked at again on waking
        this._sleep = Gio.DBus.system.signal_subscribe('org.freedesktop.login1', 'org.freedesktop.login1.Manager',
            'PrepareForSleep', '/org/freedesktop/login1', null, Gio.DBusSignalFlags.NONE,
            (connection, sender, path, iface, signal, params) => {
                if (!params.deepUnpack()[0])
                    this._tick();
            });
    }

    _disarm() {
        if (this._timer)
            GLib.source_remove(this._timer);
        this._timer = 0;
        if (this._sleep)
            Gio.DBus.system.signal_unsubscribe(this._sleep);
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
            body: window ? item.name : _('Its window was closed.'),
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
        return waiting.map(each => ({app: each.app, open: !!each.window, in: each.at - Date.now()}));
    }

    // For the suites: make what waits for a window due now
    dueNow(window) {
        for (const each of waiting.filter(item => item.window === window || window === undefined))
            each.at = Date.now();
        this._tick();
    }
}
