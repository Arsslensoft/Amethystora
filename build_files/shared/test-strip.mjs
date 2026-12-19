// The strip's ways of rounds 8 and 9 (modules/tiling/, the manual's page "strip"): the logic of each that needs no screen,
// loaded with stand-ins for GNOME Shell's modules (every import of a file is replaced by a stand-in it is given).
//   node build_files/shared/test-strip.mjs
// A failure throws, which makes node exit with an error.

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {pathToFileURL} from 'node:url';

const fail = what => { throw new Error(`test-strip: ${what}`); };
const check = (ok, what) => { if (!ok) fail(what); };
const TILING = new URL('../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules/tiling/', import.meta.url);
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'strip-'));

// Nothing a module of the strip's ways does may wait for the disk or a process, or know which key was pressed
const NEW_FILES = ['arrivals.js', 'widths.js', 'folds.js', 'back.js', 'pairs.js', 'whole.js', 'depth.js', 'carry.js', 'naps.js'];
for (const name of NEW_FILES) {
    const code = fs.readFileSync(new URL(name, TILING), 'utf8').split('\n').filter(line => !/^\s*\/\//.test(line)).join('\n');
    check(!/[a-z0-9]_sync\(|file_get_contents|file_set_contents|\.communicate|wait_check|spawn_sync/.test(code), `${name} blocks`);
    // The whole strip's find box reads the keys typed into it, inside its own grab, while it is open; no other reads any
    if (name !== 'whole.js')
        check(!/add_filter|XInput|libinput|\/dev\/input|get_key_symbol|get_key_unicode|key-press-event/.test(code), `${name} reads keys`);
    else
        check(!/add_filter|XInput|libinput|\/dev\/input|get_key_unicode/.test(code) && /Main\.pushModal\(actor, /.test(code), 'whole.js reads keys only in its grab');
}

// A file of modules/tiling/ with each import replaced by globalThis.stand_ins[the import's path]
let loads = 0;
async function load(name, stands) {
    globalThis.stand_ins = stands;
    const source = fs.readFileSync(new URL(name, TILING), 'utf8').replace(/^import (.+) from '([^']+)';$/gm, (line, what, from) => {
        const get = `globalThis.stand_ins[${JSON.stringify(from)}]`;
        if (!(from in stands))
            fail(`${name} imports ${from}, which the test has no stand-in for`);
        if (what.startsWith('* as '))
            return `const ${what.slice(5)} = ${get};`;
        if (what.startsWith('{'))
            return `const ${what.replace(/ as /g, ': ')} = ${get};`;
        return `const ${what} = ${get};`;
    });
    const file = path.join(dir, `${loads++}-${name}`);
    fs.writeFileSync(file, source);
    return import(pathToFileURL(file).href);
}

const gettext = {gettext: text => text};
const config = {config: {keepTyping: true}};

// ---- R8-01 No window steals your typing (arrivals.js) ----
{
    const A = await load('arrivals.js', {
        'gi://Gio': {}, 'gi://GLib': {get_monotonic_time: () => 0}, 'gi://Shell': {},
        'resource:///org/gnome/shell/extensions/extension.js': gettext,
        'resource:///org/gnome/shell/ui/main.js': {},
        './config.js': {...config, ruleFor: () => null},
    });
    // Mutter's times are 32-bit milliseconds, and wrap
    check(A.since(1000, 400) === 600, 'since: a plain difference');
    check(A.since(5, 0xfffffff0) === 21, 'since: across the wrap');
    check(A.HOLD_MS === 1500 && A.LAUNCH_MS === 15000, 'the board\'s 1.5 s and Mutter\'s 15 s');
    // A launch names a window by its startup id, or by its app's desktop file, within 15 s
    const seqs = [
        {id: 'gnome-shell/Files/123-0-host_TIME9000', app: '/usr/share/applications/org.gnome.Nautilus.desktop', timestamp: 9000},
        {id: 'old', app: '/usr/share/applications/org.gnome.TextEditor.desktop', timestamp: 100},
    ];
    check(A.launched(seqs, 'gnome-shell/Files/123-0-host_TIME9000', null, 10000), 'a launch by its startup id');
    check(A.launched(seqs, null, 'org.gnome.Nautilus.desktop', 10000), 'a launch by its app');
    check(!A.launched(seqs, null, 'org.gnome.TextEditor.desktop', 20000), 'a launch older than 15 s');
    check(!A.launched(seqs, null, 'org.gnome.Software.desktop', 10000), 'another app\'s launch');
    check(!A.launched([], 'x', 'y', 10), 'no launch at all');
    check(!A.launched([{id: 'x', app: '/a/b.desktop', timestamp: 0}], null, null, 10, 5), 'nothing to match');
    // A token's launch often names no app: it asks for whatever opens soon after
    check(A.launched([{id: 'x', app: null, timestamp: 9000}], null, 'org.mozilla.firefox.desktop', 10000, 9500), 'a launch that names no app');
    check(!A.launched([{id: 'x', app: null, timestamp: 100}], null, 'org.mozilla.firefox.desktop', 20000, 9500), 'a nameless launch older than 15 s');
    // Mutter's own rule: a launch that began at or after the last input, whatever its app
    check(A.launched([{id: 'y', app: '/a/b.desktop', timestamp: 9000}], null, 'c.desktop', 10000, 9000), 'a launch at the last input');
    check(A.launched([{id: 'y', app: '/a/b.desktop', timestamp: 9100}], null, 'c.desktop', 10000, 9000), 'a launch after the last input');
    check(!A.launched([{id: 'y', app: '/a/b.desktop', timestamp: 8000}], null, 'c.desktop', 10000, 9000), 'another app\'s launch before the last input');
    check(A.launched([{id: 'y', app: '/a/b.desktop', timestamp: 3}], null, 'c.desktop', 10, 0xfffffff0), 'a launch after the last input, across the wrap');
    check(A.SHORTCUT_MS === 10000, 'a shortcut of the person\'s asks for ten seconds');
    // The parent in /proc/PID/stat, whatever the program's name holds
    check(A.parentOf('4242 (bash) S 4100 4242 4242 0 -1') === 4100, 'stat: plain');
    check(A.parentOf('77 (my prog) (x) R 12 77 77') === 12, 'stat: a name with spaces and brackets');
    check(A.parentOf('garbage') === 0 && A.parentOf('1 (init) S 0 1 1') === 0, 'stat: none');
}

