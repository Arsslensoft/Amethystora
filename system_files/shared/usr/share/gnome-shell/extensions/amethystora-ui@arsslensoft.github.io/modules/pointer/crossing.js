// Edges that line up (R8-08, the pointer key `edges`, on): the pointer barriers of edges.js, made and kept while two
// screens or more are on, and the one warp a deliberate push ends in. Read edges.js first for what is decided and why.
//
// Cost. With one screen, or two that line up, there is no barrier, and nothing runs but the signal below. A barrier costs
// nothing while the pointer is elsewhere: Mutter looks at each motion against the barriers it has (meta-barrier-native.c,
// meta_barrier_manager_native_process_in_impl) and tells us only when the pointer is against one. A hit that is no more
// than a push beginning does the arithmetic of edges.js' push() on three numbers of the barrier's own record, and makes
// nothing. The barriers are made and destroyed only when the layout is really another one: the shell's `monitors-changed`
// comes in bursts on a dock (several, spurious, a second apart), so it waits SETTLE ms for the last of a burst and compares
// the layout to the one the barriers were made for.
//
// Never a trap. Mode `nearest`: a barrier lies only where no screen is beside the edge, where Mutter stops the pointer at the
// screen's edge anyway (meta-seat-impl.c:769, constrain_all_screen_monitors), so it holds back nothing that was free. Mode
// `proportion`: a barrier holds back a pointer that could cross, so every hit it does not act on lets the pointer through
// first (`release`, meta-barrier-native.c), the same moment. A warp passes through barriers as a motion does
// (meta-seat-impl.c:3436, warp_pointer_in_impl, goes to the same constrain code), so the barrier a crossing goes through is
// released before the warp. Every barrier is destroyed, and every signal disconnected, in stop(), which the pointer module
// runs at disable (a lock turns the extension off), and the barriers are made again only from a layout seen after a settle.
//
// What is left alone, whatever the layout: a button held (a drag, a window being moved, a selection), a pointer that is
// hidden (a game that locks it, typing), a window or the strip being dragged, a modal (a menu, the overview), a fullscreen
// screen on either side, and the dock's own edge, where pushing reveals the dock. A pointer lock or a confinement a client
// holds is applied by Mutter after the barriers, to a motion that does not move the pointer (meta-seat-impl.c:1488), and
// the tablet and touch devices are not constrained by barriers at all. The tiling's own edges (modules/tiling/pointer.js:
// a 1 px column, previews, the drift of a dragged window) are never touched: a barrier lies on the line outside the screen's
// last pixel, a crossing lands LAND px in, and a drag is left alone.

import Clutter from 'gi://Clutter';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {SETTLE, inside, plan, push, signature, target} from './edges.js';

const BUTTONS = Clutter.ModifierType.BUTTON1_MASK | Clutter.ModifierType.BUTTON2_MASK | Clutter.ModifierType.BUTTON3_MASK |
    Clutter.ModifierType.BUTTON4_MASK | Clutter.ModifierType.BUTTON5_MASK;
// A corner of a screen is GNOME's (the top bar's ends, the hot corner) and the windows module's corners': at least this
// much of each end of an edge is left alone, and twice the top bar's height if that is more
const GUARD = 64;
// After the pointer is put somewhere, hits of the barriers are let through for this long (µs). A warp goes through the
// same constrain code as a motion (see above): were a barrier to clamp it, the clamp would be a hit, which would warp
// again, and so on without end. Here, at most one warp in this time, whatever the barriers do.
const QUIET = 250000;

export class EdgeCrossing {
    // ext: the extension (its modules, for the dock and the tiling); tracker: Mutter's cursor tracker
    constructor(ext, tracker) {
        this._ext = ext;
        this._tracker = tracker;
        this._records = [];
        this._signature = '';
        this._mode = 'nearest';
        this._timer = 0;
        this._settling = false;
        this._seat = null;
        // One point, written into for each warp, so that a push makes no object
        this._point = {x: 0, y: 0};
        this._quiet = 0;
        this.stats = {barriers: 0, builds: 0, settled: 0, hits: 0, moved: 0, held: 0, refused: 0};
    }

    start(mode) {
        this._mode = mode;
        this._seat = global.stage.context.get_backend().get_default_seat();
        Main.layoutManager.connectObject('monitors-changed', () => this._changed(), this);
        this._build();
    }

    stop() {
        Main.layoutManager.disconnectObject(this);
        if (this._timer)
            GLib.source_remove(this._timer);
        this._timer = 0;
        this._settling = false;
        this._clear();
        this._signature = '';
        this._seat = null;
        this._tracker = null;
    }

