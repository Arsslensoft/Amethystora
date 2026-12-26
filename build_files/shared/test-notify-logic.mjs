// The notification ideas' sums of rounds 8 and 9, which need no screen and no GNOME: who dismissed (the hub that tells
// Just dismissed and Quiet what you always ignore of a person's dismissal, and nothing else), what Just dismissed keeps and
// for how long, the week a dismissal counts in, a reply's button, the keys of the notification mode, and the recent-files
// lists R8-15 reads. Checked under node and gjs alike:
//   node build_files/shared/test-notify-logic.mjs
// A failure throws, which makes either exit with an error.

const UI = '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules';
const {createHub} = await import(`${UI}/pill/dismisshub.js`);
const logic = await import(`${UI}/pill/notifylogic.js`);

const say = globalThis.print ?? console.log;
const failures = [];
let count = 0;

function same(what, got, want) {
    count++;
    if (JSON.stringify(got) !== JSON.stringify(want))
        failures.push(`${what}: expected ${JSON.stringify(want)}, got ${JSON.stringify(got)}`);
}

// --- The hub: only a person's dismissal is told ----------------------------------------------------------------------
const DISMISSED = 2;
const EXPIRED = 1;

// GNOME's Notification: destroy(reason = DISMISSED); activate() and an action's callback call destroy() with no reason
function makeProto() {
    return {
        destroy(reason = DISMISSED) {
            (this.log ?? []).push(`destroy:${reason}`);
        },
        activate() {
            this.destroy();
        },
    };
}
const proto = makeProto();
const ground = proto.destroy;
const hub = createHub(proto, DISMISSED);
const note = (more = {}) => Object.assign(Object.create(proto), {log: [], source: {}, ...more});

same('before anyone listens, the prototype is GNOME\'s own', proto.destroy === ground, true);
const told = [];
const stop = hub.listen(n => told.push(n.log.length));
same('listening wraps it once', [proto.destroy !== ground, hub.state.wrapped], [true, true]);

const a = note();
a.destroy(DISMISSED);
same('a dismissal is told, before GNOME\'s own destroy runs', [told, a.log], [[0], ['destroy:2']]);

told.length = 0;
note().activate();
note().destroy();
note().destroy(EXPIRED);
note().destroy(undefined);
same('an activation, an action (no reason), an expiry are not told', told, []);

note({source: {_inDestruction: true}}).destroy(DISMISSED);
note({isTransient: true}).destroy(DISMISSED);
note({forFeedback: true}).destroy(DISMISSED);
note({_destroyed: true}).destroy(DISMISSED);
note({_amethystoraOwn: true}).destroy(DISMISSED);
same('a source going away, a transient, a feedback, a destroyed and our own notification are not told', told, []);

const b = note({source: undefined});
b.destroy(DISMISSED);
same('a notification without a source is told', told.length, 1);

// A listener that fails does not stop the destruction, nor the next listener
const second = [];
const stopSecond = hub.listen(() => second.push(1));
const bad = hub.listen(() => { throw new Error('no'); });
const c = note();
const realError = console.error;
console.error = () => {};
c.destroy(DISMISSED);
console.error = realError;
same('one listener failing leaves the others and GNOME\'s destroy', [second.length, c.log], [1, ['destroy:2']]);
bad();
stopSecond();

stop();
same('nobody listening: GNOME\'s own destroy is back', [proto.destroy === ground, hub.state.listeners], [true, 0]);

// Another wrapper on top: ours is left passing the call on, and told nothing
const stop2 = hub.listen(() => told.push('x'));
const ours = proto.destroy;
proto.destroy = function (...args) { return ours.apply(this, args); };
stop2();
told.length = 0;
const d = note();
d.destroy(DISMISSED);
same('a wrapper over ours: still passes the call on, tells no one', [d.log, told, hub.state.passing], [['destroy:2'], [], true]);

// Another wrapper that was under ours puts back the original: ours is out of the chain, and listening wraps again
{
    const p2 = makeProto();
    const original = p2.destroy;
    const h2 = createHub(p2, DISMISSED);
    const heard = [];
    const off1 = h2.listen(() => heard.push('a'));
    const ours1 = p2.destroy;
    p2.destroy = original;
    same('ours is out of the chain', [h2.state.wrapped, h2.state.passing], [false, true]);
    const off2 = h2.listen(() => heard.push('b'));
    same('listening wraps again', [p2.destroy !== original, p2.destroy !== ours1, h2.state.wrapped], [true, true, true]);
    const n2 = Object.assign(Object.create(p2), {log: [], source: {}});
    n2.destroy(DISMISSED);
    same('each listener is told once', heard, ['a', 'b']);
    // The old wrapper of ours inside another's chain only passes the call on
    const old = Object.assign(Object.create({destroy: ours1}), {log: [], source: {}});
    heard.length = 0;
    old.destroy(DISMISSED);
    same('an old wrapper left in a chain tells no one', heard, []);
    off1();
    off2();
    same('and everything is put back', p2.destroy === original, true);
}

