// The short way, shown once (R8-12, the hints key `short-way`, on while tips are on). Do the same thing the long way
// three times in a day and a tip shows the key that does it, once ever for that action:
//
//   resize      a window on the strip resized by dragging its edge with the pointer             → its width key (Super+R)
//   overview    a window found by opening the overview and picking it among the windows there   → Alt+Tab and Super+Space
//
// A floating window or a dialog resized by its edge is not counted (the strip's width key would not apply to it), nor
// is a window raised from the overview by the dock, the app grid or a workspace's thumbnail: only a pick among the
// overview's windows themselves (GNOME's window previews), with no search typed.
//
// What is counted is what the shell itself did (a pointer grab of a window's edge that ended, the overview closing on
// another window), never a key: this file sees no key and no key event. The day's counts are held in memory, at module
// scope so that a screen lock keeps them, and start again the next day. The shared counter (lib/tally.js) keeps only
// how many days each long way reached three, by its name. The tips' own rules decide whether one shows (hints.js).
//
// Scrolling the strip by hand to the next window is a third long way, and is not counted here: the strip's swipes and
// drags are the tiling's hot path (modules/tiling/pointer.js), which this round does not change.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as WindowPreview from 'resource:///org/gnome/shell/ui/windowPreview.js';
import {gettext as _, InjectionManager} from 'resource:///org/gnome/shell/extensions/extension.js';

import {tally} from '../lib/tally.js';
import {label} from '../tiling/keys.js';

// How many times in a day before the tip
export const TIMES = 3;
export const TIPS = {resize: 'short-resize', overview: 'short-overview'};
// A grab of a window's edge: a direction set, and not done from the keyboard
const KEYBOARD = Meta.GrabOp.WINDOW_FLAG_KEYBOARD ?? 0x100;
const DIRECTIONS = 0xf000;

// The day and its counts, for the life of the shell
const today = {day: '', counts: new Map()};

// The count of an action after one more, on day; a new day starts again from one
export function countOn(store, day, action) {
    if (store.day !== day) {
        store.day = day;
        store.counts = new Map();
    }
    const n = (store.counts.get(action) ?? 0) + 1;
    store.counts.set(action, n);
    return n;
}

// Whether a grab that ended was the pointer resizing a window by its edge
export function edgeResize(op) {
    const plain = op & ~0x400;
    return (plain & DIRECTIONS) !== 0 && (plain & KEYBOARD) === 0;
}

export class LongWay {
    // hints: the hints module, which owns the tips and their rules; ext: the extension, for the tiling and its keys
    constructor(hints, ext) {
        this._hints = hints;
        this._ext = ext;
    }

    start() {
        this._counts = tally('hints');
        this._wm = new Gio.Settings({schema_id: 'org.gnome.desktop.wm.keybindings'});
        this._tilingKeys = this._ext.getSettings('org.gnome.shell.extensions.amethystora-ui.tiling.keybindings');
        if (!this._hints.wasShown(TIPS.resize)) {
            global.display.connectObject('grab-op-end', (display, window, op) => {
                const tiling = this._ext.modules?.get('tiling');
                if (edgeResize(op) && tiling?.running && tiling.engine?.isTiled?.(window))
                    this._took('resize');
            }, this);
        }
        if (!this._hints.wasShown(TIPS.overview)) {
            // Which window was picked among the overview's own windows, if one was: told by GNOME's window preview
            const longWay = this;
            this._injections = new InjectionManager();
            this._injections.overrideMethod(WindowPreview.WindowPreview.prototype, '_activate', original => function (...args) {
                if (Main.overview.visible)
                    longWay._picked = this.metaWindow ?? null;
                return original.apply(this, args);
            });
            Main.overview.connectObject(
                'showing', () => {
                    this._before = global.display.focus_window;
                    this._known = new WeakSet(global.display.list_all_windows());
                    this._searched = false;
                    this._picked = null;
                },
                'hiding', () => {
                    this._searched = !!Main.overview.searchController?.searchActive;
                },
                'hidden', () => {
                    const after = global.display.focus_window;
                    if (after && after === this._picked && after !== this._before && this._known?.has(after) &&
                        !this._searched)
                        this._took('overview');
                    this._before = this._known = this._picked = null;
                }, this);
        }
    }

    stop() {
        global.display.disconnectObject(this);
        Main.overview.disconnectObject(this);
        this._injections?.clear();
        this._injections = null;
        this._before = this._known = this._picked = null;
        this._counts?.stop();
        this._counts = null;
        this._wm?.run_dispose();
        this._wm = null;
        this._tilingKeys?.run_dispose();
        this._tilingKeys = null;
    }

    // For the lab and the checklist: the day's counts
    get today() {
        return {day: today.day, ...Object.fromEntries(today.counts)};
    }

    _took(action) {
        const day = GLib.DateTime.new_now_local().format('%F');
        const n = countOn(today, day, action);
        // The days a long way reached three, kept by the shared counter: the action's name and a number
        if (n === TIMES)
            this._counts?.add('long-way', action);
        if (n < TIMES || this._hints.wasShown(TIPS[action]))
            return;
        const text = this._text(action);
        if (!text)
            return;
        // Refused for now (the first hour, another tip lately, a full screen): the next time today asks again
        if (action === 'overview')
            this._hints.offerWhenClosed(TIPS.overview, {text});
        else
            this._hints.offer(TIPS[action], {text, anchor: 'pointer'});
    }

    // The tip, with the keys as they are set now; none when the key was taken away
    _text(action) {
        if (action === 'resize') {
            const key = label(this._tilingKeys?.get_strv('cycle-width')[0]);
            return key ? _('Tip: %s gives a window its next width, without dragging its edge.').format(key) : null;
        }
        const key = label(this._wm?.get_strv('switch-windows')[0]);
        return key ? _('Tip: %s goes straight to a window, and Super+Space finds one by its name.').format(key) : null;
    }
}
