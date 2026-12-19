// Force quit: Super+Ctrl+Shift+Escape lists the running apps with what each uses now, one that does not answer first,
// and ends the one picked after asking once more (quit/list.js). GNOME's own "not responding" dialog is shown in the
// image's look, with Wait first, and Ask the agent why while the agentic features are on (quit/frozen.js). For its first
// half minute that question waits: the window only greys a little under a chip that counts and offers Quit (quit/gentle.js).
//
// Keys of org.gnome.shell.extensions.amethystora-ui.quit, read live: force-quit (the list's key; an empty list turns it
// off), frozen-dialog (GNOME's dialog as it was when false), frozen-gentle (the question at once when false) and
// unsaved-shutdown (R8-21: the windows of the apps that hold the session, in GNOME's Power off, Restart and Log out
// dialog; quit/unsaved.js; GNOME's dialog as it was when false). Closed, the list holds nothing and reads nothing: the
// processes are read only while it is open.

import Meta from 'gi://Meta';
import Shell from 'gi://Shell';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {FrozenDialog} from './quit/frozen.js';
import {GentleWait} from './quit/gentle.js';
import {ForceQuitList, keyLabel} from './quit/list.js';
import {UnsavedSheet} from './quit/unsaved.js';

const SCHEMA = 'org.gnome.shell.extensions.amethystora-ui.quit';
const KEY = 'force-quit';

export class Quit {
    constructor(ext) {
        this._ext = ext;
    }

    enable() {
        this._settings = this._ext.getSettings(SCHEMA);
        this._settings.connectObject(
            `changed::${KEY}`, () => this._bind(),
            'changed::frozen-dialog', () => this._syncFrozen(),
            'changed::frozen-gentle', () => this._syncGentle(),
            'changed::unsaved-shutdown', () => this._syncUnsaved(),
            this);
        this._bind();
        this._syncFrozen();
        this._syncGentle();
        this._syncUnsaved();
    }

    disable() {
        this._settings?.disconnectObject(this);
        if (this._bound)
            Main.wm.removeKeybinding(KEY);
        this._bound = false;
        this._list?.destroy();
        this._list = null;
        this._frozen?.disable();
        this._frozen = null;
        this._gentle?.disable();
        this._gentle = null;
        this._unsaved?.disable();
        this._unsaved = null;
        // Disposed now rather than by the collector (dock.js says why)
        this._settings?.run_dispose();
        this._settings = null;
    }

    // Whether the agentic features are on, as the agent module knows (off when it does not run)
    _agentOn() {
        return this._ext.modules?.get('agent')?.on ?? false;
    }

    // The agent module says when that changes; the dialog asks each time it is made, so nothing is kept here
    agentChanged() {}

    // The key, while it names one
    _bind() {
        const wanted = this._settings.get_strv(KEY).some(accelerator => accelerator !== '');
        if (wanted === !!this._bound)
            return;
        if (!wanted) {
            Main.wm.removeKeybinding(KEY);
            this._bound = false;
            this._list?.close();
            return;
        }
        const action = Main.wm.addKeybinding(KEY, this._settings, Meta.KeyBindingFlags.IGNORE_AUTOREPEAT,
            Shell.ActionMode.NORMAL | Shell.ActionMode.OVERVIEW, () => this.toggle());
        if (action === Meta.KeyBindingAction.NONE)
            console.warn('Amethystora UI: the force quit key could not be set');
        this._bound = true;
    }

    _syncFrozen() {
        const wanted = this._settings.get_boolean('frozen-dialog');
        if (wanted && !this._frozen) {
            this._frozen = new FrozenDialog(() => this._agentOn());
            this._frozen.enable();
        } else if (!wanted && this._frozen) {
            this._frozen.disable();
            this._frozen = null;
        }
    }

    _syncGentle() {
        const wanted = this._settings.get_boolean('frozen-gentle');
        if (wanted && !this._gentle) {
            this._gentle = new GentleWait();
            this._gentle.enable();
        } else if (!wanted && this._gentle) {
            this._gentle.disable();
            this._gentle = null;
        }
    }

    _syncUnsaved() {
        const wanted = this._settings.get_boolean('unsaved-shutdown');
        if (wanted && !this._unsaved) {
            this._unsaved = new UnsavedSheet();
            this._unsaved.enable();
        } else if (!wanted && this._unsaved) {
            this._unsaved.disable();
            this._unsaved = null;
        }
    }

    // Opens the list, or closes it
    toggle() {
        if (this._list) {
            this._list.close();
            return;
        }
        const accelerator = this._settings.get_strv(KEY).find(a => a !== '') ?? '';
        this._list = new ForceQuitList(keyLabel(accelerator), () => {
            this._list = null;
        });
        this._list.open();
    }

    get list() {
        return this._list ?? null;
    }

    // For the suites
    state() {
        return {bound: !!this._bound, frozen: !!this._frozen, gentle: this._gentle?.state() ?? null, list: this._list?.state ?? null,
            unsaved: this._unsaved?.state() ?? null};
    }
}
