// Edges that line up (R8-08, Amethystora UI's modules/pointer/edges.js): where the pointer barriers go and where a pointer
// is put, for stand-in layouts: side by side, of different heights, of different scales, stacked, with gaps, overlapping,
// three screens, and a few thousand random ones. Whatever the layout, every barrier is on a screen's own edge and lets the
// pointer back into its screen, every pointer put somewhere is on a screen, and a push is a deliberate one. Run by
// 20-tests.sh:
//   node test-edges.mjs [EXTENSION_DIR]
import assert from 'node:assert/strict';
import path from 'node:path';
import {pathToFileURL} from 'node:url';

const dir = process.argv[2] ?? '/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io';
const {plan, signature, target, inside, push, slideAlong, crossAlong, PUSH, SETTLE, LAND} =
    await import(pathToFileURL(path.join(dir, 'modules/pointer/edges.js')).href);
const m = (x, y, width, height) => ({x, y, width, height});
const GUARD = 64;
const out = {x: 0, y: 0};
const summary = descs => descs.map(d => [d.monitor, d.side, d.kind, d.x1, d.y1, d.x2, d.y2]);

// ---- Side by side, the same height: the edges line up already, and nothing is made
{
    const layout = [m(0, 0, 1920, 1080), m(1920, 0, 1920, 1080)];
    assert.deepEqual(plan(layout, 'nearest', GUARD), []);
    assert.deepEqual(plan(layout, 'proportion', GUARD), []);
}

// ---- A laptop at the bottom right of a taller monitor: the top of the monitor's right edge leads nowhere
{
    const layout = [m(0, 0, 2560, 1440), m(2560, 360, 1920, 1080)];
    const descs = plan(layout, 'nearest', GUARD);
    // From the screen's corner down to the laptop's top, less the corner's guard; nothing on the laptop's own edge
    assert.deepEqual(summary(descs), [[0, 'right', 'slide', 2560, 64, 2560, 359]]);
    const [d] = descs;
    assert.equal(d.pass, 'NEGATIVE_X');
    assert.deepEqual(d.live, [360, 1440]);
    // Pushed at the top: put on the same screen, on its last column, a few pixels inside the laptop's top
    assert.deepEqual(target(d, 100, out), {x: 2559, y: 368});
    assert.deepEqual(target(d, 359, out), {x: 2559, y: 368});
}

// ---- A laptop at the top: the monitor's bottom right is dead, and the corner's guard cuts the stretch at the bottom end
{
    const layout = [m(0, 0, 2560, 1440), m(2560, 0, 1920, 1080)];
    const [d, ...rest] = plan(layout, 'nearest', GUARD);
    assert.equal(rest.length, 0);
    assert.deepEqual(summary([d]), [[0, 'right', 'slide', 2560, 1080, 2560, 1375]]);
    assert.deepEqual(target(d, 1300, out), {x: 2559, y: 1071});
}

// ---- A laptop in the middle of the height: two dead stretches
{
    const layout = [m(0, 0, 2560, 1440), m(2560, 180, 1920, 1080)];
    const descs = plan(layout, 'nearest', GUARD);
    assert.deepEqual(summary(descs), [[0, 'right', 'slide', 2560, 64, 2560, 179], [0, 'right', 'slide', 2560, 1260, 2560, 1375]]);
    assert.deepEqual(target(descs[0], 100, out), {x: 2559, y: 188});
    assert.deepEqual(target(descs[1], 1300, out), {x: 2559, y: 1251});
}

// ---- The laptop to the left of the taller monitor: the monitor's left edge, and a guard of the bar's size
{
    const layout = [m(-1920, 360, 1920, 1080), m(0, 0, 2560, 1440)];
    const descs = plan(layout, 'nearest', GUARD);
    assert.deepEqual(summary(descs), [[1, 'left', 'slide', 0, 64, 0, 359]]);
    assert.equal(descs[0].pass, 'POSITIVE_X');
    assert.deepEqual(target(descs[0], 10, out), {x: 0, y: 368});
    // A bigger guard (a taller bar) leaves a shorter stretch, and a stretch that is all guard is left out
    assert.deepEqual(summary(plan(layout, 'nearest', 200)), [[1, 'left', 'slide', 0, 200, 0, 359]]);
    assert.deepEqual(plan(layout, 'nearest', 340), []);
}

