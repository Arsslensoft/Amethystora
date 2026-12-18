// Each app opens at its own width (R8-02, learn-widths, on as shipped). When a person gives an app's window the same width
// twice (Super+R, the width keys, or dragging its edge), on any day, the pill asks once: "Open Terminal at this width from now
// on?" with Remember. Remembered, it is a window rule like any other in the tiling's own winprops key
// ({"wm_class": ..., "preferredWidth": "38%"}), which Tiling settings shows and edits; nothing new runs when a window opens.
//
// A width counts once it has stood for SETTLE_S (stepping through 38, 50 and 62% counts only where it stopped), as a share of
// what two windows share on that screen, in whole percent (a dragged one to the nearest 5). The counts are the shared tally's
// (modules/lib/tally.js, type width-NN and width-asked, by window class: Plain), never a title. An app is asked once: asked,
// remembered or not, it is not asked again. A window a rule of the person's already opens is never asked about.

import GLib from 'gi://GLib';
import Shell from 'gi://Shell';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';

import * as Layout from './layout.js';
import {config, ruleFor} from './config.js';
import {tally} from '../lib/tally.js';

// How long a width must stand before it counts, in seconds
export const SETTLE_S = 3;
// How many times the same width makes the question
export const TIMES = 2;
// How long the pill asks, in seconds
const ASK_S = 30;

// A width as a whole percent of what two windows share, a dragged one to the nearest 5; 0 for none worth keeping
export function share(width, available, dragged = false) {
    if (!(width > 0) || !(available > 0))
        return 0;
    const percent = 100 * width / available;
    const rounded = dragged ? 5 * Math.round(percent / 5) : Math.round(percent);
    return rounded >= 10 && rounded <= 100 ? rounded : 0;
}

// The rule that opens a window class at that share, as winprops holds it
export function ruleText(wmClass, percent) {
    return JSON.stringify({wm_class: wmClass, preferredWidth: `${percent}%`});
}

export class Widths {
    constructor(engine) {
        this._engine = engine;
        this._timers = new Map();
    }

    disable() {
        for (const id of this._timers.values())
            GLib.source_remove(id);
        this._timers.clear();
        this._counts?.stop();
        this._counts = null;
    }

    // The person gave this window a width (a key, or the end of a drag of its edge)
    given(window, {dragged = false} = {}) {
        if (!config.learnWidths || !this._engine.isTiled(window))
            return;
        const old = this._timers.get(window);
        if (old)
            GLib.source_remove(old);
        this._timers.set(window, GLib.timeout_add_seconds(GLib.PRIORITY_LOW, SETTLE_S, () => {
            this._timers.delete(window);
            this._settled(window, dragged).catch(e => console.warn(`Amethystora UI: a width was not counted: ${e.message}`));
            return GLib.SOURCE_REMOVE;
        }));
    }

    // A window that closed takes its pending count with it
    forget(window) {
        const id = this._timers.get(window);
        if (id)
            GLib.source_remove(id);
        this._timers.delete(window);
    }

    async _settled(window, dragged) {
        const engine = this._engine;
        if (!engine._info)
            return;
        const info = engine.info(window);
        const wmClass = window.get_wm_class();
        if (!info?.strip || !wmClass || !config.learnWidths)
            return;
        // A rule of the person's already says how it opens
        if (ruleFor(window)?.index !== undefined)
            return;
        const percent = share(info.width, Layout.available(engine.area(info.strip.monitor)), dragged);
        if (!percent)
            return;
        this._counts ??= tally('tiling');
        await this._counts.ready();
        if (!this._counts || this._counts.get('width-asked', wmClass))
            return;
        const times = this._counts.add(`width-${percent}`, wmClass);
        if (times === null || times < TIMES || !engine.info(window))
            return;
        this._counts.add('width-asked', wmClass);
        this._ask(window, wmClass, percent);
    }

    _ask(window, wmClass, percent) {
        const pill = this._engine.tiling._ext.modules?.get('pill');
        if (!pill?.notice)
            return;
        const name = Shell.WindowTracker.get_default().get_window_app(window)?.get_name() || wmClass;
        pill.notice(_('Open %s at this width from now on?').format(name), 'view-dual-symbolic', ASK_S, '', null,
            {label: _('Remember'), run: () => this.remember(wmClass, percent)});
    }

    // Written as a window rule after the person's own, which a window of that class meets first
    remember(wmClass, percent) {
        const settings = this._engine.tiling.settings;
        if (!settings)
            return;
        const texts = settings.get_strv('winprops');
        const text = ruleText(wmClass, percent);
        if (!texts.includes(text))
            settings.set_strv('winprops', [...texts, text]);
    }
}
