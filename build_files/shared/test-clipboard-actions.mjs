// Amethystora Clipboard's text actions (textActions.js), which run in the compositor on a copy somebody else may have made:
// what Trim spaces and One line answer, that a text at the limit made of long runs of spaces or line breaks does not
// hold the screen, and that Pretty JSON is not offered for brackets nested deep, whose indented text is huge. The file
// is loaded as it is, its imports taken out and stand-ins given in their place. And, of extension.js loaded the same way, that
// the dialogs that show a copy go when the extension stops, as a lock stops it (audit 2026-12-26, H-3).
//   node build_files/shared/test-clipboard-actions.mjs
// A failure throws, which makes node exit with an error.

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {pathToFileURL} from 'node:url';

const source = fs.readFileSync(new URL('../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-clipboard@arsslensoft.github.io/textActions.js', import.meta.url), 'utf8');
assert.equal(source.match(/^import [^;]*;$/gm).length, 8, 'the imports changed: give the new one a stand-in');

// What GJS adds to a string
String.prototype.format = function (...values) {
    let at = 0;
    return this.replace(/%[ds]/g, () => values[at++]);
};
globalThis.stand_ins = {
    Clutter: {},
    GLib: {get_language_names_with_category: () => ['en_US.UTF-8']},
    GObject: {registerClass: type => type},
    Pango: {},
    St: {},
    Gettext: {domain: () => ({gettext: text => text, ngettext: (one, many, count) => count === 1 ? one : many})},
    Main: {},
    ModalDialog: {ModalDialog: class {}},
};

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'actions-'));
const file = path.join(root, 'textActions.mjs');
fs.writeFileSync(file, 'const {Clutter, GLib, GObject, Pango, St, Gettext, Main, ModalDialog} = globalThis.stand_ins;\n' +
    source.replace(/^import [^;]*;$/gm, ''));
const {actionsFor} = await import(pathToFileURL(file).href);
fs.rmSync(root, {recursive: true});

// An action's result, or the text itself where the action would change nothing and so is not offered
const result = (text, id) => actionsFor(text).find(action => action.id === id)?.result ?? text;

// --- What they answer ------------------------------------------------------------------------------------------------
assert.equal(result('  hello   lab world  ', 'trim'), 'hello lab world');
assert.equal(result('\n\n  a \t b \n\n c  \n\n', 'trim'), 'a b\n\nc');
assert.equal(result('  a  b \n\n c  \n', 'line'), 'a  b c');
assert.equal(result('one\r\ntwo', 'line'), 'one two');

// The same answers as the two patterns that were there before, which were right and only slow, for every short text of
// the characters that matter to them
const ALPHABET = ['a', ' ', '\n', '\t', '\r', ' '];
let texts = [''];
for (let length = 1; length <= 6; length++) {
    texts = texts.flatMap(text => ALPHABET.map(character => text + character));
    for (const text of texts) {
        const trim = text.split('\n').map(line => line.replace(/[ \t ]+/g, ' ').trim()).join('\n').replace(/^\n+|\n+$/g, '');
        const line = text.replace(/\s*\n\s*/g, ' ').trim();
        // An empty result is never offered
        assert.equal(result(text, 'trim'), trim || text, JSON.stringify(text));
        assert.equal(result(text, 'line'), line || text, JSON.stringify(text));
    }
}

// --- Pretty JSON ------------------------------------------------------------------------------------------------------
const offersJson = text => actionsFor(text).some(action => action.id === 'json');
assert.equal(result('{"a":[1,2]}', 'json'), '{\n  "a": [\n    1,\n    2\n  ]\n}');
for (const text of [
    '  [1, 2, 3]  ',
    '{"name":"lab","version":"1.0","scripts":{"test":"node x.js"},"files":["a","b"]}',
    '{"type":"FeatureCollection","features":[{"geometry":{"type":"Polygon","coordinates":[[[1,2],[3,4],[1,2]]]}}]}',
    // Brackets in a string, after an escaped quote and after an escaped backslash among them, are not nesting
    JSON.stringify({pattern: '['.repeat(100), quoted: `"${'{'.repeat(100)}`, path: `\\${'['.repeat(100)}`}),
    // Many brackets side by side are not deep
    JSON.stringify(Array.from({length: 100}, () => ({a: []}))),
])
    assert.ok(offersJson(text), text.slice(0, 80));

