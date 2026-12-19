// The right size on every screen (R8-07; modules/desks/sizeslogic.js of Amethystora UI), checked under node by 20-tests.sh:
// what Mutter's display configuration is made into, which scale a screen is offered, how a layout is changed to hold it (the
// same checks Mutter makes, so that a change is never sent that would be refused), what the account's file may hold, and
// what a burst of changes calls for. The screens are this machine's own (a laptop panel, two identical LG monitors that share
// a serial, two Samsung monitors), read from `work/spikes.md`.
//   node build_files/shared/test-screen-sizes.mjs

import {strict as assert} from 'node:assert';
import {createHash} from 'node:crypto';

import {APPLY_MOST, MAX_SCREENS, MIN_LOGICAL_WIDTH, SETTLE_MS, classify, decide, hasCea, hasSize, carryKeys, hasSerial, keyScreens, mayApply, nearest,
    parseKnown, planScales, readOutputs, readState, remember, same, sameMonitor, screenKey, serializeKnown, signature, step, suggest, supports} from
    '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules/desks/sizeslogic.js';

const hash = text => createHash('sha256').update(text).digest('hex');
const FRACTIONAL = [1, 1.25, 1.5, 1.75, 2, 2.25, 2.5, 2.75, 3];
const WHOLE = [1, 2];

// ---- A state as GetCurrentState gives it, once unpacked ----
const mode = (id, width, height, supported, preferred, current = true) =>
    [id, width, height, 60, preferred, supported, current ? {'is-current': true} : {}];
const monitor = (connector, vendor, product, serial, modes, props = {}) => [[connector, vendor, product, serial], modes, props];
const logical = (x, y, scale, connector, primary = false, transform = 0, ...more) =>
    [x, y, scale, transform, primary, [connector, ...more].map(c => [c, '', '', '']), {}];

function machine(scales = FRACTIONAL, layoutProps = {'layout-mode': 1, 'supports-changing-layout-mode': true}) {
    return [7, [
        monitor('eDP-1', 'BOE', '0x0998', '0x00000000', [mode('2880x1800@120', 2880, 1800, [1, 2], 2)], {'is-builtin': true, 'width-mm': 340, 'height-mm': 190}),
        monitor('HDMI-1', 'GSM', 'LG FHD', '0x01010101', [mode('1920x1080@60', 1920, 1080, scales, 1)], {'width-mm': 480, 'height-mm': 270}),
        monitor('DP-3', 'GSM', 'LG FHD', '0x01010101', [mode('1920x1080@60', 1920, 1080, scales, 1)], {'is-underscanning': false, 'color-mode': 0}),
        monitor('DP-4', 'SAM', 'Odyssey G5', 'HNAYC00148', [mode('2560x1440@144', 2560, 1440, scales, 1)]),
    ], [
        logical(0, 0, 2, 'eDP-1', true),
        logical(1440, 0, 1, 'HDMI-1'),
        logical(3360, 0, 1, 'DP-3'),
        logical(5280, 0, 1, 'DP-4'),
    ], layoutProps];
}

// ---- readState ----
const state = readState(machine());
assert.equal(state.serial, 7);
assert.equal(state.monitors.size, 4);
assert.equal(state.logicals.length, 4);
assert.equal(state.layoutMode, 1);
assert.equal(state.canChangeLayoutMode, true);
assert.equal(state.monitors.get('eDP-1').builtin, true);
assert.equal(state.monitors.get('HDMI-1').current.width, 1920);
assert.deepEqual(state.monitors.get('HDMI-1').current.supported, FRACTIONAL);
for (const wrong of [null, [], [1, 2, 3], 'x', [1, {}, [], {}], [1, [], 'no', {}], [NaN, [], [], {}]])
    assert.equal(readState(wrong), null, `a state of no shape: ${JSON.stringify(wrong)}`);
