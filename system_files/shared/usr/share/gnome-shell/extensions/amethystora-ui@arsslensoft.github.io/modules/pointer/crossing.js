// Edges that line up (R8-08, the pointer key `edges`, on): the pointer barriers of edges.js, made and kept while two
// screens or more are on, and the one warp a deliberate push ends in. Read edges.js first for what is decided and why.
//
// Cost. With one screen, or two that line up, there is no barrier, and nothing runs but the signals below. A barrier costs
// nothing while the pointer is elsewhere: Mutter looks at each motion against the barriers it has (meta-barrier-native.c,
// meta_barrier_manager_native_process_in_impl) and tells us only when the pointer is against one. While it is against one,
// each motion, along the barrier too, is a `hit` (Mutter makes an event and an idle source for it, GJS wraps it, one call
// of _hit runs): that call does the arithmetic of edges.js' push() on three numbers of the barrier's own record and makes
// nothing. The barriers are made and destroyed only when the layout is really another one: the shell's `monitors-changed`
// comes in bursts on a dock (several, spurious, a second apart), so the barriers are taken away at the first of a burst, and
// made again once SETTLE ms passed without another, if the layout is not the one they were made for.
//
// Never a trap. Mode `nearest`: a barrier lies only where no screen is beside the edge, where Mutter stops the pointer at the
// screen's edge anyway (meta-seat-impl.c:769, constrain_all_screen_monitors), so it holds back nothing that was free (but a
// motion that ends on the screen beside it, which Mutter lets through: _across puts such a pointer across). Mode `proportion`:
// a barrier holds back a pointer that could cross, so every hit it does not act on lets the pointer through first (`release`,
// meta-barrier-native.c:628), the same moment. A warp passes through barriers as a motion does (meta-seat-impl.c:3436,
// warp_pointer_in_impl, goes to the same constrain code), so the barrier a crossing goes through is released before the warp.
//
// Why a warp cannot loop. `release` acts only on the barrier's latest hit (its serial, meta-barrier-native.c:628-640), and a
// pointer that keeps pushing makes newer hits before ours is answered. Then the warp is clamped back onto the barrier, and that
// clamp is itself a hit, with time 0 (the warp's motion has no time of its own). So the decision is kept on the barrier's
// record, and the hits that follow it, the warp's own (time 0) or any within RETRY µs, release with their newer event and
// repeat the same warp, at most RETRIES times; after that they only release. A time 0 hit never starts a decision, only a hit
// of a real motion does, and a real motion is a person's. So one push makes at most 1 + RETRIES warps, the warp's own hits
// cannot feed themselves, and a failed release cannot hold the pointer.
//
// Every barrier is destroyed, and every signal disconnected, in stop(), which the pointer module runs at disable (a lock turns
// the extension off).
//
// What is left alone, whatever the layout: a button held (a drag, a window being moved, a selection), a hidden pointer
// (typing, a game's), a window or the strip being dragged, a modal (a menu, the overview), a fullscreen screen on either
// side. A hit is also left alone when the core pointer is not where the hit was (see _allowed): a tablet in relative mode and a
// client's pointer lock are constrained by barriers like a mouse (meta-seat-impl.c:836-848, 1488-1510), but move something
// else than the pointer. The tiling's own edges (modules/tiling/pointer.js: a 1 px column, previews, the drift of a dragged
// window) are never touched: a barrier lies on the line outside the screen's last pixel and a crossing lands LAND px in.

import Clutter from 'gi://Clutter';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {SETTLE, inside, isLive, plan, push, signature, target} from './edges.js';

const BUTTONS = Clutter.ModifierType.BUTTON1_MASK | Clutter.ModifierType.BUTTON2_MASK | Clutter.ModifierType.BUTTON3_MASK |
    Clutter.ModifierType.BUTTON4_MASK | Clutter.ModifierType.BUTTON5_MASK;
// A corner of a screen is GNOME's (the top bar's ends, the hot corner) and the windows module's corners': at least this
// much of each end of an edge is left alone, and twice the top bar's height if that is more
const GUARD = 64;
// How long after a crossing was decided its warp is repeated if the barrier clamped it back (µs), and how many times
const RETRY = 60000;
const RETRIES = 2;
// How far the core pointer may be from where a barrier was hit for the hit to be the pointer's (px): across the edge, where
// it is clamped to the line, and along it, where it may have moved on while the hit waited for the main loop
const NEAR = 4;
const ALONG = 64;

