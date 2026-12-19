// A letter for every app (R9-07): one key (Super+; as the image ships it, the keys module's `leader`; Super+J where Super+; is another
// shortcut) opens a small card at the bottom of the screen that lists the apps with a letter, and a modal grab so that the next key
// goes to the card: a letter opens that app (the strip glides to its window when it is open, a new one opens beside the window in use
// when it is not), Escape or a click elsewhere leaves, and any other key is not heard by anything.
//
// Which app has which letter is keys/letterlogic.js's: the person's own choices (the keys schema's `letters`), then T, B and F for the
// terminal, the browser and Files, then each pinned and each running app by the first free letter of its name.
//
// Nothing waits on a timer and nothing is made until the key is pressed: the card and its grab exist while it is open and are gone when
// it closes (or when the module stops, as a lock does). The grab sees one key, the one after the leader, and keeps nothing of it. Which
// apps are open is read from the shell's own list of running apps and never written anywhere.

import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import Shell from 'gi://Shell';
import St from 'gi://St';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as AppFavorites from 'resource:///org/gnome/shell/ui/appFavorites.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {assign, isLeader, parseChosen, pressed} from './letterlogic.js';

// The terminals the image opens, the first one installed first (etc/xdg/xdg-terminals.list), and Files
const TERMINALS = ['kitty.desktop', 'org.gnome.Ptyxis.desktop', 'org.gnome.Console.desktop'];
const FILES = 'org.gnome.Nautilus.desktop';

export class Letters {
    // settings: the keys schema's; leader(): the accelerator that opens the card as the layout in use has it (a second press closes the card);
    // closed(): the card went away, so that its owner lets go of it
    constructor(settings, leader, closed) {
        this._settings = settings;
        this._leader = leader;
        this._closed = closed;
    }

    get open() {
        return !!this._root;
    }

    // The apps with a letter, [[letter, App]] by letter: the person's choices, the image's, then the pinned and the running
    _entries() {
        const system = Shell.AppSystem.get_default();
        const apps = new Map();
        const app = id => {
            if (!apps.has(id))
                apps.set(id, system.lookup_app(id));
            return apps.get(id);
        };
        const chosen = parseChosen(this._settings.get_strv('letters')).filter(([, id]) => app(id));
        const preferred = [];
        const terminal = TERMINALS.find(id => app(id));
        if (terminal)
            preferred.push(['t', terminal]);
        // The browser as the account has it chosen: GIO's answer for web addresses, from its own cache of the mime database
        const browser = Gio.AppInfo.get_default_for_type('x-scheme-handler/http', false)?.get_id();
        if (browser && app(browser))
            preferred.push(['b', browser]);
        if (app(FILES))
            preferred.push(['f', FILES]);
        // Pinned, then running (most recent first): each by the first free letter of its name
        const others = [];
        for (const one of [...AppFavorites.getAppFavorites().getFavorites(), ...system.get_running()]) {
            const id = one.get_id();
            if (id && !apps.has(id))
                apps.set(id, one);
            if (id)
                others.push([id, one.get_name()]);
        }
        return assign(chosen, preferred, others).map(([letter, id]) => [letter, apps.get(id)]).filter(([, one]) => one);
    }

    // Opens the card; false when there is nothing to show (the key says so, briefly, as GNOME's own keys do)
    show() {
        if (this._root)
            return true;
        const monitor = Main.layoutManager.primaryMonitor;
        const entries = this._entries();
        if (entries.length === 0 || !monitor) {
            Main.osdWindowManager.showAll(Gio.ThemedIcon.new('view-app-grid-symbolic'), _('No app has a letter yet'));
            return false;
        }
        this._apps = new Map(entries);
        // The whole stage, so that a press anywhere reaches it while it holds the input
        this._root = new St.Widget({name: 'amethystora-letters', reactive: true, x: 0, y: 0,
            width: global.stage.width, height: global.stage.height});
        this._card = this._build(entries);
        this._root.add_child(this._card);
        Main.layoutManager.uiGroup.add_child(this._root);
        this._grab = Main.pushModal(this._root, {actionMode: Shell.ActionMode.POPUP});
        // Another grab holds the input (the on-screen keyboard, a dialog): no card that nothing reaches
        if (this._grab.is_revoked()) {
            this.close();
            return false;
        }
        this._root.connect('key-press-event', (actor, event) => this._pressed(event));
        this._root.connect('button-press-event', () => {
            this.close();
            return Clutter.EVENT_STOP;
        });
        // A touch leaves as a click does, and another modal taking the input (the screenshot's, a dialog) takes the card with it
        this._root.connect('touch-event', (actor, event) => {
            if (event.type() === Clutter.EventType.TOUCH_BEGIN)
                this.close();
            return Clutter.EVENT_STOP;
        });
        this._grab.connect('notify::revoked', () => this.close());
        // The key that opened the card, as the layout has it now, is known once: pressing it again closes the card
        this._opener = this._leader?.() ?? null;
        const [, width] = this._card.get_preferred_width(-1);
        const [, height] = this._card.get_preferred_height(width);
        const area = Main.layoutManager.getWorkAreaForMonitor(Main.layoutManager.primaryIndex);
        this._card.set_position(Math.round(area.x + (area.width - width) / 2), Math.round(area.y + area.height - height - 16));
        return true;
    }

