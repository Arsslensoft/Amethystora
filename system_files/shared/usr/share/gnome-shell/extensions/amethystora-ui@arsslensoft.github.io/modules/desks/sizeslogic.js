// The right size on every screen (R8-07), the part that needs no GNOME: what Mutter's display configuration says made into
// numbers and decisions, so that build_files/shared/test-screen-sizes.mjs runs the same code under node. sizes.js is the
// part that listens, asks and shows; sizesdbus.js is the part that talks to Mutter.
//
// Nothing here reads a file or a bus: every function takes what it needs and gives back a value. What comes from Mutter
// is trusted for its shape no further than it needs (a wrong shape is null, never a throw), and what comes from the
// account's own file is cleaned to the shape it is written in.

export const VERSION = 1;
// The screens remembered, newest seen first kept
export const MAX_SCREENS = 64;
// A layout is looked at this long after the last of a burst of changes (a dock sends several, some of them for nothing)
export const SETTLE_MS = 400;
// A scale that leaves the logical width under this is never offered
export const MIN_LOGICAL_WIDTH = 1024;
// Applies of a scale in this many seconds, at most: a program that undoes ours would otherwise be answered for ever
export const APPLY_WINDOW_S = 60;
export const APPLY_MOST = 3;
// A screen of more than this many inches is taken for a television
export const TV_INCHES = 34;
// A television is read from further away than a desk: its text is made this much larger than its density asks
export const TV_FACTOR = 2;
// A screen's day is refreshed in the file only when it is this many days old
const STALE_DAYS = 7;
// What Mutter's lists are cut at, so that a broken answer is not walked for ever
const MOST_MONITORS = 32;
const MOST_MODES = 1024;
const MOST_SCALES = 64;

// Two scales that differ by less than this are one: Mutter's are doubles of a single precision (1.3333333730697632), the file keeps four
// digits, and no two sizes Mutter offers are this close
const SAME = 1e-3;
export const same = (a, b) => Math.abs(a - b) < SAME;

const KEY = /^[0-9a-f]{12}$/;
const HAS_CONTROL = /[\p{Cc}\p{Cf}]/gu;
const text = value => String(value ?? '').replace(HAS_CONTROL, '').slice(0, 64);

// A serial number that says nothing: none, Mutter's "unknown", one digit over and over ("0x00000000" is a laptop panel's), a
// short run of 01 ("0x01010101" is what two identical LG monitors here both give), or a number of one or two hex digits
// ("0x00000001": a counter, not a serial)
const NO_SERIAL = /^(?:0x)?(?:(.)\1*|(?:01)+|0*[0-9a-f]{1,2})$/i;
export function hasSerial(serial) {
    const text_ = text(serial).trim();
    return text_ !== '' && text_.toLowerCase() !== 'unknown' && !NO_SERIAL.test(text_);
}

// What a screen is known by, as a short hash that the file holds in place of the words: its maker, model and serial number, and
// its connector too when the serial says nothing (two identical monitors can share one and a laptop's panel has none: the
// serial alone is no key, as work/spikes.md found). With a serial of its own the connector is left out, so that a screen that
// a dock names differently at each plug is still the same screen. hash(text) answers a hex string; the module gives it GLib's
// SHA-256.
export function screenKey({connector, vendor, product, serial}, hash, withConnector = false) {
    const where = withConnector || !hasSerial(serial) ? text(connector) : '';
    return hash(`amethystora-screen\n${where}|${text(vendor)}|${text(product)}|${text(serial)}`).slice(0, 12);
}

// The keys of a list of screens ([{connector, vendor, product, serial}]): each screen's own, and the connector added to the key of
// every screen whose key another connected screen has too (two identical monitors whose serial looks like one of their own)
export function keyScreens(parts, hash) {
    const keys = parts.map(part => screenKey(part, hash));
    const count = new Map();
    for (const key of keys)
        count.set(key, (count.get(key) ?? 0) + 1);
    return keys.map((key, i) => (count.get(key) > 1 ? screenKey(parts[i], hash, true) : key));
}

// A screen whose key gained its connector because a twin came (key !== base, base being the key it had alone) keeps what was kept
// under the old key, so that it is not asked about again for being there already. screens: [{key, base}]; true when the file
// would change
export function carryKeys(screens, known, day) {
    let changed = false;
    for (const screen of screens) {
        const had = screen.base !== screen.key ? known.screens[screen.base] : null;
        if (had && !known.screens[screen.key])
            changed = remember(known, screen.key, had.scale, day) || changed;
    }
    return changed;
}

