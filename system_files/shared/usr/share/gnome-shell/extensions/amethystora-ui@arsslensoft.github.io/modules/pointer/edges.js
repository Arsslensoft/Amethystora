// Edges that line up (R8-08, the pointer keys `edges` and `edges-mode`): the arithmetic, on plain {x, y, width, height}
// rectangles, with no import, so that it can be checked on its own (node build_files/shared/test-edges.mjs). What it
// decides is where a pointer barrier goes and where a pointer is put; crossing.js makes the barriers and does the warp.
//
// A laptop beside a taller monitor has a stretch of the monitor's edge with no screen beside it. Mutter stops the pointer
// there (meta-seat-impl.c, constrain_all_screen_monitors), and a person who pushes towards the laptop from that stretch is
// simply stuck. Two ways out, both from the shell:
//
//   nearest     (the default) A barrier lies on each such dead stretch only. A deliberate push into it (push(): a hundred
//               pixels of pressure held for 400 ms, never one flick of the hand) puts the pointer along the edge, on
//               the same screen, at the nearest point that has a screen beside it; the next push crosses as it always did.
//               Where two screens line up, or where the edge leads nowhere at all, there is no barrier and nothing runs.
//   proportion  Where an edge has exactly one screen beside it and the two edges differ, a barrier lies along the whole
//               edge and a pointer that crosses lands at the same proportion of the other screen's edge.
//
// What is left alone, for both: a stretch of GNOME's own corners (the top bar's end, the hot corner, the corners of
// windows/corners.js) which a push into a corner is meant for, so each barrier stops `guard` pixels short of a screen's
// corner; an edge with no screen beside it, which is the outside of the whole layout; a gap between two screens; two
// screens that overlap. A barrier's ends are pixels it covers, so each stops at its last pixel (bars.js does the same).

// Milliseconds the monitor layout must stay as it is before barriers are made again
export const SETTLE = 400;
// A deliberate push: this much pressure (each event counts at most `cap` pixels, so one flick of the hand never does),
// kept up for at least `hold` ms, with no pause between two events longer than `gap` ms. `hold` is long on purpose: people
// throw the pointer at an edge and lean on it to aim at what is there (a scrollbar, the strip's edge column), and that must
// not move it. crossing.js also starts a push over when the pointer leaves the barrier.
export const PUSH = {amount: 100, cap: 10, hold: 400, gap: 300};
// A dead stretch shorter than this is not worth a barrier
const MIN_STRETCH = 24;
// Pixels in from the edge that a crossing lands, so that the pointer is off the 1 px column the strip's edges use
export const LAND = 2;
// Pixels in from the end of a live stretch that a pointer put along an edge lands
const INSET = 8;

const SIDES = {
    left: {
        vertical: true, pass: 'POSITIVE_X', sign: -1,
        // Where a pointer clamped onto the line is put to be across it (the line is the screen's own first pixel column)
        across: line => line - 1,
        line: m => m.x,
        touches: (m, n) => n.x + n.width === m.x,
        edge: m => m.x,
        into: (n, by) => n.x + n.width - 1 - by,
    },
    right: {
        vertical: true, pass: 'NEGATIVE_X', sign: 1,
        // Mutter clamps a motion to the line itself, which is the neighbour's first column: already across
        across: null,
        line: m => m.x + m.width,
        touches: (m, n) => n.x === m.x + m.width,
        edge: m => m.x + m.width - 1,
        into: (n, by) => n.x + by,
    },
    top: {
        vertical: false, pass: 'POSITIVE_Y', sign: -1,
        across: line => line - 1,
        line: m => m.y,
        touches: (m, n) => n.y + n.height === m.y,
        edge: m => m.y,
        into: (n, by) => n.y + n.height - 1 - by,
    },
    bottom: {
        vertical: false, pass: 'NEGATIVE_Y', sign: 1,
        across: null,
        line: m => m.y + m.height,
        touches: (m, n) => n.y === m.y + m.height,
        edge: m => m.y + m.height - 1,
        into: (n, by) => n.y + by,
    },
};
const SIDE_NAMES = Object.keys(SIDES);

