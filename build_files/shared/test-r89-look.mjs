// Rounds 8 and 9, the look group: what can be checked without a screen.
//   R8-20 which icons get a plate (modules/appgrid/shape.js)
//   R8-22 no key reader (modules/pointer/typing.js)
//   R8-12 the day's counts and which grabs are the long way (modules/hints/longway.js), no key reader, tally.js only
//   R9-13 the ruler's edges and box (modules/screenshot/edges.js), the words that ask for it in search, nothing written
// Each part loads the module's plain file as it is in the image; a file that imports GNOME's libraries gets stand-ins.
//   node build_files/shared/test-r89-look.mjs
// A failure throws, which makes node exit with an error.

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {pathToFileURL} from 'node:url';

const UI = new URL('../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/', import.meta.url);
const fail = what => { throw new Error(`test-r89-look: ${what}`); };
const check = (ok, what) => { if (!ok) fail(what); };
const load = rel => import(pathToFileURL(new URL(rel, UI).pathname).href);
const code = rel => fs.readFileSync(new URL(rel, UI), 'utf8').split('\n').filter(line => !/^\s*\/\//.test(line)).join('\n');

// A module whose imports are GNOME's: each import line is replaced by its stand-in, from globalThis.stand_ins
const temp = fs.mkdtempSync(path.join(os.tmpdir(), 'r89-look-'));
const loadWith = async (rel, standIns) => {
    let text = fs.readFileSync(new URL(rel, UI), 'utf8');
    text = text.replace(/^import (\{[^}]*\}|\* as \w+|\w+) from '([^']+)';$/gm, (line, what, from) => {
        if (!(from in standIns))
            fail(`${rel} imports ${from}, which has no stand-in`);
        return `const ${what.replace(/^\* as /, '').replace(/ as /g, ': ')} = globalThis.stand_ins[${JSON.stringify(from)}];`;
    });
    globalThis.stand_ins = standIns;
    const file = path.join(temp, rel.replace(/\//g, '_'));
    fs.writeFileSync(file, text);
    return import(pathToFileURL(file).href);
};
// No key reader (the plan's test): a file may know that a key went down, never which
const KEY_READER = /Clutter\.Event\.add_filter|add_filter|XInput|libinput|\/dev\/input|key-press|key-release|get_key_symbol|get_key_code|get_key_unicode|KeyController/;

// A file in the shell never waits for the disk or a process
const BLOCKING = /[a-z0-9]_sync\(|file_get_contents|file_set_contents|mkdir_with_parents|\.communicate\(|spawn_command_line/;

// ---- R8-20: the plates ----------------------------------------------------------------------------------------------
{
    const {oddShape, drawnByTheme} = await load('modules/appgrid/shape.js');
    for (const file of ['modules/appgrid/shape.js', 'modules/appgrid/plates.js'])
        check(!BLOCKING.test(code(file)), `${file} waits for the disk or a process`);

    // An icon of size n drawn by paint(x, y) -> alpha
    const icon = (n, paint, alpha = true) => {
        const channels = alpha ? 4 : 3;
        const data = new Uint8Array(n * n * channels);
        for (let y = 0; y < n; y++) {
            for (let x = 0; x < n; x++) {
                const i = (y * n + x) * channels;
                data[i] = 200;
                if (alpha)
                    data[i + 3] = paint(x, y);
            }
        }
        return {width: n, height: n, rowstride: n * channels, channels, alpha, data};
    };
    const N = 48;
    const c = (N - 1) / 2;
    const inside = (x0, y0, x1, y1) => (x, y) => x >= x0 && x <= x1 && y >= y0 && y <= y1 ? 255 : 0;
    // A rounded square of the whole icon: the corners cut by a radius r
    const rounded = r => (x, y) => {
        const dx = Math.max(0, Math.abs(x - c) - (c - r)), dy = Math.max(0, Math.abs(y - c) - (c - r));
        return dx * dx + dy * dy <= r * r ? 255 : 0;
    };

    check(oddShape(icon(N, () => 255)) === 'square', 'a full opaque square is not a square');
    check(oddShape(icon(N, () => 255, false)) === 'square', 'a picture without alpha is not a square');
    check(oddShape(icon(N, inside(0, 14, 47, 33))) === 'narrow', 'a wide logo is not narrow');
    check(oddShape(icon(N, inside(18, 0, 29, 47))) === 'narrow', 'a tall logo is not narrow');
    check(oddShape(icon(N, inside(16, 16, 31, 31))) === 'small', 'a small drawing is not small');
    check(oddShape(icon(N, (x, y) => (x - c) ** 2 + (y - c) ** 2 <= (c + 0.5) ** 2 ? 255 : 0)) === 'disc',
        'a full disc is not a disc');
    // What keeps its look: a rounded tile, a folder-like glyph with a cut corner, an empty icon, a glyph a little inset
    check(oddShape(icon(N, rounded(12))) === null, 'a rounded tile was given a plate');
    check(oddShape(icon(N, (x, y) => (y < 10 && x > 20) ? 0 : 255)) === null, 'a glyph with a notch was given a plate');
    check(oddShape(icon(N, () => 0)) === null, 'an empty icon was given a plate');
    check(oddShape(icon(N, inside(4, 6, 43, 41))) !== 'small', 'a glyph with a little margin is small');
    // A bad buffer never throws and never plates
    check(oddShape({width: 4, height: 4, rowstride: 16, channels: 4, alpha: true, data: new Uint8Array(3)}) === null,
        'a short buffer was answered');

    check(drawnByTheme('/usr/share/icons/amethystora-glass/apps/scalable/x.svg', 'amethystora-glass', ['/usr/share/icons']),
        'the theme\'s own file is not the theme\'s');
    check(!drawnByTheme('/usr/share/icons/hicolor/48x48/apps/x.png', 'amethystora-glass', ['/usr/share/icons']),
        'hicolor counted as the theme');
    check(!drawnByTheme('/usr/share/icons/amethystora-glass-light/apps/x.svg', 'amethystora-glass', ['/usr/share/icons/']),
        'a theme whose name starts the same counted as the theme');
    check(!drawnByTheme(null, 'amethystora-glass', ['/usr/share/icons']), 'no file counted as the theme');

    // The person's own icons are never plated, and the wrap comes off with the key
    const plates = code('modules/appgrid/plates.js');
    check(/_looks\?\._icons\?\.has\(id\)/.test(plates), 'plates.js does not leave the person\'s own icons alone');
    check(/this\._injections\?\.clear\(\)/.test(plates), 'plates.js does not take its wrap off');
    const appgrid = code('modules/appgrid.js');
    check(appgrid.indexOf('this.plates?.disable()') < appgrid.indexOf('this._looks?.disable()'),
        'the plates do not come off before the looks, whose wrap they go over');
}

// ---- R8-20: never behind a maker's mark, and every icon waiting for its answer is plated when it comes -------------
{
    const {LOGOS, isLogo} = await load('modules/appgrid/logos.js');
    // The packs and the plates read one list (in the checkout: the image's build context has no branding/icons.mjs)
    const packs = new URL('../../branding/icons.mjs', import.meta.url);
    if (fs.existsSync(packs)) {
        const text = fs.readFileSync(packs, 'utf8');
        check(/from '\.\.\/system_files\/[^']*\/modules\/appgrid\/logos\.js'/.test(text) && !/const LOGOS =/.test(text),
            'branding/icons.mjs keeps a list of its own');
    }
    check(LOGOS instanceof RegExp, 'no LOGOS');
    for (const [id, names] of [['firefox.desktop', ['firefox']], ['org.mozilla.firefox.desktop', ['org.mozilla.firefox']],
        ['steam.desktop', ['steam']], ['com.valvesoftware.Steam.desktop', ['com.valvesoftware.Steam']],
        ['codium.desktop', ['vscodium']], ['com.vscodium.codium.desktop', ['com.vscodium.codium']],
        [null, ['vscodium']], ['my-steam-wrapper.desktop', ['steam']]])
        check(isLogo(id, names), `${id} ${names}: a maker's mark is not known`);
    for (const [id, names] of [['org.gnome.Nautilus.desktop', ['org.gnome.Nautilus']], ['some-old-tool.desktop', ['some-old-tool']],
        ['firefoxish.desktop', ['firefoxish']]])
        check(!isLogo(id, names), `${id}: taken for a maker's mark`);

    // plates.js with stand-ins: an icon, a texture, an app
    class ThemedIcon { constructor(names) { this._names = names; } get_names() { return this._names; } }
    class FileIcon {}
    class Icon {
        constructor() { this.classes = new Set(); this.style = null; this.icon_size = 0; this.handlers = []; }
        add_style_class_name(c) { this.classes.add(c); }
        remove_style_class_name(c) { this.classes.delete(c); }
        set_style(st) { this.style = st; }
        connectObject(sig, fn) { this.handlers.push(fn); }
        disconnectObject() { this.handlers = []; }
    }
    const idles = [];
    const {Plates} = await loadWith('modules/appgrid/plates.js', {
        'gi://Gio': {ThemedIcon, FileIcon, Cancellable: class { cancel() {} is_cancelled() { return false; } }},
        'gi://GLib': {idle_add: (p, fn) => { idles.push(fn); return idles.length; }, source_remove() {}, PRIORITY_LOW: 300,
            SOURCE_CONTINUE: true, SOURCE_REMOVE: false},
        'gi://Shell': {App: {prototype: {}}},
        'gi://St': {Icon, IconTheme: class {}, IconLookupFlags: {}, Settings: {get: () => ({})}, TextureCache: {get_default: () => ({connectObject() {}, disconnectObject() {}})}},
        'resource:///org/gnome/shell/extensions/extension.js': {InjectionManager: class { overrideMethod() {} clear() {} }},
        './shape.js': {drawnByTheme: () => false, oddShape: () => 'disc'},
        './logos.js': {isLogo},
    });
    const plates = new Plates({connectObject() {}, disconnectObject() {}, get_boolean: () => true}, null);
    plates.enable();
    const asked = [];
    plates._ask = icon => asked.push(icon.key);
    const app = (id, name) => ({get_id: () => id, get_icon: () => new ThemedIcon([name])});
    const dress = (a, size = 64) => {
        const t = new Icon();
        plates._dress(a, t, size);
        return t;
    };
    // Every odd icon gets an answer of true here; a logo is never even looked at
    for (const [id, name] of [['firefox.desktop', 'firefox'], ['steam.desktop', 'steam'], ['com.vscodium.codium.desktop', 'com.vscodium.codium']]) {
        plates._answers.set(`n:${name}`, true);
        const t = dress(app(id, name));
        check(!t.classes.has('amethystora-icon-plate') && t.style === null, `${id} got a plate`);
    }
    // Two textures of one icon asked for before its answer: both wait, one look-up, both plated by the answer
    const other = app('some-old-tool.desktop', 'some-old-tool');
    const first = dress(other), second = dress(other, 32);
    check(plates._waiting.get('n:some-old-tool')?.size === 2, 'a texture asked for while its answer is pending does not wait');
    while (idles.length && idles[0]() !== false)
        ;
    idles.shift();
    check(asked.length === 1, `asked ${asked.length} times`);
    plates._answer('n:some-old-tool', true);
    check(first.classes.has('amethystora-icon-plate') && second.classes.has('amethystora-icon-plate') && second.icon_size < 32,
        'waiting textures not plated');
    check(plates._waiting.size === 0 && plates.stats.dressed === 2, 'the plated are not remembered');
    // An answer that came at once (no theme file): the texture is not left waiting with a handler on it
    plates._ask = icon => plates._answer(icon.key, false);
    const at_once = dress(app('x.desktop', 'x'));
    while (idles.length) {
        if (idles[0]() === false)
            idles.shift();
    }
    check(plates._waiting.size === 0 && at_once.handlers.length === 0, 'a texture left waiting after its answer');
    // Off: every plate taken off where it is, at its size
    plates._settings.get_boolean = () => false;
    plates._sync();
    check(!first.classes.has('amethystora-icon-plate') && first.style === null && first.icon_size === 64 && second.icon_size === 32,
        'turning plates off leaves plates');
}

// ---- R8-22: the pointer steps aside --------------------------------------------------------------------------------
{
    const typing = code('modules/pointer/typing.js');
    check(!KEY_READER.test(typing), 'pointer/typing.js reads keys');
    check(!BLOCKING.test(typing), 'pointer/typing.js waits for the disk or a process');
    check(/'last-device-changed'/.test(typing) && /inhibit_cursor_visibility/.test(typing) &&
        /uninhibit_cursor_visibility/.test(typing), 'pointer/typing.js does not hide by the kind of device');
    // Each hide has its show, and stopping shows it
    check(/stop\(\) \{[^}]*this\._show\(\)/s.test(typing), 'stopping does not give the pointer back');

    for (const file of ['modules/pointer/keyboards.js']) {
        check(!KEY_READER.test(code(file)), `${file} reads keys`);
        check(!/^import /m.test(code(file)), `${file} imports GNOME`);
    }

    // The classifier: only keyboards for typing
    const {typingKeyboard} = await load('modules/pointer/keyboards.js');
    const kb = (name, more = {}) => typingKeyboard({keyboard: true, name, ...more});
    for (const name of ['AT Translated Set 2 keyboard', 'Logitech USB Receiver Keyboard', 'USB Keypad', 'Keychron K2',
        'ZSA Moonlander Mark I', 'Apple Inc. Magic Keyboard'])
        check(kb(name), `${name}: not for typing`);
    for (const name of ['Logitech USB Receiver Consumer Control', 'Logitech USB Receiver System Control', 'Video Bus',
        'Power Button', 'Sleep Button', 'Lid Switch', 'Intel HID events', 'ThinkPad Extra Buttons', 'Dell WMI hotkeys',
        'Yubico YubiKey OTP+FIDO+CCID', 'Nitrokey 3', 'Wacom Intuos Pro M Pad pad', 'Logitech G502 HERO Gaming Mouse Keyboard',
        'Sony WH-1000XM4 (AVRCP)', 'HD Webcam: HD Webcam'])
        check(!kb(name), `${name}: taken for typing`);
    check(!kb('Some Keyboard', {pointer: true}) && !kb('Some Keyboard', {pad: true}) && !kb('Some Keyboard', {tablet: true}),
        'a keyboard that is also a pointer or a pad');
    check(!typingKeyboard({keyboard: false, name: 'Keyboard'}) && !typingKeyboard(null), 'a device that is not a keyboard');
    check(kb('Power Button', {virtual: true}), 'software typing is not typing');

    // typing.js with stand-ins: the hide waits, a pointer meanwhile cancels it, a held modifier or Locate Pointer holds
    // it back, a keyboard not for typing changes nothing
    const timers = new Map();
    let nextTimer = 1, mods = 0;
    const M = {BUTTON1_MASK: 1 << 8, BUTTON2_MASK: 1 << 9, BUTTON3_MASK: 1 << 10, SHIFT_MASK: 1, LOCK_MASK: 2,
        CONTROL_MASK: 4, MOD1_MASK: 8, MOD2_MASK: 16, MOD4_MASK: 64, SUPER_MASK: 1 << 26, HYPER_MASK: 1 << 27, META_MASK: 1 << 28};
    const handlers = {};
    globalThis.global = {
        backend: {connectObject: (sig, fn) => { handlers[sig] = fn; }, disconnectObject() { delete handlers['last-device-changed']; }},
        connectObject: (sig, fn) => { handlers[sig] = fn; }, disconnectObject() { delete handlers['locate-pointer']; },
        get_pointer: () => [0, 0, mods],
    };
    const {TypingHide, DELAY} = await loadWith('modules/pointer/typing.js', {
        'gi://Clutter': {ModifierType: M, InputDeviceType: {KEYBOARD_DEVICE: 1, POINTER_DEVICE: 0}, InputCapabilities: {POINTER: 1, TOUCHPAD: 2, TOUCH: 4, TABLET_TOOL: 8, TABLET_PAD: 16, KEYBOARD: 32}},
        'gi://GLib': {timeout_add: (p, ms, fn) => { timers.set(nextTimer, fn); return nextTimer++; }, source_remove: id => timers.delete(id), PRIORITY_DEFAULT: 0, SOURCE_REMOVE: false},
        'resource:///org/gnome/shell/ui/main.js': {sessionMode: {isLocked: false}},
        './keyboards.js': {typingKeyboard},
    });
    check(DELAY >= 200 && DELAY <= 500, 'the hide does not wait a moment');
    const tracker = {n: 0, inhibit_cursor_visibility() { this.n++; }, uninhibit_cursor_visibility() { this.n--; }};
    const device = (type, name, caps = 32) => ({get_device_type: () => type, get_capabilities: () => caps,
        get_device_node: () => 'node', get_device_name: () => name});
    const keyboard = device(1, 'AT Translated Set 2 keyboard'), mouse = device(0, 'Mouse', 1);
    const run = () => { for (const [id, fn] of [...timers]) { timers.delete(id); fn(); } };
    const hide = new TypingHide(tracker);
    hide.start();
    handlers['last-device-changed'](null, keyboard);
    check(!hide.hidden && timers.size === 1, 'hidden at once');
    run();
    check(hide.hidden && tracker.n === 1, 'not hidden after the moment');
    handlers['last-device-changed'](null, mouse);
    check(!hide.hidden && tracker.n === 0, 'the mouse did not bring it back');
    // The mouse back before the moment is over: no hide
    handlers['last-device-changed'](null, keyboard);
    handlers['last-device-changed'](null, mouse);
    check(timers.size === 0, 'the mouse coming back did not cancel the hide');
    // A modifier held (a shortcut, Ctrl): no hide; Caps Lock and Num Lock do not count
    for (const held of [M.CONTROL_MASK, M.SHIFT_MASK, M.MOD1_MASK, M.SUPER_MASK | M.MOD4_MASK, M.BUTTON1_MASK]) {
        mods = held;
        handlers['last-device-changed'](null, keyboard);
        run();
        check(!hide.hidden, `hidden with ${held} held`);
        handlers['last-device-changed'](null, mouse);
    }
    mods = M.LOCK_MASK | M.MOD2_MASK;
    handlers['last-device-changed'](null, keyboard);
    run();
    check(hide.hidden, 'Caps Lock or Num Lock kept it from hiding');
    handlers['last-device-changed'](null, mouse);
    mods = 0;
    // Locate Pointer (a tap of Ctrl): its rings round a pointer that stays
    handlers['last-device-changed'](null, keyboard);
    handlers['locate-pointer']();
    run();
    check(!hide.hidden && timers.size === 0, 'hidden under Locate Pointer\'s rings');
    handlers['last-device-changed'](null, mouse);
    // A keyboard not for typing: as if nothing happened
    handlers['last-device-changed'](null, device(1, 'Logitech USB Receiver Consumer Control'));
    check(timers.size === 0 && !hide.hidden, 'the media keys hide the pointer');
    // Stopping while hidden shows it
    handlers['last-device-changed'](null, keyboard);
    run();
    hide.stop();
    check(!hide.hidden && tracker.n === 0 && timers.size === 0, 'stopping does not give the pointer back');
    delete globalThis.global;
}

// ---- R8-12: the short way -------------------------------------------------------------------------------------------
{
    const file = 'modules/hints/longway.js';
    const text = code(file);
    check(!KEY_READER.test(text), `${file} reads keys`);
    check(!BLOCKING.test(text), `${file} waits for the disk or a process`);
    check(!/tally\.json|replace_contents|file_set_contents/.test(text), `${file} keeps a file of its own`);
    const added = [];
    const {countOn, edgeResize, TIMES, TIPS} = await loadWith(file, {
        'gi://Gio': {}, 'gi://GLib': {},
        'gi://Meta': {GrabOp: {WINDOW_FLAG_KEYBOARD: 0x100}},
        'resource:///org/gnome/shell/ui/main.js': {},
        'resource:///org/gnome/shell/ui/windowPreview.js': {},
        'resource:///org/gnome/shell/extensions/extension.js': {gettext: t => t, InjectionManager: class {}},
        '../lib/tally.js': {tally: () => ({add: (...a) => added.push(a), stop() {}})},
        '../tiling/keys.js': {label: a => a},
    });
    check(TIMES === 3, 'the tip is not the third time');
    const store = {day: '', counts: new Map()};
    check(countOn(store, '2026-12-18', 'resize') === 1 && countOn(store, '2026-12-18', 'resize') === 2, 'counts do not add');
    check(countOn(store, '2026-12-18', 'overview') === 1, 'actions share a count');
    check(countOn(store, '2026-12-18', 'resize') === 3, 'the third is not three');
    check(countOn(store, '2026-12-19', 'resize') === 1 && !store.counts.has('overview'), 'a new day keeps yesterday\'s counts');
    // Mutter's grab ops: a direction (0x1000..0x8000) by the pointer is the long way; the keyboard's, or a move, is not
    check(edgeResize(0x1000 | 1) && edgeResize(0x2000 | 0x8000 | 1) && edgeResize(0x4000 | 0x400 | 1), 'an edge drag is not counted');
    check(!edgeResize(0x1000 | 0x100 | 1), 'a keyboard resize is counted');
    check(!edgeResize(1) && !edgeResize(0x100 | 1), 'a move is counted');
    check(Object.values(TIPS).every(id => /^[a-z][a-z-]+$/.test(id)), 'the tips\' ids');
    // Only a tiled window's edge, and only a pick among the overview's windows
    check(/isTiled\?\.\(window\)/.test(text), 'a floating window\'s resize is counted');
    check(/WindowPreview\.prototype, '_activate'/.test(text) && /after === this\._picked/.test(text),
        'a window raised by the dock or the app grid is counted');
    const hints = code('modules/hints.js');
    check(/\.\.\.Object\.values\(SHORT_WAY_TIPS\)/.test(hints), 'hints.js does not know the short way\'s tips');
}

// ---- R9-13: measure ------------------------------------------------------------------------------------------------
{
    const {edgesAt, boxSize, TOLERANCE} = await load('modules/screenshot/edges.js');
    for (const file of ['modules/screenshot/edges.js', 'modules/screenshot/measure.js', 'modules/search/measure.js']) {
        const text = code(file);
        check(!BLOCKING.test(text), `${file} waits for the disk or a process`);
        // The still lives only while the ruler is open: nothing of it is ever written
        check(!/replace_contents|writeToPNG|save_to|build_filename|create\(/.test(text), `${file} writes something`);
    }
    // A still of 40x30: a white ground, a grey box from (10, 5) to (29, 19), and a 1-pixel dark line at x = 35
    const W = 40, H = 30, C = 4;
    const data = new Uint8Array(W * H * C).fill(255);
    const paint = (x0, y0, x1, y1, v) => {
        for (let y = y0; y <= y1; y++) {
            for (let x = x0; x <= x1; x++)
                data.set([v, v, v, 255], (y * W + x) * C);
        }
    };
    paint(10, 5, 29, 19, 128);
    paint(35, 0, 35, H - 1, 20);
    const still = {width: W, height: H, rowstride: W * C, channels: C, data};
    const inBox = edgesAt(still, 15, 10);
    check(inBox.left === 10 && inBox.right === 29 && inBox.top === 5 && inBox.bottom === 19, `the box measured ${JSON.stringify(inBox)}`);
    const beside = edgesAt(still, 32, 10);
    check(beside.left === 30 && beside.right === 34 && beside.top === 0 && beside.bottom === H - 1,
        `the gap measured ${JSON.stringify(beside)}`);
    // Within the tolerance a colour is the same (anti-aliasing, a gradient's step)
    paint(12, 12, 12, 12, 128 + Math.floor(TOLERANCE / 3) - 1);
    check(edgesAt(still, 15, 12).left === 10, 'a nearly equal colour stopped the line');
    check(edgesAt(still, -1, 3) === null && edgesAt(still, W, 3) === null && edgesAt(null, 1, 1) === null, 'a point outside');
    const box = boxSize(10, 5, 29.4, 19.6);
    check(box.width === 20 && box.height === 16, `a box of ${JSON.stringify(box)}`);
    check(boxSize(29, 19, 10, 5).width === 20, 'a box dragged backwards');

    // Writes nothing: the still is taken with stand-ins that have no file, no save and no log; the encoded copy is
    // taken back from its stream at once, and the collector asked to run
    const calls = [];
    const pixels = new Uint8Array(4 * 2 * 2).fill(7);
    class Screenshot {
        async screenshot_stage_to_content() { calls.push('stage'); return [{get_texture: () => 'texture'}, 2]; }
        static async composite_to_stream(texture, x, y, w, h, scale, cursor, cx, cy, cs, stream) {
            calls.push(`composite ${texture} ${scale}`);
            stream.written = true;
            return {get_width: () => 2, get_height: () => 2, get_rowstride: () => 8, get_n_channels: () => 4,
                read_pixel_bytes: () => ({toArray: () => pixels})};
        }
    }
    const stream = {closed: false, stolen: false, close() { this.closed = true; }, steal_as_bytes() { this.stolen = true; }};
    const logged = [];
    const consoleLog = console.log;
    console.log = (...a) => logged.push(a);
    const {takeStill} = await loadWith('modules/screenshot/measure.js', {
        'gi://Clutter': {}, 'gi://St': {}, 'system': {gc: () => calls.push('gc')},
        'gi://Gio': {_promisify() {}, MemoryOutputStream: {new_resizable: () => stream}},
        'gi://Shell': {Screenshot},
        'resource:///org/gnome/shell/ui/main.js': {},
        'resource:///org/gnome/shell/extensions/extension.js': {gettext: t => t},
        './edges.js': {boxSize() {}, edgesAt() {}},
    });
    const taken = await takeStill();
    console.log = consoleLog;
    check(taken.width === 2 && taken.scale === 2 && taken.data === pixels, 'the still');
    check(stream.closed && stream.stolen && calls.includes('gc'), 'the encoded copy is kept');
    check(logged.length === 0, 'the still is logged');
    const fromTool = await takeStill('frozen', 1.5);
    check(fromTool.scale === 1.5 && calls.filter(c => c === 'stage').length === 1, 'the tool\'s still is taken again');
    const ruler = code('modules/screenshot/measure.js');
    check(/'monitors-changed', \(\) => this\.close\(\)/.test(ruler), 'the ruler outlives the screens it measured');
    check(/this\._still = null;\s*System\.gc\(\);/.test(ruler), 'the still is kept after the ruler closes');

    const {asksToMeasure} = await loadWith('modules/search/measure.js', {
        'gi://GLib': {}, 'gi://St': {}, 'resource:///org/gnome/shell/ui/main.js': {},
        'resource:///org/gnome/shell/extensions/extension.js': {gettext: t => t},
    });
    check(asksToMeasure(['mea']) && asksToMeasure(['Measure']) && asksToMeasure(['ruler']) && asksToMeasure(['measure', 'it']),
        'measure is not asked for');
    check(!asksToMeasure(['me']) && !asksToMeasure(['measurement']) && !asksToMeasure(['files']), 'measure asked for by other words');
    // No key of its own: the schema has no keybinding for it
    const schema = fs.readFileSync(new URL('schemas/org.gnome.shell.extensions.amethystora-ui.screenshot.gschema.xml', UI), 'utf8');
    check(/<key name="measure" type="b">\s*<default>true<\/default>/.test(schema), 'measure is not a switch, on');
}

fs.rmSync(temp, {recursive: true, force: true});
console.log('test-r89-look: ok');
