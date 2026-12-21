// Round 8's apps group, what needs no screen (amethystora-plans/ui-ideas/r8-r9/spec-apps.md): R8-13's reading of GTK's
// list of recent files (only what Files opened, and of it a kind, a command line and a time, never a file's name), the
// keys its counts go under and which app a command line is; R8-03's times. Run under node, as test-devices.mjs is:
//   node build_files/shared/test-r8-apps.mjs
// A failure throws, which makes node exit with an error.

import {ASK_AFTER, MAX_BYTES, MAX_OPENS, NEVER, appKey, appOfCommand, kindKey, newest, readLimited, readOpens} from
    '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules/tools/openwithrules.js';
import {LATEST_S, SAVED_MAX, choices, dueAt, readSaved, savedText} from
    '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules/windows/comebackrules.js';

const failures = [];
let count = 0;

function same(what, got, want) {
    count++;
    const [a, b] = [JSON.stringify(got), JSON.stringify(want)];
    if (a !== b)
        failures.push(`${what}: expected ${b}, got ${a}`);
}

// --- R8-13 Open with what you chose ---------------------------------------------------------------------------------

const CANARY = 'secret-budget-2026';
const bookmark = (href, mime, apps) => `
  <bookmark href="file:///home/a/${href}" added="2026-12-01T10:00:00Z" modified="2026-12-01T10:00:00Z" visited="2026-12-01T10:00:00Z">
    <info>
      <metadata owner="http://freedesktop.org">
        <mime:mime-type type="${mime}"/>
        <bookmark:applications>
${apps.map(([name, exec, modified]) => `          <bookmark:application name="${name}" exec="&apos;${exec}&apos;" modified="${modified}" count="1"/>`).join('\n')}
        </bookmark:applications>
      </metadata>
    </info>
  </bookmark>`;
const PAPERS = '/usr/bin/flatpak run --branch=stable --arch=x86_64 --command=papers --file-forwarding org.gnome.Papers @@u %U @@';
const xbel = `<?xml version="1.0" encoding="UTF-8"?>
<xbel version="1.0" xmlns:bookmark="http://www.freedesktop.org/standards/desktop-bookmarks" xmlns:mime="http://www.freedesktop.org/standards/shared-mime-info">
${bookmark(`${CANARY}.md`, 'text/markdown', [['org.gnome.Nautilus', 'gnome-text-editor %U', '2026-12-02T09:00:00.1Z'],
        ['gnome-shell', 'gio open %u', '2026-12-02T09:30:00Z']])}
${bookmark('b.pdf', 'application/pdf', [['org.gnome.Nautilus', PAPERS, '2026-12-01T08:00:00Z']])}
${bookmark('c.png', 'image/png', [['xdg-desktop-portal-gnome', 'xdg-desktop-portal-gnome %u', '2026-12-03T08:00:00Z']])}
${bookmark('d.txt', 'not a type', [['org.gnome.Nautilus', 'gnome-text-editor %U', '2026-12-04T08:00:00Z']])}
${bookmark('e.txt', 'text/plain', [['org.gnome.Nautilus', 'gnome-text-editor %U', 'yesterday']])}
</xbel>`;

let read = readOpens(xbel);
same('only what Files opened, oldest first', read.opens.map(open => [open.mime, open.command]),
    [['application/pdf', PAPERS], ['text/markdown', 'gnome-text-editor %U']]);
same('the newest time of any line', read.latest, '2026-12-04T08:00:00Z');
same('nothing of a file is read out', JSON.stringify(read).includes(CANARY) || JSON.stringify(read).includes('file://'), false);
read = readOpens(xbel, '2026-12-01T08:00:00Z');
same('only what came after a time', read.opens.map(open => open.mime), ['text/markdown']);
same('nothing new', readOpens(xbel, read.latest).opens, []);
same('not the list', readOpens('Connection failure').opens, []);
same('nothing at all', readOpens(null), {latest: '', opens: []});

// A list written by another process, to freeze the shell: reading is in time proportional to its size, and a long list is not
// read at all
// A builder busy with other work can hold one run up: one over its time is run twice more, and the quickest counts
function timed(what, run, limitMs) {
    let result;
    let took = Infinity;
    for (let round = 0; round < 3 && took >= limitMs; round++) {
        const from = performance.now();
        result = run();
        took = Math.min(took, performance.now() - from);
    }
    same(`${what} in time (${Math.round(took)} ms)`, took < limitMs, true);
    return result;
}
const opened = (n, close) => `<bookmark href="file:///x/${n}" added="2026-12-01T10:00:00Z" modified="2026-12-01T10:00:00Z" visited="2026-12-01T10:00:00Z">\n`
    + `<info><metadata><mime:mime-type type="text/plain"/><bookmark:applications>`
    + `<bookmark:application name="org.gnome.Nautilus" exec="&apos;gnome-text-editor %U&apos;" modified="2026-12-05T10:00:00Z" count="1"/>`
    + `</bookmark:applications></metadata></info>${close ? '\n</bookmark>' : ''}\n`;
