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
        'gi://Gio': {}, 'gi://GLib': {get_monotonic_time: () => 0}, 'gi://Shell': {WindowTracker: {get_default: () => ({get_window_app: window => window.of})}},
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
    // Mutter's rule, for the shell's own launches: began at or after the last input, whatever the app
    const shell = (id, timestamp, app = '/a/b.desktop') => ({id: `gnome-shell/${id}/1-0-host_TIME${timestamp}`, app, timestamp});
    check(A.launched([shell('B', 9000)], null, 'c.desktop', 10000, 9000), 'a launch of the shell at the last input');
    check(A.launched([shell('B', 9100)], null, 'c.desktop', 10000, 9000), 'a launch of the shell after the last input');
    check(!A.launched([shell('B', 8000)], null, 'c.desktop', 10000, 9000), 'another app\'s launch before the last input');
    check(A.launched([shell('B', 3)], null, 'c.desktop', 10, 0xfffffff0), 'a launch after the last input, across the wrap');
    // An activation token of Wayland (every gtk_window_present makes one) says nothing: never judged by its time, nameless or not
    const token = (timestamp, app = null) => ({id: `0f3c8a52-1d6e-4b0a-9a53-6f0d2b1c7e11_TIME${timestamp}`, app, timestamp});
    check(!A.launched([token(9600)], null, 'org.gnome.Fractal.desktop', 10000, 9500), 'a window\'s own token is no asking, newer than the input');
    check(!A.launched([token(0)], null, 'org.gnome.Fractal.desktop', 10000, 9500), 'a token with no time either');
    check(A.launched([token(9600, '/a/org.mozilla.firefox.desktop')], null, 'org.mozilla.firefox.desktop', 10000, 9500), 'a token that names the window\'s app is that app\'s');
    check(A.launched([token(9600)], token(9600).id, null, 10000, 9500), 'a token that is the window\'s startup id');
    // Prompts come forward whoever asked
    check(A.isPrompt('Gcr-prompter', null) && A.isPrompt('Polkit-gnome-authentication-agent-1', null) &&
        A.isPrompt('pinentry-gnome3', null) && A.isPrompt('ssh-askpass', null) && A.isPrompt('x11-ssh-askpass', null), 'keyring, polkit, pinentry and askpass prompts');
    check(!A.isPrompt('Xdg-desktop-portal-gtk', null) && !A.isPrompt(null, 'org.freedesktop.impl.portal.desktop.gnome'), 'a portal\'s dialog is no prompt');
    // What a click on Share opens: a portal's dialog comes forward, unless it is for a window of an app the person is not in
    check(A.isPortal('xdg-desktop-portal-gnome', null) && A.isPortal('Xdg-desktop-portal-gtk', null) &&
        A.isPortal(null, 'org.freedesktop.impl.portal.desktop.gnome.desktop'), 'the portals\' dialogs');
    check(!A.isPortal('my-xdg-desktop-portal-gnome', null) && !A.isPortal('firefox', null) && !A.isPortal(null, null), 'other windows are no portal\'s');
    globalThis.global = {display: {get_last_user_time: () => 0}};
    const app = {get_id: () => 'google-chrome.desktop'};
    const win = (wmClass, of, parent = null) => ({of, get_transient_for: () => parent, get_wm_class: () => wmClass, get_title: () => null,
        get_sandboxed_app_id: () => null, get_startup_id: () => null});
    const asked = Object.create(A.Arrivals.prototype);
    asked._launches = [];
    const browser = win('google-chrome', app), other = win('org.gnome.Software', {get_id: () => 'org.gnome.Software.desktop'});
    const sharing = parent => asked._asked(win('xdg-desktop-portal-gnome', null, parent), {from: browser, family: false});
    check(sharing(null) && sharing(browser) && sharing(win('google-chrome', app)), 'what to share comes forward for the app the person is in');
    check(!sharing(other), 'a portal\'s dialog for another app waits');
    check(!asked._asked(other, {from: browser, family: false}), 'an app\'s own window still waits');
    check(!A.isPrompt('firefox', 'org.mozilla.firefox') && !A.isPrompt('kitty', null) && !A.isPrompt(null, null), 'an ordinary window is no prompt');
    // wl-copy's and wl-paste's pixel is held by nothing, however old they are; an app that says the same in its title is an app
    const named = (wmClass, title) => ({get_wm_class: () => wmClass, get_title: () => title});
    check(A.isClipboardTool(named('io.github.bugaevc.wl-clipboard', 'wl-clipboard')) && A.isClipboardTool(named(null, 'wl-clipboard')), 'wl-clipboard, with an app id and before it had one');
    check(!A.isClipboardTool(named('kitty', 'wl-clipboard')) && !A.isClipboardTool(named(null, null)) && !A.isClipboardTool(named('firefox', 'Firefox')), 'other windows are no clipboard tool');
    // The pill's line goes with the window it is about, once, and no other line does
    const ended = [];
    const arrivals = Object.create(A.Arrivals.prototype);
    arrivals._engine = {tiling: {_ext: {modules: new Map([['pill', {endNotice: notice => ended.push(notice)}]])}}};
    const told = {arrival: {held: true, notice: 'line'}};
    arrivals.forget(told);
    arrivals.forget(told);
    arrivals.forget({arrival: {held: true}});
    arrivals.forget({});
    arrivals.forget(null);
    check(ended.join() === 'line', `a waiting window that closes takes its line along: ${ended.join()}`);
    check(A.SHORTCUT_MS === 5000, 'a shortcut of the person\'s asks for five seconds, of one window');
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
    // A window put into the stack after it folded is left in a column of its own
    const late = F.unfoldColumns([['a'], ['n'], ['d'], ['b', 'c', 'e', 'f', 'g', 'z']], plan.runs, present);
    check(late.flat().includes('z') && late.flat().length === 8 && late.some(c => c.length === 1 && c[0] === 'z'), 'a window put into the stack since is not lost');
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
    const Clutter = {TouchpadGesturePhase: {BEGIN: 0, UPDATE: 1, END: 2, CANCEL: 3}, EVENT_STOP: true, EVENT_PROPAGATE: false};
    const W = await load('whole.js', {
        'gi://Clutter': Clutter, 'gi://GLib': {}, 'gi://Mtk': {}, 'gi://Shell': {}, 'gi://St': {},
        'resource:///org/gnome/shell/extensions/extension.js': gettext,
        'resource:///org/gnome/shell/ui/background.js': {}, 'resource:///org/gnome/shell/ui/main.js': {},
        '../emoji/paste.js': {giveBackTextInput: () => {}},
        './config.js': {config: {wholeStrip: true, gestures: true}}, './backgrounds.js': {backgroundActor: () => null},
    });
    // Four fingers spread close the view; a gesture that opened it never does; other counts are not its
    const whole = new W.Whole({});
    let closed = 0;
    whole.close = () => { closed++; };
    const pinch = (phase, scale, fingers = 4) => whole._pinch({
        get_touchpad_gesture_finger_count: () => fingers, get_gesture_phase: () => phase, get_gesture_pinch_scale: () => scale,
    });
    check(pinch(1, 1.5) === false, 'no view: not its');
    whole._view = {};
    check(pinch(1, 1.5) === true && closed === 0, 'the gesture that opened it does not close it');
    check(pinch(2, 1) === true && pinch(0, 1) === true, 'a new gesture begins');
    check(pinch(1, 1.02) === true && closed === 0, 'a little spread is not enough');
    check(pinch(1, W.SPREAD_OUT) === true && closed === 1, 'spread: closes');
    check(pinch(1, 1.5) === true && closed === 1, 'once per gesture');
    pinch(0, 1);
    check(pinch(1, 1.5, 3) === false && closed === 1, 'three fingers are the windows module\'s');
    // A window that closes takes its card, and the choice follows the card it was on
    const card = (name, calls) => ({window: {disconnectObject: () => calls.push(`${name}-off`)}, card: {destroy: () => calls.push(`${name}-gone`)}});
    const calls = [], cards = ['a', 'b', 'c', 'd'].map(n => card(n, calls));
    whole._view = {cards: [...cards], chosen: 2};
    whole._filter = () => {};
    whole._gone(cards[0]);
    check(whole._view.cards.length === 3 && whole._view.chosen === 1 && calls.join() === 'a-off,a-gone', 'a card before the choice goes: the choice stays on its window');
    whole._gone(cards[2]);
    check(whole._view.chosen === 1 && whole._view.cards[1] === cards[3], 'the chosen card goes: the next is chosen');
    whole._gone(cards[3]);
    check(whole._view.chosen === 0 && whole._view.cards.length === 1, 'the last card chosen goes: the one before');
    whole._gone(cards[3]);
    whole._gone(cards[1]);
    check(closed === 2 && whole._view.cards.length === 0, 'the last card going closes the view');
    check(W.PINCH_IN < 1 && W.SPREAD_OUT > 1, 'pinch in and spread out are either side of one');
    const code = fs.readFileSync(new URL('whole.js', TILING), 'utf8');
    check(/popModal[\s\S]*set_key_focus\(null\);\s*giveBackTextInput\(\)/.test(code), 'the input method goes back to the window when it closes');
    const bare = code.replace(/^\s*\/\/.*$/gm, '');
    check((bare.match(/paint_to_content/g) ?? []).length === 1 && /_photograph\(current\)/.test(bare), 'one picture a step, never all at once');
    check(/view\.stills/.test(code) && /source_remove\(view\.stills\)/.test(code), 'the stills\' timer is the view\'s and goes with it');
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
    // A stand-in for the files the freezer writes: each write takes the time it is given, in the order asked
    const files = new Map(), writes = [], slow = [];
    let failList = false;
    const wait = ms => new Promise(resolve => setTimeout(resolve, ms));
    class File {
        constructor(path) { this.path = path; }
        get_parent() { return new File(this.path.slice(0, this.path.lastIndexOf('/'))); }
        make_directory_async(p, c, cb) { setTimeout(() => cb(this, {}), 1); }
        make_directory_finish() {}
        append_to_async(f, p, c, cb) { setTimeout(() => cb(this, {path: this.path}), 1); }
        append_to_finish(r) {
            const path = r.path;
            const stream = {
                write_bytes_async: (bytes, p, c, cb) => setTimeout(() => {
                    const text = new TextDecoder().decode(bytes.data);
                    writes.push([path, text.trim()]);
                    files.set(path, text);
                    cb(stream, {});
                }, slow.shift() ?? 1),
                write_bytes_finish() {},
                close_async: (p, c, cb) => cb(stream, {}),
                close_finish() {},
            };
            return stream;
        }
        load_contents_async(c, cb) { setTimeout(() => cb(this, {path: this.path}), 1); }
        load_contents_finish(r) {
            if (!files.has(r.path))
                throw new Error('missing');
            return [true, new TextEncoder().encode(files.get(r.path))];
        }
        replace_contents_bytes_async(bytes, e, b, f, c, cb) {
            setTimeout(() => { if (!failList) files.set(this.path, new TextDecoder().decode(bytes.data)); cb(this, {}); }, 1);
        }
        replace_contents_finish() { if (failList) throw new Error('no room'); }
        // The shell is going away: written at once
        append_to(f, c) {
            const path = this.path;
            return {write_bytes(bytes) { const text = new TextDecoder().decode(bytes.data); writes.push([path, text.trim()]); files.set(path, text); }, close() {}};
        }
        delete() { files.delete(this.path); }
        delete_async(p, c, cb) { setTimeout(() => { files.delete(this.path); cb(this, {}); }, 1); }
        delete_finish() {}
    }
    const stands = () => ({
        'gi://Gio': {File: {new_for_path: path => new File(path)}, FileCreateFlags: {NONE: 0, PRIVATE: 1, REPLACE_DESTINATION: 2}},
        'gi://GLib': {
            build_filenamev: parts => parts.join('/'), get_user_runtime_dir: () => '/run/user/1000', PRIORITY_DEFAULT: 0, PRIORITY_LOW: 1,
            Bytes: class { constructor(data) { this.data = data; } },
        },
        'gi://Gvc': {}, 'gi://Shell': {}, 'resource:///org/gnome/shell/extensions/extension.js': {InjectionManager: class {}},
        'resource:///org/gnome/shell/ui/main.js': {}, 'resource:///org/gnome/shell/ui/status/volume.js': {},
        './config.js': {config: {restHidden: false, restApps: []}},
    });
    const N = await load('naps.js', stands());
    const slice = '/user.slice/user-1000.slice/user@1000.service/app.slice';
    const app = `0::${slice}/app-flatpak-im.riot.Riot-4242.scope\n`;
    check(N.scopeOf(app) === `${slice}/app-flatpak-im.riot.Riot-4242.scope`, 'an app\'s scope');
    check(N.scopeOf('0::/user.slice/user-1000.slice/user@1000.service/session.slice/org.gnome.Shell@wayland.service') === null, 'never the shell\'s');
    check(N.scopeOf('0::app.slice/app-x.scope') === null && N.scopeOf('0::/system.slice/foo/app.slice/app-x.scope') === null, 'only this account\'s, by a full path');
    check(N.sessionOf('4242 (my prog) (x) S 100 4242 4200 0 -1') === 4200 && N.sessionOf('garbage') === 0, 'the session in a stat line');
    check(N.scopeOf(`0::${slice}/app-gnome-kitty-99.scope/sub`) === null, 'not inside a scope');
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
    // What a scope holds, and which scopes are one Flatpak's
    check([...N.pidsOf('12\n300\nx\n0\n')].join() === '12,300', 'cgroup.procs');
    const names = ['app-flatpak-im.riot.Riot-4242.scope', 'app-flatpak-im.riot.Riot-4243.scope', 'app-flatpak-im.riotX.Riot-1.scope',
        'app-flatpak-org.gnome.Boxes-9.scope', 'app-gnome-kitty-99.scope', 'x.service'];
    check(N.siblingsOf(`${slice}/${names[0]}`, names).join() === `${slice}/${names[1]}`, 'a Flatpak\'s sibling scopes, and no other app\'s');
    check(N.siblingsOf(`${slice}/app-gnome-kitty-99.scope`, names).length === 0, 'a scope that is not a Flatpak\'s has none');
    // A media player playing: by process, by name, or when it cannot be told
    check(N.playerOwns({name: 'org.mpris.MediaPlayer2.firefox.instance_1_5', pid: 7}, element, new Set([7])), 'a player in the scope');
    check(N.playerOwns({name: 'org.mpris.MediaPlayer2.riot', pid: 8}, element, new Set([7])), 'a player named for the app');
    check(!N.playerOwns({name: 'org.mpris.MediaPlayer2.spotify', pid: 8}, element, new Set([7])), 'another app\'s player');
    check(N.playerOwns({name: 'org.mpris.MediaPlayer2.spotify', pid: 0}, element, new Set([7])), 'a player nobody can place holds it back');
    check(N.inhibitorOwns('im.riot.Riot.desktop', element) && !N.inhibitorOwns('org.gnome.Music', element) && !N.inhibitorOwns('', element), 'an inhibitor\'s app');

    // The freezer: a thaw never lands before the freeze it follows, and the list of scopes frozen is written first
    const scope = `${slice}/app-gnome-kitty-99.scope`, file = `/sys/fs/cgroup${scope}/cgroup.freeze`;
    slow.push(30, 1);
    const frozenOk = N.freeze(scope);
    const thawed = N.thaw(scope);
    await Promise.all([frozenOk, thawed]);
    check(writes.filter(w => w[0] === file).map(w => w[1]).join() === '1,0', `freeze then thaw, in that order (${JSON.stringify(writes)})`);
    check(files.get(file) === '0\n' && !files.has('/run/user/1000/amethystora/resting') && N.frozen.size === 0, 'thawed: the list is gone');
    writes.length = 0;
    // The list is on disk before the freeze is written, and holds the scope until the thaw
    await N.freeze(scope);
    check(files.get('/run/user/1000/amethystora/resting') === `${scope}\n`, 'the list names the scope frozen');
    check(files.get(file) === '1\n', 'frozen');
    // The list cannot be written: nothing is frozen unrecorded
    failList = true;
    writes.length = 0;
    check(await N.freeze(scope) === false && !writes.some(w => w[0] === file) && N.frozen.size === 0, 'no list, no freeze');
    failList = false;
    // A shell that died with the scope frozen: the next one thaws what the list names, and only app scopes, then removes the list
    const D = await load('naps.js', stands());
    files.set('/run/user/1000/amethystora/resting', `${scope}\n/sys/../etc/passwd\n${slice}/../x.scope\nnot a path\n`);
    writes.length = 0;
    await D.recover();
    check(writes.length === 1 && writes[0][0] === file && writes[0][1] === '0', `a crashed shell's frozen scope is thawed, and nothing else (${JSON.stringify(writes)})`);
    check(files.get(file) === '0\n' && !files.has('/run/user/1000/amethystora/resting'), 'thawed at start, the list removed');
    // Looked for once
    files.set('/run/user/1000/amethystora/resting', `${scope}\n`);
    writes.length = 0;
    await D.recover();
    check(writes.length === 0, 'looked for once a run');
    // The shell is going away: all that is frozen is thawed before it returns, and nothing freezes after
    const T = await load('naps.js', stands());
    await T.freeze(scope);
    writes.length = 0;
    T.thawNow();
    check(writes.length === 1 && writes[0][0] === file && writes[0][1] === '0' && T.frozen.size === 0 && !files.has('/run/user/1000/amethystora/resting'), 'thawed at once at the end');
    writes.length = 0;
    check(await T.freeze(scope) === false && writes.length === 0, 'nothing freezes once the shell is going');
    // The code never blocks and reads the freezer only through Gio
    const code = fs.readFileSync(new URL('naps.js', TILING), 'utf8');
    check(!/get_property|_cameraMonitor\?\.cameras_in_use \?\? false/.test(code) && /camera: cameraUse \?\? true/.test(code), 'unknown camera or screen counts as in use');
}

console.log('test-strip: ok');
