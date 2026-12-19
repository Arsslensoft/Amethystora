// Keys of the keys schema that are bound as the layout in use allows (lib/keylayout.js says which layouts lack a key and
// what stands in for it): `Super+;` on a layout where it lands on another shortcut is bound as `Super+J`, its second key,
// for as long as that layout is in use, and `Super+;` again on the next.
//
// One signal of the shell's input sources, and the keys' own settings; nothing is read or looked at when a key is pressed,
// and a change of layout (a window's own layout coming back, the layout switch) costs one string comparison unless it
// moved to a layout of another kind. Every binding is removed, and every signal given up, in destroy().

import Meta from 'gi://Meta';
import Shell from 'gi://Shell';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {getInputSourceManager} from 'resource:///org/gnome/shell/ui/status/keyboard.js';

import {ALTERNATES, keyFor} from './keylayout.js';

export class LayoutKeys {
    // `keys`: [{name, action, warning}], each name a key of `settings` (an `as` of accelerators); `action` is run when it is pressed.
    // `changed()`, if given, is called after a key's binding changed (another key of the pair now stands for it)
    constructor(settings, keys, changed = null) {
        this._settings = settings;
        this._changed = changed;
        this._keys = keys.map(({name, action, warning}) => ({name, action, warning, bound: null}));
        this._layout = null;
        this._manager = null;
        const signals = [];
        for (const key of this._keys) {
            signals.push(`changed::${key.name}`, () => this._sync());
            const alt = ALTERNATES[key.name]?.alt;
            if (alt)
                signals.push(`changed::${alt}`, () => this._sync());
        }
        settings.connectObject(...signals, this);
        if (this._keys.some(key => ALTERNATES[key.name]))
            this._manager = getInputSourceManager();
        this._layout = this._layoutId();
        this._sync();
    }

    destroy() {
        this._settings?.disconnectObject(this);
        this._manager?.disconnectObject(this);
        this._watching = false;
        for (const key of this._keys) {
            if (key.bound)
                Main.wm.removeKeybinding(key.bound);
            key.bound = null;
        }
        this._settings = null;
        this._manager = null;
    }

    // The key bound now for a name, or null: for the tests
    bound(name) {
        return this._keys.find(key => key.name === name)?.bound ?? null;
    }

    _layoutId() {
        return this._manager?.currentSource?.xkbId ?? '';
    }

    _layoutChanged() {
        const id = this._layoutId();
        if (id === this._layout)
            return;
        this._layout = id;
        this._sync();
    }

    // The accelerator a name is bound to now (its second key's where that stands in), or null
    accelerator(name) {
        const bound = this.bound(name);
        return bound ? this._settings?.get_strv(bound).find(accelerator => accelerator !== '') ?? null : null;
    }

    _sync() {
        if (!this._settings)
            return;
        let changed = false;
        for (const key of this._keys) {
            const entry = ALTERNATES[key.name];
            const wanted = keyFor(key.name, this._settings.get_strv(key.name),
                entry ? this._settings.get_strv(entry.alt) : [], this._layout);
            if (wanted === key.bound)
                continue;
            changed = true;
            if (key.bound)
                Main.wm.removeKeybinding(key.bound);
            key.bound = null;
            if (!wanted)
                continue;
            const action = Main.wm.addKeybinding(wanted, this._settings, Meta.KeyBindingFlags.IGNORE_AUTOREPEAT,
                Shell.ActionMode.NORMAL, key.action);
            if (action === Meta.KeyBindingAction.NONE)
                console.warn(key.warning);
            // Counted as bound even then: the key may be taken by another, and a next change tries again
            key.bound = wanted;
        }
        this._watch(this._keys.some(key => ALTERNATES[key.name] && this._settings.get_strv(key.name).some(a => a !== '')));
        if (changed)
            this._changed?.();
    }

    // The input sources' signal is connected only while a key with a second key is on: with all of them off nothing here is listening
    _watch(on) {
        if (!this._manager || on === !!this._watching)
            return;
        this._watching = on;
        if (!on) {
            this._manager.disconnectObject(this);
            return;
        }
        this._manager.connectObject('current-source-changed', () => this._layoutChanged(), this);
        // The layout may have changed while nobody listened: the keys are settled again on it
        const id = this._layoutId();
        if (id !== this._layout) {
            this._layout = id;
            this._sync();
        }
    }
}