const header = '<?xml version="1.0"?>\n<xbel version="1.0">\n';
// 4 000 bookmarks that never close (some 1.2 MB): was seconds, and grew with the square of the size
const unclosed = header + Array.from({length: 4000}, (_, n) => opened(n, false)).join('');
same('unclosed tags: nothing read, nothing thrown', timed('unclosed bookmarks', () => readOpens(unclosed), 250).opens, []);
// Many applications lines and no closing tags inside one bookmark; many opening angle brackets and no ends
const crowded = `${header}<bookmark href="x">${'<bookmark:application name="a" '.repeat(40000)}`;
same('unclosed applications', timed('unclosed application tags', () => readOpens(crowded), 250).opens, []);
const bare = `${header}${'<bookmark '.repeat(100000)}`;
same('bare openings', timed('bare opening tags', () => readOpens(bare), 250).opens, []);
// A big list that is well formed: 8 000 bookmarks (some 4 MB of text: about the cap)
const big = header + Array.from({length: 8000}, (_, n) => opened(n, true)).join('') + '</xbel>';
read = timed('a big well-formed list', () => readOpens(big), 400);
same('a big list is counted', read.opens.length, 8000);
same('the cap is a few MB', MAX_BYTES >= 2 * 1024 * 1024 && MAX_BYTES <= 16 * 1024 * 1024, true);
same('a list over the cap is not the module\'s to read', big.length < MAX_BYTES, true);
// A list made of lines that are all new: of the opens a read finds only the newest are counted (each costs a look at the apps
// of its kind in the shell), so what is made up cannot make the shell work for seconds
const flood = header + Array.from({length: 7000}, (_, n) => opened(n, true).replace('2026-12-05T10:00:00Z',
    `2026-12-18T${String(10 + Math.floor(n / 3600)).padStart(2, '0')}:${String(Math.floor(n / 60) % 60).padStart(2, '0')}:${String(n % 60).padStart(2, '0')}Z`)).join('') + '</xbel>';
same('a flood stays under the cap of the file', flood.length < MAX_BYTES, true);
const flooded = timed('a flood of new opens', () => readOpens(flood, '2026-12-01T00:00:00Z'), 400);
same('the flood is all new', flooded.opens.length, 7000);
const counted = newest(flooded.opens);
same('only the newest are counted', counted.length, MAX_OPENS);
same('the newest of them, oldest first', [counted[0].at <= counted[counted.length - 1].at, counted.at(-1).at === flooded.opens.at(-1).at], [true, true]);
same('a few opens are all counted', newest(flooded.opens.slice(0, 3)).length, 3);

// A file that is not what it was when it was looked at (it grows, or has no end, as a link to /dev/zero has): read through a
// stream that gives up at the limit, in chunks, without ever holding more than the limit and a chunk
let chunks = 0;
const endless = async () => { chunks++; return new Uint8Array(65536); };
same('a stream with no end is given up', await readLimited(endless, MAX_BYTES), null);
same('and stopped at the limit, not read on', chunks <= MAX_BYTES / 65536 + 2, true);
let left = 3;
same('a stream that ends', (await readLimited(async () => (left-- > 0 ? Uint8Array.of(left, left) : null), 100)).join(','), '2,2,1,1,0,0');
same('a stream of exactly the limit', (await readLimited((() => { let once = true; return async () => (once ? (once = false, new Uint8Array(10)) : null); })(), 10)).length, 10);
same('a stream one byte over', await readLimited((() => { let once = true; return async () => (once ? (once = false, new Uint8Array(11)) : null); })(), 10), null);

// One line dated far ahead does not stop counting
read = readOpens(xbel.replace('2026-12-04T08:00:00Z', '2099-01-01T00:00:00Z'));
same('a time far ahead is not the newest', read.latest, '2026-12-03T08:00:00Z');
same('a time far ahead is not an open', read.opens.map(open => open.mime), ['application/pdf', 'text/markdown']);

same('a kind', kindKey('text/markdown'), 'open-text-markdown');
same('two long kinds stay apart', kindKey('application/vnd.oasis.opendocument.text') !==
    kindKey('application/vnd.oasis.opendocument.spreadsheet'), true);
same('a long kind, always the same', kindKey('application/vnd.oasis.opendocument.text'),
    kindKey('Application/vnd.oasis.opendocument.text'));
same('a kind is the tally\'s type', /^[a-z][a-z0-9-]{0,39}$/.test(kindKey('application/vnd.oasis.opendocument.text+xml')), true);
same('not a kind', [kindKey('../../etc'), kindKey(''), kindKey('text/'), kindKey(null)], [null, null, null, null]);
same('never is not a kind', kindKey('never/x') === NEVER, false);
same('an app', appKey('org.gnome.TextEditor.desktop'), 'org.gnome.TextEditor');
same('not an app', [appKey('../x.desktop'), appKey('/usr/bin/x'), appKey('a b'), appKey(undefined)], [null, null, null, null]);

