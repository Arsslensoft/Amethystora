// Not responding, gently (R8-04, the key frozen-gentle): for its first half minute, a window that stopped answering only
// greys a little and shows a chip over its top that takes no focus, "Waiting for Image Editor · 6 s · Quit"; its
// neighbours stay as usable as they are while GNOME's question shows. After that the question itself comes, as before
// (in the image's look when frozen-dialog is on, quit/frozen.js; GNOME's own when it is off).
//
// Mutter's ping is unchanged: GNOME's dialog is still the one Mutter asks for and answers with, shown and hidden by Mutter
// as always. Only how it looks for its first GENTLE_S seconds changes: its card is made at once, hidden, its buttons kept
// from Enter and Escape, and the chip is put in the same layer over the window, so a hidden card leaves nothing behind.
// Two wraps of GNOME's CloseDialog, on methods its show and hide call (_addWindowEffect, _removeWindowEffect), never the
// ones quit/frozen.js wraps, so that either can be turned off alone. Off costs nothing: the methods are GNOME's own
// again. A window that hangs costs one timeout a second, for the count, until it answers, quits or the card shows.

import Clutter from 'gi://Clutter';
import GLib from 'gi://GLib';
import Shell from 'gi://Shell';
import St from 'gi://St';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as CloseDialog from 'resource:///org/gnome/shell/ui/closeDialog.js';

// How long a window stays only greyed before the question shows (s)
export const GENTLE_S = 30;
// The grey of the first half minute, and GNOME's own once the question shows (closeDialog.js FROZEN_WINDOW_BRIGHTNESS)
export const GENTLE_BRIGHTNESS = -0.12;
const FROZEN_BRIGHTNESS = -0.3;
// GNOME's name for the effect over a frozen window's surface (closeDialog.js _addWindowEffect)
const EFFECT = 'gnome-shell-frozen-window';

// "Waiting for Image Editor · 6 s": the chip's words after a number of seconds
export function waitingText(name, seconds) {
    const s = Math.max(1, Math.floor(seconds));
    return name
        ? _('Waiting for %s · %d s').format(name, s)
        : _('Waiting · %d s').format(s);
}

// Whether the question is due, after a number of seconds of waiting
export function questionDue(seconds) {
    return seconds >= GENTLE_S;
}

function effectOf(dialog) {
    return dialog._window?.get_compositor_private()?.get_first_child()?.get_effect(EFFECT) ?? null;
}

export class GentleWait {
    constructor() {
        this._waiting = new Set();
    }

    enable() {
        const proto = CloseDialog.CloseDialog.prototype;
        const original = {add: proto._addWindowEffect, remove: proto._removeWindowEffect};
        this._original = original;
        const self = this;
        // A show: GNOME greys the window, then makes its card; here the card is made first, and hidden
        proto._addWindowEffect = function () {
            original.add.call(this);
            if (self._original)
                self._begin(this);
        };
        // A hide (the window answers, Wait, Force quit, the window gone): the count stops
        proto._removeWindowEffect = function () {
            self._end(this);
            original.remove.call(this);
        };
    }

    disable() {
        if (!this._original)
            return;
        // What still waits gets its question now, as it would have without this
        for (const dialog of [...this._waiting])
            this._reveal(dialog);
        const proto = CloseDialog.CloseDialog.prototype;
        proto._addWindowEffect = this._original.add;
        proto._removeWindowEffect = this._original.remove;
        this._original = null;
    }

    _begin(dialog) {
        dialog._initDialog();
        const layout = dialog._dialog;
        if (!layout || this._waiting.has(dialog))
            return;
        effectOf(dialog)?.set_brightness(GENTLE_BRIGHTNESS);
        const card = layout._dialog;
        card.hide();
        // Enter and Escape reach the card's buttons only once it shows; the key focus Mutter gives a frozen window
        // stays on the layer itself meanwhile
        const buttons = layout.buttonLayout.get_children();
        for (const button of buttons)
            button.reactive = false;
        const keyFocus = layout._initialKeyFocus;
        layout._initialKeyFocus = null;

        const app = Shell.WindowTracker.get_default().get_window_app(dialog._window);
        const name = app?.get_name() ?? dialog._window.get_title() ?? '';
        const chip = new St.BoxLayout({
            style_class: 'amethystora-quit-gentle', x_align: Clutter.ActorAlign.CENTER,
            y_align: Clutter.ActorAlign.START, x_expand: true, y_expand: true, reactive: true,
        });
        const label = new St.Label({style_class: 'amethystora-quit-gentle-text', y_align: Clutter.ActorAlign.CENTER});
        label.clutter_text.use_markup = false;
        const quit = new St.Button({style_class: 'amethystora-quit-gentle-quit', label: _('Quit'), can_focus: false});
        quit.connect('clicked', () => dialog._onClose());
        chip.add_child(label);
        chip.add_child(quit);
        layout.add_child(chip);

        const state = {since: GLib.get_monotonic_time(), name, label, chip, card, buttons, keyFocus, tick: 0};
        dialog._amethystoraGentle = state;
        this._waiting.add(dialog);
        label.text = waitingText(name, 1);
        state.tick = GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, 1, () => {
            const seconds = (GLib.get_monotonic_time() - state.since) / 1e6;
            if (questionDue(seconds)) {
                state.tick = 0;
                this._reveal(dialog);
                return GLib.SOURCE_REMOVE;
            }
            label.text = waitingText(name, seconds);
            return GLib.SOURCE_CONTINUE;
        });
    }

    // The half minute is over (or this was turned off): GNOME's question, as it shows without this
    _reveal(dialog) {
        const state = this._end(dialog);
        if (!state || dialog._dialog?.contains(state.chip) === false)
            return;
        state.chip.destroy();
        for (const button of state.buttons)
            button.reactive = true;
        const layout = dialog._dialog;
        if (state.keyFocus && layout && !layout._initialKeyFocus && state.buttons.includes(state.keyFocus))
            layout._setInitialKeyFocus(state.keyFocus);
        effectOf(dialog)?.set_brightness(FROZEN_BRIGHTNESS);
        state.card.set_pivot_point(0.5, 0.5);
        state.card.scale_x = state.card.scale_y = 0.8;
        state.card.show();
        state.card.ease({scale_x: 1, scale_y: 1, mode: Clutter.AnimationMode.EASE_OUT_BACK, duration: 150});
        // The key focus Mutter gave the layer itself moves to the card's first answer, as GNOME's show gives it
        if (layout && (global.display.focus_window === dialog._window || global.stage.key_focus === layout))
            layout.initialKeyFocus.grab_key_focus();
    }

    // The count stops; what it kept is handed back
    _end(dialog) {
        const state = dialog._amethystoraGentle;
        if (!state)
            return null;
        if (state.tick)
            GLib.source_remove(state.tick);
        state.tick = 0;
        dialog._amethystoraGentle = null;
        this._waiting.delete(dialog);
        return state;
    }

    // For the suites: the windows waiting now, with their seconds
    state() {
        return [...this._waiting].map(dialog => ({
            title: dialog._window?.get_title() ?? '',
            seconds: Math.floor((GLib.get_monotonic_time() - dialog._amethystoraGentle.since) / 1e6),
        }));
    }
}