// The layout as it is, in one string, of the screens that count (real and on) by their key and scale: a burst of changes that
// leaves it as it was is no change (where a screen is in the shell's list of monitors is part of it: a card goes to its index).
// entries: [{key, scale, index}]
export function signature(entries) {
    const parts = entries.map(entry => `${entry.key}@${Math.round(entry.scale * 1000)}#${entry.index ?? ''}`);
    parts.sort();
    return parts.join(' ');
}

// ---- What Mutter says ----

const num = value => (typeof value === 'number' && Number.isFinite(value) ? value : null);

// GetCurrentState as unpacked from its variant ([serial, monitors, logicalMonitors, properties]) into what is used of it,
// or null when it is not that shape. monitors: connector -> {vendor, product, serial, modes, current, props, builtin};
// logicals: [{x, y, scale, transform, primary, connectors}]
export function readState(raw) {
    if (!Array.isArray(raw) || raw.length < 4 || num(raw[0]) === null || !Array.isArray(raw[1]) || !Array.isArray(raw[2]))
        return null;
    const monitors = new Map();
    for (const monitor of raw[1].slice(0, MOST_MONITORS)) {
        if (!Array.isArray(monitor) || !Array.isArray(monitor[0]) || !Array.isArray(monitor[1]))
            return null;
        const [connector, vendor, product, serial] = monitor[0].map(text);
        const props = monitor[2] && typeof monitor[2] === 'object' ? monitor[2] : {};
        const modes = [];
        let current = null;
        for (const mode of monitor[1].slice(0, MOST_MODES)) {
            if (!Array.isArray(mode) || typeof mode[0] !== 'string' || num(mode[1]) === null || num(mode[2]) === null)
                continue;
            const flags = mode[6] && typeof mode[6] === 'object' ? mode[6] : {};
            const supported = (Array.isArray(mode[5]) ? mode[5] : []).slice(0, MOST_SCALES).filter(s => num(s) !== null && s > 0);
            supported.sort((a, b) => a - b);
            const entry = {id: mode[0], width: mode[1], height: mode[2], preferred: num(mode[4]) ?? 1, supported};
            modes.push(entry);
            if (flags['is-current'] === true)
                current = entry;
        }
        monitors.set(connector, {
            connector, vendor, product, serial, modes, current, builtin: props['is-builtin'] === true,
            widthMm: num(props['width-mm']) ?? 0, heightMm: num(props['height-mm']) ?? 0,
            underscanning: props['is-underscanning'] === true, forLease: props['is-for-lease'] === true,
            colorMode: num(props['color-mode']), rgbRange: num(props['rgb-range']),
        });
    }
    const logicals = [];
    for (const logical of raw[2].slice(0, MOST_MONITORS)) {
        if (!Array.isArray(logical) || !Array.isArray(logical[5]))
            return null;
        const [x, y, scale, transform] = logical;
        if ([x, y, scale, transform].some(v => num(v) === null) || scale <= 0)
            return null;
        const connectors = logical[5].filter(m => Array.isArray(m)).map(m => text(m[0]));
        if (connectors.length === 0 || connectors.some(c => !monitors.has(c) || !monitors.get(c).current))
            return null;
        logicals.push({x, y, scale, transform, primary: logical[4] === true, connectors});
    }
    const props = raw[3] && typeof raw[3] === 'object' ? raw[3] : {};
    return {
        serial: raw[0], monitors, logicals,
        // 1: a logical monitor's size is its mode's over the scale; 2: it is the mode's. Absent: 1
        layoutMode: num(props['layout-mode']) ?? 1,
        canChangeLayoutMode: props['supports-changing-layout-mode'] === true,
        globalScale: props['global-scale-required'] === true,
    };
}

// What the EDID bytes say of a television: an extension block of the CEA-861 kind (tag 0x02), as every television and many
// monitors have. bytes: anything indexable (a Uint8Array, an array); the base block's byte 126 counts the extensions
export function hasCea(bytes) {
    if (!bytes || typeof bytes.length !== 'number' || bytes.length < 256)
        return false;
    const blocks = Math.min(bytes[126] ?? 0, 3, Math.floor(bytes.length / 128) - 1);
    for (let i = 1; i <= blocks; i++) {
        if (bytes[128 * i] === 0x02)
            return true;
    }
    return false;
}