export class EdgeCrossing {
    // ext: the extension (its modules, for the tiling); tracker: Mutter's cursor tracker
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
        this.stats = {barriers: 0, builds: 0, settled: 0, hits: 0, moved: 0, held: 0, refused: 0, retried: 0};
    }

    start(mode) {
        this._mode = mode;
        this._seat = global.stage.context.get_backend().get_default_seat();
        Main.layoutManager.connectObject('monitors-changed', () => this._changed(), this);
        // GNOME's corner barriers are as long as the top bar is high, and the guard follows
        Main.panel?.connectObject('notify::height', () => this._changed(), this);
        this._build();
    }

    stop() {
        Main.layoutManager.disconnectObject(this);
        Main.panel?.disconnectObject(this);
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
        // In a burst of screen changes there are no barriers, and the settle makes them, for this mode
        if (!this._settling)
            this._build();
    }

    // The screens changed, or may have: from the first event of a burst there is no barrier, since Mutter goes on holding the
    // pointer at the old ones, wherever the screens now are. They are made once the burst has been quiet for SETTLE ms.
    // The signature is forgotten, so that they are made again even for the layout they were made for.
    _changed() {
        if (!this._settling) {
            this._settling = true;
            this._clear();
            this._signature = '';
        }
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
        // sum, start, last: a push in the making; px, py, until, tries: a crossing decided, to be repeated if it is clamped back
        const record = {desc, barrier, sum: 0, start: 0, last: 0, px: 0, py: 0, until: 0, tries: 0};
        // The pointer leaving the barrier ends a push: leaning into an edge, letting go and leaning again is not one push
        barrier.connectObject('hit', (_barrier, event) => this._hit(record, event), 'left', () => {
            record.sum = 0;
        }, this);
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
        if (desc.kind === 'cross') {
            this._cross(record, event);
            return;
        }
        // A motion that ends level with a screen beside the edge was headed there, and Mutter would have let it through: a
        // person's, a remote desktop's, and a warp of GNOME's or the strip's (time 0) alike. The warp that puts it across
        // never crosses a barrier (it is outside every barrier's span, and ours never go through a slide barrier), so what
        // it makes is no hit and nothing can come back from it.
        if (isLive(desc.live, desc.vertical ? event.y : event.x)) {
            this._across(desc, event);
            return;
        }
        // A warp's own motion (time 0: ours, the strip's, a screen cast's) is nobody's push
        if (event.time === 0)
            return;
        // Only what pushes into the barrier counts, not what moves along it or back
        const into = desc.sign * (desc.vertical ? event.dx : event.dy);
        if (!push(record, event.time, into > 0 ? into : 0))
            return;
        try {
            if (this._allowed(desc, event)) {
                target(desc, desc.vertical ? event.y : event.x, this._point);
                this._warp();
            } else {
                this.stats.held++;
            }
        } catch (e) {
            console.error(`Amethystora UI: the pointer's edges: ${e.message}`);
        }
    }

    // A crossing: decided on the first hit of a real motion, repeated on the hits that follow it if the barrier clamped the warp
    _cross(record, event) {
        const desc = record.desc;
        try {
            const now = GLib.get_monotonic_time();
            const mine = event.time === 0 || now < record.until;
            // Always let the held pointer go first, with this event, whose serial is the barrier's latest
            record.barrier.release(event);
            if (mine) {
                // Only the warp's own hit repeats it: a hit of a real motion, clamped before the warp, is stale and its release
                // too, and would use the repeats up before the warp's own hit comes
                if (event.time === 0 && record.tries > 0 && now < record.until) {
                    record.tries--;
                    this.stats.retried++;
                    this._point.x = record.px;
                    this._point.y = record.py;
                    this._warp();
                }
                return;
            }
            if (this._settling || !this._allowed(desc, event)) {
                this.stats.held++;
                return;
            }
            target(desc, desc.vertical ? event.y : event.x, this._point);
            record.px = this._point.x;
            record.py = this._point.y;
            record.until = now + RETRY;
            record.tries = RETRIES;
            this._warp();
        } catch (e) {
            // Whatever failed, the pointer is not held
            try {
                record.barrier.release(event);
            } catch {}
            console.error(`Amethystora UI: the pointer's edges: ${e.message}`);
        }
    }

    // A pointer clamped onto a barrier on the near side of its screen, at a point with a screen across the line: put across
    _across(desc, event) {
        if (desc.across === null)
            return;
        try {
            if (!this._atPointer(desc, event))
                return;
            this._point.x = desc.vertical ? desc.across : Math.floor(event.x);
            this._point.y = desc.vertical ? Math.floor(event.y) : desc.across;
            this._warp();
        } catch (e) {
            console.error(`Amethystora UI: the pointer's edges: ${e.message}`);
        }
    }

    // The pointer is put at this._point, if that is on a screen: never anywhere else, whatever the layout has become
    _warp() {
        if (!inside(Main.layoutManager.monitors, this._point.x, this._point.y)) {
            this.stats.refused++;
            return;
        }
        this._seat.warp_pointer(this._point.x, this._point.y);
        this.stats.moved++;
    }

    // Asked only when a push has been deliberate or a crossing is at hand, never per motion
    _allowed(desc, event) {
        if (Main.modalCount > 0 || global.display.is_grabbed() || !this._tracker.get_pointer_visible())
            return false;
        const monitors = Main.layoutManager.monitors;
        if (monitors[desc.monitor]?.inFullscreen || (desc.kind === 'cross' && monitors[desc.to]?.inFullscreen))
            return false;
        // The strip is carrying a window, or a window is being dragged along it (modules/tiling/pointer.js)
        const engine = this._ext.modules?.get('tiling')?.engine;
        if (engine && (engine.session || engine.dragging))
            return false;
        const [at, mods] = this._tracker.get_pointer();
        if ((mods & BUTTONS) !== 0)
            return false;
        return this._near(desc, event, at);
    }

    // A hit that is not where the core pointer is belongs to a device that moves something else (a tablet in relative mode, a
    // client holding the pointer locked): the pointer must not be moved for it
    _atPointer(desc, event) {
        return this._near(desc, event, this._tracker.get_pointer()[0]);
    }

    _near(desc, event, at) {
        const across = desc.vertical ? Math.abs(at.x - event.x) : Math.abs(at.y - event.y);
        const along = desc.vertical ? Math.abs(at.y - event.y) : Math.abs(at.x - event.x);
        return across <= NEAR && along <= ALONG;
    }
}