// ---- Different scales: logical sizes are what the stage has (3840x2160 at 200% is 1920x1080; 2560x1440 at 150% is 1707x960)
{
    const layout = [m(0, 0, 1920, 1080), m(1920, 0, 1707, 960)];
    const descs = plan(layout, 'nearest', GUARD);
    assert.deepEqual(summary(descs), [[0, 'right', 'slide', 1920, 960, 1920, 1015]]);
    // 125% and 175%: odd sizes, a gap of a pixel's rounding is a stretch too short to matter
    const rounded = [m(0, 0, 3072, 1728), m(3072, 0, 2194, 1727)];
    assert.deepEqual(plan(rounded, 'nearest', GUARD), []);
}

// ---- Stacked: a monitor above a wider one has dead stretches on the bottom edge's two sides of the wide one
{
    const layout = [m(0, 0, 1920, 1080), m(-320, 1080, 2560, 1440)];
    const descs = plan(layout, 'nearest', GUARD);
    // The wide one's top edge: [-320, 0) and [1920, 2240) lead nowhere; each is 320 wide, and a corner's guard cuts the outer end
    assert.deepEqual(summary(descs), [[1, 'top', 'slide', -256, 1080, -1, 1080], [1, 'top', 'slide', 1920, 1080, 2175, 1080]]);
    assert.equal(descs[0].pass, 'POSITIVE_Y');
    assert.equal(descs[0].vertical, false);
    assert.deepEqual(target(descs[0], -200, out), {x: 8, y: 1080});
    assert.deepEqual(target(descs[1], 2100, out), {x: 1911, y: 1080});
}

// ---- Gaps and overlaps: nothing joins them, so nothing is made
{
    assert.deepEqual(plan([m(0, 0, 1920, 1080), m(1930, 0, 1920, 1080)], 'nearest', GUARD), []);
    assert.deepEqual(plan([m(0, 0, 1920, 1080), m(1930, 0, 1920, 1080)], 'proportion', GUARD), []);
    assert.deepEqual(plan([m(0, 0, 1920, 1080), m(1900, 100, 1920, 1080)], 'nearest', GUARD), []);
    assert.deepEqual(plan([m(0, 0, 1920, 1080), m(1900, 100, 1920, 1080)], 'proportion', GUARD), []);
    // Screens that touch only at a corner share no edge
    assert.deepEqual(plan([m(0, 0, 1920, 1080), m(1920, 1080, 1920, 1080)], 'nearest', GUARD), []);
    // A screen of no size is not one
    assert.deepEqual(plan([m(0, 0, 1920, 1080), m(1920, 0, 0, 0)], 'nearest', GUARD), []);
    assert.deepEqual(plan([m(0, 0, 1920, 1080)], 'nearest', GUARD), []);
    assert.deepEqual(plan([], 'proportion', GUARD), []);
}

// ---- Three screens: two beside one, with a gap between them that no screen covers
{
    const layout = [m(0, 0, 1920, 1080), m(1920, 0, 1280, 500), m(1920, 540, 1280, 540)];
    const descs = plan(layout, 'nearest', GUARD);
    assert.deepEqual(summary(descs), [[0, 'right', 'slide', 1920, 500, 1920, 539]]);
    assert.deepEqual(descs[0].live, [0, 500, 540, 1080]);
    // From the gap's top the nearest live point is in the upper screen, from its bottom in the lower one
    assert.deepEqual(target(descs[0], 505, out), {x: 1919, y: 491});
    assert.deepEqual(target(descs[0], 535, out), {x: 1919, y: 548});
    // Beside it, the two screens' own left edges are live all along
    const touching = [m(0, 0, 1920, 1080), m(1920, 0, 1280, 540), m(1920, 540, 1280, 540)];
    assert.deepEqual(plan(touching, 'nearest', GUARD), []);
}