// GetResources' outputs (its third field), as unpacked, into connector -> {widthMm, heightMm, connectorType, cea}; an
// output of a shape that is not Mutter's is left out. The EDID is looked at here and not kept.
export function readOutputs(raw) {
    const sizes = new Map();
    if (!Array.isArray(raw))
        return sizes;
    for (const output of raw.slice(0, MOST_MONITORS)) {
        if (!Array.isArray(output) || typeof output[4] !== 'string' || !output[7] || typeof output[7] !== 'object')
            continue;
        const props = output[7];
        sizes.set(text(output[4]), {
            widthMm: num(props['width-mm']) ?? 0, heightMm: num(props['height-mm']) ?? 0,
            connectorType: typeof props['connector-type'] === 'string' ? text(props['connector-type']) : '',
            cea: hasCea(props.edid),
        });
    }
    return sizes;
}

// Mutter's own test (meta_monitor_has_aspect_as_size): a size that is really a ratio, as projectors and televisions write it
const RATIOS = new Set(['16x9', '16x10', '160x90', '160x100', '1600x900', '1600x1000']);

// Whether the size says anything about the glass: not when a side is 0 or the two are a ratio
export function hasSize(widthMm, heightMm) {
    return widthMm > 0 && heightMm > 0 && !RATIOS.has(`${widthMm}x${heightMm}`);
}

// What the screen is: {kind: 'laptop' | 'monitor' | 'tv', inches: whole inches or null, dpi: pixels an inch or null}
export function classify({builtin, widthMm, heightMm, connectorType = '', cea = false, modeWidth}) {
    const sized = hasSize(widthMm, heightMm);
    const inches = sized ? Math.hypot(widthMm, heightMm) / 25.4 : null;
    const dpi = sized && modeWidth > 0 ? modeWidth / (widthMm / 25.4) : null;
    let kind;
    if (builtin)
        kind = 'laptop';
    else if (sized)
        kind = inches > TV_INCHES ? 'tv' : 'monitor';
    else
        kind = cea && /^HDMI/i.test(connectorType) ? 'tv' : 'monitor';
    return {kind, inches: inches === null ? null : Math.round(inches), dpi};
}

// The supported scale nearest a target (by ratio, the smaller on a tie), among those that leave the logical width its
// least; null when there are none
export function nearest(supported, target, modeWidth) {
    let pool = supported.filter(s => modeWidth / s >= MIN_LOGICAL_WIDTH);
    if (pool.length === 0)
        pool = supported;
    let best = null;
    let bestDistance = Infinity;
    for (const scale of pool) {
        const distance = Math.abs(Math.log(scale / target));
        if (distance < bestDistance - 1e-9) {
            best = scale;
            bestDistance = distance;
        }
    }
    return best;
}

// The scale for a screen: its mode's {width, supported, preferred} and what classify said. A laptop's panel and a screen
// with no size take Mutter's own preferred scale; the rest the one nearest what their density asks (a television, more).
export function suggest(mode, {kind, dpi}) {
    if (!mode || mode.supported.length === 0)
        return null;
    if (kind === 'laptop' || dpi === null)
        return nearest(mode.supported, mode.preferred, mode.width);
    const wanted = Math.max(1, dpi / 96 * (kind === 'tv' ? TV_FACTOR : 1));
    return nearest(mode.supported, wanted, mode.width);
}

// The next scale up (direction 1) or down (-1) from the current one among the mode's, skipping what leaves the width too
// small; null when there is no other
export function step(mode, current, direction) {
    const list = mode.supported;
    let at = 0;
    for (let i = 1; i < list.length; i++) {
        if (Math.abs(list[i] - current) < Math.abs(list[at] - current))
            at = i;
    }
    for (let i = at + direction; i >= 0 && i < list.length; i += direction) {
        if (mode.width / list[i] >= MIN_LOGICAL_WIDTH || direction < 0)
            return list[i];
    }
    return null;
}

// ---- What a layout can take ----

// The size of a logical monitor on the layout, in layout units, or null when its scale does not divide its mode evenly
function logicalSize(state, logical, scale = logical.scale) {
    const mode = state.monitors.get(logical.connectors[0]).current;
    const turned = logical.transform % 2 === 1 && logical.transform < 8;
    const width = turned ? mode.height : mode.width;
    const height = turned ? mode.width : mode.height;
    if (state.layoutMode === 2)
        return {width, height};
    const w = width / scale;
    const h = height / scale;
    if (Math.abs(w - Math.round(w)) > 1e-3 || Math.abs(h - Math.round(h)) > 1e-3)
        return null;
    return {width: Math.round(w), height: Math.round(h)};
}

const overlaps = (a, b) => a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height;

// Mutter's mtk_rectangle_is_adjacent_to: edges that meet along some length
function touches(a, b) {
    const sideBySide = (a.x + a.width === b.x || b.x + b.width === a.x) && a.y < b.y + b.height && b.y < a.y + a.height;
    const stacked = (a.y + a.height === b.y || b.y + b.height === a.y) && a.x < b.x + b.width && b.x < a.x + a.width;
    return sideBySide || stacked;
}

