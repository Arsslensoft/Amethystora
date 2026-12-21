// Edit it as text, see it at once (R9-11; offered, off until turned on): saving ~/.config/amethystora/setup.json in any
// editor applies it. `ame setup apply --live` checks the whole file first and changes nothing unless all of it is right, then
// sets its settings, and adds or removes no software, which waits for `ame setup apply` in a terminal (it asks first). A
// mistake is said in one notification, what is wrong and where, and goes with the next save; it is never logged and never
// written (Memory). The run is `ame`'s own, so the settings' history keeps what it changed as the setup file's (R8-17).
//
// Off, nothing is watched. On, one file monitor on the one file, and nothing runs until it changes: then one wait of half a
// second (an editor writes a file in several steps) and one process, never two at once, the last save winning.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

import {gettext as _, ngettext} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as MessageTray from 'resource:///org/gnome/shell/ui/messageTray.js';

import {outcome} from './setuplive/outcome.js';

const SCHEMA = 'org.gnome.shell.extensions.amethystora-ui.setup';
const WAIT_MS = 500;
const APPLY = ['env', 'AMETHYSTORA_BY=setup-file', 'ame', 'setup', 'apply', '--live'];
const IN_TERMINAL = ['/usr/libexec/amethystora-in-terminal', 'ame', 'setup', 'apply'];
// What an editor's save looks like: written in place, or a copy moved over it
const SAVED = [
    Gio.FileMonitorEvent.CHANGED,
    Gio.FileMonitorEvent.CHANGES_DONE_HINT,
    Gio.FileMonitorEvent.CREATED,
    Gio.FileMonitorEvent.MOVED_IN,
    Gio.FileMonitorEvent.RENAMED,
];

// One `ame setup apply --live` at a time, whichever enable of the module started it (it outlives a turn off and on, and a lock and
// an unlock): busy until its process has ended, and the instance that asked meanwhile, run once after it
let busy = false;
let next = null;

export class SetupLive {
    constructor(ext) {
        this._ext = ext;
        this._timer = 0;
    }

    enable() {
        this._settings = this._ext.getSettings(SCHEMA);
        this._settings.connectObject('changed::live', () => this._sync(), this);
        this._sync();
    }

    disable() {
        this._settings?.disconnectObject(this);
        this._stop();
        this._source?.destroy();
        this._source = null;
        // Disposed now rather than by the collector (dock.js says why)
        this._settings?.run_dispose();
        this._settings = null;
    }

    _sync() {
        if (this._settings.get_boolean('live'))
            this._watch();
        else
            this._stop();
    }

    _watch() {
        if (this._monitor)
            return;
        const file = Gio.File.new_for_path(GLib.build_filenamev([GLib.get_user_config_dir(), 'amethystora', 'setup.json']));
        this._monitor = file.monitor_file(Gio.FileMonitorFlags.WATCH_MOVES, null);
        this._monitor.connectObject('changed', (monitor, changed, other, event) => {
            if (SAVED.includes(event))
                this._saved();
        }, this);
    }

    _stop() {
        this._monitor?.disconnectObject(this);
        this._monitor?.cancel();
        this._monitor = null;
        if (this._timer)
            GLib.source_remove(this._timer);
        this._timer = 0;
        // What the run says is no longer read; the run itself ends on its own, and the next waits for it
        this._cancellable?.cancel();
        this._cancellable = null;
        if (next === this)
            next = null;
    }

    // Each step of a save waits again: one run, half a second after the last of them
    _saved() {
        if (this._timer)
            GLib.source_remove(this._timer);
        this._timer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, WAIT_MS, () => {
            this._timer = 0;
            this._apply();
            return GLib.SOURCE_REMOVE;
        });
    }

    _apply() {
        if (busy) {
            next = this;
            return;
        }
        let process;
        try {
            process = Gio.Subprocess.new(APPLY, Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_PIPE);
        } catch {
            return;
        }
        busy = true;
        const cancellable = new Gio.Cancellable();
        this._cancellable = cancellable;
        // Free again once both the answer is read (or no longer wanted) and the process has ended, in either order
        let left = 2;
        const ended = () => {
            if (--left > 0)
                return;
            busy = false;
            const then = next;
            next = null;
            if (then?._monitor)
                then._apply();
        };
        process.communicate_utf8_async(null, cancellable, (p, result) => {
            // Turned off or stopped meanwhile: nothing more is said
            if (!cancellable.is_cancelled() && this._cancellable === cancellable) {
                this._cancellable = null;
                let said = null;
                try {
                    const [, stdout, stderr] = p.communicate_utf8_finish(result);
                    said = outcome({ok: p.get_successful(), stdout, stderr}, _, ngettext);
                } catch {}
                this._show(said);
            }
            ended();
        });
        process.wait_async(null, () => ended());
    }

    // One notification at a time: the last save's
    _show(said) {
        this._shown?.destroy();
        this._shown = null;
        if (!said)
            return;
        if (!this._source) {
            this._source = new MessageTray.Source({title: _('Your setup'), iconName: 'document-edit-symbolic'});
            this._source.connect('destroy', () => (this._source = null));
            Main.messageTray.add(this._source);
        }
        const notification = new MessageTray.Notification({source: this._source, title: said.title, body: said.body});
        if (said.terminal) {
            notification.addAction(_('Apply in a terminal'), () => {
                try {
                    Gio.Subprocess.new(IN_TERMINAL, Gio.SubprocessFlags.NONE);
                } catch {}
            });
        }
        notification.connect('destroy', () => {
            if (this._shown === notification)
                this._shown = null;
        });
        this._shown = notification;
        this._source.addNotification(notification);
    }
}
