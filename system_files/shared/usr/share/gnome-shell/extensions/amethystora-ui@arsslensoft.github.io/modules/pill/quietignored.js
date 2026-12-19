// Quiet what you always ignore (R8-14, offered, off): an app whose notifications a person closes without ever opening them,
// twenty times in one week, is asked about once: "Show its notifications in the list only?" with List only and Keep banners.
// List only sets GNOME's own per-app switches (what Settings > Notifications shows as Pop-up banners and Sound alerts, off); the
// notifications still wait in the list and count on the dot, and the person turns the banners back on in Settings. Nothing is
// done without that answer.
//
// What is counted is an app id and a number a week, through lib/tally.js (the one counter file, 0600, written at most once an
// hour); never a title, a body or a count of anything but dismissals. The dismissal is told by dismissed.js, which says a
// person closed it: a notification that was opened (or answered, or replaced, or expired) ends another way and is not counted.
// Off: nothing listens, nothing is counted, nothing is asked; what a person chose stays chosen (it is GNOME's own setting).

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as MessageTray from 'resource:///org/gnome/shell/ui/messageTray.js';

import {tally} from '../lib/tally.js';
import {listen} from './dismissed.js';
import {ASK_AT, appSettingsPath, oldWeekTypes, weekOf, weekType} from './notifylogic.js';
import {plain} from './text.js';

const APP_SCHEMA = 'org.gnome.desktop.notifications.application';
// The tally's type of an app already asked, whatever the answer
const ASKED = 'quiet-asked';
// Clear closes every notification in one go: an app counts once for those closed within this long (µs) of each other, and
// a person closing them by hand is never that quick
const BURST = 250 * 1000;

export class QuietIgnored {
    enable() {
        this._counts = tally('pill');
        this._week = -1;
        this._asking = new Set();
        this._read = false;
        this._lastAt = new Map();
        this._off = listen(notification => this._dismissed(notification));
    }

    disable() {
        this._off?.();
        this._off = null;
        this._asking = null;
        this._lastAt = null;
        this._counts?.stop();
        this._counts = null;
        // The question not answered goes with the module, unless a lock stopped it: the answer still works then
        if (!Main.sessionMode.isLocked)
            this._shown?.destroy();
        this._shown = null;
    }

    // A person closed this one: one more for its app this week, and at twenty the question, once per app ever
    _dismissed(notification) {
        const source = notification.source;
        const policy = source?.policy;
        // An app without a policy of its own is not an app (a generic source is shared by all of them), and one whose banners
        // are already off has been quietened
        if (!policy?.id || policy.id === 'generic' || policy.showBanners === false)
            return;
        const now = GLib.get_monotonic_time();
        const last = this._lastAt.get(policy.id) ?? -BURST;
        if (this._lastAt.size > 64)
            this._lastAt.clear();
        // The window slides: every close of the app moves it, so a Clear that runs slowly is still one
        this._lastAt.set(policy.id, now);
        if (now - last < BURST)
            return;
        const week = weekOf(new Date());
        if (week !== this._week) {
            this._week = week;
            // The weeks before are forgotten: twenty in a week, never twenty in a month
            for (const type of oldWeekTypes(week))
                this._counts.forget(type);
        }
        const count = this._counts.add(weekType(week), policy.id);
        // Until the file of earlier sessions has been read the count is this session's alone: it is looked at after the read
        if (count !== null && (count >= ASK_AT || !this._read))
            this._maybeAsk(policy.id, weekType(week), plain(source.title, 40) || policy.id)
                .catch(e => console.warn(`Amethystora UI: the question about an app's banners failed: ${e.message}`));
    }

    async _maybeAsk(id, type, name) {
        const counts = this._counts;
        if (this._asking.has(id))
            return;
        this._asking.add(id);
        try {
            // The count of earlier sessions in this week is in the file: wait for it before deciding
            await counts.ready();
            this._read = true;
            if (this._counts !== counts || counts.get(type, id) < ASK_AT || counts.get(ASKED, id) > 0)
                return;
            counts.add(ASKED, id);
            this._ask(id, name);
        } finally {
            this._asking?.delete(id);
        }
    }

    _ask(id, name) {
        if (!this._source) {
            this._source = new MessageTray.Source({title: _('Notifications'), iconName: 'preferences-system-notifications-symbolic'});
            this._source.connect('destroy', () => (this._source = null));
            Main.messageTray.add(this._source);
        }
        this._shown?.destroy();
        const notification = new MessageTray.Notification({
            source: this._source,
            title: _('Show %s in the list only?').format(name),
            body: _('You close its banners without opening them. In the list only, they still wait there, without a banner or a sound.'),
        });
        // Not for Just dismissed, nor counted
        notification._amethystoraOwn = true;
        notification.addAction(_('List only'), () => this.listOnly(id));
        notification.addAction(_('Keep banners'), () => {});
        notification.connect('destroy', () => {
            if (this._shown === notification)
                this._shown = null;
        });
        this._shown = notification;
        this._source.addNotification(notification);
    }

    // GNOME's own per-app switches for APP: no banner, no sound; the notifications stay in the list
    listOnly(id) {
        const settings = new Gio.Settings({schema_id: APP_SCHEMA, path: appSettingsPath(id)});
        try {
            settings.set_boolean('show-banners', false);
            settings.set_boolean('enable-sound-alerts', false);
        } finally {
            settings.run_dispose();
        }
    }

    // For the suites: how it stands, never an app or a count
    state() {
        return {listening: !!this._off, asking: this._asking?.size ?? 0, question: !!this._shown};
    }

    // For the suites: counts one dismissal as a person's would
    countForTest(notification) {
        this._dismissed(notification);
    }
}