// ---- A stretch under 24 pixels is not worth a barrier
{
    assert.deepEqual(plan([m(0, 0, 1920, 1080), m(1920, 0, 1920, 1070)], 'nearest', 0), []);
    assert.equal(plan([m(0, 0, 1920, 1080), m(1920, 0, 1920, 1050)], 'nearest', 0).length, 1);
}

// ---- Proportion: one barrier along the whole edge, less the guards, and the same proportion on the other side
{
    const layout = [m(0, 0, 2560, 1440), m(2560, 360, 1920, 1080)];
    const descs = plan(layout, 'proportion', GUARD);
    assert.deepEqual(summary(descs), [[0, 'right', 'cross', 2560, 64, 2560, 1375], [1, 'left', 'cross', 2560, 424, 2560, 1375]]);
    const [a, b] = descs;
    assert.equal(a.to, 1);
    assert.equal(b.to, 0);
    // Across: the middle of the big screen lands in the middle of the laptop; the ends at its ends
    assert.deepEqual(target(a, 720, out), {x: 2562, y: 900});
    assert.deepEqual(target(a, 0, out), {x: 2562, y: 360});
    assert.deepEqual(target(a, 1439, out), {x: 2562, y: 1439});
    assert.deepEqual(target(a, -50, out), {x: 2562, y: 360});
    assert.deepEqual(target(a, 5000, out), {x: 2562, y: 1439});
    // Back: from the laptop, onto the big screen's own last columns
    assert.deepEqual(target(b, 900, out), {x: 2557, y: 720});
    assert.deepEqual(target(b, 360, out), {x: 2557, y: 0});
    assert.ok(target(b, 1439, out).y <= 1439);
    // Equal edges: none, even in this mode
    assert.deepEqual(plan([m(0, 0, 1920, 1080), m(1920, 0, 1920, 1080)], 'proportion', GUARD), []);
    // Stacked: along x
    const stacked = plan([m(0, 0, 1920, 1080), m(0, 1080, 2560, 1440)], 'proportion', GUARD);
    assert.deepEqual(summary(stacked), [[0, 'bottom', 'cross', 64, 1080, 1855, 1080], [1, 'top', 'cross', 64, 1080, 2495, 1080]]);
    assert.deepEqual(target(stacked[0], 960, out), {x: 1280, y: 1082});
    assert.deepEqual(target(stacked[1], 1280, out), {x: 960, y: 1077});
    // Two screens beside one edge: the dead stretch's way (a proportion has no one other edge to map to)
    const three = plan([m(0, 0, 1920, 1080), m(1920, 0, 1280, 500), m(1920, 540, 1280, 540)], 'proportion', GUARD);
    assert.ok(three.some(d => d.kind === 'slide' && d.monitor === 0));
}

// ---- The layout's signature: the same for the same layout, never for another
{
    const layout = [m(0, 0, 2560, 1440), m(2560, 360, 1920, 1080)];
    assert.equal(signature(layout, 'nearest', GUARD), signature(layout.map(x => ({...x})), 'nearest', GUARD));
    assert.notEqual(signature(layout, 'nearest', GUARD), signature(layout, 'proportion', GUARD));
    assert.notEqual(signature(layout, 'nearest', GUARD), signature(layout, 'nearest', 80));
    assert.notEqual(signature(layout, 'nearest', GUARD), signature([layout[0], m(2560, 361, 1920, 1080)], 'nearest', GUARD));
    assert.notEqual(signature(layout, 'nearest', GUARD), signature([layout[0]], 'nearest', GUARD));
    assert.equal(SETTLE, 400);
    assert.equal(LAND, 2);
}

