// Waiting for the screens to settle before what is made for them is made again (the dock, the glass's pictures).
// Mutter sends monitors-changed several times for one change (seen five times within 50 ms), also when nothing about
// the screens changed at all. What is made again on each of them costs GPU memory that GJS gives back only at its
// next collection: a burst of them left over a gigabyte of the GPU's memory waiting, and the shell crashed out of
// video memory on 2026-12-19. So a change is acted on once, after the screens have stayed as they are for a while,
// and only if they really differ from the ones the thing was made for.
//
// No GNOME import, so that build_files/shared/test-screens-settle.mjs runs it under node.

// How long the screens have to stay as they are, in milliseconds
export const SCREENS_SETTLE = 400;

// The screens as something is made for them: where each is, its size and its scale, and, when given, which one is the
// main screen. monitors: GNOME's Main.layoutManager.monitors, or anything with x, y, width, height, geometry_scale.
export function screensKey(monitors, primaryIndex = null) {
    const screens = monitors.map(m => `${m.x},${m.y},${m.width}x${m.height}@${m.geometry_scale}`).join(' ');
    return primaryIndex === null ? screens : `${primaryIndex} ${screens}`;
}

export class ScreensSettle {
    // timers: {add(ms, fn) → id, remove(id)}; key(): the screens now, as screensKey gives them; rebuild(): make it
    // again; stale(): whether it has to be made again even for the same screens (optional)
    constructor({timers, key, rebuild, stale = () => false, delay = SCREENS_SETTLE}) {
        this._timers = timers;
        this._key = key;
        this._rebuild = rebuild;
        this._stale = stale;
        this._delay = delay;
        this._id = 0;
        this._force = false;
        this._built = null;
    }

    // Made now, for the screens as they are
    built() {
        this._built = this._key();
    }

    get pending() {
        return Boolean(this._id);
    }

    // The screens changed, or seem to. force: make it again once they have settled, whatever they are (a new scale).
    // Gives back whether the screens differ already from the ones it was made for, so that what depends on a screen
    // that may be gone can be let go of at once.
    changed({force = false} = {}) {
        if (force)
            this._force = true;
        if (this._id)
            this._timers.remove(this._id);
        this._id = this._timers.add(this._delay, () => {
            this._id = 0;
            const forced = this._force;
            this._force = false;
            if (forced || this._key() !== this._built || this._stale())
                this._rebuild();
        });
        return this._key() !== this._built;
    }

    // Nothing more to wait for (it is being made again now, or taken away)
    cancel() {
        if (this._id)
            this._timers.remove(this._id);
        this._id = 0;
        this._force = false;
    }
}