const candidates = [
    {id: 'org.gnome.TextEditor.desktop', commandline: 'gnome-text-editor %U', executable: 'gnome-text-editor'},
    {id: 'org.gnome.Papers.desktop', commandline: PAPERS, executable: '/usr/bin/flatpak'},
    {id: 'org.gnome.Loupe.desktop', commandline: '/usr/bin/flatpak run --branch=stable --arch=x86_64 --command=loupe org.gnome.Loupe %U',
        executable: '/usr/bin/flatpak'},
    {id: 'vim.desktop', commandline: '/usr/bin/vim %F', executable: '/usr/bin/vim'},
];
same('the very command line', appOfCommand('gnome-text-editor  %U', candidates)?.id, 'org.gnome.TextEditor.desktop');
same('a Flatpak by its id', appOfCommand('/usr/bin/flatpak run --arch=x86_64 org.gnome.Loupe @@u %U @@', candidates)?.id,
    'org.gnome.Loupe.desktop');
same('a Flatpak of the same program is not another', appOfCommand('/usr/bin/flatpak run org.example.Other %U', candidates), null);
same('a program by its name', appOfCommand('vim %f', candidates)?.id, 'vim.desktop');
same('nothing known', appOfCommand('emacs %f', candidates), null);
same('asked after twice', ASK_AFTER, 2);

// --- R8-03 Come back to this ----------------------------------------------------------------------------------------

const at = (y, mo, d, h, mi) => new Date(y, mo - 1, d, h, mi, 0, 0).getTime();
const now = at(2026, 12, 18, 14, 32);
const times = {evening: '18:00', morning: '09:00'};
same('in an hour', dueAt('hour', now, times), at(2026, 12, 18, 15, 32));
same('tonight', dueAt('evening', now, times), at(2026, 12, 18, 18, 0));
same('tomorrow morning', dueAt('morning', now, times), at(2026, 12, 19, 9, 0));
same('tonight is gone after the evening\'s time', dueAt('evening', at(2026, 12, 18, 19, 0), times), null);
same('the morning, before its time, is that morning', dueAt('morning', at(2026, 12, 18, 1, 0), times), at(2026, 12, 18, 9, 0));
same('times that are not times', dueAt('evening', now, {evening: '25:99', morning: 'x'}), at(2026, 12, 18, 18, 0));
same('not a choice', dueAt('never', now, times), null);
same('never further than the latest', dueAt('morning', at(2026, 12, 18, 9, 1), times) - at(2026, 12, 18, 9, 1) <= LATEST_S * 1000, true);
same('the menu\'s choices in the afternoon', choices(now, times), ['hour', 'evening', 'morning']);
same('the menu\'s choices at night', choices(at(2026, 12, 18, 22, 0), times), ['hour', 'morning']);

// What is kept across a restart: an app's id and a time, nothing else, no older or further than a day and a half
const kept = savedText([{app: 'org.gnome.TextEditor.desktop', at: now + 1000, window: {}, name: 'Text Editor', title: 'x'},
    {app: 'window:12', at: now}]);
same('the file holds the app and the time only', kept,
    JSON.stringify({version: 1, items: [{app: 'org.gnome.TextEditor.desktop', at: now + 1000}]}));
same('read back', readSaved(kept, now), [{app: 'org.gnome.TextEditor.desktop', at: now + 1000}]);
same('a day old comes', readSaved(JSON.stringify({version: 1, items: [{app: 'a.desktop', at: now - 24 * 3600 * 1000}]}), now).length, 1);
same('older than the latest is dropped',
    readSaved(JSON.stringify({version: 1, items: [{app: 'a.desktop', at: now - LATEST_S * 1000 - 1}]}), now), []);
same('further than the latest is dropped',
    readSaved(JSON.stringify({version: 1, items: [{app: 'a.desktop', at: now + LATEST_S * 1000 + 1}]}), now), []);
same('not a desktop id', readSaved(JSON.stringify({version: 1, items: [{app: '../x', at: now}, {app: 'a.desktop', at: 'x'}]}), now), []);
same('another version', readSaved(JSON.stringify({version: 2, items: [{app: 'a.desktop', at: now}]}), now), []);
same('not JSON', readSaved('{', now), []);
same('at most SAVED_MAX', readSaved(savedText(Array.from({length: 30}, (_, i) => ({app: 'a.desktop', at: now + i}))), now).length, SAVED_MAX);

if (failures.length > 0) {
    console.log(failures.join('\n'));
    throw new Error(`${failures.length} of ${count} failed`);
}
console.log(`test-r8-apps: ${count} passed`);
