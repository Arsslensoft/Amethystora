// The wallpaper follows the strip (R9-16, wallpaper-drift, offered and off). As the strip glides, the screen's wallpaper
// moves the same way by a small part of it, so that the windows seem to pass over a place: from one end of the strip to
// the other the wallpaper moves DEPTH of the screen's width each way from the middle, enlarged by as much so that its
// edges never show. A strip no wider than the screen leaves it still.
//
// One translation of the background actor a frame of a glide (and its clip to its own screen), nothing between glides. Off with GNOME's reduce motion
// (or its animations off) and in the power saver, where the wallpaper goes back to its place and stays. Nothing stored.

import St from 'gi://St';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {config} from './config.js';

// How far the wallpaper goes each way from the middle, as a share of the screen's width
export const DEPTH = 0.03;

// The wallpaper's offset for a strip drawn at `drawn` (its left end from the work area's), `width` wide on an area
// `areaWidth` wide, on a screen `screenWidth` wide: from +DEPTH at the start of the strip to -DEPTH at its end
export function offsetOf(drawn, width, areaWidth, screenWidth, depth = DEPTH) {
    const range = width - areaWidth;
    if (range <= 0)
        return 0;
    const along = Math.max(0, Math.min(1, -drawn / range));
    return Math.round(screenWidth * depth * (1 - 2 * along));
}

// How much larger the wallpaper is drawn while it drifts, so that no edge shows
export function scaleOf(depth = DEPTH) {
    return 1 + 2 * depth;
}

export class Depth {
    constructor(engine) {
        this._engine = engine;
        // The actors moved, to put back
        this._moved = new Set();
        const comfort = engine.tiling._ext.modules?.get('comfort');
        this._comfort = comfort ?? null;
        this._unlisten = comfort?.listen?.(() => {
            if (!this._on())
                this.reset();
        }) ?? null;
    }

    _on() {
        return config.wallpaperDrift && St.Settings.get().enable_animations &&
            !this._comfort?.reduceMotion && !this._comfort?.powerSaver;
    }

    // A frame of a glide, a swipe, or the strip come to rest; `geo` the strip's geometry as laid out
    follow(strip, geo) {
        if (!config.wallpaperDrift) {
            if (this._moved.size)
                this.reset();
            return;
        }
        if (!this._on()) {
            this.reset();
            return;
        }
        const engine = this._engine;
        const shown = engine.screens?.shownOn(strip.monitor) ?? global.workspace_manager.get_active_workspace();
        if (strip.workspace !== shown)
            return;
        const monitor = Main.layoutManager.monitors[strip.monitor];
        const first = strip.columns[0]?.[0];
        const vis = first ? engine.info(first)?.vis : null;
        if (!monitor || !vis)
            return;
        const offset = offsetOf(vis.x - geo.area.x, geo.width, geo.area.width, monitor.width);
        // GNOME's wallpaper of the screen, and the workspace's own picture over it
        this._move(Main.layoutManager._bgManagers?.[strip.monitor]?.backgroundActor, offset);
        this._move(engine.backgrounds?._shown?.get(strip.monitor)?.actor, offset);
    }

    // One picture, drawn larger and shifted, and clipped to its own screen: what the enlargement and the shift put past
    // the screen's edge would show on the next screen
    _move(actor, offset) {
        if (!actor)
            return;
        const scale = scaleOf();
        if (!this._moved.has(actor)) {
            actor.set_pivot_point(0.5, 0.5);
            actor.scale_x = actor.scale_y = scale;
            this._moved.add(actor);
            actor.connectObject('destroy', () => this._moved.delete(actor), this);
        } else if (actor.translation_x === offset) {
            return;
        }
        actor.translation_x = offset;
        // The screen's rectangle in the actor's own space, scaled about its middle and shifted
        const {width, height} = actor;
        actor.set_clip(width * (scale - 1) / (2 * scale) - offset / scale, height * (scale - 1) / (2 * scale), width / scale, height / scale);
    }

    // Every wallpaper back in its place
    reset() {
        for (const actor of this._moved) {
            actor.disconnectObject(this);
            actor.translation_x = 0;
            actor.scale_x = actor.scale_y = 1;
            actor.set_pivot_point(0, 0);
            actor.remove_clip();
        }
        this._moved.clear();
    }

    disable() {
        this._unlisten?.();
        this._unlisten = null;
        this.reset();
    }
}