// A logical monitor over a monitor that has no current mode, or is unknown, is no state
{
    const broken = machine();
    broken[1][1][1][0][6] = {};
    assert.equal(readState(broken), null, 'no current mode');
    const unknown = machine();
    unknown[2][1][5] = [['NOPE-9', '', '', '']];
    assert.equal(readState(unknown), null, 'a connector that is not a monitor');
}
// Control characters of a name never get through, and a name is cut
{
    const named = machine();
    named[1][1][0][0] = 'HDMI-1\u0007\u202e';
    assert.equal([...readState(named).monitors.keys()].includes('HDMI-1'), true);
    named[1][1][0][1] = 'x'.repeat(500);
    assert.equal(readState(named).monitors.get('HDMI-1\u0007\u202e'.replace(/[\u0007\u202e]/g, '')).vendor.length, 64);
}
// A list of monitors and modes is cut, never walked in full
{
    const huge = machine();
    huge[1][1][1] = Array.from({length: 5000}, (unused, i) => mode(`m${i}`, 640 + i, 480, [1], 1, i === 0));
    assert.ok(readState(huge).monitors.get('HDMI-1').modes.length <= 1024);
}

// ---- Which scale a screen is offered ----
assert.equal(hasSize(480, 270), true, '480 by 270 millimetres is a glass, not a ratio');
assert.equal(hasSize(16, 9), false);
assert.equal(hasSize(160, 90), false);
assert.equal(hasSize(1600, 1000), false);
assert.equal(hasSize(0, 270), false);
assert.equal(hasSize(597, 336), true);

const laptop = classify({builtin: true, widthMm: 340, heightMm: 190, modeWidth: 2880});
assert.equal(laptop.kind, 'laptop');
const m27 = classify({builtin: false, widthMm: 597, heightMm: 336, modeWidth: 3840});
assert.equal(m27.kind, 'monitor');
assert.equal(m27.inches, 27);
const m24 = classify({builtin: false, widthMm: 531, heightMm: 299, modeWidth: 1920});
assert.equal(m24.kind, 'monitor');
const tv55 = classify({builtin: false, widthMm: 1210, heightMm: 680, modeWidth: 3840});
assert.equal(tv55.kind, 'tv');
assert.equal(tv55.inches, 55);
// No size: a ratio or a zero. HDMI with a CEA block is a television; anything else a monitor
assert.equal(classify({builtin: false, widthMm: 16, heightMm: 9, connectorType: 'HDMI-A', cea: true, modeWidth: 3840}).kind, 'tv');
assert.equal(classify({builtin: false, widthMm: 0, heightMm: 0, connectorType: 'DP', cea: true, modeWidth: 3840}).kind, 'monitor');
assert.equal(classify({builtin: false, widthMm: 0, heightMm: 0, connectorType: 'HDMI-A', cea: false, modeWidth: 3840}).kind, 'monitor');
assert.equal(classify({builtin: false, widthMm: 0, heightMm: 0, connectorType: 'HDMI-A', cea: true, modeWidth: 3840}).dpi, null);

const wide = (width, scales, preferred = 1) => ({width, supported: scales, preferred});
// A 27-inch 4K monitor: 1.75 where fractions exist, 2 where they do not (the nearest by ratio)
assert.equal(suggest(wide(3840, FRACTIONAL), m27), 1.75);
assert.equal(suggest(wide(3840, WHOLE), m27), 2);
// A 24-inch 1080p monitor stays at 1; a density under 96 never goes below 1
assert.equal(suggest(wide(1920, FRACTIONAL), m24), 1);
// A 55-inch television is read from across the room
assert.equal(suggest(wide(3840, FRACTIONAL), tv55), 1.75);
assert.equal(suggest(wide(3840, WHOLE), tv55), 2);
// The laptop takes Mutter's own preferred scale
assert.equal(suggest(wide(2880, [1, 2], 2), laptop), 2);
assert.equal(suggest(wide(2880, FRACTIONAL, 2.25), laptop), 2.25);
// No size: Mutter's own, even for a television
assert.equal(suggest(wide(3840, FRACTIONAL, 2), {kind: 'tv', dpi: null}), 2);
// Nothing offered when the mode supports nothing
assert.equal(suggest(wide(1920, []), m24), null);
assert.equal(suggest(null, m24), null);
// Never a scale that leaves the logical width under the least, while another does not
assert.equal(nearest([1, 3], 3, 2560), 1);
assert.equal(nearest([3], 3, 2560), 3, 'but when all do, the nearest of all');
assert.ok(3840 / suggest(wide(3840, FRACTIONAL), {kind: 'tv', dpi: 300}) >= MIN_LOGICAL_WIDTH);
// A tie is the smaller scale (the larger picture)
assert.equal(nearest([1, 4], 2, 8000), 1);