// Toggling the key while another extension's wrapper sits on top reaches GNOME's destroy once, however often
{
    const p3 = makeProto();
    const base = p3.destroy;
    const h3 = createHub(p3, DISMISSED);
    for (let i = 0; i < 1000; i++) {
        const off = h3.listen(() => {});
        // Another extension wraps on top of ours each time, and puts its own back under ours never: ours stays under it
        const ours = p3.destroy;
        const other = function (...a) { return ours.apply(this, a); };
        p3.destroy = other;
        off();
    }
    const probe = Object.assign(Object.create(p3), {log: [], source: {}});
    // Each layer of ours calls the one below once: a destroy reaches GNOME's own once, whatever the depth
    probe.destroy(DISMISSED);
    same('1000 toggles under another extension still reach GNOME\'s destroy once', probe.log.length, 1);
    }

// Another extension that wraps destroy is turned off and on again many times: ours is cut out each time and wraps again, and is never refused
{
    const p4 = makeProto();
    const gnomes = p4.destroy;
    const wrapIt = () => { const under = p4.destroy; p4.destroy = function (...a) { return under.apply(this, a); }; };
    wrapIt();
    const h4 = createHub(p4, DISMISSED);
    const told4 = [];
    h4.listen(() => told4.push(1));
    for (let round = 0; round < 12; round++) {
        p4.destroy = gnomes;
        wrapIt();
        const off = h4.listen(() => {});
        off();
        const n4 = Object.assign(Object.create(p4), {log: [], source: {}});
        n4.destroy(DISMISSED);
    }
    same('twelve cut-outs and wraps again: each dismissal told once', told4.length, 12);
    same('and ours is on top', h4.state.wrapped, true);
}

// A body with markup Pango cannot parse (a link) is shown as words
same('tags taken off, entities decoded, a lone < kept', [logic.stripTags('<b>Sam</b>: see <a href="x">this</a> &amp; that'), logic.stripTags('a <b'), logic.stripTags('')],
    ['Sam: see this & that', 'a <b', '']);
// How long RUN takes: a builder busy with other work can hold one run up, so one over LIMIT is run twice more and the
// quickest counts (a scan as slow as the square of its text is over it every time)
function quickest(run, limit) {
    let result;
    let took = Infinity;
    for (let round = 0; round < 3 && took >= limit; round++) {
        const began = Date.now();
        result = run();
        took = Math.min(took, Date.now() - began);
    }
    return {result, took};
}
const markup = quickest(() => {
    logic.stripTags('<'.repeat(200000) + 'x'.repeat(1 << 20));
    logic.stripTags('<a '.repeat(300000));
}, 500);
same(`markup made to cost is stripped in well under a second (${markup.took} ms)`, markup.took < 500, true);

// --- Just dismissed keeps five, each for ten minutes ----------------------------------------------------------------
const T0 = 1_800_000_000_000;
const e = (n, at = T0) => ({at, title: `t${n}`});
let list = [];
for (let i = 0; i < 7; i++)
    list = logic.kept(list, e(i, T0 + i * 1000), T0 + i * 1000);
same('at most five, the newest first', list.map(x => x.title), ['t6', 't5', 't4', 't3', 't2']);
same('a ten-minute-old one is gone, a nine-minute one stays', logic.pruned([e(1, T0), e(2, T0 + 60000)], T0 + logic.KEEP_MS).map(x => x.title), ['t2']);
same('one from the future (a clock set back) is dropped', logic.pruned([e(1, T0 + 3_600_000)], T0).length, 0);
same('minutes left, at least one', [logic.minutesLeft(e(1), T0), logic.minutesLeft(e(1), T0 + 9 * 60000 + 59000), logic.minutesLeft(e(1), T0 + 5 * 60000)], [10, 1, 5]);
same('the next to go', logic.nextGone([e(1, T0 + 5000), e(2, T0)]), T0 + logic.KEEP_MS);
same('nothing kept: no next, so no timer', logic.nextGone([]), null);

