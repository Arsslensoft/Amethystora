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

export class SetupLive {
    constructor(ext) {
        this._ext = ext;
        this._timer = 0;
        this._running = false;
        this._again = false;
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
        this._cancellable?.cancel();
        this._cancellable = null;
        this._running = false;
        this._again = false;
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
        if (this._running) {
            this._again = true;
            return;
        }
        let process;
        try {
            process = Gio.Subprocess.new(APPLY, Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_PIPE);
        } catch {
            return;
        }
        this._running = true;
        const cancellable = new Gio.Cancellable();
        this._cancellable = cancellable;
        process.communicate_utf8_async(null, cancellable, (p, result) => {
            // Turned off or stopped meanwhile: nothing more is said
            if (cancellable.is_cancelled() || this._cancellable !== cancellable)
                return;
            this._cancellable = null;
            this._running = false;
            let said = null;
            try {
                const [, stdout, stderr] = p.communicate_utf8_finish(result);
                said = outcome({ok: p.get_successful(), stdout, stderr}, _, ngettext);
            } catch {}
            this._show(said);
            if (this._again) {
                this._again = false;
                this._apply();
            }
        });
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
