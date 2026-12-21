// Nothing unsaved at shutdown (R8-21, plans/ui-ideas/r8-r9/spec-screens.md): Power off, Restart and Log out already list the
// apps that hold the session, by name (GNOME's end-session dialog); on the strip, an app's window may be off the screen, and
// "which letter?" has no answer. This adds, below GNOME's list and in the same dialog, each such app's windows as pictures,
// the reason the app gave in its own words, and Show: the dialog is cancelled (nothing is lost, nothing is closed) and the
// strip glides to the app's most recently used window, the next one at each further press. A picture is a window's own
// picture, so a window off the screen is as visible as one on it; pressing a picture goes to that window.
//
// What GNOME 51 gives (work/spikes.md): an inhibitor has an app id, a reason and flags, and no window, so this is by app,
// never "this window"; the words are the app's ("Download in progress"), never "unsaved" said for it.
//
// Cost: nothing exists while the dialog is closed. One signal on the dialog (`opened`), and while it is open three kinds of
// asynchronous question to the session manager (quit/unsaveddbus.js, each ended within 1.5 s and when the dialog closes) and a
// few Clutter.Clones of window actors, which go with the section when the dialog closes. Nothing is written, no file is read,
// nothing waits: the dialog's own countdown, buttons and answer are not touched, so a logout is never later because of it.
// With the key (`unsaved-shutdown`) off the dialog is GNOME's as it was.

import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';
import Pango from 'gi://Pango';
import Shell from 'gi://Shell';
import St from 'gi://St';

import {gettext as _, ngettext} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {readInhibitors} from './unsaveddbus.js';
import {MOST_WINDOWS, fit, holders, nextWindow} from './unsavedlogic.js';

const THUMB_WIDTH = 112;
const THUMB_HEIGHT = 70;
const ICON = 24;
// The apps' list is no taller than this share of the screen it is shown on (it scrolls past that), so that the dialog, whose own
// list and buttons are above and below it, still fits a small screen; and never under this many pixels
const MOST_SHARE = 0.34;
const LEAST_HEIGHT = 150;

// The window each app's Show went to last, by app id: in memory, for this GNOME Shell's run (a lock disables the module and
// the next dialog goes on from there). A number, never a title.
const lastShown = new Map();

const label = (text, style) => {
    const actor = new St.Label({style_class: style, text});
    actor.clutter_text.use_markup = false;
    actor.clutter_text.ellipsize = Pango.EllipsizeMode.END;
    return actor;
};

// The windows of an app Show may go to, the most recently used first
function windowsOf(app) {
    return app.get_windows().filter(w => w.get_window_type() === Meta.WindowType.NORMAL && !w.skip_taskbar);
}

export class UnsavedSheet {
    enable() {
        this._token = (this._token ?? 0) + 1;
        this._dialog = Main.endSessionDialog;
        this._dialog?.connectObject('opened', () => this._opened(), 'closed', () => this._clear(), this);
    }

    disable() {
        this._dialog?.disconnectObject(this);
        this._dialog = null;
        this._clear();
    }

    // The dialog is open: ask who holds the session, and draw what comes
    _opened() {
        this._clear();
        const token = this._token;
        const cancellable = new Gio.Cancellable();
        this._cancellable = cancellable;
        readInhibitors(cancellable).then(list => {
            if (token === this._token && this._cancellable === cancellable && !cancellable.is_cancelled())
                this._build(list);
        }).catch(e => {
            if (!e?.matches?.(Gio.IOErrorEnum, Gio.IOErrorEnum.CANCELLED))
                console.warn(`Amethystora UI: the apps that hold the session could not be read: ${e.message}`);
        });
    }

    // The dialog is closed, or about to be asked again: what was made is taken away, and every question still out ends
    _clear() {
        this._token++;
        this._cancellable?.cancel();
        this._cancellable = null;
        this._section?.destroy();
        this._section = null;
    }

    _build(list) {
        const dialog = this._dialog;
        if (!dialog || this._section)
            return;
        const system = Shell.AppSystem.get_default();
        const rows = [];
        const {apps, more} = holders(list);
        for (const held of apps) {
            const app = system.lookup_heuristic_basename(held.id);
            const windows = app ? windowsOf(app) : [];
            if (windows.length)
                rows.push({app, held, windows});
        }
        if (rows.length === 0)
            return;
        const section = new St.BoxLayout({
            style_class: 'amethystora-unsaved',
            orientation: Clutter.Orientation.VERTICAL,
            x_expand: true,
        });
        const count = rows.length + more;
        section.add_child(label(ngettext('%d app is holding things up', '%d apps are holding things up', count).format(count),
            'amethystora-unsaved-title'));
        const column = new St.BoxLayout({style_class: 'amethystora-unsaved-list', orientation: Clutter.Orientation.VERTICAL, x_expand: true});
        for (const row of rows)
            column.add_child(this._row(row));
        const scroll = new St.ScrollView({
            style_class: 'amethystora-unsaved-scroll',
            hscrollbar_policy: St.PolicyType.NEVER,
            vscrollbar_policy: St.PolicyType.AUTOMATIC,
            overlay_scrollbars: true,
            x_expand: true,
        });
        // In pixels of the layout (the style's own are scaled by the theme's factor)
        const monitor = Main.layoutManager.currentMonitor ?? Main.layoutManager.primaryMonitor;
        const room = Math.max(LEAST_HEIGHT, Math.floor(monitor.height * MOST_SHARE / St.ThemeContext.get_for_stage(global.stage).scale_factor));
        scroll.style = `max-height: ${room}px;`;
        scroll.add_child(column);
        section.add_child(scroll);
        const after = dialog._applicationSection;
        if (after && after.get_parent() === dialog.contentLayout)
            dialog.contentLayout.insert_child_above(section, after);
        else
            dialog.contentLayout.add_child(section);
        this._section = section;
    }