// Smaller and Larger: the next scale of the mode, none past the ends, and not so large that the width is too small
{
    const m = wide(3840, FRACTIONAL);
    assert.equal(step(m, 1.75, 1), 2);
    assert.equal(step(m, 1.75, -1), 1.5);
    assert.equal(step(m, 1, -1), null);
    assert.equal(step(m, 3, 1), null);
    assert.equal(step(wide(2560, [1, 2, 3]), 2, 1), null, '2560 over 3 is under the least');
    // A current scale that is not on the list takes the nearest
    assert.equal(step(m, 1.8, 1), 2);
    assert.equal(step(m, 1.8, -1), 1.5);
}

// ---- EDID and GetResources ----
const edid = (blocks, tags = []) => {
    const bytes = new Uint8Array(128 * (1 + blocks));
    bytes[126] = blocks;
    tags.forEach((tag, i) => { bytes[128 * (i + 1)] = tag; });
    return bytes;
};
assert.equal(hasCea(edid(1, [0x02])), true);
assert.equal(hasCea(edid(2, [0x70, 0x02])), true);
assert.equal(hasCea(edid(1, [0x70])), false);
assert.equal(hasCea(edid(0)), false);
assert.equal(hasCea(new Uint8Array(100)), false);
assert.equal(hasCea(null), false);
assert.equal(hasCea(undefined), false);
// A count that lies (255 blocks over 256 bytes) reads no further than the bytes
{
    const liar = new Uint8Array(256);
    liar[126] = 255;
    assert.equal(hasCea(liar), false);
}
const outputs = [
    [1, 1, 1, [], 'HDMI-1', [], [], {'width-mm': 480, 'height-mm': 270, 'connector-type': 'HDMI-A', edid: edid(1, [0x02])}],
    [2, 1, 2, [], 'eDP-1', [], [], {'width-mm': 340, 'height-mm': 190, 'connector-type': 'eDP'}],
    'junk', [1, 2], [3, 3, 3, [], 7, [], [], {}],
];
const sizes = readOutputs(outputs);
assert.equal(sizes.size, 2);
assert.deepEqual(sizes.get('HDMI-1'), {widthMm: 480, heightMm: 270, connectorType: 'HDMI-A', cea: true});
assert.equal(sizes.get('eDP-1').cea, false);
assert.equal(readOutputs(null).size, 0);
assert.equal(readOutputs('x').size, 0);

// ---- Keys and signatures ----
const lg1 = screenKey({connector: 'HDMI-1', vendor: 'GSM', product: 'LG FHD', serial: '0x01010101'}, hash);
const lg2 = screenKey({connector: 'DP-3', vendor: 'GSM', product: 'LG FHD', serial: '0x01010101'}, hash);
assert.notEqual(lg1, lg2, 'two monitors that share a serial are two screens');
assert.match(lg1, /^[0-9a-f]{12}$/);
assert.equal(lg1, screenKey({connector: 'HDMI-1', vendor: 'GSM', product: 'LG FHD', serial: '0x01010101'}, hash));
// The laptop's panel has no serial: the connector tells it apart, and nothing else of it changes the key
assert.notEqual(screenKey({connector: 'eDP-1', vendor: 'BOE', product: '0x0998', serial: '0x00000000'}, hash),
    screenKey({connector: 'eDP-2', vendor: 'BOE', product: '0x0998', serial: '0x00000000'}, hash));
// A serial of its own is the screen, on whatever connector a dock gives it today
const odyssey = connector => screenKey({connector, vendor: 'SAM', product: 'Odyssey G5', serial: 'HNAYC00148'}, hash);
assert.equal(odyssey('DP-4'), odyssey('DP-9'), 'the same monitor on another connector is the same screen');
assert.notEqual(odyssey('DP-4'), screenKey({connector: 'DP-4', vendor: 'SAM', product: 'Odyssey G5', serial: 'HNAY301400'}, hash),
    'two of one model with their own serials are two screens');
for (const none of ['', 'unknown', '0x00', '0x00000000', '00000000', '0x01010101', '0101', 'FFFFFFFF', null, undefined])
    assert.equal(hasSerial(none), false, `no serial: ${none}`);
for (const some of ['HNAYC00148', '0x0A1B2C3D', 'ABC123', '0x00012345', '1234'])
    assert.equal(hasSerial(some), true, `a serial: ${some}`);