// ---- The maths of a landing, on its own
{
    assert.equal(slideAlong([100, 200], 50), 108);
    assert.equal(slideAlong([100, 200], 150), 150);
    assert.equal(slideAlong([100, 200], 900), 191);
    // A stretch too short for an inset lands in its middle
    assert.equal(slideAlong([100, 110], 0), 104);
    assert.equal(slideAlong([100, 101], 500), 100);
    // The nearest of two stretches
    assert.equal(slideAlong([0, 500, 540, 1080], 519), 491);
    assert.equal(slideAlong([0, 500, 540, 1080], 520), 548);
    assert.equal(crossAlong(0, 100, 0, 200, 50), 100);
    assert.equal(crossAlong(0, 100, 0, 200, 100), 199);
    assert.equal(crossAlong(0, 0, 10, 20, 5), 10);
    assert.equal(crossAlong(100, 200, 0, 10, 99), 0);
}

// ---- A push is a deliberate one: pressure, held for a while, with no pause
{
    const rec = () => ({sum: 0, start: 0, last: 0});
    // A flick: big moves, but the hand stops within a few events
    let r = rec();
    for (let i = 0; i < 6; i++)
        assert.equal(push(r, 1000 + i * 8, 40), false);
    // Leaning on it slowly: 2 px an event, every 8 ms, becomes a push at event 50 (400 ms)
    r = rec();
    let fired = -1;
    for (let i = 0; i < 80 && fired < 0; i++) {
        if (push(r, 5000 + i * 8, 2))
            fired = i;
    }
    assert.equal(fired, 49);
    // Hard against it, a thousand events a second: the amount is there in 10 ms, the hold makes it wait for 150 ms
    r = rec();
    fired = -1;
    for (let i = 0; i < 400 && fired < 0; i++) {
        if (push(r, 9000 + i, 10))
            fired = i;
    }
    assert.equal(fired, PUSH.hold);
    // A pause longer than the gap starts it over
    r = rec();
    for (let i = 0; i < 30; i++)
        push(r, 100 + i * 8, 2);
    assert.ok(r.sum > 0);
    assert.equal(push(r, 100 + 30 * 8 + PUSH.gap + 1, 2), false);
    assert.equal(r.sum, 2);
    // Moving along the edge adds nothing: a hundred events of nothing across it never fire
    r = rec();
    for (let i = 0; i < 100; i++)
        assert.equal(push(r, 100 + i * 8, 0), false);
    // The clock of a 32-bit time wraps; a push across the wrap is still one push
    r = rec();
    fired = -1;
    const t0 = 4294967296 - 200;
    for (let i = 0; i < 80 && fired < 0; i++) {
        if (push(r, (t0 + i * 8) % 4294967296, 2))
            fired = i;
    }
    assert.equal(fired, 49);
}

