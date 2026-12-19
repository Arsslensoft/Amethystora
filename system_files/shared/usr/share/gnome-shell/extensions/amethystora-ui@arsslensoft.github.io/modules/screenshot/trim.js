// Trim a recording (R6-19, offered, off: recording-trim). GNOME's notice that a screen recording was saved gains Trim,
// which opens the recording in the Amethystora apps' small trimming window (amethystora-trim): drag its two ends, then
// save that part as WebM or a short GIF beside it. The recording itself is never changed.
//
// GNOME says a recording was saved from ScreenshotUI.stopScreencast, through its _showNotification (screenshot.js of
// GNOME 50 and 51 alike): while the key is on, both are hooked on GNOME's one screenshot UI (through the wrapper shared with Record a
// how-to, screenshot/recwrap.js), so that the notice shown while a recording stops, and only that one, gets the button. Its path is the one GNOME recorded to, handed to the
// window as one argument.

import Gio from 'gi://Gio';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as MessageTray from 'resource:///org/gnome/shell/ui/messageTray.js';

import {recordingHooks} from './recwrap.js';

const KEY = 'recording-trim';
const TRIM = '/usr/bin/amethystora-trim';
// Lower than Record a how-to's, so that this wraps that one's stop (the path of a how-to is known to it)
const RANK = 10;

export class RecordingTrim {
    constructor(ui, settings) {
        this._ui = ui;
        this._settings = settings;
    }

    enable() {
        this._settings.connectObject(`changed::${KEY}`, () => this._sync(), this);
        this._sync();
    }

    disable() {
        this._settings?.disconnectObject(this);
        this._unwrap();
    }

    _sync() {
        if (this._settings.get_boolean(KEY))
            this._wrap();
        else
            this._unwrap();
    }

    // The UI's stop and notice are hooked through the wrapper Record a how-to shares (screenshot/recwrap.js), so that neither undoes
    // the other, whichever key goes off first
    _wrap() {
        const ui = this._ui;
        if (this._wrapped || typeof ui?.stopScreencast !== 'function' || typeof ui._showNotification !== 'function')
            return;
        this._wrapped = true;
        const trim = this;
        recordingHooks(ui).register('trim', RANK, {
            stopScreencast: async (self, next) => {
                trim._stopping = self._screencastPath ?? null;
                try {
                    return await next();
                } finally {
                    trim._stopping = null;
                }
            },
            // The notice is caught as GNOME hands it to its source, for the moment of the call only, and gets Trim after GNOME's own
            // button, before it is shown
            _showNotification: (self, next) => {
                const path = trim._stopping;
                if (!path)
                    return next();
                const proto = MessageTray.Source.prototype;
                const add = proto.addNotification;
                proto.addNotification = function (notification, ...rest) {
                    try {
                        trim._addTrim(path, notification);
                    } catch (e) {
                        console.error(`Amethystora UI: Trim could not be added to the recording's notice: ${e.message}`);
                    }
                    return add.call(this, notification, ...rest);
                };
                try {
                    return next();
                } finally {
                    proto.addNotification = add;
                }
            },
        });
    }

    _unwrap() {
        if (!this._wrapped)
            return;
        this._wrapped = false;
        recordingHooks(this._ui).unregister('trim');
        this._stopping = null;
    }

    // The recording's notice, as GNOME adds it: Trim, while the recording is there
    _addTrim(path, notification) {
        if (!notification?.addAction || !Gio.File.new_for_path(path).query_exists(null))
            return;
        notification.addAction(_('Trim'), () => this.open(path));
    }

    // The trimming window on a recording, the path one argument of its own
    open(path) {
        try {
            const launcher = new Gio.SubprocessLauncher({flags: Gio.SubprocessFlags.INHERIT_FDS});
            launcher.spawnv([TRIM, '--', path]);
        } catch (e) {
            Main.notifyError(_('The recording could not be opened for trimming'), e.message);
        }
    }

    get wrapped() {
        return !!this._wrapped;
    }
}
