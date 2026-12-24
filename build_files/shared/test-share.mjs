// Share, one sheet (R9-05): what the sheet is handed and which ways it offers, which need no screen and no GNOME. Checked under
// node and gjs alike:
//   node build_files/shared/test-share.mjs
// A failure throws, which makes either exit with an error.

const UI = '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules';
const {classify, classifyText, webAddress, ways, command, fileUri, copiedFiles, baseName, fitsQr, fitsMail, pathAllowed, walkLinks, MAX_ITEMS, MAX_PATH, MAX_TEXT, MAIL_BODY} =
    await import(`${UI}/tools/shareways.js`);
const {flatpakOf, snapOf} = await import(`${UI}/lib/cgroup.js`);

const say = globalThis.print ?? console.log;
const failures = [];
let count = 0;

function same(what, got, want) {
    count++;
    if (JSON.stringify(got) !== JSON.stringify(want))
        failures.push(`${what}: expected ${JSON.stringify(want)}, got ${JSON.stringify(got)}`);
}

// A stand-in for GLib.filename_from_uri: file:///a%20b is /a b, anything else is not a file
const filenameOf = uri => /^file:\/\/\//i.test(uri) ? decodeURIComponent(uri.slice(7)) : null;

// --- What is handed over ---------------------------------------------------------------------------------------------
same('files by path', classify(['/home/a/Beach.jpg', '/home/a/b c.png'], filenameOf),
    {kind: 'files', items: ['/home/a/Beach.jpg', '/home/a/b c.png'], left: 0});
same('files by address', classify(['file:///home/a/b%20c.png'], filenameOf), {kind: 'files', items: ['/home/a/b c.png'], left: 0});
same('one link', classify(['https://amethystora.org/manual'], filenameOf), {kind: 'link', items: ['https://amethystora.org/manual'], left: 0});
same('a link after files is left out', classify(['/a', 'https://x.org'], filenameOf), {kind: 'files', items: ['/a'], left: 1});
same('files after a link are left out', classify(['https://x.org', '/a'], filenameOf), {kind: 'link', items: ['https://x.org'], left: 1});
same('only one link', classify(['https://x.org', 'https://y.org'], filenameOf), {kind: 'link', items: ['https://x.org'], left: 1});
same('a relative path is not a file', classify(['a/b'], filenameOf), null);
same('a name with a line break is not sent on', classify(['/a\nb'], filenameOf), null);
same('a name with a NUL is not sent on', classify(['/a\u0000b'], filenameOf), null);
same('another scheme is not a link', classify(['ftp://x.org/a', 'javascript:alert(1)', 'data:text/plain,hi'], filenameOf), null);
same('a link with a space is not one', webAddress('https://x.org/a b'), null);
same('a link with no host is not one', webAddress('https:///a'), null);
same('a link is trimmed', webAddress('  https://x.org/a \n'), 'https://x.org/a');
same('nothing', classify([], filenameOf), null);
same('not a list', classify('/a', filenameOf), null);
same('not strings', classify([1, null, {}], filenameOf), null);
same('an address of another computer is not a file', classify(['file://host/a'], filenameOf), null);
same('a path too long', classify(['/' + 'a'.repeat(MAX_PATH)], filenameOf), null);
const many = Array.from({length: MAX_ITEMS + 30}, (_, i) => `/f${i}`);
const taken = classify(many, filenameOf);
same('at most so many files', taken.items.length, MAX_ITEMS);
same('and the rest are counted', taken.left, 30);
same('a huge list is cut before it is read', classify(Array.from({length: 100000}, () => '/x'), filenameOf).left, 100000 - MAX_ITEMS);

same('a note', classifyText('hello'), {kind: 'text', items: ['hello'], left: 0});
same('an empty note', classifyText('  \n'), null);
same('a note too long', classifyText('x'.repeat(MAX_TEXT + 1)), null);
same('a note at the limit', classifyText('x'.repeat(MAX_TEXT))?.kind, 'text');
same('not text', classifyText(5), null);