// A counter as a serial is no serial; two identical monitors whose serial looks like their own are told apart by connector, and only they
for (const counter of ['0x00000001', '0x00000002', '07', 'a'])
    assert.equal(hasSerial(counter), false, `a counter: ${counter}`);
{
    const lg = connector => ({connector, vendor: 'GSM', product: 'LG FHD', serial: 'ABCD1234'});
    const twin = connector => ({connector, vendor: 'GSM', product: 'LG FHD', serial: '0x00000001'});
    const odysseyOn = connector => ({connector, vendor: 'SAM', product: 'Odyssey G5', serial: 'HNAYC00148'});
    const [a, b, c] = keyScreens([twin('DP-1'), twin('DP-2'), odysseyOn('DP-3')], hash);
    assert.notEqual(a, b, 'two identical monitors with one serial are two screens');
    assert.equal(c, screenKey(odysseyOn('DP-3'), hash), 'a screen that is alone in its key keeps it');
    // Two with the same serial that looks like a serial: the connector is added to both
    const [d, e] = keyScreens([lg('DP-1'), lg('DP-2')], hash);
    assert.notEqual(d, e);
    // One of them alone keeps the key without a connector (and is asked again when its twin comes: a limit, said in the spec)
    assert.equal(keyScreens([lg('DP-1')], hash)[0], screenKey(lg('DP-1'), hash));
    assert.deepEqual(keyScreens([], hash), []);
}
assert.notEqual(screenKey({connector: 'HDMI-1', vendor: 'GSM', product: 'LG FHD', serial: ''}, hash),
    screenKey({connector: 'HDMI-2', vendor: 'GSM', product: 'LG FHD', serial: ''}, hash));
assert.notEqual(screenKey({connector: 'eDP-1', vendor: 'BOE', product: '0x0998', serial: '0x00000000'}, hash),
    screenKey({connector: 'eDP-1', vendor: 'BOE', product: '0x0999', serial: '0x00000000'}, hash));
assert.ok(!lg1.includes('0101'), 'the file holds a hash, not the serial');
assert.equal(signature([{key: 'b', scale: 1}, {key: 'a', scale: 2}]), signature([{key: 'a', scale: 2}, {key: 'b', scale: 1}]),
    'the order of the screens is no change');
assert.notEqual(signature([{key: 'a', scale: 2}]), signature([{key: 'a', scale: 1.75}]));
assert.notEqual(signature([{key: 'a', scale: 2}]), signature([{key: 'a', scale: 2}, {key: 'b', scale: 1}]));
assert.notEqual(signature([{key: 'a', scale: 2, index: 0}]), signature([{key: 'a', scale: 2, index: 1}]), 'a screen that moved in the list is a change');
assert.equal(SETTLE_MS, 400);

