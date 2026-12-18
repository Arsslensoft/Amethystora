// "Measure" in search (R9-13): typing measure (or ruler) offers one row, Measure the screen, which puts the screenshot
// module's ruler over the screen once the search has gone (screenshot/measure.js). Here while the screenshot key
// `measure` is on. Nothing is kept.

import GLib from 'gi://GLib';
import St from 'gi://St';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';

const ROW = 'measure:ruler';
// The words that ask for it, from their third letter, in English and in the session's language
const WORDS = ['measure', 'ruler'];
// How often (milliseconds) to look whether the search has gone, how many times at most, and how many looks more once it
// has, so that the screen is painted without it before the still is taken
const EVERY = 50;
const TRIES = 60;
const SETTLE = 2;

export function asksToMeasure(terms, words = WORDS) {
    const typed = terms.join(' ').trim().toLowerCase();
    return typed.length >= 3 && words.some(word => word.startsWith(typed) || typed.startsWith(`${word} `));
}

export class MeasureProvider {
    constructor(ext) {
        this._ext = ext;
        this.id = 'amethystora-measure';
        this.isRemoteProvider = false;
        this.canLaunchSearch = false;
        this._timer = 0;
    }

    destroy() {
        if (this._timer)
            GLib.source_remove(this._timer);
        this._timer = 0;
    }

    _words() {
        return [...new Set([...WORDS, _('measure').toLowerCase(), _('ruler').toLowerCase()])];
    }

    getInitialResultSet(terms) {
        return Promise.resolve(asksToMeasure(terms, this._words()) ? [ROW] : []);
    }

    getSubsearchResultSet(previous, terms) {
        return this.getInitialResultSet(terms);
    }

    getResultMetas(ids) {
        return Promise.resolve(ids.map(id => ({
            id, name: _('Measure the screen'),
            description: _('Lines to the nearest edges, in screen pixels. Drag for a box; click to copy.'),
            createIcon: size => new St.Icon({
                gicon: this._ext.modules?.get('screenshot')?.icon('measure') ?? null,
                icon_name: 'applications-graphics-symbolic', icon_size: size,
            }),
        })));
    }

    filterResults(ids, max) {
        return ids.slice(0, Math.min(max, 1));
    }

    // Once the search box or the overview has gone, so that the still is of the screen and not of the search
    activateResult() {
        if (this._timer)
            return;
        let tries = 0, clear = 0;
        this._timer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, EVERY, () => {
            tries++;
            if (!this._searchGone()) {
                clear = 0;
                if (tries < TRIES)
                    return GLib.SOURCE_CONTINUE;
                // Still there after three seconds: no ruler over it
                this._timer = 0;
                return GLib.SOURCE_REMOVE;
            }
            if (++clear <= SETTLE)
                return GLib.SOURCE_CONTINUE;
            this._timer = 0;
            this._ext.modules?.get('screenshot')?.measure(false);
            return GLib.SOURCE_REMOVE;
        });
    }

    // Neither the overview nor the search box (Super+Space) is on the screen, fading or not, and nothing holds it
    _searchGone() {
        if (Main.overview.visible || Main.overview.animationInProgress || Main.modalCount > 0)
            return false;
        const search = this._ext.modules?.get('search');
        if (search?.open)
            return false;
        const box = search?._box;
        return !(box?.visible && box.opacity > 0 && box.get_stage?.());
    }
}