// What Mutter checks of a list of rectangles before it takes them: none over another, every one reaching every other
// through the ones it touches, and the least x and y 0
export function validLayout(rects) {
    if (rects.length === 0)
        return false;
    for (let i = 0; i < rects.length; i++) {
        for (let j = i + 1; j < rects.length; j++) {
            if (overlaps(rects[i], rects[j]))
                return false;
        }
    }
    const seen = new Set([0]);
    const queue = [0];
    while (queue.length) {
        const at = queue.pop();
        for (let j = 0; j < rects.length; j++) {
            if (!seen.has(j) && touches(rects[at], rects[j])) {
                seen.add(j);
                queue.push(j);
            }
        }
    }
    return seen.size === rects.length && Math.min(...rects.map(r => r.x)) === 0 && Math.min(...rects.map(r => r.y)) === 0;
}

// The layout with the scales in `wanted` (connector -> scale) in place of the current ones, to hand to ApplyMonitorsConfig,
// or null when it cannot be made as Mutter wants it: the layout must hold every other logical monitor as it was (the
// ones right of, or below, one whose size changed move by that change), every scale must be one its mode supports, and
// the whole must pass validLayout. Nothing is guessed: null is "leave the screens as they are".
//   -> {serial, method, logicals: [{x, y, scale, transform, primary, monitors: [{connector, mode, props}]}], props}
export function planScales(state, wanted) {
    if (!state || state.globalScale || wanted.size === 0)
        return null;
    // A monitor offered for lease (a headset) is not in any logical monitor, and an apply that does not name it takes the lease
    // away: nothing is sent while there is one
    for (const monitor of state.monitors.values()) {
        if (monitor.forLease)
            return null;
    }
    const items = state.logicals.map(l => ({...l, size: logicalSize(state, l)}));
    if (items.some(item => item.size === null))
        return null;
    for (const [connector, scale] of wanted) {
        const index = items.findIndex(item => item.connectors.includes(connector));
        if (index < 0)
            return null;
        const item = items[index];
        // Every monitor of a mirrored logical monitor must take the scale, and it is sent as the mode itself writes it
        let exact = null;
        for (const name of item.connectors) {
            exact = state.monitors.get(name).current.supported.find(s => same(s, scale)) ?? null;
            if (exact === null)
                return null;
        }
        if (same(item.scale, exact))
            continue;
        const size = logicalSize(state, item, exact);
        if (size === null)
            return null;
        const right = item.x + item.size.width;
        const below = item.y + item.size.height;
        const moveX = size.width - item.size.width;
        const moveY = size.height - item.size.height;
        for (const other of items) {
            if (other === item)
                continue;
            if (other.x >= right)
                other.x += moveX;
            if (other.y >= below)
                other.y += moveY;
        }
        item.scale = exact;
        item.size = size;
    }
    if (!validLayout(items.map(item => ({x: item.x, y: item.y, width: item.size.width, height: item.size.height}))))
        return null;
    return {
        serial: state.serial,
        method: 1,
        logicals: items.map(item => ({
            x: item.x, y: item.y, scale: item.scale, transform: item.transform, primary: item.primary,
            monitors: item.connectors.map(connector => {
                const monitor = state.monitors.get(connector);
                const props = {};
                if (monitor.underscanning)
                    props.underscanning = true;
                if (monitor.colorMode !== null)
                    props.colorMode = monitor.colorMode;
                if (monitor.rgbRange !== null)
                    props.rgbRange = monitor.rgbRange;
                return {connector, mode: monitor.current.id, props};
            }),
        })),
        props: state.canChangeLayoutMode ? {layoutMode: state.layoutMode} : {},
    };
}

// Whether a connector's monitor can take a scale at all: the scale is one its current mode supports. A scale that is not is the
// only reason a kept scale is given up when it cannot be brought back (any other failure is for another time)
export function supports(state, connector, scale) {
    const mode = state?.monitors.get(connector)?.current;
    return !!mode && mode.supported.some(s => same(s, scale));
}

// Whether a connector is still the monitor it was: the maker, model and serial number as the screens were read. A monitor with no EDID
// has none of the three: the shell's monitor says nothing and GetCurrentState says "unknown", so both sides are read that way.
const said = value => text(value) || 'unknown';
export function sameMonitor(state, connector, {vendor, product, serial}) {
    const monitor = state?.monitors.get(connector);
    return !!monitor && said(monitor.vendor) === said(vendor) && said(monitor.product) === said(product) &&
        said(monitor.serial) === said(serial);
}

