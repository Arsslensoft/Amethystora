// The pointer steps aside (R8-22, the pointer key `hide-typing`, on): when you start typing, the pointer hides, and it is
// back as soon as the mouse, the touchpad, a pen or a finger is used again.
//
// It knows only which device was used last, as Mutter says when that changes (MetaBackend's `last-device-changed`,
// which GNOME's on-screen keyboard also reads): a keyboard, or something else. It never sees a key, a key's name or a key
// event, and it is told nothing while you type, only once when you go from the mouse to the keyboard and once when you
// come back. Hiding is not a move: the pointer stays where it was, so nothing that follows the pointer (the strip's
// edges, screen-follows-pointer) reacts to it hiding or coming back.
//
// Not every key is typing, and it holds back:
//   - only a keyboard for typing counts (keyboards.js): not the media or power keys, a security key, a mouse's or a
//     receiver's extra interface, a tablet's pad;
//   - the hide waits a moment (DELAY), and the pointer coming back meanwhile cancels it;
//   - not while a mouse button or a modifier (Shift, Ctrl, Alt, Super) is held then: a shortcut, a drag with Ctrl, a
//     tap of Ctrl. Which modifier is not looked at, only that one is down; Caps Lock and Num Lock do not count;
//   - not after GNOME's Locate Pointer was asked for (a tap of Ctrl, when that is on): its rings are drawn round the
//     pointer, which then stays until the mouse is used and the keyboard again.

import Clutter from 'gi://Clutter';
import GLib from 'gi://GLib';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {typingKeyboard} from './keyboards.js';

const BUTTONS = Clutter.ModifierType.BUTTON1_MASK | Clutter.ModifierType.BUTTON2_MASK |
    Clutter.ModifierType.BUTTON3_MASK;
// Held keys that make a key a shortcut: Shift, Ctrl, Alt, Super, Hyper, Meta (not Caps Lock, not Num Lock)
const HELD = Clutter.ModifierType.SHIFT_MASK | Clutter.ModifierType.CONTROL_MASK | Clutter.ModifierType.MOD1_MASK |
    Clutter.ModifierType.MOD4_MASK | Clutter.ModifierType.SUPER_MASK | Clutter.ModifierType.HYPER_MASK |
    Clutter.ModifierType.META_MASK;
// Milliseconds from the first key to the hide
export const DELAY = 300;

// What keyboards.js is told of a device: its type and capabilities, and its name
function describe(device) {
    const caps = device.get_capabilities?.() ?? 0;
    const has = name => name in (Clutter.InputCapabilities ?? {}) && (caps & Clutter.InputCapabilities[name]) !== 0;
    return {
        keyboard: device.get_device_type() === Clutter.InputDeviceType.KEYBOARD_DEVICE,
        pointer: has('POINTER') || has('TOUCHPAD'),
        touch: has('TOUCH'),
        tablet: has('TABLET_TOOL'),
        pad: has('TABLET_PAD'),
        // Made by software, with no device node of its own (the on-screen keyboard, a remote desktop)
        virtual: !device.get_device_node?.(),
        name: device.get_device_name?.() ?? '',
    };
}

export class TypingHide {
    // tracker: Mutter's cursor tracker, whose hiding is counted (each hide has its show)
    constructor(tracker) {
        this._tracker = tracker;
        this._hidden = false;
        this._timer = 0;
        this.stats = {hides: 0, shows: 0, held: 0, ignored: 0};
    }

    start() {
        global.backend.connectObject('last-device-changed', (backend, device) => this._changed(device), this);
        // Locate Pointer's rings are drawn round a visible pointer
        global.connectObject('locate-pointer', () => {
            this._cancel();
            this._show();
            this._located = true;
        }, this);
    }

    stop() {
        global.backend.disconnectObject(this);
        global.disconnectObject(this);
        this._cancel();
        this._show();
    }

    get hidden() {
        return this._hidden;
    }

    _changed(device) {
        try {
            if (device && typingKeyboard(describe(device))) {
                this._located = false;
                this._timer ||= GLib.timeout_add(GLib.PRIORITY_DEFAULT, DELAY, () => {
                    this._timer = 0;
                    this._hide();
                    return GLib.SOURCE_REMOVE;
                });
            } else {
                if (device?.get_device_type() === Clutter.InputDeviceType.KEYBOARD_DEVICE) {
                    // A keyboard that is not for typing: as if nothing happened
                    this.stats.ignored++;
                    return;
                }
                this._cancel();
                this._show();
            }
        } catch (e) {
            console.error(`Amethystora UI: the pointer stepping aside: ${e.message}`);
            this._cancel();
            this._show();
        }
    }

    _cancel() {
        if (this._timer)
            GLib.source_remove(this._timer);
        this._timer = 0;
    }

    _hide() {
        if (this._hidden || this._located || Main.sessionMode.isLocked)
            return;
        // Not in the middle of a drag or a stroke, whose pointer is part of what is being done, nor while a shortcut's
        // modifier is held
        const [, , mods] = global.get_pointer();
        if (mods & (BUTTONS | HELD)) {
            this.stats.held++;
            return;
        }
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
