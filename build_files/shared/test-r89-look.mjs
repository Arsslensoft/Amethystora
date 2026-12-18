// Rounds 8 and 9, the look group: what can be checked without a screen.
//   R8-20 which icons get a plate (modules/appgrid/shape.js)
//   R8-22 no key reader (modules/pointer/typing.js)
//   R8-12 the day's counts and which grabs are the long way (modules/hints/longway.js), no key reader, tally.js only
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

// ---- R8-22: the pointer steps aside --------------------------------------------------------------------------------
{
    const typing = code('modules/pointer/typing.js');
    check(!KEY_READER.test(typing), 'pointer/typing.js reads keys');
    check(!BLOCKING.test(typing), 'pointer/typing.js waits for the disk or a process');
    check(/'last-device-changed'/.test(typing) && /inhibit_cursor_visibility/.test(typing) &&
        /uninhibit_cursor_visibility/.test(typing), 'pointer/typing.js does not hide by the kind of device');
    // Each hide has its show, and stopping shows it
    check(/stop\(\) \{[^}]*this\._show\(\)/s.test(typing), 'stopping does not give the pointer back');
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
        'resource:///org/gnome/shell/extensions/extension.js': {gettext: t => t},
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
    const hints = code('modules/hints.js');
    check(/\.\.\.Object\.values\(SHORT_WAY_TIPS\)/.test(hints), 'hints.js does not know the short way\'s tips');
}

fs.rmSync(temp, {recursive: true, force: true});
console.log('test-r89-look: ok');