    _row({app, held, windows}) {
        const box = new St.BoxLayout({style_class: 'amethystora-unsaved-app', orientation: Clutter.Orientation.VERTICAL, x_expand: true});
        const head = new St.BoxLayout({style_class: 'amethystora-unsaved-head', x_expand: true});
        head.add_child(new St.Icon({gicon: app.get_icon(), icon_size: ICON, y_align: Clutter.ActorAlign.CENTER}));
        const name = label(app.get_name(), 'amethystora-unsaved-name');
        name.x_expand = true;
        name.y_align = Clutter.ActorAlign.CENTER;
        head.add_child(name);
        const show = new St.Button({style_class: 'button amethystora-unsaved-show', label: _('Show'), can_focus: true});
        show.connect('clicked', () => this._show(app, held.id));
        head.add_child(show);
        box.add_child(head);
        if (held.reason) {
            const reason = label(held.reason, 'amethystora-unsaved-reason');
            // The app's own words, quieter than the name, whatever the theme's colours
            reason.opacity = 180;
            box.add_child(reason);
        }
        const pictures = new St.BoxLayout({style_class: 'amethystora-unsaved-pictures'});
        for (const window of windows.slice(0, MOST_WINDOWS))
            pictures.add_child(this._picture(app, held.id, window));
        box.add_child(pictures);
        if (windows.length > MOST_WINDOWS) {
            const rest = windows.length - MOST_WINDOWS;
            box.add_child(label(ngettext('and %d more window', 'and %d more windows', rest).format(rest), 'amethystora-unsaved-reason'));
        }
        return box;
    }

    // A window's own picture, in a box of a fixed size, its proportions kept: a clone costs no texture of its own
    _picture(app, id, window) {
        const frame = new St.Widget({style_class: 'amethystora-unsaved-frame', width: THUMB_WIDTH, height: THUMB_HEIGHT,
            clip_to_allocation: true});
        const actor = window.get_compositor_private();
        if (actor) {
            const [width, height] = actor.get_size();
            const size = fit(width, height, THUMB_WIDTH, THUMB_HEIGHT);
            if (size.width > 0) {
                const clone = new Clutter.Clone({source: actor});
                clone.set_scale(size.scale, size.scale);
                clone.set_position(Math.round((THUMB_WIDTH - size.width) / 2), Math.round((THUMB_HEIGHT - size.height) / 2));
                frame.add_child(clone);
            }
        }
        const button = new St.Button({style_class: 'amethystora-unsaved-picture', child: frame, can_focus: true,
            accessible_name: app.get_name()});
        button.connect('clicked', () => this._show(app, id, window));
        return button;
    }

    // Show: the dialog is cancelled, which stops the logout, the shutdown or the restart as it would have been by Cancel, and
    // the strip glides to the window (the tiling follows a window that takes the focus). Without a window given, the app's most
    // recently used one, and at each press after the next.
    _show(app, id, window = null) {
        const dialog = this._dialog;
        const windows = windowsOf(app);
        // A picture's window that has gone since is not used: the app's most recently used one is shown instead
        const target = window && windows.includes(window) ? window
            : windows[nextWindow(windows.map(w => w.get_stable_sequence()), lastShown.get(id))];
        if (!dialog || !target)
            return;
        lastShown.set(id, target.get_stable_sequence());
        if (typeof dialog.cancel === 'function')
            dialog.cancel();
        else
            dialog.close();
        // After the dialog has let go of the keyboard and the pointer
        GLib.idle_add(GLib.PRIORITY_DEFAULT_IDLE, () => {
            if (target.get_compositor_private())
                Main.activateWindow(target);
            return GLib.SOURCE_REMOVE;
        });
    }

    // For the harness and the suites
    state() {
        return {
            open: !!this._section,
            apps: this._section ? this._section.get_n_children() - 1 : 0,
            reading: !!this._cancellable,
        };
    }

    get section() {
        return this._section ?? null;
    }
}