// ---- What a layout can take ----
const plan = (scales, rawState = machine()) => planScales(readState(rawState), new Map(Object.entries(scales)));
{
    // The second monitor to 1.5: it is 1280 wide now, so the two to its right move 640 left
    const p = plan({'HDMI-1': 1.5});
    assert.equal(p.method, 1, 'only ever the temporary one');
    assert.equal(p.serial, 7);
    assert.deepEqual(p.logicals.map(l => [l.x, l.y, l.scale]), [[0, 0, 2], [1440, 0, 1.5], [2720, 0, 1], [4640, 0, 1]]);
    assert.deepEqual(p.logicals.map(l => l.primary), [true, false, false, false]);
    assert.deepEqual(p.logicals[1].monitors, [{connector: 'HDMI-1', mode: '1920x1080@60', props: {}}]);
    assert.deepEqual(p.props, {layoutMode: 1});
    // Larger: the ones on the right move right
    const q = plan({'HDMI-1': 1});
    assert.equal(q.logicals[1].scale, 1);
    const r = plan({'DP-3': 1.25});
    assert.deepEqual(r.logicals.map(l => l.x), [0, 1440, 3360, 3360 + 1536]);
    // The laptop panel shrinks: the rest follow it
    const s = plan({'eDP-1': 1});
    assert.deepEqual(s.logicals.map(l => l.x), [0, 2880, 4800, 6720]);
    // Two at once, one after the other
    const t = plan({'HDMI-1': 1.5, 'DP-4': 1.25});
    assert.deepEqual(t.logicals.map(l => [l.x, l.scale]), [[0, 2], [1440, 1.5], [2720, 1], [4640, 1.25]]);
    // Nothing changes when the scale is already so
    const same = plan({'HDMI-1': 1});
    assert.deepEqual(same.logicals.map(l => l.x), [0, 1440, 3360, 5280]);
}
// A scale the mode does not support, a connector that is not there, a state that insists on one scale, nothing asked
assert.equal(plan({'HDMI-1': 1.33}), null);
assert.equal(plan({'HDMI-1': 3}, machine(WHOLE)), null);
assert.equal(plan({'NOPE-1': 2}), null);
assert.equal(plan({'HDMI-1': 2}, machine(FRACTIONAL, {'layout-mode': 1, 'global-scale-required': true})), null);
assert.equal(planScales(readState(machine()), new Map()), null);
assert.equal(planScales(null, new Map([['HDMI-1', 2]])), null);
// A scale that does not divide the mode (a logical size that is no whole number) is refused as Mutter would
assert.notEqual(plan({'DP-3': 1.5}), null, '1920 and 1080 over 1.5 are whole');
assert.equal(plan({'DP-3': 1.75}), null, '1920 over 1.75 is not whole, so Mutter would refuse it: it is not sent');
// Layouts that cannot be kept are not sent: B below-right of A, whose neighbour D then overlaps
{
    const grid = [1, [
        monitor('A', 'v', 'p', 'a', [mode('m', 1920, 1080, FRACTIONAL, 1)]), monitor('B', 'v', 'p', 'b', [mode('m', 1920, 1080, FRACTIONAL, 1)]),
        monitor('C', 'v', 'p', 'c', [mode('m', 1920, 1080, FRACTIONAL, 1)]), monitor('D', 'v', 'p', 'd', [mode('m', 1920, 1080, FRACTIONAL, 1)]),
    ], [logical(0, 0, 1, 'A', true), logical(1920, 0, 1, 'B'), logical(0, 1080, 1, 'C'), logical(1920, 1080, 1, 'D')], {}];
    assert.equal(plan({A: 1.5}, grid), null, 'a grid cannot follow one monitor shrinking');
}
// A monitor below: it moves up with the change of height
{
    const stack = [1, [
        monitor('A', 'v', 'p', 'a', [mode('m', 1920, 1080, FRACTIONAL, 1)]), monitor('B', 'v', 'p', 'b', [mode('m', 1920, 1080, FRACTIONAL, 1)]),
    ], [logical(0, 0, 1, 'A', true), logical(0, 1080, 1, 'B')], {}];
    const p = plan({A: 1.5}, stack);
    assert.deepEqual(p.logicals.map(l => [l.x, l.y]), [[0, 0], [0, 720]]);
    assert.deepEqual(p.props, {}, 'a layout mode that cannot be changed is not sent');
}
// A rotated screen: its width is its mode's height
{
    const turned = [1, [
        monitor('A', 'v', 'p', 'a', [mode('m', 2560, 1440, FRACTIONAL, 1)]), monitor('B', 'v', 'p', 'b', [mode('m', 1920, 1080, FRACTIONAL, 1)]),
    ], [logical(0, 0, 1, 'A', true, 1), logical(1440, 0, 1, 'B')], {'layout-mode': 1}];
    const p = plan({A: 2}, turned);
    assert.deepEqual(p.logicals.map(l => l.x), [0, 720]);
}
// In the layout mode where a logical monitor is its mode's size, nothing else moves
{
    const physical = machine(FRACTIONAL, {'layout-mode': 2, 'supports-changing-layout-mode': true});
    [1, 2, 3].forEach((at, i) => { physical[2][at][0] = [2880, 4800, 6720][i]; });
    const p = plan({'HDMI-1': 1.5}, physical);
    assert.deepEqual(p.logicals.map(l => l.x), [0, 2880, 4800, 6720]);
    assert.deepEqual(p.props, {layoutMode: 2});
}
// What a monitor has set is kept (underscanning, colour mode, range)
{
    const set = machine();
    set[1][1][2] = {'is-underscanning': true, 'color-mode': 1, 'rgb-range': 2};
    const p = plan({'HDMI-1': 1.5}, set);
    assert.deepEqual(p.logicals[1].monitors[0].props, {underscanning: true, colorMode: 1, rgbRange: 2});
}
// Mutter's scales are doubles of single precision, the file keeps four digits: they are the same size, and the one sent is Mutter's own
{
    const third = 1.3333333730697632;
    assert.equal(same(third, 1.3333), true);
    assert.equal(same(1.5, 1.25), false);
    assert.equal(same(1, 1.0004), true);
    const fine = [1, [monitor('A', 'v', 'p', 'a', [mode('m', 2880, 1620, [1, third, 1.5], 1)]),
        monitor('B', 'v', 'p', 'b', [mode('m', 1920, 1080, FRACTIONAL, 1)])],
    [logical(0, 0, 1, 'A', true), logical(2880, 0, 1, 'B')], {}];
    const p = plan({A: 1.3333}, fine);
    assert.equal(p.logicals[0].scale, third, 'the scale sent is the mode\'s own');
    assert.deepEqual(p.logicals.map(l => l.x), [0, 2160]);
    assert.equal(plan({A: third}, fine).logicals[0].scale, third);
    assert.equal(plan({A: 1.0004}, fine).logicals[1].x, 2880, 'a scale that is the one it has changes nothing');
}
// A monitor for lease (a headset) is not in any logical monitor: any apply would take its lease away, so none is made
{
    const leased = machine();
    leased[1].push(monitor('DP-9', 'VR', 'Headset', 'x1', [mode('m', 2160, 1200, [1], 1)], {'is-for-lease': true}));
    assert.equal(readState(leased).monitors.get('DP-9').forLease, true);
    assert.equal(plan({'HDMI-1': 1.5}, leased), null);
}
// supports() and sameMonitor(): the scale is one the mode has; the connector is the monitor it was
{
    const st = readState(machine());
    assert.equal(supports(st, 'HDMI-1', 1.5), true);
    assert.equal(supports(st, 'HDMI-1', 1.3333), false);
    assert.equal(supports(st, 'NOPE-1', 1), false);
    assert.equal(supports(null, 'HDMI-1', 1), false);
    assert.equal(sameMonitor(st, 'HDMI-1', {vendor: 'GSM', product: 'LG FHD', serial: '0x01010101'}), true);
    assert.equal(sameMonitor(st, 'HDMI-1', {vendor: 'SAM', product: 'Odyssey G5', serial: 'HNAYC00148'}), false, 'another monitor is on that connector now');
    assert.equal(sameMonitor(st, 'DP-9', {vendor: 'GSM', product: 'LG FHD', serial: '0x01010101'}), false);
}
// A monitor with no EDID has no maker, model or serial: the shell says nothing, GetCurrentState says "unknown", and it is the same monitor
{
    const noEdid = machine();
    noEdid[1][1][0] = ['HDMI-1', 'unknown', 'unknown', 'unknown'];
    const st = readState(noEdid);
    for (const ident of [{vendor: null, product: null, serial: null}, {vendor: '', product: '', serial: ''},
        {vendor: undefined, product: 'unknown', serial: 'unknown'}, {vendor: 'unknown', product: 'unknown', serial: 'unknown'}])
        assert.equal(sameMonitor(st, 'HDMI-1', ident), true, `no EDID: ${JSON.stringify(ident)}`);
    assert.equal(sameMonitor(st, 'HDMI-1', {vendor: 'GSM', product: null, serial: null}), false);
}
// A twin that comes changes the first monitor's key: what was kept under its old key goes with it, and nothing else is touched
{
    const known = parseKnown('');
    const lg = {vendor: 'GSM', product: 'LG FHD', serial: 'ABCD1234'};
    const alone = keyScreens([{connector: 'DP-1', ...lg}], hash)[0];
    remember(known, alone, 1.5, 20000);
    const both = keyScreens([{connector: 'DP-1', ...lg}, {connector: 'DP-2', ...lg}], hash);
    assert.notEqual(both[0], alone);
    const screens = both.map((key, i) => ({key, base: alone}));
    assert.equal(carryKeys(screens, known, 20001), true);
    assert.equal(known.screens[both[0]].scale, 1.5);
    assert.equal(known.screens[both[1]].scale, 1.5);
    assert.equal(carryKeys(screens, known, 20001), false, 'once');
    assert.equal(carryKeys([{key: alone, base: alone}], known, 20001), false, 'a screen whose key did not change carries nothing');
    const none = parseKnown('');
    assert.equal(carryKeys(screens, none, 20001), false, 'nothing kept, nothing carried');
}
// A mirrored pair takes the scale together
{
    const mirrored = [1, [
        monitor('A', 'v', 'p', 'a', [mode('m', 1920, 1080, FRACTIONAL, 1)]), monitor('B', 'v', 'p', 'b', [mode('m', 1920, 1080, [1, 1.5], 1)]),
    ], [[0, 0, 1, 0, true, [['A', '', '', ''], ['B', '', '', '']], {}]], {}];
    assert.equal(plan({A: 1.5}, mirrored).logicals[0].monitors.length, 2);
    assert.equal(plan({A: 1.25}, mirrored), null, 'a scale the other of the pair cannot take');
}