// ---- R8-02 Each app opens at its own width (widths.js) ----
{
    const W = await load('widths.js', {
        'gi://GLib': {}, 'gi://Shell': {},
        'resource:///org/gnome/shell/extensions/extension.js': gettext,
        './layout.js': {}, './config.js': {config: {learnWidths: true}, ruleFor: () => null},
        '../lib/tally.js': {tally: () => fail('tally() before a width was given')},
    });
    // The tiling's three steps of what two windows share come back as their whole percent
    const available = 1888;
    check([0.38195, 0.5, 0.61804].map(f => W.share(Math.floor(available * f), available)).join() === '38,50,62', 'the steps');
    check(W.share(700, 1888, true) === 35 && W.share(731, 1888, true) === 40, 'a dragged width to the nearest 5');
    check(W.share(0, 1888) === 0 && W.share(100, 0) === 0 && W.share(50, 1888) === 0 && W.share(4000, 1888) === 0, 'no share');
    check(W.TIMES === 2, 'twice');
    // The rule is what the window rules read, and preferredWidth gives the width back (config.js)
    const rule = JSON.parse(W.ruleText('kitty', 38));
    check(rule.wm_class === 'kitty' && rule.preferredWidth === '38%' && Object.keys(rule).length === 2, 'the rule');
    check(W.ruleText('a"b', 50) === '{"wm_class":"a\\"b","preferredWidth":"50%"}', 'a class is quoted');
}

// ---- R8-25 The far end folds away (folds.js) ----
{
    const F = await load('folds.js', {
        'gi://GLib': {}, './layout.js': {}, './config.js': {config: {foldIdle: true}},
    });
    const names = columns => columns.map(c => c.join('')).join(' ');
    const old = new Set(['b', 'c', 'e', 'f', 'g']);
    const stale = w => old.has(w);
    // a [b] [c] d [e f] [g] -> a d and the stack of b c e f g at the end; the shown one never folds
    const cols = [['a'], ['b'], ['c'], ['d'], ['e', 'f'], ['g']];
    const plan = F.foldPlan(cols, stale, 'a');
    check(names(plan.columns) === 'a d bcefg', `the plan: ${names(plan.columns)}`);
    check(plan.runs.length === 2 && plan.runs[0].after === 'a' && plan.runs[1].after === 'd', 'the runs and where they stood');
    check(F.foldPlan(cols, stale, 'g').folded.join('') === 'bcef', 'the shown window stays out');
    check(F.foldPlan([['a'], ['b'], ['c']], w => w === 'b', 'a') === null, 'one column alone does not fold');
    check(F.foldPlan([['b', 'x'], ['c'], ['e']], stale, 'z').folded.join('') === 'ce', 'a column with a used window stays');
    // Opened out: in the order they had, a new window opened since kept where it is
    const present = w => w !== 'e';
    const back = F.unfoldColumns([['a'], ['n'], ['d'], ['b', 'c', 'e', 'f', 'g']], plan.runs, present);
    check(names(back) === 'a b c n d f g', `opened out: ${names(back)}`);
    // The window left of a run closed: the run goes after the one before it, or first
    const gone = F.unfoldColumns([['d'], plan.folded], plan.runs, w => w !== 'a');
    check(names(gone) === 'b c d ef g', `left neighbour gone: ${names(gone)}`);
    check(F.LEAST === 2, 'two columns at least');
}