const nested = (depth, inside) => `${'['.repeat(depth)}${inside}${']'.repeat(depth)}`;
assert.ok(offersJson(nested(32, '1')), '32 deep');
assert.ok(!offersJson(nested(33, '1')), '33 deep');
assert.ok(!offersJson(`${'{"a":'.repeat(33)}1${'}'.repeat(33)}`), '33 objects deep');
// Behind a string that ends in a backslash, the brackets are counted again
assert.ok(!offersJson(`["\\\\",${nested(33, '1')}]`), 'deep after a string');
// The audit's review: 44 KB that became 88 million characters
assert.ok(!offersJson(nested(2000, Array(20000).fill(1).join())), '2000 deep');

// --- How long they take ----------------------------------------------------------------------------------------------
// A quarter of the longest text the actions take: the two old patterns needed minutes for it, a pass through it needs
// less than a second on a slow machine
const RUN = 256 * 1024;
for (const [what, text] of [
    ['spaces with no line break', `a${' '.repeat(RUN)}b`],
    ['line breaks before a letter', `a${'\n'.repeat(RUN)}b`],
]) {
    const start = performance.now();
    actionsFor(text);
    const taken = performance.now() - start;
    assert.ok(taken < 5000, `${what}: ${Math.round(taken)} ms`);
}

// --- The dialogs that show a copy, at a lock -------------------------------------------------------------------------------
{
    const extension = fs.readFileSync(new URL('../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-clipboard@arsslensoft.github.io/extension.js', import.meta.url), 'utf8');
    // Every dialog made here goes through the one place that keeps it for destroy()
    assert.equal(extension.match(/new ModalDialog\.ModalDialog\(/g).length, 1, 'a dialog of extension.js that nothing keeps');
    const still = () => new Proxy(function () {}, {get: () => still(), set: () => true, apply: () => still(), construct: () => still()});
    const open = [];
    class Dialog {
        constructor() {
            this.contentLayout = still();
            this.buttons = {};
            this.closed = [];
        }
        connect(signal, heard) { if (signal === 'closed') this.closed.push(heard); }
        addButton({label, action}) { this.buttons[label] = action; }
        open() { open.push(this); }
        close() {
            if (!open.includes(this))
                return;
            open.splice(open.indexOf(this), 1);
            this.closed.forEach(heard => heard());
        }
    }
    const stands = {Clutter: still(), Cogl: still(), Gio: still(), GLib: still(), Meta: still(), Shell: still(), St: still(),
        GObject: {registerClass: (...given) => given.at(-1)}, AnimationUtils: still(), MessageTray: still(), Main: still(),
        ModalDialog: {ModalDialog: Dialog}, PanelMenu: {Button: class { destroy() {} }}, PopupMenu: still(), Extension: class {},
        _: text => text, Registry: class {}, ClipboardEntry: class {}, copyFits: still(), DialogManager: class {},
        PrefsFields: still(), Keyboard: class {}, TextActionsDialog: class {}, MAX_PICTURE_BYTES: 1, MAX_TEXT_BYTES: 1};
    const code = extension.replace(/^import [^;]*;$/gm, '').replace('export default class', 'class')
        .replaceAll('#showEditDialog', '_showEditDialog').replaceAll('#showTagDialog', '_showTagDialog');
    // eslint-disable-next-line no-new-func
    const Indicator = new Function('stands', `const {${Object.keys(stands).join(', ')}} = stands;\n${code}\nreturn ClipboardIndicator;`)(stands);
    for (const show of ['_showEditDialog', '_showTagDialog']) {
        const indicator = new Indicator();
        const did = [];
        Object.assign(indicator, {
            menu: {open: () => did.push('menu'), close() {}}, dialogManager: {destroy() {}}, keyboard: {destroy() {}}, _cursorActor: {destroy() {}},
            _updateTagLabel() {}, _setEntryLabel() {}, _updateCache: () => did.push('cache'),
        });
        for (const own of ['_disconnectSettings', '_unbindShortcuts', '_disconnectSelectionListener', '_clearDelayedSelectionTimeout', '_removeHistoryLabel', '_destroyNotifSource'])
            indicator[own] = () => {};
        const item = {entry: {getTag: () => '', getStringValue: () => 'a password', setText: () => did.push('text'), setTag: () => did.push('tag')}};
        indicator[show](item, true);
        const dialog = open[0];
        dialog.buttons.Save();
        assert.ok(did.includes('cache') && did.includes('menu') && open.length === 0, `${show}: Save works`);
        // One at a time
        indicator[show](item, true);
        indicator[show](item, true);
        assert.equal(open.length, 1, `${show}: a dialog left behind another`);
        const left = open[0];
        did.length = 0;
        indicator.destroy();
        assert.equal(open.length, 0, `${show}: still open over the lock screen`);
        left.buttons.Save();
        left.buttons.Discard();
        assert.deepEqual(did, [], `${show}: a button did something after the lock`);
    }
}

console.log('test-clipboard-actions: passed');