// ---- Random layouts: whatever the arrangement, a barrier is on a screen's own edge and lets the pointer back in, and
// a pointer is put only on a screen, at a live point of the edge it was pushed against (or across it, at a proportion)
{
    let seed = 20261219;
    const rand = () => {
        seed = (seed * 1664525 + 1013904223) % 4294967296;
        return seed / 4294967296;
    };
    const pick = list => list[Math.floor(rand() * list.length)];
    const sizes = [[1280, 720], [1366, 768], [1707, 960], [1920, 1080], [2194, 1234], [2560, 1440], [3072, 1728], [1440, 900], [1280, 1024]];
    const overlap = (p, q) => p.x < q.x + q.width && q.x < p.x + p.width && p.y < q.y + q.height && q.y < p.y + p.height;
    const OUTWARD = {left: 'POSITIVE_X', right: 'NEGATIVE_X', top: 'POSITIVE_Y', bottom: 'NEGATIVE_Y'};
    let layouts = 0;
    let barriers = 0;
    let landings = 0;
    for (let round = 0; round < 3000; round++) {
        const [w0, h0] = pick(sizes);
        const monitors = [m(Math.floor(rand() * 200) - 100, Math.floor(rand() * 200) - 100, w0, h0)];
        const count = 1 + Math.floor(rand() * 4);
        for (let k = 1; k < count; k++) {
            const base = pick(monitors);
            const [w, h] = pick(sizes);
            const side = pick(['left', 'right', 'top', 'bottom']);
            // Along the shared edge anywhere from a corner past the other corner, sometimes with a gap or a step in
            const along = Math.floor(rand() * 1.4 * (side === 'left' || side === 'right' ? base.height : base.width) - 0.2 * base.height);
            const gap = rand() < 0.1 ? Math.floor(rand() * 20) + 1 : 0;
            const next = side === 'right' ? m(base.x + base.width + gap, base.y + along, w, h)
                : side === 'left' ? m(base.x - w - gap, base.y + along, w, h)
                    : side === 'bottom' ? m(base.x + along, base.y + base.height + gap, w, h)
                        : m(base.x + along, base.y - h - gap, w, h);
            // A layout of screens that overlap is made too, once in a while: the maths must still hold
            if (rand() < 0.9 && monitors.some(other => overlap(other, next)))
                continue;
            monitors.push(next);
        }
        layouts++;
        const guard = pick([0, 48, 64, 96, 200]);
        for (const mode of ['nearest', 'proportion']) {
            for (const d of plan(monitors, mode, guard)) {
                barriers++;
                const own = monitors[d.monitor];
                assert.equal(d.pass, OUTWARD[d.side], 'the pointer is let back into its own screen');
                if (d.vertical) {
                    assert.equal(d.x1, d.x2);
                    assert.ok(d.x1 === (d.side === 'right' ? own.x + own.width : own.x), 'on its own screen\'s edge');
                    assert.ok(d.y1 >= own.y && d.y2 <= own.y + own.height - 1 && d.y2 >= d.y1, 'within the edge');
                } else {
                    assert.equal(d.y1, d.y2);
                    assert.ok(d.y1 === (d.side === 'bottom' ? own.y + own.height : own.y), 'on its own screen\'s edge');
                    assert.ok(d.x1 >= own.x && d.x2 <= own.x + own.width - 1 && d.x2 >= d.x1, 'within the edge');
                }
                if (guard > 0) {
                    // Never in a corner's guard
                    const [lo, hi] = d.vertical ? [own.y, own.y + own.height] : [own.x, own.x + own.width];
                    const [from, to] = d.vertical ? [d.y1, d.y2 + 1] : [d.x1, d.x2 + 1];
                    assert.ok(d.kind === 'cross' ? from >= lo + guard && to <= hi - guard : from > lo && to < hi, 'short of the corners');
                }
                const from = d.vertical ? d.y1 : d.x1;
                const to = d.vertical ? d.y2 : d.x2;
                const probes = [from - 500, from - 1, from, (from + to) >> 1, to, to + 1, to + 500];
                for (let at = from; at <= to; at += 37)
                    probes.push(at);
                for (const pos of probes) {
                    target(d, pos + 0.5, out);
                    landings++;
                    assert.ok(inside(monitors, out.x, out.y), `a landing is on a screen: ${JSON.stringify({d, pos, out})}`);
                    if (d.kind === 'slide') {
                        assert.ok(inside([own], out.x, out.y), 'a slide stays on its own screen');
                        // And the point it comes to has a screen across the edge from it
                        const across = d.vertical ? [d.side === 'right' ? d.x1 : d.x1 - 1, out.y] : [out.x, d.side === 'bottom' ? d.y1 : d.y1 - 1];
                        assert.ok(inside(monitors.filter(o => o !== own), ...across), 'a live point');
                        // Not inside the barrier's own stretch: the next push is not held back again
                        assert.ok(d.vertical ? (out.y < d.y1 || out.y > d.y2) : (out.x < d.x1 || out.x > d.x2));
                    } else {
                        assert.ok(inside([monitors[d.to]], out.x, out.y), 'a crossing lands on the other screen');
                        assert.ok(d.vertical ? Math.abs(out.x - d.x1) <= LAND + 1 : Math.abs(out.y - d.y1) <= LAND + 1);
                    }
                }
            }
        }
    }
    assert.ok(barriers > 1000 && landings > 20000, `the random layouts made ${barriers} barriers and ${landings} landings`);
    assert.equal(layouts, 3000);
}

console.log('edges ok');