    // The mode changed in the settings: the barriers are made for the new one
    setMode(mode) {
        if (mode === this._mode || !this._seat)
            return;
        this._mode = mode;
        this._build();
    }

    // A burst of changes is one: the barriers are made once its last has been quiet for SETTLE ms, and only if the layout
    // is not the one they were made for. Until then they are inert (_hit lets everything through).
    _changed() {
        this._settling = true;
        if (this._timer)
            GLib.source_remove(this._timer);
        this._timer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, SETTLE, () => {
            this._timer = 0;
            this._settling = false;
            this.stats.settled++;
            this._build();
            return GLib.SOURCE_REMOVE;
        });
    }

    _build() {
        const monitors = Main.layoutManager.monitors;
        const guard = Math.max(GUARD, Math.round((Main.panel?.height ?? 0) * 2));
        const now = signature(monitors, this._mode, guard);
        if (now === this._signature)
            return;
        this._signature = now;
        this._clear();
        for (const desc of plan(monitors, this._mode, guard))
            this._make(desc);
        this.stats.builds++;
    }

    _make(desc) {
        let barrier;
        try {
            barrier = new Meta.Barrier({
                backend: global.backend,
                x1: desc.x1, y1: desc.y1, x2: desc.x2, y2: desc.y2,
                directions: Meta.BarrierDirection[desc.pass],
            });
        } catch (e) {
            console.error(`Amethystora UI: a pointer barrier was not made: ${e.message}`);
            return;
        }
        const record = {desc, barrier, sum: 0, start: 0, last: 0};
        barrier.connectObject('hit', (_barrier, event) => this._hit(record, event), this);
        this._records.push(record);
        this.stats.barriers = this._records.length;
    }

    _clear() {
        for (const {barrier} of this._records) {
            barrier.disconnectObject(this);
            barrier.destroy();
        }
        this._records = [];
        this.stats.barriers = 0;
    }

    // The pointer is against a barrier. `nearest`: count the push (no object is made) and act once it is deliberate.
    // `proportion`: the pointer crosses at once, or goes through as it would have.
    _hit(record, event) {
        this.stats.hits++;
        const desc = record.desc;
        if (desc.kind === 'slide') {
            if (this._settling || !push(record, event.time, Math.abs(desc.vertical ? event.dx : event.dy)))
                return;
            this._move(record, event, false);
        } else {
            this._move(record, event, true);
        }
    }

    // Puts the pointer where the barrier says, if nothing forbids it; a crossing releases the barrier first either way
    _move(record, event, release) {
        const desc = record.desc;
        try {
            const now = GLib.get_monotonic_time();
            const allowed = !this._settling && now >= this._quiet && this._allowed(desc);
            if (release)
                record.barrier.release(event);
            if (!allowed) {
                this.stats.held++;
                return;
            }
            target(desc, desc.vertical ? event.y : event.x, this._point);
            // Never anywhere that is not a screen: the layout may have changed since the barrier was made
            if (!inside(Main.layoutManager.monitors, this._point.x, this._point.y)) {
                this.stats.refused++;
                return;
            }
            this._quiet = now + QUIET;
            this._seat.warp_pointer(this._point.x, this._point.y);
            this.stats.moved++;
        } catch (e) {
            // Whatever failed, the pointer is not held
            try {
                record.barrier.release(event);
            } catch {}
            console.error(`Amethystora UI: the pointer's edges: ${e.message}`);
        }
    }

    // Asked only when a push has been deliberate or a crossing is at hand, never per motion
    _allowed(desc) {
        if (Main.modalCount > 0 || global.display.is_grabbed() || !this._tracker.get_pointer_visible())
            return false;
        const monitors = Main.layoutManager.monitors;
        if (monitors[desc.monitor]?.inFullscreen || (desc.kind === 'cross' && monitors[desc.to]?.inFullscreen))
            return false;
        // The strip is carrying a window, or a window is being dragged along it (modules/tiling/pointer.js)
        const engine = this._ext.modules?.get('tiling')?.engine;
        if (engine && (engine.session || engine.dragging))
            return false;
        // Pushing against the dock's edge reveals it
        if (this._ext.modules?.get('dock')?.docks?.some(site => site.monitorIndex === desc.monitor && site.edgeName === desc.side))
            return false;
        const [, mods] = this._tracker.get_pointer();
        return (mods & BUTTONS) === 0;
    }
}