    close() {
        // The grab let go first: popping it announces its revoking, which comes back here
        const grab = this._grab;
        this._grab = null;
        if (grab)
            Main.popModal(grab);
        this._root?.destroy();
        this._root = null;
        this._card = null;
        this._apps = null;
        this._opener = null;
        // Once: popping the grab announces its revoking, which comes back here
        const closed = this._closed;
        this._closed = null;
        closed?.();
    }

    _build(entries) {
        // The notification mode's card, which is the pill's own look; wrapping, so that a longer name makes a second row
        const card = new St.BoxLayout({style_class: 'amethystora-pill-mode', orientation: Clutter.Orientation.VERTICAL,
            accessible_name: _('Open an app by its letter')});
        card.add_child(new St.Label({style_class: 'amethystora-pill-mode-title', text: _('Open an app by its letter')}));
        const list = new St.Widget({style_class: 'amethystora-pill-mode-keys', x_expand: true,
            layout_manager: new Clutter.FlowLayout({column_spacing: 18, row_spacing: 6})});
        for (const [letter, app] of entries) {
            const hint = new St.BoxLayout({style_class: 'amethystora-pill-mode-hint'});
            hint.add_child(new St.Label({style_class: 'amethystora-pill-mode-cap', text: letter.toUpperCase(), y_align: Clutter.ActorAlign.CENTER}));
            hint.add_child(new St.Label({text: app.get_name(), y_align: Clutter.ActorAlign.CENTER}));
            // A dot after an app that is open: the strip glides to it; the others open beside the window in use
            if (app.state === Shell.AppState.RUNNING)
                hint.add_child(new St.Label({text: '•', y_align: Clutter.ActorAlign.CENTER}));
            list.add_child(hint);
        }
        card.add_child(list);
        const foot = new St.Label({style_class: 'amethystora-pill-mode-hint', text: _('• is open · Esc to leave')});
        card.add_child(foot);
        return card;
    }

    _pressed(event) {
        const state = event.get_state();
        const name = Clutter.keyval_name(event.get_key_symbol());
        const code = event.get_key_code();
        const char = String.fromCodePoint(Clutter.keysym_to_unicode(event.get_key_symbol()) || 0x20).trim();
        // The key that opened the card, pressed again, closes it (the binding itself is not heard while the card holds the keyboard): with
        // whatever modifiers it has, Ctrl and Alt too
        if (isLeader(this._opener, name, code, char, (state & (Clutter.ModifierType.SUPER_MASK | Clutter.ModifierType.MOD4_MASK)) !== 0)) {
            this.close();
            return Clutter.EVENT_STOP;
        }
        // A letter with Ctrl or Alt held is not a letter
        if (state & (Clutter.ModifierType.CONTROL_MASK | Clutter.ModifierType.MOD1_MASK))
            return Clutter.EVENT_STOP;
        const key = pressed(name, code, char);
        if (key === null)
            return Clutter.EVENT_STOP;
        if (key === 'leave') {
            this.close();
            return Clutter.EVENT_STOP;
        }
        const app = this._apps?.get(key);
        this.close();
        if (!app) {
            Main.osdWindowManager.showAll(Gio.ThemedIcon.new('view-app-grid-symbolic'), _('No app on %s').format(key.toUpperCase()));
            return Clutter.EVENT_STOP;
        }
        // The overview, if it was open, gives way to the app, as a click on the dock does
        if (Main.overview.visible)
            Main.overview.hide();
        app.activate();
        return Clutter.EVENT_STOP;
    }

    // For the suites: what the card shows
    state() {
        return this._root ? {open: true, letters: [...this._apps].map(([letter, app]) => `${letter}=${app.get_id()}`)} : {open: false};
    }
}
