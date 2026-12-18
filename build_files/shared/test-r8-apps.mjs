// Round 8's apps group, what needs no screen (amethystora-plans/ui-ideas/r8-r9/spec-apps.md): R8-13's reading of GTK's
// list of recent files (only what Files opened, and of it a kind, a command line and a time, never a file's name), the
// keys its counts go under and which app a command line is. Run under node, as test-devices.mjs is:
//   node build_files/shared/test-r8-apps.mjs
// A failure throws, which makes node exit with an error.

import {ASK_AFTER, NEVER, appKey, appOfCommand, kindKey, readOpens} from
    '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules/tools/openwithrules.js';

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

if (failures.length > 0) {
    console.log(failures.join('\n'));
    throw new Error(`${failures.length} of ${count} failed`);
}
console.log(`test-r8-apps: ${count} passed`);