// ---- R8-09 Back to where you were (back.js) ----
{
    const B = await load('back.js', {
        'gi://GLib': {}, 'gi://Shell': {},
        'resource:///org/gnome/shell/extensions/extension.js': gettext,
        'resource:///org/gnome/shell/ui/main.js': {}, './config.js': {config: {jumpBack: true}},
    });
    const jump = {from: 'editor', to: 'browser', hidden: true, navigating: false, overview: false};
    check(B.isJump(jump), 'a jump to a window off the screen');
    check(!B.isJump({...jump, hidden: false}), 'a window that could be seen is no jump');
    check(!B.isJump({...jump, navigating: true}), 'moving along the strip with its keys is no jump');
    check(!B.isJump({...jump, overview: true}), 'a choice in the overview is no jump');
    check(!B.isJump({...jump, from: null}) && !B.isJump({...jump, to: 'editor'}), 'nothing to go back to');
    check(B.KEEP_S === 60, 'a minute');
}

// ---- R8-06 Pairs stay together (pairs.js) ----
{
    const P = await load('pairs.js', {'./layout.js': {MIN_HEIGHT: 50}, './config.js': {config: {pairs: true}}});
    const s = P.span({x: 100, width: 600}, {x: 708, width: 500}, 1904);
    check(s && s.x === 100 && s.width === 1108, 'the span of two neighbours');
    check(P.span({x: 708, width: 500}, {x: 100, width: 600}, 1904).x === 100, 'either order');
    check(P.span({x: 0, width: 1200}, {x: 1208, width: 1200}, 1904) === null, 'too wide for the screen: no span');
    check(P.span(null, {x: 0, width: 1}, 100) === null, 'no column');
    check(P.complement(721, 1888) === 1167 && P.complement(1880, 1888) === 0, 'the other takes the rest');
    // The live switcher lists a pair once, by the one used last
    const pairs = new P.Pairs({});
    const partners = {a: 'b', b: 'a'};
    pairs.partner = w => partners[w] ?? null;
    check(pairs.once(['b', 'c', 'a', 'd']).join('') === 'bcd', 'a pair once');
    check(pairs.once(['c', 'a']).join('') === 'ca', 'a pair whose other half is not listed');
}

// ---- R9-15 The whole strip at once (whole.js) ----
{
    const W = await load('whole.js', {
        'gi://Clutter': {}, 'gi://GLib': {}, 'gi://Mtk': {}, 'gi://Shell': {}, 'gi://St': {},
        'resource:///org/gnome/shell/extensions/extension.js': gettext,
        'resource:///org/gnome/shell/ui/background.js': {}, 'resource:///org/gnome/shell/ui/main.js': {},
        './config.js': {config: {wholeStrip: true}}, './backgrounds.js': {backgroundActor: () => null},
    });
    const f = W.fit(9000, 1000, {width: 1920, height: 1080});
    check(Math.abs(f.scale - 1920 * 0.92 / 9000) < 1e-9, 'a long strip fits the screen\'s width');
    check(f.x === Math.round((1920 - 9000 * f.scale) / 2), 'in the middle');
    check(W.fit(800, 1000, {width: 1920, height: 1080}).scale < 1, 'the height counts too');
    check(W.fit(100, 100, {width: 1920, height: 1080}).scale === 1, 'never larger than it is');
    check([...W.liveOnes(20, 10)].sort((a, b) => a - b).join() === '4,5,6,7,8,9,10,11,12,13,14,15', 'the twelve nearest live');
    check([...W.liveOnes(20, 0)].sort((a, b) => a - b).join() === '0,1,2,3,4,5,6,7,8,9,10,11', 'from the start');
    check(W.liveOnes(5, 2).size === 5, 'fewer windows: all live');
    check(W.matches('', 'Files') && W.matches('fil', 'Files') && W.matches('REPORT', 'x', 'Q4 report.odt') &&
        !W.matches('mail', 'Files', 'Home'), 'find by app or title');
}