same('the last part of a path', baseName('/home/a/Beach.jpg'), 'Beach.jpg');
same('a folder is never shown', baseName('/home/a/'), '/home/a/');

// --- The ways, those that work now first -----------------------------------------------------------------------------
const ids = list => list.map(way => way.id);
const nothing = {phones: [], tv: null, mail: false, anyone: null, qr: false, save: true};
same('nothing paired, nothing set up: copy and save first for files',
    ways('files', nothing).map(way => `${way.id}:${way.ready}`),
    ['copy:true', 'save:true', 'phone:false', 'computer:false', 'mail:false']);
same('a link with nothing paired', ids(ways('link', {...nothing, qr: true})), ['qr', 'copy', 'phone', 'mail']);
same('a note', ids(ways('text', {...nothing, qr: true})), ['qr', 'copy', 'mail']);
same('a note too long for a code', ids(ways('text', nothing)), ['copy', 'mail']);
const rich = {phones: [{type: 'phone'}, {type: 'laptop'}], tv: 'ready', mail: true, anyone: 'ready', qr: false, save: true};
same('everything ready for files, in the board\'s order', ids(ways('files', rich)),
    ['phone', 'computer', 'tv', 'mail', 'anyone', 'copy', 'save']);
same('a tablet is a phone, a desktop is a computer',
    ways('files', {...nothing, phones: [{type: 'tablet'}, {type: 'desktop'}]}).filter(way => way.ready).map(way => way.id),
    ['phone', 'computer', 'copy', 'save']);
same('a TV the tile offers and the app is not there is set up first', ways('files', {...nothing, tv: 'setup'}).find(way => way.id === 'tv').ready, false);
same('a TV the tile does not offer is not listed', ids(ways('files', nothing)).includes('tv'), false);
same('anyone needs a yes the first time', ways('files', {...nothing, anyone: 'setup'}).find(way => way.id === 'anyone').ready, false);
same('anyone is for files only', ids(ways('link', {...rich, qr: true})).includes('anyone'), false);
same('save is for files only', ids(ways('text', rich)).includes('save'), false);
same('qr is never for files', ids(ways('files', {...rich, qr: true})).includes('qr'), false);
same('a code of a long note is not offered', fitsQr('text', ['x'.repeat(1001)]), false);
same('a code of a short note', fitsQr('text', ['x'.repeat(1000)]), true);
same('a code of a file is never made', fitsQr('files', ['/a']), false);

// --- Commands: argument vectors, never a shell -----------------------------------------------------------------------
const phone = {id: 'p1', type: 'phone'};
same('phone with one phone', command('phone', 'files', ['/a', '/b c'], [phone, {id: 'l1', type: 'laptop'}]),
    ['/usr/bin/amethystora-phone', 'send', '--device', 'p1', '--', '/a', '/b c']);
same('phone with two: the window asks which', command('phone', 'files', ['/a'], [phone, {id: 'p2', type: 'tablet'}]),
    ['/usr/bin/amethystora-phone', 'send', '--', '/a']);
same('computer with one laptop', command('computer', 'files', ['/a'], [phone, {id: 'l1', type: 'laptop'}]),
    ['/usr/bin/amethystora-phone', 'send', '--device', 'l1', '--', '/a']);
same('a link to the phone', command('phone', 'link', ['https://x.org'], [phone]),
    ['/usr/bin/amethystora-phone', 'send', '--device', 'p1', '--', 'https://x.org']);