// Whether another apply is allowed now: fewer than APPLY_MOST in the last APPLY_WINDOW_S seconds (times: the seconds of each,
// oldest first; the ones too old are dropped from it)
export function mayApply(times, now) {
    while (times.length && now - times[0] >= APPLY_WINDOW_S)
        times.shift();
    return times.length < APPLY_MOST;
}

// ---- What is remembered ----

// The account's file as text into {screens: {key: {scale, seen}}, readOnly}: anything that does not fit is left out, a file
// of a newer version is read and never written over, and a file that is not this one's is an empty memory
export function parseKnown(source) {
    const known = {screens: Object.create(null), readOnly: false};
    let data;
    try {
        data = JSON.parse(source);
    } catch {
        return known;
    }
    if (!data || typeof data !== 'object' || !data.screens || typeof data.screens !== 'object' || Array.isArray(data.screens))
        return known;
    if (data.version > VERSION)
        known.readOnly = true;
    for (const [key, entry] of Object.entries(data.screens)) {
        if (Object.keys(known.screens).length >= MAX_SCREENS)
            break;
        if (!KEY.test(key) || !entry || typeof entry !== 'object')
            continue;
        const {scale, seen} = entry;
        if (typeof scale === 'number' && Number.isFinite(scale) && scale >= 0.5 && scale <= 8 &&
            Number.isInteger(seen) && seen >= 0 && seen < 1e6)
            known.screens[key] = {scale, seen};
    }
    return known;
}

// What the file holds: the version, and each screen's scale and the day it was last seen
export function serializeKnown(known) {
    const screens = {};
    for (const key of Object.keys(known.screens).sort())
        screens[key] = {scale: Math.round(known.screens[key].scale * 10000) / 10000, seen: known.screens[key].seen};
    return JSON.stringify({version: VERSION, screens});
}

// A screen's scale kept as of `day` (a day number); true when the file would change. At most MAX_SCREENS: the one seen
// longest ago goes first.
export function remember(known, key, scale, day) {
    const had = known.screens[key];
    if (had && same(had.scale, scale) && day - had.seen < STALE_DAYS)
        return false;
    known.screens[key] = {scale, seen: Math.max(day, had?.seen ?? 0)};
    const keys = Object.keys(known.screens);
    if (keys.length > MAX_SCREENS) {
        keys.sort((a, b) => known.screens[a].seen - known.screens[b].seen || (a < b ? -1 : 1));
        for (const old of keys.slice(0, keys.length - MAX_SCREENS))
            delete known.screens[old];
    }
    return true;
}

// ---- What a settled layout calls for ----

// Screens: [{key, scale}] of the real, active screens now. previous: the set of keys of the layout before this one, or null
// when there was none (the shell has just started). known: parseKnown's. expected: key -> scale of what this module just
// applied (taken out of it as it is met). personal: whether a person has just changed the display configuration for good (Settings
// and every tool that sets one with the persistent method make the shell ask "keep these display settings?"; Mutter putting a
// stored layout back after a lid or a dock does not, and neither does a temporary one, as gdctl makes without -P). The answer says,
// of each screen:
//   learn  [[key, scale]]  its scale as it is is what it keeps (a screen already there at the start, or one the person
//                          has set for good since)
//   apply  [[key, scale]]  a screen that has appeared (it was not in the last layout) whose kept scale is not the one it has
// A screen that stayed with another scale that nobody set for good is left alone: not learned (a transient is never the kept scale)
// and not put back (a person's own temporary change is theirs until the screen goes).
//   ask    [{key, scale}]  a screen never seen before, now connected
export function decide({screens, previous, known, expected, personal = false}) {
    const learn = [];
    const apply = [];
    const ask = [];
    for (const screen of screens) {
        const had = known.screens[screen.key];
        const appeared = previous === null || !previous.has(screen.key);
        const meant = expected.get(screen.key);
        expected.delete(screen.key);
        if (!had) {
            if (previous === null)
                learn.push([screen.key, screen.scale]);
            else
                ask.push(screen);
        } else if (same(had.scale, screen.scale)) {
            // As remembered: only its day may need refreshing
            learn.push([screen.key, screen.scale]);
        } else if (meant !== undefined && same(meant, screen.scale)) {
            // What this module set, before it was written down
            learn.push([screen.key, screen.scale]);
        } else if (appeared) {
            apply.push([screen.key, had.scale]);
        } else if (personal) {
            // The person set it (Settings, a command) while the screen was there: theirs is the scale to keep
            learn.push([screen.key, screen.scale]);
        }
        // else: a screen that stayed, changed by something that is not a person's change for good: left as it is, the kept scale untouched
    }
    return {learn, apply, ask};
}