// ---- R9-16 The wallpaper follows the strip (depth.js) ----
{
    const D = await load('depth.js', {
        'gi://St': {}, 'resource:///org/gnome/shell/ui/main.js': {}, './config.js': {config: {wallpaperDrift: false}},
    });
    check(D.offsetOf(0, 5000, 1920, 1920) === Math.round(1920 * D.DEPTH), 'at the start: the most one way');
    check(D.offsetOf(-3080, 5000, 1920, 1920) === -Math.round(1920 * D.DEPTH), 'at the end: the most the other');
    check(D.offsetOf(-1540, 5000, 1920, 1920) === 0, 'in the middle: in its place');
    check(D.offsetOf(400, 5000, 1920, 1920) === D.offsetOf(0, 5000, 1920, 1920), 'past the start: no further');
    check(D.offsetOf(0, 1500, 1920, 1920) === 0, 'a strip narrower than the screen: still');
    check(Math.abs(D.scaleOf() - 1.06) < 1e-9 && (D.scaleOf() - 1) / 2 >= D.DEPTH, 'enlarged enough that no edge shows');
}

// ---- R8-05 Carry it along the strip (carry.js) ----
{
    const C = await load('carry.js', {
        'gi://Clutter': {}, 'gi://GLib': {}, 'gi://Meta': {}, 'gi://Mtk': {},
        'resource:///org/gnome/shell/ui/dnd.js': {}, 'resource:///org/gnome/shell/ui/main.js': {},
        './config.js': {config: {carryDrift: true}},
    });
    const screen = {x: 1920, y: 0, width: 2560, height: 1440};
    check(C.sideOf(1925, 700, screen, 32) === 1 && C.sideOf(1920 + 2555, 700, screen, 32) === -1, 'the two sides');
    check(C.sideOf(2500, 700, screen, 32) === 0, 'not in the middle');
    check(C.sideOf(1921, 10, screen, 32) === 0 && C.sideOf(4479, 10, screen, 32) === 0, 'not in a top corner (the hot corner)');
    check(C.REST_MS === 600, 'a rest of 0.6 s');
    // The pointer is heard only between a drag's begin and end
    const code = fs.readFileSync(new URL('carry.js', TILING), 'utf8');
    check(/'drag-begin'/.test(code) && /addDragMonitor/.test(code) && /removeDragMonitor/.test(code) &&
        !/captured-event|motion-event|get_pointer/.test(code), 'no pointer listening outside a drag');
}

// ---- R8-19 Rest what you're not looking at (naps.js) ----
{
    const N = await load('naps.js', {
        'gi://Gio': {}, 'gi://GLib': {}, 'gi://Gvc': {}, 'gi://Shell': {},
        'resource:///org/gnome/shell/ui/main.js': {}, 'resource:///org/gnome/shell/ui/status/volume.js': {},
        './config.js': {config: {restHidden: false, restApps: []}},
    });
    const app = '0::/user.slice/user-1000.slice/user@1000.service/app.slice/app-flatpak-im.riot.Riot-4242.scope\n';
    check(N.scopeOf(app) === '/user.slice/user-1000.slice/user@1000.service/app.slice/app-flatpak-im.riot.Riot-4242.scope', 'an app\'s scope');
    check(N.scopeOf('0::/user.slice/user-1000.slice/user@1000.service/session.slice/org.gnome.Shell@wayland.service') === null, 'never the shell\'s');
    check(N.scopeOf('0::/user.slice/user-1000.slice/user@1000.service/app.slice/app-gnome-kitty-99.scope/sub') === null, 'not inside a scope');
    check(N.scopeOf('0::/user.slice/user-1000.slice/session-2.scope') === null && N.scopeOf(null) === null, 'not a session');
    const element = {id: 'im.riot.Riot.desktop', name: 'Element'}, music = {id: 'org.gnome.Music.desktop', name: 'Music'};
    check(N.soundOf({id: 'im.riot.Riot', name: null}, element) && N.soundOf({id: null, name: 'element'}, element) &&
        N.soundOf({id: 'riot'}, element) && !N.soundOf({id: 'firefox', name: 'Firefox'}, element), 'whose sound');
    check(N.awake([], [element, music]).all === false, 'quiet: every app may rest');
    check(N.awake([{id: 'org.gnome.Music'}], [element, music]).apps.has('org.gnome.Music.desktop') &&
        !N.awake([{id: 'org.gnome.Music'}], [element, music]).all, 'the one playing stays awake');
    check(N.awake([{id: 'firefox', name: 'Firefox'}], [element]).all, 'a sound nobody chosen owns: nothing rests');
    check(N.awake([], [element], {camera: true}).all && N.awake([], [element], {recording: true}).all &&
        N.awake([], [element], {screen: true}).all, 'microphone, camera, screen: nothing rests');
    check(N.AFTER_S === 300, 'five minutes');
}

console.log('test-strip: ok');