// ---- What the file may hold ----
{
    const known = parseKnown(JSON.stringify({version: 1, screens: {
        '0123456789ab': {scale: 1.75, seen: 20000},
        'zzzzzzzzzzzz': {scale: 1, seen: 1},
        '0123456789ac': {scale: 99, seen: 1},
        '0123456789ad': {scale: 1, seen: -1},
        '0123456789ae': {scale: 'big', seen: 1},
        '0123456789af': {scale: 1.5, seen: 1.5},
        '__proto__': {scale: 1, seen: 1},
    }}));
    assert.deepEqual(Object.keys(known.screens), ['0123456789ab']);
    assert.equal(known.readOnly, false);
    assert.equal(Object.getPrototypeOf(known.screens), null, 'no prototype to pollute');
}
for (const bad of ['', 'not json', '[]', 'null', '7', '{"screens":[]}', '{"screens":"x"}', '{"version":1}'])
    assert.deepEqual(Object.keys(parseKnown(bad).screens), [], `a file that is not this one's: ${bad}`);
assert.equal(parseKnown('{"version":2,"screens":{}}').readOnly, true, 'a newer file is never written over');
{
    const many = {};
    for (let i = 0; i < 500; i++)
        many[i.toString(16).padStart(12, '0')] = {scale: 1, seen: i};
    assert.equal(Object.keys(parseKnown(JSON.stringify({version: 1, screens: many})).screens).length, MAX_SCREENS);
}
{
    const known = parseKnown('');
    assert.equal(remember(known, 'aaaaaaaaaaaa', 1.75, 20000), true);
    assert.equal(remember(known, 'aaaaaaaaaaaa', 1.75, 20003), false, 'the same, seen again within the week: no write');
    assert.equal(remember(known, 'aaaaaaaaaaaa', 1.75, 20009), true, 'the same, a week on: the day is refreshed');
    assert.equal(remember(known, 'aaaaaaaaaaaa', 2, 20009), true);
    assert.equal(known.screens.aaaaaaaaaaaa.scale, 2);
    for (let i = 0; i < MAX_SCREENS + 10; i++)
        remember(known, i.toString(16).padStart(12, '0'), 1, 100 + i);
    assert.equal(Object.keys(known.screens).length, MAX_SCREENS);
    assert.ok(known.screens.aaaaaaaaaaaa === undefined || known.screens.aaaaaaaaaaaa.seen >= 20009);
    const text = serializeKnown(known);
    assert.deepEqual(parseKnown(text).screens, known.screens, 'what is written is read back');
    assert.ok(!/serial|connector|HDMI|DP-/.test(text), 'no name of a screen in the file');
    assert.equal(JSON.parse(text).version, 1);
}