// [start, end) of a monitor along an edge: its height for a left or right edge, its width for a top or bottom one
function span(m, vertical) {
    return vertical ? [m.y, m.y + m.height] : [m.x, m.x + m.width];
}

function usable(m) {
    return m.width > 0 && m.height > 0;
}

// The neighbours of m's `side` edge that share some of it: [{index, from, to}] where [from, to) is the shared part
function neighbours(m, side, monitors) {
    const s = SIDES[side];
    const [a1, a2] = span(m, s.vertical);
    const found = [];
    monitors.forEach((n, index) => {
        if (n === m || !usable(n) || !s.touches(m, n))
            return;
        const [b1, b2] = span(n, s.vertical);
        const from = Math.max(a1, b1);
        const to = Math.min(a2, b2);
        if (to > from)
            found.push({index, from, to, b1, b2});
    });
    return found;
}

// The parts of the edge a screen leads from, merged and in order: [[from, to), ...]
function live(found) {
    const sorted = found.map(f => [f.from, f.to]).sort((p, q) => p[0] - q[0]);
    const merged = [];
    for (const interval of sorted) {
        const last = merged[merged.length - 1];
        if (last && interval[0] <= last[1])
            last[1] = Math.max(last[1], interval[1]);
        else
            merged.push([interval[0], interval[1]]);
    }
    return merged;
}

// What of [a1, a2) is not in `intervals` (merged, in order, inside [a1, a2))
function dead(a1, a2, intervals) {
    const out = [];
    let at = a1;
    for (const [from, to] of intervals) {
        if (from > at)
            out.push([at, from]);
        at = Math.max(at, to);
    }
    if (a2 > at)
        out.push([at, a2]);
    return out;
}

// The barrier on m's edge between from and to (to exclusive), as plain numbers
function barrier(index, m, side, from, to) {
    const s = SIDES[side];
    const line = s.line(m);
    const base = {monitor: index, side, vertical: s.vertical, pass: s.pass, sign: s.sign, across: s.across ? s.across(line) : null};
    return s.vertical
        ? {...base, x1: line, x2: line, y1: from, y2: to - 1}
        : {...base, y1: line, y2: line, x1: from, x2: to - 1};
}

// The barriers a layout needs, for a mode ('nearest' or 'proportion') and a guard in pixels. Each is
//   {monitor, side, vertical, pass, x1, y1, x2, y2, kind: 'slide', cross, live: [from, to, ...]}   or
//   {monitor, side, vertical, pass, x1, y1, x2, y2, kind: 'cross', to, a1, a2, b1, b2, into}
// where `sign` is +1 where a push is towards positive x or y (right, bottom) and -1 otherwise, `across` the pixel line a pointer
// clamped onto a slide barrier is put on to be across it (null where it already is), `pass` is the direction the pointer is let through in (back into its own screen), `cross` is the pixel line of the
// pointer's own screen it stays on, and `into` the pixel line of the other screen it lands on.
export function plan(monitors, mode, guard) {
    const out = [];
    monitors.forEach((m, index) => {
        if (!usable(m))
            return;
        for (const side of SIDE_NAMES) {
            const s = SIDES[side];
            const found = neighbours(m, side, monitors);
            // No screen beside it: the outside of the whole layout, which is Mutter's, and a gap leads nowhere either
            if (!found.length)
                continue;
            const [a1, a2] = span(m, s.vertical);
            if (mode === 'proportion' && found.length === 1 &&
                (found[0].b1 !== a1 || found[0].b2 !== a2)) {
                const n = found[0];
                const from = a1 + guard;
                const to = a2 - guard;
                if (to - from >= MIN_STRETCH) {
                    const other = monitors[n.index];
                    const depth = s.vertical ? other.width : other.height;
                    out.push({
                        ...barrier(index, m, side, from, to), kind: 'cross', to: n.index, a1, a2, b1: n.b1, b2: n.b2,
                        into: s.into(other, Math.min(LAND, depth - 1)),
                    });
                }
                continue;
            }
            const intervals = live(found);
            const flat = intervals.flat();
            for (const [d1, d2] of dead(a1, a2, intervals)) {
                // A dead stretch that reaches a corner of the screen stops short of it
                const from = d1 === a1 ? d1 + guard : d1;
                const to = d2 === a2 ? d2 - guard : d2;
                if (to - from >= MIN_STRETCH)
                    out.push({...barrier(index, m, side, from, to), kind: 'slide', cross: s.edge(m), live: flat});
            }
        }
    });
    return out;
}