// --- R8-14: weeks start on Monday, and count from the week of 1 January 1970 ---------------------------------------------
const wk = (y, m, d) => logic.weekOf(new Date(y, m - 1, d));
same('1 January 1970 (a Thursday) is week 0 and so is the Sunday after it', [wk(1970, 1, 1), wk(1970, 1, 4)], [0, 0]);
same('the Monday after starts week 1', wk(1970, 1, 5), 1);
same('Sunday and Monday of 2026-12', [wk(2026, 12, 13), wk(2026, 12, 14)], [logic.weekOf(new Date(2026, 11, 7)), logic.weekOf(new Date(2026, 11, 7)) + 1]);
same('a week\'s type is its number', logic.weekType(2900), 'unopened-2900');
same('the sixty weeks before are forgotten', [logic.oldWeekTypes(2900).length, logic.oldWeekTypes(2900)[0], logic.oldWeekTypes(2900)[59], logic.oldWeekTypes(2900, 2)], [60, 'unopened-2899', 'unopened-2840', ['unopened-2899', 'unopened-2898']]);
same('GNOME\'s folder for an app\'s settings', [logic.canonicalId('org.gnome.Fractal'), logic.canonicalId('Foo__Bar.baz'), logic.appSettingsPath('org.gnome.Fractal')],
    ['org-gnome-fractal', 'foo-bar-baz', '/org/gnome/desktop/notifications/application/org-gnome-fractal/']);

// --- R9-12: which of a notification's buttons is a reply -----------------------------------------------------------------
same('Reply, in any case and with its stops', ['Reply', 'reply…', 'REPLY:', ' Reply '].map(w => logic.isReply(w)), [true, true, true, true]);
same('Reply to ..., Respond; not Answer (it takes a call)', ['Reply to Sam', 'Respond', 'Answer'].map(w => logic.isReply(w)), [true, true, false]);
same('not a reply', ['Open', 'Replying later', 'Mark as read', '', '   ', null, 5].map(w => logic.isReply(w)), [false, false, false, false, false, false, false]);
{
    // In the compositor, for every button of a notification an app sends (audit 2026-12-26, H-4)
    const began = Date.now();
    same('a label with no end is no reply', [logic.isReply(`${'!'.repeat(100000)}a`), logic.isReply(`Reply ${'.'.repeat(100000)}`)], [false, false]);
    same('and is not walked over and over', Date.now() - began < 200, true);
}
same('our own words count', [logic.isReply('Antworten', ['Antworten']), logic.isReply('Antworten', [])], [true, false]);

// --- R9-12: the order of the list, the steps, the keys --------------------------------------------------------------------
same('urgent first, then the newest, then the later one of two at the same time', logic.ordered([{at: 5}, {at: 9}, {critical: true, at: 1}, {at: 9}, {}]), [2, 3, 1, 0, 4]);
same('no notifications', logic.ordered([]), []);
same('steps stay inside the list', [logic.stepIndex(0, 3, -1), logic.stepIndex(0, 3, 1), logic.stepIndex(2, 3, 1), logic.stepIndex(0, 0, 1)], [0, 1, 2, 0]);
same('after one goes the next takes its place, the last steps back', [logic.afterRemove(0, 3), logic.afterRemove(1, 3), logic.afterRemove(2, 3), logic.afterRemove(0, 1)], [0, 1, 1, 0]);
same('the keys', [['Return', false], ['KP_Enter', false], ['Delete', false], ['Delete', true], ['KP_Delete', true], ['Up', false], ['Down', false], ['Escape', false], ['r', false], ['R', true], ['x', false]]
    .map(([name, shift]) => logic.modeAction(name, shift)),
    ['open', 'open', 'dismiss', 'dismiss-all', 'dismiss-all', 'previous', 'next', 'leave', 'reply', 'reply', null]);
same('R by its place on a layout where it is another letter, not where it is a Latin one', [logic.modeAction('Cyrillic_ka', false, 27), logic.modeAction('Cyrillic_ka', false, 28), logic.modeAction('p', false, 27)], ['reply', null, null]);
same('the reply button among the others', [logic.replyIndex(['Open', 'Reply']), logic.replyIndex(['Mark as read']), logic.replyIndex([])], [1, -1, -1]);