// ---- What a settled layout calls for ----
{
    const known = parseKnown(JSON.stringify({version: 1, screens: {aaaaaaaaaaaa: {scale: 1.75, seen: 1}, bbbbbbbbbbbb: {scale: 2, seen: 1}}}));
    const screens = [{key: 'aaaaaaaaaaaa', scale: 1}, {key: 'bbbbbbbbbbbb', scale: 2}, {key: 'cccccccccccc', scale: 1}];
    // The shell has just started: new screens are learned as they are, a known one is brought back to its size
    let d = decide({screens, previous: null, known, expected: new Map()});
    assert.deepEqual(d.apply, [['aaaaaaaaaaaa', 1.75]]);
    assert.deepEqual(d.learn.map(([key]) => key), ['bbbbbbbbbbbb', 'cccccccccccc']);
    assert.deepEqual(d.ask, [], 'nothing is asked of what was there at the start');
    // A screen plugged in later that was never seen is asked about; one that was seen comes back as remembered
    d = decide({screens, previous: new Set(['bbbbbbbbbbbb']), known, expected: new Map()});
    assert.deepEqual(d.apply, [['aaaaaaaaaaaa', 1.75]]);
    assert.deepEqual(d.ask.map(s => s.key), ['cccccccccccc']);
    // A screen that stayed, whose scale the person changed: theirs is kept, nothing is applied over it
    d = decide({screens, previous: new Set(['aaaaaaaaaaaa', 'bbbbbbbbbbbb', 'cccccccccccc']), known, expected: new Map(), personal: true});
    assert.deepEqual(d.apply, []);
    assert.deepEqual(d.learn.map(([key, scale]) => `${key}:${scale}`), ['aaaaaaaaaaaa:1', 'bbbbbbbbbbbb:2']);
    assert.deepEqual(d.ask.map(s => s.key), ['cccccccccccc'], 'a screen the last layout had but nobody wrote down is asked about once');
    // A change that nobody asked for (Mutter put a stored layout back after a lid or a dock) is not learned: the kept scale is put back
    // (and a person's own temporary change, gdctl without -P, is theirs: also neither learned nor put back while the screen stays)
    d = decide({screens, previous: new Set(['aaaaaaaaaaaa', 'bbbbbbbbbbbb']), known, expected: new Map(), personal: false});
    assert.deepEqual(d.apply, [], 'a screen that stayed is not put back over a temporary change');
    assert.ok(!d.learn.some(([key]) => key === 'aaaaaaaaaaaa'), 'and a transient is never learned');
    // The same screen when it appears again is put back
    d = decide({screens, previous: new Set(['bbbbbbbbbbbb']), known, expected: new Map(), personal: false});
    assert.deepEqual(d.apply, [['aaaaaaaaaaaa', 1.75]]);
    // A person's change (a confirmation was asked) is learned and nothing is applied over it
    d = decide({screens, previous: new Set(['aaaaaaaaaaaa', 'bbbbbbbbbbbb']), known, expected: new Map(), personal: true});
    assert.deepEqual(d.apply, []);
    assert.deepEqual(d.learn.map(([key, scale]) => `${key}:${scale}`), ['aaaaaaaaaaaa:1', 'bbbbbbbbbbbb:2']);
    // What this module just set is not the person's change
    const expected = new Map([['aaaaaaaaaaaa', 1]]);
    d = decide({screens, previous: new Set(['aaaaaaaaaaaa']), known, expected});
    assert.deepEqual(d.apply, []);
    assert.equal(expected.size, 0, 'an expected scale is used up once it is met');
    // A burst that leaves the layout as it was is no change
    const sig = signature(screens);
    assert.equal(sig, signature([...screens].reverse()));
}

