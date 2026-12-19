// Just dismissed (R8-23): a notification closed by mistake is not lost. The last five a person dismissed (the close button,
// Delete, Clear; not one that was opened, answered, replaced or went away by itself) are kept for ten minutes, and the
// calendar's list shows them under Just dismissed, each with how long is left and Open, which does what a click on the
// notification would have done: a GTK app's own default action (an app's action works after the notification is gone),
// else the app is opened.
//
// Memory only: the app's name and icon, the title and the body as plain text, when, and how to open it, in this file's
// variable and nowhere else: never written, never logged. The variable is at module scope, outside the class, so that the
// lock (which turns the extension off and on again) keeps it; a session that ends, the key turned off or the extension
// turned off for any other reason forgets it. While nothing is kept there is no timer, and with the key off nothing
// listens (dismissed.js). One timeout exists while something is kept, for the next to go.

import Clutter from 'gi://Clutter';
import GLib from 'gi://GLib';
import St from 'gi://St';

import {gettext as _, ngettext} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {listen} from './dismissed.js';
import {appOf} from './later.js';
import {listHeading, listRow} from './listrow.js';
import {kept, minutesLeft, nextGone, pruned} from './notifylogic.js';
import {bodyText, plain} from './text.js';

// What is kept: [{at, title, body, name, gicon, app, action, target}], newest first
const store = {list: []};

// The key was turned off: everything is forgotten now
export function forgetDismissed() {
    if (store.list.length > 0)
        store.list = [];
}

// What a person closed, as it is kept: null for one with nothing to show
function entryOf(notification, now) {
    const title = plain(notification.title, 120);
    const body = plain(bodyText(notification), 160);
    if (!title && !body)
        return null;
    const source = notification.source;
    const app = appOf(source);
    return {
        at: now,
        title: title || body,
        body: title ? body : '',
        name: app?.name ?? plain(source?.title, 40),
        gicon: notification.gicon ?? app?.gicon ?? source?.icon ?? null,
        // GNOME names a source's app more than one way (hold.js idsOf)
        app: source?.app ?? source?._app ?? null,
        // A GTK app's default action ('app.NAME' and its target), which still works after the notification is gone
        action: typeof notification._defaultAction === 'string' ? notification._defaultAction : null,
        target: notification._defaultActionTarget ?? null,
    };
}

export class JustDismissed {
    enable() {
        this._list = new DismissedList(this);
        this._list.enable();
        this._off = listen(notification => this._keep(notification));
        // Back from a lock: what is left has its times, and the ones past are gone
        store.list = pruned(store.list, Date.now());
        this._arm();
    }

    disable() {
        this._off?.();
        this._off = null;
        this._disarm();
        this._list?.disable();
        this._list = null;
        // Kept through a lock alone; any other way of stopping forgets it, as the session's end does
        if (!Main.sessionMode.isLocked)
            store.list = [];
    }

    get entries() {
        return store.list;
    }

    _keep(notification) {
        const now = Date.now();
        const entry = entryOf(notification, now);
        if (!entry)
            return;
        store.list = kept(store.list, entry, now);
        this._arm();
        this._list?.refresh();
    }

    // The timeout for the next to go, or none while nothing is kept
    _arm() {
        this._disarm();
        const next = nextGone(store.list);
        if (next === null)
            return;
        const seconds = Math.max(1, Math.ceil((next - Date.now()) / 1000));
        this._timer = GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, seconds, () => {
            this._timer = 0;
            store.list = pruned(store.list, Date.now());
            this._list?.refresh();
            this._arm();
            return GLib.SOURCE_REMOVE;
        });
    }

    _disarm() {
        if (this._timer)
            GLib.source_remove(this._timer);
        this._timer = 0;
    }

    // Open: what a click on the notification did, and it leaves the list
    open(entry) {
        store.list = store.list.filter(e => e !== entry);
        this._arm();
        this._list?.refresh();
        Main.panel.closeCalendar();
        const app = entry.app;
        if (!app)
            return;
        if (entry.action?.startsWith('app.')) {
            const target = entry.target ? GLib.Variant.new('av', [entry.target]) : null;
            try {
                app.activate_action(entry.action.slice('app.'.length), target, 0, -1, null)?.catch?.(() => app.activate());
                return;
            } catch {
                // The app's action is not there any more: the app itself opens
            }
        }
        app.activate();
    }

    // For the suites and the harness: how many are kept and what the list shows, never the words themselves
    state() {
        return {kept: store.list.length, timer: !!this._timer, list: this._list?.shown ?? false,
            openable: store.list.filter(e => !!e.app).length};
    }

    // For the suites: keeps a notification as a person's dismissal would
    keepForTest(notification) {
        this._keep(notification);
        return store.list.length;
    }
}

// The group in the calendar's menu, under GNOME's list and above its Clear: made again each time the menu opens, and while it
// is open whenever what is kept changes. Closed, it holds nothing.
class DismissedList {
    constructor(part) {
        this._part = part;
    }

    enable() {
        const dateMenu = Main.panel.statusArea.dateMenu;
        const scroll = dateMenu?._messageList?._scrollView;
        const parent = scroll?.get_parent();
        if (!parent)
            return;
        this._dateMenu = dateMenu;
        this._box = new St.BoxLayout({
            orientation: Clutter.Orientation.VERTICAL,
            style_class: 'amethystora-pill-later-list',
            x_expand: true,
            visible: false,
        });
        parent.insert_child_above(this._box, scroll);
        dateMenu.menu.connectObject('open-state-changed', (menu, open) => {
            if (open)
                this.refresh();
            else
                this._box?.destroy_all_children();
        }, this);
        if (dateMenu.menu.isOpen)
            this.refresh();
    }

    disable() {
        this._dateMenu?.menu.disconnectObject(this);
        this._dateMenu = null;
        this._box?.destroy();
        this._box = null;
    }

    get shown() {
        return !!this._box?.visible;
    }

    refresh() {
        const box = this._box;
        if (!box)
            return;
        box.destroy_all_children();
        const now = Date.now();
        store.list = pruned(store.list, now);
        box.visible = store.list.length > 0 && !!this._dateMenu?.menu.isOpen;
        if (!box.visible)
            return;
        // Translators: the heading of the notifications just closed, with how many
        box.add_child(listHeading(ngettext('Just dismissed · %d', 'Just dismissed · %d', store.list.length).format(store.list.length)));
        for (const entry of store.list) {
            const left = minutesLeft(entry, now);
            const status = ngettext('%s · %d min left', '%s · %d min left', left).format(entry.name, left);
            box.add_child(listRow(entry.gicon, entry.title, status, entry.app ? _('Open') : null,
                () => this._part.open(entry), entry.body));
        }
    }
}
