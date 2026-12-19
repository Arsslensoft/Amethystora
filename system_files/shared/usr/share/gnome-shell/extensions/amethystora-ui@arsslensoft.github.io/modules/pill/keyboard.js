// Notifications from the keyboard (R9-12): one key (Super+' as the image ships it, the keys module's notification-mode) opens
// a small card under the top bar with the newest notification of GNOME's list, its app, title and words and "1 of 4", and
// a modal grab, so that the keys go to the card and not to the window:
//   Enter      opens it (what a click on it does)
//   R          replies: the notification's own Reply button if it has one, else it opens, where the reply is typed
//   Delete     dismisses it and shows the next (a person's dismissal: Just dismissed keeps it)
//   Shift+Delete  dismisses them all
//   Up, Down   move between them
//   Esc        leaves (a click elsewhere too)
// GNOME's notification daemons offer no inline reply (notificationDaemon.js advertises no inline-reply, and a GTK
// notification has buttons and actions only), so the shell can never hand typed words to an app: what is typed in the app is
// not here at all, which is also why there is nothing to keep. The card says which R will do.
//
// Nothing waits on a timer and nothing is made until the key is pressed: the card and its signals exist while it is open and
// are gone when it closes (or when the module stops, as a lock does). What a notification says is shown and never kept or logged.

import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import Pango from 'gi://Pango';
import Shell from 'gi://Shell';
import St from 'gi://St';

import {gettext as _, ngettext} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as MessageTray from 'resource:///org/gnome/shell/ui/messageTray.js';

import {appOf} from './later.js';
import {afterRemove, modeAction, ordered, replyIndex, stepIndex} from './notifylogic.js';
import {bodyText, plain} from './text.js';

// The notifications of GNOME's list in the order the card walks them
function listed() {
    const found = [];
    for (const source of Main.messageTray.getSources()) {
        for (const notification of source.notifications) {
            // One that a banner's end has just destroyed (animations off) is not listed
            if (!notification._destroyed)
                found.push(notification);
        }
    }
    const order = ordered(found.map(n => ({
        critical: n.urgency === MessageTray.Urgency.CRITICAL,
        at: n.datetime ? n.datetime.to_unix() * 1000 + n.datetime.get_microsecond() / 1000 : 0,
    })));
    return order.map(i => found[i]);
}

export class NotificationMode {
    // closed(): the card went away, so that its owner lets go of it
    constructor(closed) {
        this._closed = closed;
    }

    get open() {
        return !!this._root;
    }

    // Opens the card on the newest notification; false when there is none to show (the key says so, briefly, as GNOME's
    // own keys do)
    show() {
        if (this._root)
            return true;
        // A banner showing sits where the card goes: it goes to the list first, where the card will find it (with animations
        // off a transient one is destroyed by that, and is not listed)
        Main.messageTray._expireNotification?.();
        const items = listed();
        const monitor = Main.layoutManager.primaryMonitor;
        if (items.length === 0 || !monitor) {
            Main.osdWindowManager.showAll(Gio.ThemedIcon.new('preferences-system-notifications-symbolic'), _('No notifications'));
            return false;
        }
        this._items = items;
        this._index = 0;
        // The whole stage, so that a press anywhere reaches it while it holds the input
        this._root = new St.Widget({name: 'amethystora-notification-mode', reactive: true, x: 0, y: 0,
            width: global.stage.width, height: global.stage.height});
        this._card = this._build();
        this._root.add_child(this._card);
        Main.layoutManager.uiGroup.add_child(this._root);
        this._grab = Main.pushModal(this._root, {actionMode: Shell.ActionMode.POPUP});
        // Another grab holds the input (the on-screen keyboard, a dialog): no card that nothing reaches
        if (this._grab.is_revoked()) {
            this.close();
            return false;
        }
        this._root.connect('key-press-event', (actor, event) => this._pressed(event));
        this._root.connect('button-press-event', (actor, event) => {
            // A click outside the card leaves; a click on it is its own
            const [x, y] = event.get_coords();
            const [cx, cy] = this._card.get_transformed_position();
            const [w, h] = this._card.get_transformed_size();
            if (x < cx || x > cx + w || y < cy || y > cy + h)
                this.close();
            return Clutter.EVENT_STOP;
        });
        // One that goes meanwhile (the app withdrew it): the card moves on
        for (const notification of items)
            notification.connectObject('destroy', () => this._gone(notification), this);
        this._render();
        const [, width] = this._card.get_preferred_width(-1);
        this._card.set_position(Math.round(monitor.x + (monitor.width - width) / 2),
            Main.layoutManager.panelBox.y + Main.layoutManager.panelBox.height + 8);
        return true;
    }

    close() {
        for (const notification of this._items ?? [])
            notification.disconnectObject(this);
        this._items = null;
        if (this._grab) {
            Main.popModal(this._grab);
            this._grab = null;
        }
        this._root?.destroy();
        this._root = null;
        this._card = null;
        this._words = null;
        this._closed?.();
    }

