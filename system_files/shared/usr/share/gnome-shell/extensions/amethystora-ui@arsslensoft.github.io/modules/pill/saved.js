// Saved, and where (R8-15): a file you just saved is named by the pill for a few seconds, "Saved to Documents › Notes.odt",
// with Show, which asks Files to open next to it with the file picked out, from where it can be dragged. The shell itself
// cannot be the source of a drag into a window of another app (Wayland), which is why Show opens Files and no drag starts here.
//
// It learns of a save from the recent-files lists the apps already write: GLib's recently-used.xbel in the data folder, and
// each Flatpak app's own under ~/.var/app/ID/data that exists when the module starts. Each list has a Gio.FileMonitor (inotify:
// nothing runs while nothing is written), and a change is read once, asynchronously, a short moment after the last event. A
// bookmark added since the last read, of a file in the home outside any hidden folder, that was created (else modified) within
// the last two minutes is a save: opening an old file adds a bookmark too, but with an old date.
//
// Memory only: what is kept between two reads is the time of the newest bookmark, never a name; the file's name is in the
// pill's word while it shows. Never logged. Off: no monitor, nothing read.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';

import {RecentList} from '../lib/recentlist.js';
import {addedSince, bookmarksOf, folderOf, nameOf, newestAdded, savedPath} from './notifylogic.js';
import {plain} from './text.js';

// A change is read this long after the first event of its list (ms): an app rewrites the whole list, in a few events; and a
// list is read at most this often (ms), however often it is written
const SETTLE = 600;
const EVERY = 5000;
// A file counts as just saved for this long after its birth (or last change), and the pill says so this long (s)
const WITHIN = 120 * 1000;
const SAID = 8;
// The most bookmarks of one read that are looked at, newest first
const LOOKED = 3;
// The events that mean the list may have changed (the rest, attributes and an unmount, do not)
const CHANGES = [Gio.FileMonitorEvent.CHANGED, Gio.FileMonitorEvent.CREATED, Gio.FileMonitorEvent.CHANGES_DONE_HINT,
    Gio.FileMonitorEvent.RENAMED, Gio.FileMonitorEvent.MOVED_IN];

export class Saved {
    // notice(text, icon, seconds, plate, activate, action): the pill's word; quiet(): whether to keep quiet now (a call, a
    // recording, Focus)
    constructor(notice, quiet) {
        this._notice = notice;
        this._quiet = quiet;
    }

    enable() {
        this._cancellable = new Gio.Cancellable();
        // path -> {monitor, newest (ms: nothing added before it is news), timer, last (ms of the last read)}. The newest is
        // the time this started: no read is made to learn where a list stands, and a bookmark older than two minutes is
        // never a save anyway
        this._lists = new Map();
        this._home = GLib.get_home_dir();
        this._watchList(GLib.build_filenamev([GLib.get_user_data_dir(), 'recently-used.xbel']));
        this._apps();
    }

    disable() {
        this._cancellable?.cancel();
        this._cancellable = null;
        for (const list of this._lists?.values() ?? []) {
            if (list.timer)
                GLib.source_remove(list.timer);
            list.monitor.disconnectObject(this);
            list.monitor.cancel();
        }
        this._lists = null;
    }

    // Each Flatpak app's own list that exists now: one async look at the apps' folder, then at each list
    _apps() {
        const cancellable = this._cancellable;
        const root = Gio.File.new_for_path(GLib.build_filenamev([this._home, '.var', 'app']));
        root.enumerate_children_async('standard::name', Gio.FileQueryInfoFlags.NOFOLLOW_SYMLINKS, GLib.PRIORITY_LOW, cancellable,
            (file, result) => {
                let children;
                try {
                    children = file.enumerate_children_finish(result);
                } catch {
                    // No Flatpak apps, or the module stopped
                    return;
                }
                this._next(children, cancellable);
            });
    }

    _next(children, cancellable) {
        children.next_files_async(64, GLib.PRIORITY_LOW, cancellable, (stream, result) => {
            let infos;
            try {
                infos = stream.next_files_finish(result);
            } catch {
                children.close_async(GLib.PRIORITY_LOW, null, null);
                return;
            }
            if (infos.length === 0 || this._cancellable !== cancellable) {
                children.close_async(GLib.PRIORITY_LOW, null, null);
                return;
            }
            for (const info of infos) {
                const list = Gio.File.new_for_path(GLib.build_filenamev([this._home, '.var', 'app', info.get_name(), 'data',
                    'recently-used.xbel']));
                // Not through a link: an app owns its own folder, and a link in it is not a list
                list.query_info_async('standard::type', Gio.FileQueryInfoFlags.NOFOLLOW_SYMLINKS, GLib.PRIORITY_LOW, cancellable,
                    (file, answer) => {
                        try {
                            if (file.query_info_finish(answer).get_file_type() !== Gio.FileType.REGULAR)
                                return;
                        } catch {
                            return;
                        }
                        if (this._cancellable === cancellable)
                            this._watchList(file.get_path());
                    });
            }
            this._next(children, cancellable);
        });
    }

