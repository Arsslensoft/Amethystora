// Carry it along the strip (R8-05, carry-drift, on). A file, a picture or some text dragged out of an app and held still
// for REST_MS at a side of the screen makes the strip drift that way, as a dragged window already does, until the pointer
// leaves the side; the drop then lands in the window that came into view, as any drop does. The top corners are left out
// (the hot corner and the Activities button open the overview during a drag, GNOME's own), and so is a side another
// screen is beside, which the pointer only passes through on its way there.
//
// GNOME tells of a drag from an app (Main.xdndHandler's drag-begin and drag-end); between the two a drag monitor hears
// the pointer. Nothing listens to the pointer at any other time, and nothing is stored.

import Clutter from 'gi://Clutter';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';
import Mtk from 'gi://Mtk';

import * as DND from 'resource:///org/gnome/shell/ui/dnd.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {config} from './config.js';

// How long the pointer rests at a side before the strip drifts
export const REST_MS = 600;
// The side's width, as a dragged window's (pointer.js)
export const EDGE = 12;

// The way the strip drifts for a pointer at x, y on a screen {x, y, width, height}: 1 (towards its start) at the left
// side, -1 at the right, 0 elsewhere and in the top `corner` pixels of either side
export function sideOf(x, y, screen, corner) {
    if (y < screen.y + corner)
        return 0;
    if (x <= screen.x + EDGE)
        return 1;
    if (x >= screen.x + screen.width - EDGE)
        return -1;
    return 0;
}

export class Carry {
    constructor(engine) {
        this._engine = engine;
        this._monitor = null;
        this._rest = 0;
        this._drift = null;
        this._side = 0;
        this._strip = null;
    }

    enable() {
        Main.xdndHandler?.connectObject(
            'drag-begin', () => this._begin(),
            'drag-end', () => this._end(),
            this);
    }

    disable() {
        Main.xdndHandler?.disconnectObject(this);
        this._end();
    }

    _begin() {
        if (!config.carryDrift || this._monitor)
            return;
        this._monitor = {dragMotion: event => this._motion(event.x, event.y)};
        DND.addDragMonitor(this._monitor);
    }

    _end() {
        if (this._monitor) {
            DND.removeDragMonitor(this._monitor);
            this._monitor = null;
        }
        this._stop();
    }

    _motion(x, y) {
        const index = global.display.get_monitor_index_for_rect(new Mtk.Rectangle({
            x: Math.round(x), y: Math.round(y), width: 1, height: 1,
        }));
        const screen = Main.layoutManager.monitors[index];
        let side = screen ? sideOf(x, y, screen, Math.max(Main.panel?.height ?? 0, 32)) : 0;
        const beyond = side > 0 ? Meta.DisplayDirection.LEFT : Meta.DisplayDirection.RIGHT;
        if (side && global.display.get_monitor_neighbor_index(index, beyond) >= 0)
            side = 0;
        const strip = side ? this._engine.activeStrip(index) : null;
        if (!strip?.columns.length || Main.overview.visible)
            side = 0;
        if (side !== this._side || strip !== this._strip) {
            this._stop();
            this._side = side;
            this._strip = strip;
            if (side) {
                this._rest = GLib.timeout_add(GLib.PRIORITY_DEFAULT, REST_MS, () => {
                    this._rest = 0;
                    this._start();
                    return GLib.SOURCE_REMOVE;
                });
            }
        }
        return DND.DragMotionResult.CONTINUE;
    }

    _start() {
        const strip = this._strip, side = this._side;
        if (!strip || !side || !this._engine.strips?.().includes(strip))
            return;
        // No further than either end of the strip
        const geo = this._engine.geometry(strip);
        const [low, high] = [Math.min(0, geo.area.width - geo.width), 0];
        const timeline = new Clutter.Timeline({actor: global.stage, duration: 1000, repeat_count: -1});
        let last = 0;
        timeline.connect('new-frame', (t, elapsed) => {
            const step = side * config.dragDriftSpeed * (elapsed >= last ? elapsed - last : elapsed);
            last = elapsed;
            const scroll = Math.max(low, Math.min(high, strip.scroll + step));
            if (scroll !== strip.scroll)
                this._engine.scrollTo(strip, scroll);
        });
        this._drift = {timeline, strip};
        timeline.start();
    }

    // The pointer left the side, or the drag ended: the strip rests where it drifted to
    _stop() {
        if (this._rest)
            GLib.source_remove(this._rest);
        this._rest = 0;
        const drift = this._drift;
        this._drift = null;
        this._side = 0;
        this._strip = null;
        if (drift) {
            drift.timeline.stop();
            if (this._engine.strips?.().includes(drift.strip))
                this._engine.layout(drift.strip, {animate: false});
        }
    }
}