// ---- A loop is stopped ----
{
    const times = [];
    for (let i = 0; i < APPLY_MOST; i++) {
        assert.equal(mayApply(times, 100 + i), true);
        times.push(100 + i);
    }
    assert.equal(mayApply(times, 110), false, 'a fourth in a minute is not made');
    assert.equal(mayApply(times, 161), true, 'a minute later it is');
    assert.equal(times.length, 1, "the two that are a minute old are dropped");
}

// ---- Cost: a burst of changes is one signature compare, and a plan over four screens is quick ----
{
    const screens = Array.from({length: 4}, (unused, i) => ({key: `${i}`.padStart(12, '0'), scale: 1}));
    const t = process.hrtime.bigint();
    let same = 0;
    const last = signature(screens);
    for (let i = 0; i < 20000; i++)
        same += signature(screens) === last ? 1 : 0;
    const ms = Number(process.hrtime.bigint() - t) / 1e6;
    assert.equal(same, 20000);
    assert.ok(ms < 1000, `20000 signatures took ${ms} ms`);
    const t2 = process.hrtime.bigint();
    for (let i = 0; i < 2000; i++)
        plan({'HDMI-1': 1.5});
    assert.ok(Number(process.hrtime.bigint() - t2) / 1e6 < 1000, 'a plan is quick');
}

console.log('test-screen-sizes: ok');