same('a note is not sent to a phone', command('phone', 'text', ['hi'], [phone]), null);
same('a path starting with a dash is never an option', command('phone', 'files', ['-x'], []), null);
same('mail with files', command('mail', 'files', ['/a', '/b'], []), ['/usr/bin/xdg-email', '--attach', '/a', '--attach', '/b']);
same('mail with a link', command('mail', 'link', ['https://x.org'], []), ['/usr/bin/xdg-email', '--body', 'https://x.org']);
same('mail with a short note', command('mail', 'text', ['hi; rm -rf /'], []), ['/usr/bin/xdg-email', '--body', 'hi; rm -rf /']);
same('mail with a long note', command('mail', 'text', ['x'.repeat(MAIL_BODY + 1)], []), null);
same('anyone', command('anyone', 'files', ['/a'], []),
    ['/usr/libexec/amethystora-in-terminal', '/usr/libexec/amethystora-send-anyone', 'send', '--', '/a']);
same('anyone with a link', command('anyone', 'link', ['https://x.org'], []), null);
// xdg-email puts a Thunderbird's attachments into one comma-separated field, and reads a backslash as an escape (H-3)
same('mail never takes a comma in a path', command('mail', 'files', ["/a/b',bcc='x@y"], []), null);
same('...of any of the files', command('mail', 'files', ['/a/b', '/a/c,d'], []), null);
same('...nor a backslash, which can spell one', command('mail', 'files', ['/a/x\\x2Cy'], []), null);
same('mail takes a space, a quote and other letters', command('mail', 'files', ["/a/it's \u00e9t\u00e9.pdf"], []),
    ['/usr/bin/xdg-email', '--attach', "/a/it's \u00e9t\u00e9.pdf"]);
same('the other ways take a comma', command('anyone', 'files', ['/a,b'], []),
    ['/usr/libexec/amethystora-in-terminal', '/usr/libexec/amethystora-send-anyone', 'send', '--', '/a,b']);

// --- A folder's real path, as the kernel walks it (what Mail is handed, and what the path rule looks at) -----------------
const links = {'/h/plain': 'a,b', '/h/out': '/proc/self', '/h/s': '/proc/self', '/h/up': 's/../self', '/h/loop': 'loop'};
const look = async path => links[path] ?? null;
same('no link', await walkLinks('/h/a/b', look), '/h/a/b');
same('a link to a folder beside it', await walkLinks('/h/plain/c', look), '/h/a,b/c');
same('an absolute link', await walkLinks('/h/out', look), '/proc/self');
same('.. goes up from where a link led, not from its name', await walkLinks('/h/up', look), '/proc/self');
same('a loop ends', await walkLinks('/h/loop', look), null);
same('a part that cannot be read', await walkLinks('/h/x', async () => { throw new Error('no'); }), null);
same('the root', await walkLinks('/', look), '/');
same('copy has no command', command('copy', 'files', ['/a'], []), null);
same('an unknown way has none', command('burn', 'files', ['/a'], []), null);
same('no argument is a shell string', command('mail', 'files', ['/a b; ls'], []).every(part => typeof part === 'string'), true);

// --- The clipboard ---------------------------------------------------------------------------------------------------
same('an address percent-encodes', fileUri('/home/a/b c#d.png'), 'file:///home/a/b%20c%23d.png');
same('and a quote', fileUri("/a/it's"), 'file:///a/it%27s');
same('the clipboard form', copiedFiles(['/a', '/b c']), 'copy\nfile:///a\nfile:///b%20c');