    _build() {
        const card = new St.BoxLayout({style_class: 'amethystora-pill-mode', orientation: Clutter.Orientation.VERTICAL,
            accessible_name: _('Notifications')});
        const head = new St.BoxLayout({style_class: 'amethystora-pill-mode-head', x_expand: true});
        this._words = {
            icon: new St.Icon({style_class: 'amethystora-pill-mode-icon', icon_size: 22, y_align: Clutter.ActorAlign.CENTER}),
            app: new St.Label({style_class: 'amethystora-pill-mode-app', x_expand: true, y_align: Clutter.ActorAlign.CENTER}),
            place: new St.Label({style_class: 'amethystora-pill-mode-place', y_align: Clutter.ActorAlign.CENTER}),
            title: new St.Label({style_class: 'amethystora-pill-mode-title'}),
            body: new St.Label({style_class: 'amethystora-pill-mode-body'}),
            reply: new St.Label({style_class: 'amethystora-pill-mode-hint'}),
        };
        for (const key of ['app', 'title'])
            this._words[key].clutter_text.ellipsize = Pango.EllipsizeMode.END;
        this._words.body.clutter_text.line_wrap = true;
        this._words.body.clutter_text.ellipsize = Pango.EllipsizeMode.END;
        head.add_child(this._words.icon);
        head.add_child(this._words.app);
        head.add_child(this._words.place);
        card.add_child(head);
        card.add_child(this._words.title);
        card.add_child(this._words.body);
        // Wrapping, so that a longer word in another language makes a second row and not a cut one
        const keys = new St.Widget({style_class: 'amethystora-pill-mode-keys', x_expand: true,
            layout_manager: new Clutter.FlowLayout({column_spacing: 14, row_spacing: 4})});
        for (const [cap, what] of [[_('Enter'), _('open')], [_('R'), null], [_('Del'), _('dismiss')],
            [_('Shift+Del'), _('dismiss all')], [_('↑ ↓'), _('move')], [_('Esc'), _('leave')]]) {
            const hint = new St.BoxLayout({style_class: 'amethystora-pill-mode-hint'});
            hint.add_child(new St.Label({style_class: 'amethystora-pill-mode-cap', text: cap, y_align: Clutter.ActorAlign.CENTER}));
            hint.add_child(what === null ? this._words.reply : new St.Label({text: what, y_align: Clutter.ActorAlign.CENTER}));
            keys.add_child(hint);
        }
        card.add_child(keys);
        return card;
    }

    // What the card says of the notification it is on, and which of R's two things it will do
    _render() {
        const notification = this._items[this._index];
        const source = notification.source;
        const app = appOf(source);
        const words = this._words;
        words.icon.gicon = notification.gicon ?? app?.gicon ?? source?.icon ?? null;
        words.icon.visible = !!words.icon.gicon;
        words.app.text = app?.name ?? plain(source?.title, 40);
        words.place.text = _('%d of %d').format(this._index + 1, this._items.length);
        words.title.text = plain(notification.title, 100);
        const body = plain(bodyText(notification), 220);
        words.body.text = body;
        words.body.visible = body !== '';
        words.reply.text = this._replyIn(notification) >= 0 ? _('reply') : _('open to reply');
        this._card.accessible_description = ngettext('%d notification', '%d notifications', this._items.length).format(this._items.length);
    }

    // The place of the notification's own reply button among its buttons, or -1
    _replyIn(notification) {
        return replyIndex(notification.actions.map(action => action.label), [_('Reply')]);
    }

    _pressed(event) {
        const shift = (event.get_state() & Clutter.ModifierType.SHIFT_MASK) !== 0;
        const action = modeAction(Clutter.keyval_name(event.get_key_symbol()), shift, event.get_key_code());
        const notification = this._items?.[this._index];
        if (!notification || !action)
            return Clutter.EVENT_STOP;
        switch (action) {
        case 'open':
            this.close();
            notification.activate();
            break;
        case 'reply': {
            const at = this._replyIn(notification);
            this.close();
            // The app's own button, which opens its reply; without one, the notification's own opening
            if (at >= 0)
                notification.actions[at].activate();
            else
                notification.activate();
            break;
        }
        case 'dismiss':
            notification.destroy(MessageTray.NotificationDestroyedReason.DISMISSED);
            break;
        case 'dismiss-all':
            for (const one of [...this._items])
                one.destroy(MessageTray.NotificationDestroyedReason.DISMISSED);
            break;
        case 'previous':
        case 'next':
            this._index = stepIndex(this._index, this._items.length, action === 'next' ? 1 : -1);
            this._render();
            break;
        case 'leave':
            this.close();
            break;
        }
        return Clutter.EVENT_STOP;
    }

    // A notification went (dismissed here, or by its app): the card moves on, or goes when none is left
    _gone(notification) {
        const at = this._items?.indexOf(notification) ?? -1;
        if (at < 0)
            return;
        notification.disconnectObject(this);
        this._items.splice(at, 1);
        if (this._items.length === 0) {
            this.close();
            return;
        }
        if (at < this._index)
            this._index--;
        else if (at === this._index)
            this._index = afterRemove(this._index, this._items.length + 1);
        this._render();
    }

    // For the suites: what the card says, and how the keys go
    state() {
        const words = this._words;
        return this._root ? {
            open: true, place: words.place.text, app: words.app.text, title: words.title.text, reply: words.reply.text,
            count: this._items.length,
        } : {open: false};
    }
}
