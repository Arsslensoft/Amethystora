// Nothing unsaved at shutdown (R8-21; modules/quit/unsavedlogic.js of Amethystora UI), checked under node by 20-tests.sh: which of
// the session's inhibitors the sheet is about, what is made of the words an app gives as its reason (they come from another
// process), how many apps and windows are drawn, which window Show goes to next, and what a picture's size is. The sheet's
// files are also read for what must never be in them (a write, a blocking call, a title).
//   node build_files/shared/test-unsaved.mjs

import {strict as assert} from 'node:assert';
import {readFileSync} from 'node:fs';

const UI = '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules/quit/';
import {INHIBIT_LOGOUT, MOST_APPS, MOST_INHIBITORS, MOST_REASON, cleanReason, desktopId, fit, holders, nextWindow, validPath} from
    '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules/quit/unsavedlogic.js';

// ---- Which inhibitors ----
const inhibitor = (appId, flags, reason = 'Busy', path = '/org/gnome/SessionManager/Inhibitor1') => ({path, appId, flags, reason});
{
    // The four this machine had (work/spikes.md): only those that stop a logout are the sheet's business
    const {apps, more} = holders([
        inhibitor('com.brave.Browser', 1, 'Download in progress'),
        inhibitor('mutter', 8, 'idle-inhibit'),
        inhibitor('org.gnome.TextEditor', 1 | 4, 'Unsaved changes'),
        inhibitor('com.brave.Browser', 4, 'Playing audio'),
    ]);
    assert.deepEqual(apps.map(a => [a.id, a.reason, a.count]), [['com.brave.Browser.desktop', 'Download in progress', 1],
        ['org.gnome.TextEditor.desktop', 'Unsaved changes', 1]]);
    assert.equal(more, 0);
}
// One entry for each app, however many inhibitors it holds, with the first reason it gave
{
    const {apps} = holders([inhibitor('a.b', 1, 'first'), inhibitor('a.b.desktop', 1, 'second'), inhibitor('c.d', 1, 'third')]);
    assert.deepEqual(apps.map(a => [a.id, a.reason, a.count]), [['a.b.desktop', 'first', 2], ['c.d.desktop', 'third', 1]]);
}
// Not an app id, not a number of flags, not an inhibitor: left out
{
    const {apps} = holders([inhibitor('', 1), inhibitor('../../etc/passwd x', 1), inhibitor('with space', 1), inhibitor('a/b', 1),
        inhibitor('x'.repeat(300), 1), inhibitor(null, 1), inhibitor('ok.app', '1'), null, undefined, 7, 'x', inhibitor('good.app', 1)]);
    assert.deepEqual(apps.map(a => a.id), ['good.app.desktop']);
}
// The count of apps is bounded, and what is left out is counted
{
    const many = Array.from({length: 20}, (unused, i) => inhibitor(`app.n${i}`, 1));
    const {apps, more} = holders(many);
    assert.equal(apps.length, MOST_APPS);
    assert.equal(more, 20 - MOST_APPS);
    // Past the most inhibitors read, nothing more is looked at
    const huge = Array.from({length: 5000}, (unused, i) => inhibitor(`app.n${i}`, 1));
    assert.equal(holders(huge).apps.length + holders(huge).more, MOST_INHIBITORS);
}
assert.equal(holders([]).apps.length, 0);
assert.equal(INHIBIT_LOGOUT, 1);

// ---- Paths, and the id a name is looked up by ----
assert.equal(validPath('/org/gnome/SessionManager/Inhibitor7'), true);
for (const bad of ['/org/gnome/SessionManager', '/org/gnome/SessionManager/Inhibitor', '/org/gnome/SessionManager/InhibitorX',
    '/org/gnome/SessionManager/Inhibitor1/../x', '/org/freedesktop/DBus', '', null, 7, '/org/gnome/SessionManager/Inhibitor' + '9'.repeat(40)])
    assert.equal(validPath(bad), false, `a path that is not an inhibitor's: ${bad}`);
assert.equal(desktopId('org.gnome.TextEditor'), 'org.gnome.TextEditor.desktop');
assert.equal(desktopId('org.gnome.TextEditor.desktop'), 'org.gnome.TextEditor.desktop');
assert.equal(desktopId('a b'), '');
assert.equal(desktopId('a\u0000b'), '');
assert.equal(desktopId(''), '');
assert.equal(desktopId(5), '');