// What a layout is, as one string: the same string for the same layout, so that an event that changed nothing is seen
export function signature(monitors, mode, guard) {
    return `${mode}|${guard}|${monitors.map(m => `${m.x},${m.y},${m.width},${m.height}`).join(';')}`;
}

// Whether `pos` along the edge is in a live stretch (flat [from, to, ...]): a motion that ends there was headed for the screen
// beside it, which Mutter lets through where no barrier is
export function isLive(live, pos) {
    for (let i = 0; i < live.length; i += 2) {
        if (pos >= live[i] && pos < live[i + 1])
            return true;
    }
    return false;
}

// The nearest point of a live stretch to `pos`, as a pixel along the edge: INSET pixels in from the stretch's ends where
// it is long enough, else its middle, and always a pixel the stretch covers
export function slideAlong(live, pos) {
    let best = 0;
    let bestDistance = Infinity;
    for (let i = 0; i < live.length; i += 2) {
        const from = live[i];
        const last = live[i + 1] - 1;
        const lo = last - from >= 2 * INSET ? from + INSET : Math.floor((from + last) / 2);
        const hi = last - from >= 2 * INSET ? last - INSET : lo;
        const at = pos < lo ? lo : pos > hi ? hi : Math.round(pos);
        const distance = Math.abs(at - pos);
        if (distance < bestDistance) {
            bestDistance = distance;
            best = at;
        }
    }
    return best;
}

// The same proportion of the other screen's edge: pos's place in [a1, a2) carried to [b1, b2), a pixel it covers
export function crossAlong(a1, a2, b1, b2, pos) {
    const f = a2 > a1 ? Math.min(1, Math.max(0, (pos - a1) / (a2 - a1))) : 0;
    const at = Math.floor(b1 + f * (b2 - b1));
    return Math.min(b2 - 1, Math.max(b1, at));
}

// Where a barrier puts the pointer, written into `out` ({x, y}): `pos` is the pointer's place along the edge
export function target(desc, pos, out) {
    const along = desc.kind === 'cross' ? crossAlong(desc.a1, desc.a2, desc.b1, desc.b2, pos) : slideAlong(desc.live, pos);
    const across = desc.kind === 'cross' ? desc.into : desc.cross;
    out.x = desc.vertical ? across : along;
    out.y = desc.vertical ? along : across;
    return out;
}

// Whether a point is on one of the screens: a pointer is never put anywhere else
export function inside(monitors, x, y) {
    for (const m of monitors) {
        if (x >= m.x && x < m.x + m.width && y >= m.y && y < m.y + m.height)
            return true;
    }
    return false;
}

// One more event of a push against a barrier, `time` in ms (a 32-bit clock) and `distance` the pixels it pushed across
// the barrier. True once the push is deliberate; `rec` ({sum, start, last}) is the barrier's own, and nothing is made here.
export function push(rec, time, distance) {
    if (rec.sum === 0 || ((time - rec.last) >>> 0) > PUSH.gap) {
        rec.sum = 0;
        rec.start = time;
    }
    rec.last = time;
    rec.sum += distance > PUSH.cap ? PUSH.cap : distance;
    if (rec.sum >= PUSH.amount && ((time - rec.start) >>> 0) >= PUSH.hold) {
        rec.sum = 0;
        return true;
    }
    return false;
}
