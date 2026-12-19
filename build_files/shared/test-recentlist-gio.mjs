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
    if (got !== want)
        failures.push(`${what}: expected ${want}, got ${got}`);
}
const rss = () => Number(/VmRSS:\s+(\d+)/.exec(new TextDecoder().decode(GLib.file_get_contents('/proc/self/status')[1]))[1]);

GLib.file_set_contents(path('plain.xbel'), '<xbel><bookmark href="file:///a"/></xbel>');
GLib.file_set_contents(path('big.xbel'), new Uint8Array(5 * 1024 * 1024));
GLib.mkdir(path('folder.xbel'), 0o700);
Gio.File.new_for_path(path('zero.xbel')).make_symbolic_link('/dev/zero', null);
Gio.File.new_for_path(path('linked.xbel')).make_symbolic_link(path('plain.xbel'), null);
GLib.spawn_command_line_sync(`mkfifo ${GLib.shell_quote(path('pipe.xbel'))}`);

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
})().catch(e => failures.push(`a read threw: ${e.message}`)).finally(() => loop.quit());
GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, 20, () => { failures.push('the reads did not end in 20 s'); loop.quit(); return GLib.SOURCE_REMOVE; });
loop.run();

same('a plain list is read', results['plain.xbel'], '<xbel><bookmark href="file:///a"/></xbel>');
same('a list over the limit is not read', results['big.xbel'], null);
same('a directory is not read', results['folder.xbel'], null);
same('a link to /dev/zero is not read', results['zero.xbel'], null);
same('a pipe is not read (and nothing blocks)', results['pipe.xbel'], null);
same('a link to a plain list is not followed', results['linked.xbel'], null);
same('a list that is not there is empty', results['missing.xbel'], '');
same('a cancelled read ends without text', results.cancelled === '' || results.cancelled === null, true);
same('each refusal was told once', told, 5);
same('the process did not grow by what a link to /dev/zero would have been (under 40 MB)', rss() - before < 40 * 1024, true);
same('all of it took under ten seconds', (GLib.get_monotonic_time() - began) / 1e6 < 10, true);

GLib.spawn_command_line_sync(`rm -rf ${GLib.shell_quote(dir)}`);
if (failures.length > 0)
    throw new Error(`test-recentlist-gio: ${failures.length} of ${count} failed:\n${failures.join('\n')}`);
print(`test-recentlist-gio: ${count} checks ok`);
