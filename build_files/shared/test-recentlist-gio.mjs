// lib/recentlist.js against real files, under gjs (it imports Gio): a plain list is read; a link to /dev/zero, a pipe, a
// directory and a file over the limit are refused without being read (the process does not grow, nothing blocks); a list
// that is not there is ''; a cancelled read ends. Everything is made in a folder of its own and taken away.
//   gjs -m build_files/shared/test-recentlist-gio.mjs
// A failure throws, which makes gjs exit with an error.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

import {RecentList} from '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules/lib/recentlist.js';

const loop = new GLib.MainLoop(null, false);
const dir = GLib.dir_make_tmp('recentlist-XXXXXX');
const path = name => GLib.build_filenamev([dir, name]);
const failures = [];
let count = 0;
function same(what, got, want) {
    count++;
    if (JSON.stringify(got) !== JSON.stringify(want))
        failures.push(`${what}: expected ${want}, got ${got}`);
}
const rss = () => Number(/VmRSS:\s+(\d+)/.exec(new TextDecoder().decode(GLib.file_get_contents('/proc/self/status')[1]))[1]);

GLib.file_set_contents(path('plain.xbel'), '<xbel><bookmark href="file:///a"/></xbel>');
GLib.file_set_contents(path('big.xbel'), new Uint8Array(5 * 1024 * 1024));
GLib.mkdir(path('folder.xbel'), 0o700);
Gio.File.new_for_path(path('zero.xbel')).make_symbolic_link('/dev/zero', null);
Gio.File.new_for_path(path('linked.xbel')).make_symbolic_link(path('plain.xbel'), null);
GLib.spawn_command_line_sync(`mkfifo ${GLib.shell_quote(path('pipe.xbel'))}`);

const sleep = ms => new Promise(resolve => GLib.timeout_add(GLib.PRIORITY_DEFAULT, ms, () => { resolve(); return GLib.SOURCE_REMOVE; }));
const threads = () => Number(/Threads:\s+(\d+)/.exec(new TextDecoder().decode(GLib.file_get_contents('/proc/self/status')[1]))[1]);
// The descriptors of this process that point at a file
const openAt = target => GLib.Dir.open('/proc/self/fd', 0) && (() => {
    const dir = GLib.Dir.open('/proc/self/fd', 0);
    let found = 0;
    for (let name = dir.read_name(); name !== null; name = dir.read_name()) {
        try {
            if (GLib.file_read_link(`/proc/self/fd/${name}`) === target)
                found++;
        } catch {
            // closed meanwhile
        }
    }
    return found;
})();
// A list whose first look is at one file and whose open is at another (a file swapped after it was looked at), counting its opens
function swapped(lookAt, openAt_) {
    const looked = Gio.File.new_for_path(lookAt);
    const opened = Gio.File.new_for_path(openAt_);
    const file = {opens: 0, query_info_async: (...a) => looked.query_info_async(...a), get_path: () => openAt_,
        read_async: (...a) => { file.opens++; return opened.read_async(...a); }};
    return file;
}
async function swaps() {
    // The stream that was opened is looked at again: a plain file swapped for /dev/zero after the first look is refused, closed
    const zeroed = swapped(path('plain.xbel'), '/dev/zero');
    results.zeroedTold = 0;
    // Counted against what was open before (a container gives the process /dev/null as its stdin)
    const openBefore = openAt('/dev/null') + openAt('/dev/zero');
    results.zeroed = await new RecentList(zeroed, () => results.zeroedTold++).load(new Gio.Cancellable());
    await sleep(200);
    results.zeroOpen = openAt('/dev/null') + openAt('/dev/zero') - openBefore;
    // A blocked open (a pipe put in the file's place) ends with a cancel, at once, though its thread stays blocked
    const piped = swapped(path('plain.xbel'), path('pipe.xbel'));
    const list = new RecentList(piped);
    const cancel = new Gio.Cancellable();
    const baseline = threads();
    const began = GLib.get_monotonic_time();
    GLib.timeout_add(GLib.PRIORITY_DEFAULT, 300, () => { cancel.cancel(); return GLib.SOURCE_REMOVE; });
    results.blocked = await list.load(cancel);
    results.blockedMs = (GLib.get_monotonic_time() - began) / 1000;
    // Never a second open while that one is stuck: twenty loads, one open, and the pool of threads does not grow
    for (let i = 0; i < 20; i++) {
        const again = new Gio.Cancellable();
        GLib.timeout_add(GLib.PRIORITY_DEFAULT, 20, () => { again.cancel(); return GLib.SOURCE_REMOVE; });
        await list.load(again);
    }
    results.opens = piped.opens;
    results.grown = threads() - baseline;
    // Two readers of one path at once (the other feature's, say): neither is refused for the other's open merely running
    const here = path('plain.xbel');
    const two = await Promise.all([new RecentList(Gio.File.new_for_path(here)).load(new Gio.Cancellable()),
        new RecentList(Gio.File.new_for_path(here)).load(new Gio.Cancellable())]);
    results.twoReaders = two.every(text => text === '<xbel><bookmark href="file:///a"/></xbel>');
    // Loads asked for while one runs are one run and one rerun
    const shared = swapped(path('plain.xbel'), path('plain.xbel'));
    const one = new RecentList(shared);
    const [first, second, third] = [one.load(new Gio.Cancellable()), one.load(new Gio.Cancellable()), one.load(new Gio.Cancellable())];
    results.sharedAnswer = (await Promise.all([first, second, third])).every(text => text === '<xbel><bookmark href="file:///a"/></xbel>');
    results.sharedOpens = shared.opens;
    // The pipe is let go of (something opens it for writing): the late stream is closed, and the list reads again
    GLib.spawn_command_line_sync(`sh -c ': > ${GLib.shell_quote(path('pipe.xbel'))}'`);
    await sleep(500);
    results.pipeOpen = openAt(path('pipe.xbel'));
    const before = piped.opens;
    const later = new Gio.Cancellable();
    GLib.timeout_add(GLib.PRIORITY_DEFAULT, 100, () => { later.cancel(); return GLib.SOURCE_REMOVE; });
    await list.load(later);
    results.reopened = piped.opens - before;
    GLib.spawn_command_line_sync(`sh -c ': > ${GLib.shell_quote(path('pipe.xbel'))}'`);
    await sleep(300);
}