    _watchList(path) {
        if (!this._lists || this._lists.has(path))
            return;
        let monitor;
        try {
            monitor = Gio.File.new_for_path(path).monitor_file(Gio.FileMonitorFlags.NONE, this._cancellable);
        } catch {
            return;
        }
        this._lists.set(path, {monitor, newest: Date.now(), timer: 0, last: 0, reader: new RecentList(Gio.File.new_for_path(path))});
        monitor.connectObject('changed', (m, file, other, event) => {
            if (CHANGES.includes(event))
                this._changed(path);
        }, this);
    }

    // One timer a list, started by its first event and not moved by the ones after it, and never sooner than EVERY after the
    // list was last read: a list written every half second does not hold up the others, nor cost a read each time
    _changed(path) {
        const list = this._lists?.get(path);
        if (!list || list.timer)
            return;
        const wait = Math.max(SETTLE, list.last + EVERY - GLib.get_monotonic_time() / 1000);
        list.timer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, wait, () => {
            list.timer = 0;
            list.last = GLib.get_monotonic_time() / 1000;
            this._read(path).catch(e => console.warn(`Amethystora UI: a list of recent files could not be read: ${e.message}`));
            return GLib.SOURCE_REMOVE;
        });
    }

    // The list's text through the shared reader (lib/recentlist.js: a plain file of a limited size, taken in a limited number
    // of bytes, never a link, a pipe or a device); '' or null says nothing to look at
    async _read(path) {
        const cancellable = this._cancellable;
        const list = this._lists?.get(path);
        if (!list)
            return;
        const text = await list.reader.load(cancellable);
        // The module stopped, or stopped and started again (a lock), while this was reading: it is not this one's list
        if (!text || this._cancellable !== cancellable || this._lists?.get(path) !== list)
            return;
        const marks = bookmarksOf(text);
        const since = list.newest;
        list.newest = Math.max(list.newest, newestAdded(marks));
        const fresh = addedSince(marks, since, Date.now()).slice(0, LOOKED);
        if (fresh.length > 0 && !this._quiet())
            this._look(fresh.map(mark => savedPath(mark.href, this._home)).filter(Boolean), cancellable);
    }

    // The first of PATHS (newest first) that is a file made or changed in the last two minutes: the pill says so
    _look(paths, cancellable) {
        const [path, ...rest] = paths;
        if (!path)
            return;
        const file = Gio.File.new_for_path(path);
        file.query_info_async('standard::type,time::created,time::modified', Gio.FileQueryInfoFlags.NOFOLLOW_SYMLINKS, GLib.PRIORITY_DEFAULT,
            cancellable, (f, result) => {
                let info;
                try {
                    info = f.query_info_finish(result);
                } catch {
                    this._look(rest, cancellable);
                    return;
                }
                if (this._cancellable !== cancellable)
                    return;
                // A link is not a save (the type is the link's own, not followed). Where the file system tells a birth time, that;
                // else the last change
                const born = info.has_attribute('time::created') ? info.get_attribute_uint64('time::created') : info.get_attribute_uint64('time::modified');
                if (info.get_file_type() === Gio.FileType.REGULAR && Date.now() - born * 1000 <= WITHIN && born * 1000 <= Date.now() + 60 * 1000)
                    this._say(path);
                else
                    this._look(rest, cancellable);
            });
    }

    _say(path) {
        const folder = folderOf(path, this._home, _('Home'));
        const text = _('Saved to %s › %s').format(plain(folder, 30), plain(nameOf(path), 50));
        const show = () => this.show(path);
        this._notice(text, 'document-save-symbolic', SAID, '', show, {label: _('Show'), run: show});
    }

    // Files, next to the window in use or in a new one, with the file picked out; the folder when Files does not answer
    show(path) {
        const uri = Gio.File.new_for_path(path).get_uri();
        Gio.DBus.session.call('org.freedesktop.FileManager1', '/org/freedesktop/FileManager1', 'org.freedesktop.FileManager1',
            'ShowItems', new GLib.Variant('(ass)', [[uri], '']), null, Gio.DBusCallFlags.NONE, -1, null, (connection, result) => {
                try {
                    connection.call_finish(result);
                } catch {
                    Gio.app_info_launch_default_for_uri_async(Gio.File.new_for_path(GLib.path_get_dirname(path)).get_uri(), null, null, null);
                }
            });
    }

    // For the suites: how many lists are watched, and whether a read waits; never a path or a name
    state() {
        return {lists: this._lists?.size ?? 0, waiting: [...this._lists?.values() ?? []].some(list => list.timer)};
    }

    // For the suites: reads the list at PATH now, as a change would
    readForTest(path) {
        return this._read(path);
    }
}
