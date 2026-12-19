// The far end folds away (R8-25, fold-idle, offered and off). On a strip wider than the screen, the columns none of whose
// windows has had the keyboard for fold-after-minutes (4 hours as shipped) fold into one stack, a column of their own at
// the strip's far end (the right), as Super+I stacks windows. Nothing closes. Giving any of them the keyboard (a click on
// one, moving onto it with the keys and stopping there) opens them out again in the order they had, each at its width, and
// counts them all as used.
//
// When each window last had the keyboard is kept in the tiling's memory only (info.usedAt), never written. Nothing runs on a
// clock: a strip is looked at when the keyboard moves, which happens anyway; off, nothing is kept or looked at.

import GLib from 'gi://GLib';

import * as Layout from './layout.js';
import {config} from './config.js';

// Fewer columns than this to fold are left where they are
export const LEAST = 2;

const now = () => GLib.get_monotonic_time() / 1000;

// What folding makes of a strip's columns: `stale(window)` says a window has not been used for long enough, `keep` is a
// window whose column never folds (the shown one). {columns, folded, runs} with the folded windows' column last, and
// the runs (each the columns that stood together, and the window left of them) that opening them out puts back; null
// when there is not enough to fold
export function foldPlan(columns, stale, keep) {
    const runs = [];
    const kept = [];
    let run = null;
    for (const column of columns) {
        const fold = !column.includes(keep) && column.every(stale);
        if (fold) {
            if (!run) {
                run = {after: kept.at(-1)?.at(-1) ?? null, columns: []};
                runs.push(run);
            }
            run.columns.push([...column]);
        } else {
            run = null;
            kept.push(column);
        }
    }
    const folded = runs.flatMap(r => r.columns.flat());
    if (runs.reduce((n, r) => n + r.columns.length, 0) < LEAST)
        return null;
    return {columns: [...kept, folded], folded, runs};
}

// The columns again with the runs put back where they stood: after the window left of them when it is still there, else
// after the run put back before it (or first); only the windows still in `present` come back. The folded column itself
// is taken out first, and a window put into it since it folded (a drop on the stack, a consume into its column) stays,
// in a column of its own where the stack stood.
export function unfoldColumns(columns, runs, present) {
    const folded = new Set(runs.flatMap(r => r.columns.flat()));
    const out = [];
    for (const column of columns) {
        if (!column.some(window => folded.has(window)))
            out.push(column);
        else if (column.some(window => !folded.has(window)))
            out.push(column.filter(window => !folded.has(window)));
    }
    let last = -1;
    for (const run of runs) {
        let at = -1;
        if (run.after)
            at = out.findIndex(column => column.includes(run.after));
        let index = at >= 0 ? at + 1 : last + 1;
        for (const column of run.columns) {
            const back = column.filter(window => present(window));
            if (!back.length)
                continue;
            out.splice(index, 0, back);
            last = index;
            index++;
        }
    }
    return out;
}

export class Folds {
    constructor(engine) {
        this._engine = engine;
    }

    // The keyboard went to `window`: when it was used, and whether its strip folds or opens out
    used(window, info) {
        if (!config.foldIdle)
            return;
        const strip = info.strip;
        if (strip?.fold?.folded.includes(window))
            this.unfold(strip);
        info.usedAt = now();
        if (strip)
            this._check(strip);
    }

    _check(strip) {
        if (strip.fold || strip.columns.length < LEAST + 1)
            return;
        const engine = this._engine;
        const t = now();
        const limit = config.foldAfter * 60000;
        const stale = window => {
            const info = engine.info(window);
            if (!info || window.is_fullscreen())
                return false;
            // A window from before the switch was on counts from then
            info.usedAt ??= t;
            return t - info.usedAt >= limit;
        };
        // Nothing to fold, the usual case: no geometry is worked out
        let columns = 0;
        for (const column of strip.columns) {
            if (!column.includes(strip.selected) && column.every(stale))
                columns++;
        }
        if (columns < LEAST || engine.geometry(strip).narrow)
            return;
        const plan = foldPlan(strip.columns, stale, strip.selected);
        if (!plan)
            return;
        const area = engine.area(strip.monitor);
        const narrow = Math.round(Layout.available(area) * Layout.WIDTH_STEPS[0]);
        for (const window of plan.folded) {
            const info = engine.info(window);
            info.foldWidth = info.width;
            info.width = narrow;
            info.height = 0;
        }
        strip.columns = plan.columns;
        strip.fold = {folded: plan.folded, runs: plan.runs};
        engine.endAtEdge(strip);
        if (strip.selected)
            engine.ensureVisible(strip, strip.selected);
    }

    // Opened out, in the order they had, each at its width, all counted as used now
    unfold(strip) {
        const fold = strip.fold;
        if (!fold)
            return;
        strip.fold = null;
        const engine = this._engine;
        const t = now();
        const present = window => engine.stripOf(window) === strip;
        strip.columns = unfoldColumns(strip.columns, fold.runs, present);
        for (const window of fold.folded) {
            const info = engine.info(window);
            if (!info || !present(window))
                continue;
            info.width = info.foldWidth || info.width;
            info.foldWidth = 0;
            info.height = 0;
            info.usedAt = t;
        }
        if (strip.selected)
            engine.ensureVisible(strip, strip.selected);
        else
            engine.layout(strip);
    }

    unfoldAll() {
        for (const strip of this._engine.strips())
            this.unfold(strip);
    }
}