// --- R8-15: the recent-files list ----------------------------------------------------------------------------------------
const xbel = `<?xml version="1.0" encoding="UTF-8"?>
<xbel version="1.0">
  <bookmark href="file:///home/p/Documents/a%20b.pdf" added="2026-12-19T10:00:00Z" modified="2026-12-19T10:00:00Z" visited="2026-12-19T10:00:00Z">
    <info/>
  </bookmark>
  <bookmark href="file:///home/p/.cache/x.png" added="2026-12-19T10:00:30Z" modified="x" visited="y"/>
  <bookmark href="file:///home/p/old.txt" added="2020-01-01T00:00:00Z"/>
  <bookmark href="file:///home/p/bad.txt" added="not a date"/>
  <bookmark added="2026-12-19T10:00:00Z"/>
</xbel>`;
const marks = logic.bookmarksOf(xbel);
same('three bookmarks have an address and a date', marks.length, 3);
const NOW = Date.parse('2026-12-19T10:01:00Z');
same('newest added', logic.newestAdded(marks), Date.parse('2026-12-19T10:00:30Z'));
same('added since, within two minutes, newest first', logic.addedSince(marks, 0, NOW).map(m => m.href),
    ['file:///home/p/.cache/x.png', 'file:///home/p/Documents/a%20b.pdf']);
same('nothing is new after the last read', logic.addedSince(marks, logic.newestAdded(marks), NOW), []);
same('one added an hour ago is not a save', logic.addedSince(marks, 0, NOW + 3_600_000), []);
same('not text: no bookmarks', [logic.bookmarksOf(null), logic.bookmarksOf(7), logic.newestAdded([])], [[], [], 0]);
same('a file in the home', logic.savedPath('file:///home/p/Documents/a%20b.pdf', '/home/p'), '/home/p/Documents/a b.pdf');
same('not in a hidden folder, not outside the home, not an odd address',
    ['file:///home/p/.cache/x.png', 'file:///home/p/Documents/.x', 'file:///tmp/x', 'file:///home/pp/x', 'http://x/y', 'file:///home/p/%00', 'file:///home/p/%E0%A4%A', 'file:///home/p/', 'file:///home/p//x']
        .map(h => logic.savedPath(h, '/home/p')), Array(9).fill(null));
same('the folder\'s name, Home for the home', [logic.folderOf('/home/p/Documents/a.pdf', '/home/p', 'Home'), logic.folderOf('/home/p/a.pdf', '/home/p', 'Home'),
    logic.folderOf('/home/p/a/b/c.pdf', '/home/p/', 'Home'), logic.nameOf('/home/p/a/b.pdf')], ['Documents', 'Home', 'b', 'b.pdf']);

// --- The list is a file anyone can write: a name with & or ', and text made to cost time ----------------------------------------
const listed = `<xbel><bookmark href="file:///home/p/Documents/Tom%20&amp;%20Jerry&apos;s.odt" added="2026-12-19T10:00:00Z"/>
<bookmark href="file:///home/p/a&amp;amp;b.txt" added="2026-12-19T10:00:00Z"/><bookmark href="file:///home/p/%26&#38;&#x26;.txt" added="2026-12-19T10:00:00Z"/></xbel>`;
same('the entities of an address are decoded, once', logic.bookmarksOf(listed).map(m => logic.savedPath(m.href, '/home/p')),
    ["/home/p/Documents/Tom & Jerry's.odt", '/home/p/a&amp;b.txt', '/home/p/&&&.txt']);
for (const [what, text] of [['tags never closed', '<bookmark '.repeat(100000)], ['an attribute never closed', `<bookmark href="${'x'.repeat(1 << 20)}`],
    ['bookmarks of one open quote', '<bookmark href="'.repeat(60000)], ['tags and no ends', '<bookmark a="1" '.repeat(60000)]]) {
    const {result: found, took} = quickest(() => logic.bookmarksOf(text), 300);
    same(`${what}: about 1 MiB is read in well under a second (${took} ms)`, [took < 300, found.length], [true, 0]);
}
{
    // A well-formed list at the cap: some 31,000 bookmarks
    const line = '<bookmark href="file:///home/p/Documents/file-0000.odt" added="2026-12-19T10:00:00Z" modified="2026-12-19T10:00:00Z" visited="2026-12-19T10:00:00Z"><info/></bookmark>\n';
    const big = line.repeat(Math.floor(4 * 1024 * 1024 / line.length));
    const {result: found, took} = quickest(() => logic.bookmarksOf(big), 500);
    same(`a list at the cap is read in well under a second (${took} ms)`, [took < 500, found.length > 20000], [true, true]);
}

if (failures.length > 0)
    throw new Error(`test-notify-logic: ${failures.length} of ${count} failed:\n${failures.join('\n')}`);
say(`test-notify-logic: ${count} checks ok`);