// ---- The words of an app ----
assert.equal(cleanReason('Download in progress'), 'Download in progress');
assert.equal(cleanReason('  Unsaved\n\tchanges\u0007  in\u202e a   file  '), 'Unsaved changes in a file');
assert.equal(cleanReason('line\u2028break\u2029here'), 'line break here');
assert.equal(cleanReason(null), '');
assert.equal(cleanReason({}), '');
assert.equal(cleanReason(''), '');
{
    const long = cleanReason('x'.repeat(100000));
    assert.equal(long.length, MOST_REASON);
    assert.ok(long.endsWith('…'));
    // A million characters of space and one of text is cut before it is walked: bounded work, no pattern that backs up
    const started = process.hrtime.bigint();
    cleanReason(' '.repeat(5e6) + 'x');
    cleanReason('a\u0007'.repeat(2.5e6));
    assert.ok(Number(process.hrtime.bigint() - started) / 1e6 < 200, 'a hostile reason is cut before it is cleaned');
}

// An emoji at the cut, or half of one, never leaves a broken character
{
    const emoji = '😀';
    const cut = cleanReason('x'.repeat(MOST_REASON - 2) + emoji + emoji + 'tail');
    assert.ok(!/[\ud800-\udfff](?![\udc00-\udfff])|(?<![\ud800-\udbff])[\udc00-\udfff]/.test(cut.replace(/😀/g, 'e')), 'no half of a pair');
    assert.equal(Array.from(cut).length, MOST_REASON);
    assert.equal(cleanReason('a\ud83dz'), 'a z', 'a lone half is a space');
    assert.equal(cleanReason('a\ude00z'), 'a z');
    assert.equal(cleanReason('a😀z'), 'a😀z');
    assert.equal(cleanReason('x'.repeat(MOST_REASON - 1) + '😀'), 'x'.repeat(MOST_REASON - 1) + '😀');
}

// ---- Which window Show goes to ----
assert.equal(nextWindow([], undefined), -1);
assert.equal(nextWindow([5, 3, 9], undefined), 0, 'the first time, the most recently used');
assert.equal(nextWindow([5, 3, 9], 5), 1, 'then the next');
assert.equal(nextWindow([5, 3, 9], 9), 0, 'and round again');
assert.equal(nextWindow([3, 5, 9], 5), 2, 'the window shown is the first after it is activated: the next is its neighbour');
assert.equal(nextWindow([5], 5), 0);
assert.equal(nextWindow([5, 3], 77), 0, 'a window that was closed since: from the start');

// ---- A picture's size ----
assert.deepEqual(fit(1000, 500, 200, 200), {scale: 0.2, width: 200, height: 100});
assert.deepEqual(fit(100, 50, 200, 200), {scale: 1, width: 100, height: 50}, 'never larger than it is');
assert.equal(fit(0, 10, 100, 100).width, 0);
assert.equal(fit(NaN, 10, 100, 100).width, 0);
assert.equal(fit(10, -1, 100, 100).width, 0);

// ---- What the three files must never hold ----
const files = ['unsaved.js', 'unsavedlogic.js', 'unsaveddbus.js'].map(name => [name, readFileSync(new URL(UI + name, import.meta.url), 'utf8')]);
for (const [name, source] of files) {
    assert.ok(!/[a-z]_sync\(|file_get_contents|load_contents|file_test|query_exists|communicate_utf8\(|\.spawn_sync|wait_check\(/.test(source), `${name} blocks the shell`);
    assert.ok(!/Subprocess|spawn|replace_contents|make_directory|\.delete\(|set_contents|console\.(log|info|debug)/.test(source), `${name} starts, writes or logs`);
    assert.ok(!/get_title|get_description|set_markup|use_markup = true|use_markup: true/.test(source), `${name} reads a title or draws markup`);
}
const sheet = files[0][1];
// It never answers the dialog for the person: no confirm, no signal of its own, no Power off on the person's behalf
assert.ok(!/_confirm|ConfirmedShutdown|ConfirmedReboot|ConfirmedLogout|emit_signal|SessionManager.*(Shutdown|Logout|Reboot)/.test(sheet), 'the sheet only ever cancels');
assert.ok(/dialog\.cancel\(\)/.test(sheet), 'Show cancels');
const bus = files[2][1];
assert.deepEqual([...bus.matchAll(/'(Get[A-Za-z]+)'/g)].map(m => m[1]).sort(), ['GetAppId', 'GetFlags', 'GetInhibitors', 'GetReason'], 'only reads');
assert.ok(/TIMEOUT = \d+/.test(bus) && !/, -1,|-1, cancellable/.test(bus), 'every call has a time limit');

console.log('test-unsaved: ok');