// --- Where a file may be shared from, and names that do not lie ------------------------------------------------------------
const RUN = '/run/user/1000';
same('a home file', pathAllowed('/home/a/b.txt', RUN), true);
same('/proc is no place', pathAllowed('/proc/self/environ', RUN), false);
same('/sys is no place', pathAllowed('/sys/kernel/notes', RUN), false);
same('/dev is no place', pathAllowed('/dev/zero', RUN), false);
same('/run is no place', pathAllowed('/run/secrets/x', RUN), false);
same('...but the portal documents are', pathAllowed(`${RUN}/doc/abc/photo.jpg`, RUN), true);
same('...and GVFS', pathAllowed(`${RUN}/gvfs/smb-share/photo.jpg`, RUN), true);
same('...and nothing else of the runtime folder', pathAllowed(`${RUN}/bus`, RUN), false);
same('another account\'s runtime folder', pathAllowed('/run/user/0/doc/x', RUN), false);
same('a .. part', pathAllowed('/home/a/../../proc/self/environ', RUN), false);
same('a . part', pathAllowed('/home/a/./b', RUN), false);
same('an empty part', pathAllowed('/home//b', RUN), false);
same('not absolute', pathAllowed('home/a', RUN), false);
same('a prefix is not the folder (/procfoo)', pathAllowed('/procfoo/a', RUN), true);
same('classify refuses them too', classify(['/proc/self/environ', '/home/a/ok.txt', '/dev/sda'], filenameOf, RUN), {kind: 'files', items: ['/home/a/ok.txt'], left: 2});
same('a right-to-left override in a name', classify(['/x/photo\u202Egpj.sh'], filenameOf), null);
same('...and in a link', webAddress('https://example.org/\u202Efdp.exe'), null);
same('a zero-width joiner', classify(['/x/a\u200Db'], filenameOf), null);
same('a C1 control', classify(['/x/a\u0085b'], filenameOf), null);
same('a line separator', classify(['/x/a\u2028b'], filenameOf), null);
same('an ordinary non-Latin name stays', classify(['/x/\u0645\u0631\u062d\u0628\u0627.txt'], filenameOf)?.items.length, 1);
same('files fit a mail', fitsMail('files', ['/a']), true);
same('a note that fits', fitsMail('text', ['x'.repeat(MAIL_BODY)]), true);
same('a note too long', fitsMail('text', ['x'.repeat(MAIL_BODY + 1)]), false);
same('Mail is not ready for what it cannot carry', ways('text', {...nothing, mail: true, mailFits: false}).find(way => way.id === 'mail'), {id: 'mail', ready: false, why: 'long'});
same('Mail is ready for what it can', ways('text', {...nothing, mail: true, mailFits: true}).find(way => way.id === 'mail').ready, true);

// --- A Flatpak's scope, as the shell tells a sandboxed caller ---------------------------------------------------------------
same('a Flatpak app', flatpakOf('0::/user.slice/user-1000.slice/user@1000.service/app.slice/app-flatpak-com.brave.Browser-12345.scope\n'), 'com.brave.Browser');
same('an escaped id', flatpakOf('0::/app.slice/app-flatpak-org.foo.Bar\\x2dBaz-1.scope'), 'org.foo.Bar-Baz');
same('a program outside', flatpakOf('0::/user.slice/user-1000.slice/session-3.scope\n'), null);
same('an app of the host in a scope of its own', flatpakOf('0::/app.slice/app-gnome-Files-2222.scope'), null);
same('no cgroup', flatpakOf(''), null);
same('a Snap', snapOf('0::/user.slice/user-1000.slice/user@1000.service/app.slice/snap.firefox.firefox-1a2b.scope'), 'firefox');
same('not a Snap', snapOf('0::/app.slice/app-gnome-Files-2222.scope'), null);
same('a drive of the person\'s own', pathAllowed('/run/media/u/USB/photo.jpg', RUN, 'u'), true);
same('...not another account\'s', pathAllowed('/run/media/other/USB/photo.jpg', RUN, 'u'), false);
same('...not the folder of drives itself', pathAllowed('/run/media/u/x', RUN, 'u'), false);
same('...not with no account named', pathAllowed('/run/media/u/USB/photo.jpg', RUN), false);
same('...and not another place under /run', pathAllowed('/run/media/u/../../secrets/x', RUN, 'u'), false);
same('not text', flatpakOf(null), null);

if (failures.length > 0)
    throw new Error(`${failures.length} of ${count} checks failed:\n${failures.join('\n')}`);
say(`test-share: ${count} checks passed`);