let told = 0;
const read = name => new RecentList(Gio.File.new_for_path(path(name)), () => told++).load(new Gio.Cancellable());

const before = rss();
const began = GLib.get_monotonic_time();
const results = {};
(async () => {
    for (const name of ['plain.xbel', 'big.xbel', 'folder.xbel', 'zero.xbel', 'pipe.xbel', 'linked.xbel', 'missing.xbel'])
        results[name] = await read(name);
    // A read cancelled at once ends, and a read cancelled while it waits ends too
    const cancelled = new Gio.Cancellable();
    cancelled.cancel();
    results.cancelled = await new RecentList(Gio.File.new_for_path(path('plain.xbel'))).load(cancelled);
    // A list asked for with a smaller limit (R8-07's own small file) is refused over it, read under it, and never given a larger one than the module's
    let small = 0;
    results.overSmall = await new RecentList(Gio.File.new_for_path(path('plain.xbel')), () => small++, 10).load(new Gio.Cancellable());
    results.underSmall = await new RecentList(Gio.File.new_for_path(path('plain.xbel')), null, 4096).load(new Gio.Cancellable());
    results.hugeLimit = await new RecentList(Gio.File.new_for_path(path('big.xbel')), null, 1e12).load(new Gio.Cancellable());
    results.smallTold = small;
    // A limit that is no number (null, NaN, 0, negative) is the module's own, never "nothing is read"
    results.noLimit = [];
    for (const limit of [null, NaN, 0, -5, undefined])
        results.noLimit.push(await new RecentList(Gio.File.new_for_path(path('plain.xbel')), null, limit).load(new Gio.Cancellable()));
    await swaps();
})().catch(e => failures.push(`a read threw: ${e.message}`)).finally(() => loop.quit());
GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, 20, () => { failures.push('the reads did not end in 20 s'); loop.quit(); return GLib.SOURCE_REMOVE; });
loop.run();

same('a plain list is read', results['plain.xbel'], '<xbel><bookmark href="file:///a"/></xbel>');
same('a list over the limit is not read', results['big.xbel'], null);
same('a list over a smaller limit is not read', results.overSmall, null);
same('and the one who asked is told', results.smallTold, 1);
same('a list under a smaller limit is read', results.underSmall, '<xbel><bookmark href="file:///a"/></xbel>');
same('no limit asked for goes past the module\'s own', results.hugeLimit, null);
same('a limit that is no number is the module\'s own', results.noLimit.every(text => text === '<xbel><bookmark href="file:///a"/></xbel>'), true);
same('a directory is not read', results['folder.xbel'], null);
same('a link to /dev/zero is not read', results['zero.xbel'], null);
same('a pipe is not read (and nothing blocks)', results['pipe.xbel'], null);
same('a link to a plain list is not followed', results['linked.xbel'], null);
same('a list that is not there is empty', results['missing.xbel'], '');
same('a cancelled read ends without text', results.cancelled === '' || results.cancelled === null, true);
same('each refusal was told once', told, 5);
same('the process did not grow by what a link to /dev/zero would have been (under 40 MB)', rss() - before < 40 * 1024, true);
same('a plain file swapped for /dev/zero after it was looked at is refused when opened', results.zeroed, null);
same('and told, and nothing of it is left open', [results.zeroedTold, results.zeroOpen], [1, 0]);
same('a blocked open ends with a cancel, in time', results.blocked === null && results.blockedMs < 1500, true);
same('twenty loads on a stuck list start no second open', results.opens, 1);
same('and no thread is added to the pool for them (at most one more)', results.grown <= 2, true);
same('two readers of the same list both get its text', results.twoReaders, true);
same('three loads at once give one answer, with one run and one rerun', [results.sharedAnswer, results.sharedOpens], [true, 2]);
same('the stream that came late is closed', results.pipeOpen, 0);
same('once the stuck open has come back, the list is opened again', results.reopened, 1);
same('all of it took under ten seconds', (GLib.get_monotonic_time() - began) / 1e6 < 10, true);

GLib.spawn_command_line_sync(`rm -rf ${GLib.shell_quote(dir)}`);
if (failures.length > 0)
    throw new Error(`test-recentlist-gio: ${failures.length} of ${count} failed:\n${failures.join('\n')}`);
print(`test-recentlist-gio: ${count} checks ok`);
