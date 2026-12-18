// The pointer steps aside (R8-22, the pointer key `hide-typing`, on): when you start typing, the pointer hides, and it is
// back as soon as the mouse, the touchpad, a pen or a finger is used again.
//
// It knows only which kind of device was used last, as Mutter says when that changes (MetaBackend's
// `last-device-changed`, which GNOME's on-screen keyboard also reads): a keyboard, or something else. It never sees a key,
// a key's name or a key event, and it is told nothing while you type, only once when you go from the mouse to the
// keyboard and once when you come back. Hiding is not a move: the pointer stays where it was, so nothing that follows
// the pointer (the strip's edges, screen-follows-pointer) reacts to it hiding or coming back.

import Clutter from 'gi://Clutter';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';

const BUTTONS = Clutter.ModifierType.BUTTON1_MASK | Clutter.ModifierType.BUTTON2_MASK |
    Clutter.ModifierType.BUTTON3_MASK;

export class TypingHide {
    // tracker: Mutter's cursor tracker, whose hiding is counted (each hide has its show)
    constructor(tracker) {
        this._tracker = tracker;
        this._hidden = false;
        this.stats = {hides: 0, shows: 0};
    }

    start() {
        global.backend.connectObject('last-device-changed', (backend, device) => this._changed(device), this);
    }

    stop() {
        global.backend.disconnectObject(this);
        this._show();
    }

    get hidden() {
        return this._hidden;
    }

    _changed(device) {
        try {
            if (device?.get_device_type() === Clutter.InputDeviceType.KEYBOARD_DEVICE)
                this._hide();
            else
                this._show();
        } catch (e) {
            console.error(`Amethystora UI: the pointer stepping aside: ${e.message}`);
            this._show();
        }
    }

    _hide() {
        if (this._hidden || Main.sessionMode.isLocked)
            return;
        // Not in the middle of a drag or a stroke, whose pointer is part of what is being done
        const [, , mods] = global.get_pointer();
        if (mods & BUTTONS)
            return;
        this._tracker.inhibit_cursor_visibility();
        this._hidden = true;
        this.stats.hides++;
    }

    _show() {
        if (!this._hidden)
            return;
        this._hidden = false;
        this._tracker.uninhibit_cursor_visibility();
        this.stats.shows++;
    }
}
