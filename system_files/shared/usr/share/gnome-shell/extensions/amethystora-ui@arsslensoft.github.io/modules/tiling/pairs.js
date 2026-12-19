// Pairs stay together (R8-06, pairs, offered and off). Two neighbours on the strip can be paired from the window menu
// ("Pair with the window on the right"): focusing either glides the strip until both are in view (when the two fit on the
// screen), Super+R steps the one it is on through the widths and gives the other what is left of the two's share, and the
// live switcher lists the pair once, by the one used last. "Unpair" makes them ordinary again; so does either leaving the
// strip. Not tabs and not a column: the two stay side by side, and a pair whose windows are no longer neighbours (one was
// moved away) does nothing until they are again.
//
// A pair is the two windows, in the tiling's memory (info.pair, kept across a screen lock), never written. Off, nothing of
// it acts and the menu offers nothing.

import * as Layout from './layout.js';
import {config} from './config.js';

// The span a pair takes on the strip, from its two columns ({x, width} each), or null when they are not neighbours or do
// not fit on a screen `room` wide
export function span(a, b, room) {
    if (!a || !b)
        return null;
    const x = Math.min(a.x, b.x);
    const width = Math.max(a.x + a.width, b.x + b.width) - x;
    return width <= room ? {x, width} : null;
}

// The least width the other window of a pair is left with, in pixels
export const LEAST_WIDTH = 200;

// What the other window of a pair is given when one takes `width` of the `available` share two windows have; 0 for
// nothing to give (too little left)
export function complement(width, available) {
    const rest = Math.round(available - width);
    return rest >= LEAST_WIDTH ? rest : 0;
}

export class Pairs {
    constructor(engine) {
        this._engine = engine;
    }

    // The window paired with this one, while pairs are on and the two are neighbours on one strip
    partner(window) {
        if (!config.pairs)
            return null;
        const engine = this._engine;
        const other = engine.info(window)?.pair;
        const strip = engine.stripOf(window);
        if (!other || !strip || engine.stripOf(other) !== strip)
            return null;
        const a = strip.find(window), b = strip.find(other);
        return a && b && Math.abs(a[0] - b[0]) === 1 ? other : null;
    }

    // The window right of this one in the strip, alone in its column as this one is, which a pair can be made with
    _right(window) {
        const strip = this._engine.stripOf(window);
        const at = strip?.find(window);
        if (!at || strip.columns[at[0]].length !== 1)
            return null;
        const next = strip.columns[at[0] + 1];
        return next?.length === 1 ? next[0] : null;
    }

    pair(a, b) {
        this.unpair(a);
        this.unpair(b);
        this._engine.info(a).pair = b;
        this._engine.info(b).pair = a;
        const strip = this._engine.stripOf(a);
        if (strip?.selected)
            this._engine.ensureVisible(strip, strip.selected);
    }

    unpair(window) {
        const info = this._engine.info(window);
        const other = info?.pair;
        if (!other)
            return;
        info.pair = null;
        const otherInfo = this._engine.info(other);
        if (otherInfo?.pair === window)
            otherInfo.pair = null;
    }

    // The window menu's entry for a tiled window: [label, run] or null
    menuEntry(window, _) {
        if (!config.pairs || !this._engine.isTiled(window))
            return null;
        if (this._engine.info(window)?.pair)
            return [_('Unpair'), () => this.unpair(window)];
        const right = this._right(window);
        return right ? [_('Pair with the window on the right'), () => this.pair(window, right)] : null;
    }

    // The span ensureVisible shows for a window: its column's, or the pair's when both fit
    column(strip, window, geo, at) {
        const other = this.partner(window);
        if (!other)
            return null;
        const b = strip.find(other);
        return span(geo.columns[at[0]], geo.columns[b[0]], geo.area.width - 2 * Layout.MARGIN);
    }

    // Super+R on one of a pair: the other takes what is left of the two's share
    resized(window) {
        const other = this.partner(window);
        if (!other)
            return;
        const engine = this._engine;
        const info = engine.info(window);
        const rest = complement(info.width, Layout.available(engine.area(info.strip.monitor)));
        if (rest)
            engine.info(other).width = rest;
        // The one layout for both widths: the window's own width was set without one (actions.js cycleWidth)
        engine.endAtEdge(info.strip);
        engine.ensureVisible(info.strip, window);
    }

    // The live switcher's list with each pair once, by whichever of the two comes first
    once(windows) {
        if (!config.pairs)
            return windows;
        return windows.filter((window, i) => {
            const other = this.partner(window);
            const j = other ? windows.indexOf(other) : -1;
            return j < 0 || j > i;
        });
    }
}
