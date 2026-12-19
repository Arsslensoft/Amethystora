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

import {addedSince, bookmarksOf, folderOf, nameOf, newestAdded, savedPath} from './notifylogic.js';
import {plain} from './text.js';

// A change is read this long after the last event of its list (ms): an app rewrites the whole list, in a few events
const SETTLE = 600;
// A list longer than this is not read (the lists keep a few hundred entries, some tens of kilobytes)
const MOST = 4 * 1024 * 1024;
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
        // path -> {monitor, newest (ms of the newest bookmark read, or -1 before the first read)}
        this._lists = new Map();
        this._pending = new Set();
        this._home = GLib.get_home_dir();
        this._watchList(GLib.build_filenamev([GLib.get_user_data_dir(), 'recently-used.xbel']));
        this._apps();
    }

    disable() {
        this._cancellable?.cancel();
        this._cancellable = null;
        if (this._timer)
            GLib.source_remove(this._timer);
        this._timer = 0;
        for (const list of this._lists?.values() ?? []) {
            list.monitor.disconnectObject(this);
            list.monitor.cancel();
        }
        this._lists = null;
        this._pending = null;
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
                list.query_info_async('standard::type', Gio.FileQueryInfoFlags.NONE, GLib.PRIORITY_LOW, cancellable,
                    (file, answer) => {
                        try {
                            file.query_info_finish(answer);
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
        this._lists.set(path, {monitor, newest: -1});
        monitor.connectObject('changed', (m, file, other, event) => {
            if (CHANGES.includes(event))
                this._changed(path);
        }, this);
        // The first read is the baseline: what the list holds already is not news
        this._changed(path);
    }

    _changed(path) {
        this._pending.add(path);
        if (this._timer)
            GLib.source_remove(this._timer);
        this._timer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, SETTLE, () => {
            this._timer = 0;
            const paths = [...this._pending];
            this._pending.clear();
            for (const one of paths)
                this._read(one);
            return GLib.SOURCE_REMOVE;
        });
    }

    _read(path) {
        const cancellable = this._cancellable;
        Gio.File.new_for_path(path).load_contents_async(cancellable, (file, result) => {
            let bytes;
            try {
                [, bytes] = file.load_contents_finish(result);
            } catch {
                // No list yet: the baseline is an empty one, so that the first save is news
                const empty = this._lists?.get(path);
                if (empty && empty.newest < 0)
                    empty.newest = 0;
                return;
            }
            const list = this._lists?.get(path);
            if (!list || this._cancellable !== cancellable || bytes.length > MOST)
                return;
            const marks = bookmarksOf(new TextDecoder().decode(bytes));
            const since = list.newest;
            list.newest = Math.max(list.newest, newestAdded(marks));
            // The first read only learns where the list stands
            if (since < 0)
                return;
            const fresh = addedSince(marks, since, Date.now()).slice(0, LOOKED);
            if (fresh.length > 0 && !this._quiet())
                this._look(fresh.map(mark => savedPath(mark.href, this._home)).filter(Boolean), cancellable);
        });
    }

    // The first of PATHS (newest first) that is a file made or changed in the last two minutes: the pill says so
    _look(paths, cancellable) {
        const [path, ...rest] = paths;
        if (!path)
            return;
        const file = Gio.File.new_for_path(path);
        file.query_info_async('standard::type,time::created,time::modified', Gio.FileQueryInfoFlags.NONE, GLib.PRIORITY_DEFAULT,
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
                // Where the file system tells a birth time, that; else the last change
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
        return {lists: this._lists?.size ?? 0, waiting: !!this._timer};
    }

    // For the suites: reads the list at PATH now, as a change would
    readForTest(path) {
        this._read(path);
    }
}
