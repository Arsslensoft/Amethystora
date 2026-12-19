// Record a how-to (R9-06, the key howto): the screenshot bar's How-to button, beside the pointer button while the bar is in
// recording mode. With it on, the bar's Record starts /usr/libexec/amethystora-record in place of GNOME's recorder. That helper makes
// the same kind of file (WebM, in Screencasts) and draws three things into the recording only, in its own pipeline, never on the
// stage: a ring at every click, a zoom on the pointer, and the camera in a circle at a corner the person chose (a button of the
// bar goes through the corners). Whoever watches the recording sees them; the person recording sees nothing added to the screen.
//
// What the shell tells the helper, on its standard input, is a few short lines: where a button was pressed (a place and nothing
// else), where the pointer is while zoomed, and stop. The listener for presses is on only while a how-to records, and it is
// connected to the pointer's events alone: it never sees a key. The zoom is a key of the person's (recording-zoom of the keys
// schema, Super+Alt+Z): pressed, it zooms in on the pointer and follows it; pressed again, or after twenty seconds, it goes back.
// (A key held cannot be known without reading keys, which this never does.)
//
// GNOME's own recording indicator and its stop button stay what they are: this wraps the screenshot UI's _startScreencast and
// stopScreencast only while a how-to is armed, and gives them back when the key goes off. The notice at the end has Show in Files,
// Trim and Share. Off, or not armed, the bar's recorder is GNOME's, untouched. Nothing runs between recordings.

import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';
import Shell from 'gi://Shell';

import Gettext from 'gettext';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as MessageTray from 'resource:///org/gnome/shell/ui/messageTray.js';

import {FOLLOW_MS, MAX_SAID, STOP_LINE, ZOOM_MAX_MS, clickLine, isCorner, nextCorner, parseSaid, rectArgument, zoomLine} from './howtologic.js';

Gio._promisify(Gio.OutputStream.prototype, 'write_all_async', 'write_all_finish');
// Another module may have promised this already, with the finish that gives bytes: both are read
Gio._promisify(Gio.DataInputStream.prototype, 'read_line_async', 'read_line_finish_utf8');
const DECODER = new TextDecoder();

const HELPER = '/usr/libexec/amethystora-record';
const TRIM = '/usr/bin/amethystora-trim';
const KEYS_SCHEMA = 'org.gnome.shell.extensions.amethystora-ui.keys';
const ZOOM_KEY = 'recording-zoom';
const FPS = 30;
// The recorder is waited for this long to say it began, and this long to finish the file
const START_MS = 15000;
const STOP_MS = 15000;
const ENCODER = new TextEncoder();
// GNOME's own words for the folder of recordings, in its own translations, as the recorder it replaces names it
const gnome = text => Gettext.dgettext('gnome-shell', text);

export class Howto {
    constructor(ui, settings, ext) {
        this._ui = ui;
        this._settings = settings;
        this._ext = ext;
        this._armed = false;
        this._run = null;
    }

    enable() {
        this._settings.connectObject('changed::howto', () => this._sync(), this);
        this._sync();
    }

    disable() {
        this._settings?.disconnectObject(this);
        this._abort();
        this._unwrap();
        this._armed = false;
    }

    // Whether the key is on and the helper is there: the bar offers the button
    get offered() {
        return this._wrapped && GLib.file_test(HELPER, GLib.FileTest.IS_EXECUTABLE);
    }

    get armed() {
        return this._armed && this.offered;
    }

    set armed(on) {
        this._armed = Boolean(on);
    }

    get recording() {
        return this._run !== null;
    }

    get corner() {
        const word = this._settings.get_string('howto-camera');
        return isCorner(word) ? word : 'off';
    }

    // The camera button goes to the next corner, and the choice stays
    cycleCorner() {
        const next = nextCorner(this.corner);
        this._settings.set_string('howto-camera', next);
        return next;
    }

    _sync() {
        if (this._settings.get_boolean('howto')) {
            this._wrap();
        } else {
            this._abort();
            this._unwrap();
            this._armed = false;
        }
    }

    // --- GNOME's start and stop, while the key is on --------------------------------------------------------------------

    _wrap() {
        const ui = this._ui;
        const needed = ['_startScreencast', 'stopScreencast', '_getSelectedGeometry', '_setScreencastInProgress', '_showNotification'];
        if (this._wrapped || needed.some(name => typeof ui?.[name] !== 'function') || !ui._screencastAreaIndicator?.setSelectionRect)
            return;
        this._wrapped = true;
        this._startDescriptor = Object.getOwnPropertyDescriptor(ui, '_startScreencast');
        this._stopDescriptor = Object.getOwnPropertyDescriptor(ui, 'stopScreencast');
        const start = ui._startScreencast;
        const stop = ui.stopScreencast;
        const howto = this;
        ui._startScreencast = function (...args) {
            if (!howto.armed || howto._run || this._windowButton.checked)
                return start.apply(this, args);
            return howto._start(this).catch(e => {
                console.error(`Amethystora UI: a how-to did not start: ${e.message}`);
                howto._failed(this);
            });
        };
        ui.stopScreencast = function (...args) {
            if (!howto._run)
                return stop.apply(this, args);
            return howto._stop(this).catch(e => console.error(`Amethystora UI: a how-to did not stop: ${e.message}`));
        };
    }

    _unwrap() {
        if (!this._wrapped)
            return;
        this._wrapped = false;
        const ui = this._ui;
        for (const [name, descriptor] of [['_startScreencast', this._startDescriptor], ['stopScreencast', this._stopDescriptor]]) {
            if (descriptor)
                Object.defineProperty(ui, name, descriptor);
            else
                delete ui[name];
        }
        this._startDescriptor = this._stopDescriptor = null;
    }

    // --- Starting -------------------------------------------------------------------------------------------------------

    // The file's name without its end, as GNOME names a recording: the Videos folder's Screencasts, then a name with the day and
    // the time. The helper adds .webm and takes the next free name.
    _stem() {
        const folder = GLib.get_user_special_dir(GLib.UserDirectory.DIRECTORY_VIDEOS) || GLib.get_home_dir();
        const now = GLib.DateTime.new_now_local();
        const clean = text => text.replaceAll('/', '').replace(/[\u0000-\u001f]/gu, '');
        const name = clean(_('How-to From %s %s').format(now.format('%Y-%m-%d'), now.format('%H-%M-%S')));
        return GLib.build_filenamev([folder, clean(gnome('Screencasts')), name || 'How-to']);
    }

    async _start(ui) {
        const [x, y, w, h] = ui._getSelectedGeometry(false);
        const rect = rectArgument(x, y, w, h);
        if (!rect)
            throw new Error('the area is not one that can be recorded');
        const argv = [HELPER, '--rect', rect, '--output', this._stem(), '--fps', String(FPS)];
        if (ui._cursor?.visible)
            argv.push('--cursor');
        const corner = this.corner;
        if (corner !== 'off')
            argv.push('--camera', corner);
        ui._screencastAreaIndicator.setSelectionRect(x, y, w, h);
        // Close instantly, so that the fade-out is not recorded, as GNOME's does
        ui.close(true);
        ui._setScreencastInProgress(true);
        const process = Gio.Subprocess.new(argv, Gio.SubprocessFlags.STDIN_PIPE | Gio.SubprocessFlags.STDOUT_PIPE |
            Gio.SubprocessFlags.STDERR_SILENCE);
        const run = {
            process,
            input: process.get_stdin_pipe(),
            output: new Gio.DataInputStream({base_stream: process.get_stdout_pipe(), close_base_stream: true}),
            writing: Promise.resolve(),
            cancellable: new Gio.Cancellable(),
            path: null,
            state: 'starting',
            zoom: false,
            waiting: null,
        };
        this._run = run;
        run.started = new Promise((resolve, reject) => {
            run.waiting = {resolve, reject};
        });
        run.timer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, START_MS, () => {
            run.timer = 0;
            run.waiting?.reject(new Error('the recorder did not begin'));
            return GLib.SOURCE_REMOVE;
        });
        this._read(run).catch(e => console.error(`Amethystora UI: the recorder's words could not be read: ${e.message}`));
        process.wait_async(null, () => this._ended(run));
        await run.started;
        if (run.timer)
            GLib.source_remove(run.timer);
        run.timer = 0;
        run.state = 'recording';
        ui._screencastPath = run.path;
        this._listen();
    }

    // The recorder's lines, one at a time, until it closes its output
    async _read(run) {
        for (;;) {
            let line;
            try {
                line = (await run.output.read_line_async(GLib.PRIORITY_DEFAULT, run.cancellable))?.[0] ?? null;
            } catch {
                line = null;
            }
            if (line === null || line === undefined)
                return;
            if (typeof line !== 'string')
                line = line.length <= MAX_SAID ? DECODER.decode(line) : '';
            const said = line.length <= MAX_SAID ? parseSaid(line) : null;
            if (!said)
                continue;
            if (said.kind === 'started') {
                run.path = said.path;
                run.waiting?.resolve();
                run.waiting = null;
            } else if (said.kind === 'camera') {
                Main.notify(_('The camera is not available'), _('The how-to goes on without it.'));
            } else if (said.kind === 'error') {
                run.waiting?.reject(new Error('the recorder failed'));
                run.waiting = null;
            } else if (said.kind === 'stopped') {
                run.finished = said.path ?? null;
                run.stopped?.();
            }
        }
    }

    // The recorder's process ended: whatever the cause, the recording is over (a stop was asked, the recorder failed, or it was
    // killed)
    _ended(run) {
        run.stopped?.();
        run.waiting?.reject(new Error('the recorder ended'));
        run.waiting = null;
        if (this._run !== run || run.state === 'stopping')
            return;
        // Not asked for: the recording ends here; the file, if there is one, was finished by the recorder
        this._done(run);
        this._ui?._setScreencastInProgress?.(false);
        if (run.finished || run.path)
            Main.notify(_('The how-to ended'), _('The recorder stopped by itself.'));
        else
            Main.notifyError(_('The how-to could not start'), _('Nothing was recorded.'));
    }

    // A start that did not work: GNOME's indicator is put right and the helper is let go
    _failed(ui) {
        const run = this._run;
        if (run)
            this._done(run);
        ui._setScreencastInProgress?.(false);
        Main.notifyError(_('The how-to could not start'), _('Nothing was recorded.'));
    }

    // --- While it records -----------------------------------------------------------------------------------------------

    // Presses of a button, and the zoom's key, only for as long as this one recording lasts
    _listen() {
        global.stage.connectObject('captured-event::pointer', (stage, event) => this._pointer(event), this);
        this._keys = this._ext.getSettings(KEYS_SCHEMA);
        if (this._keys.settings_schema.has_key(ZOOM_KEY) && this._keys.get_strv(ZOOM_KEY).some(accelerator => accelerator !== '')) {
            const id = Main.wm.addKeybinding(ZOOM_KEY, this._keys, Meta.KeyBindingFlags.IGNORE_AUTOREPEAT,
                Shell.ActionMode.NORMAL | Shell.ActionMode.OVERVIEW | Shell.ActionMode.POPUP, () => this._toggleZoom());
            this._bound = id !== Meta.KeyBindingAction.NONE;
        }
    }

    _unlisten() {
        global.stage.disconnectObject(this);
        if (this._bound)
            Main.wm.removeKeybinding(ZOOM_KEY);
        this._bound = false;
        this._keys?.run_dispose();
        this._keys = null;
        if (this._followTimer)
            GLib.source_remove(this._followTimer);
        if (this._zoomTimer)
            GLib.source_remove(this._zoomTimer);
        this._followTimer = this._zoomTimer = 0;
        this._at = null;
    }

    _pointer(event) {
        const run = this._run;
        if (!run || run.state !== 'recording')
            return Clutter.EVENT_PROPAGATE;
        const type = event.type();
        if (type === Clutter.EventType.BUTTON_PRESS) {
            const [x, y] = event.get_coords();
            this._send(clickLine(x, y));
        } else if (type === Clutter.EventType.MOTION && run.zoom) {
            this._at = event.get_coords();
            this._follow();
        }
        return Clutter.EVENT_PROPAGATE;
    }

    // While zoomed, the pointer's place goes on at most every FOLLOW_MS, by a timer that stops when the pointer does
    _follow() {
        if (this._followTimer)
            return;
        this._followTimer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, FOLLOW_MS, () => {
            const at = this._at;
            this._at = null;
            if (!at || !this._run?.zoom) {
                this._followTimer = 0;
                return GLib.SOURCE_REMOVE;
            }
            this._send(zoomLine('move', at[0], at[1]));
            return GLib.SOURCE_CONTINUE;
        });
    }

    _toggleZoom() {
        const run = this._run;
        if (!run || run.state !== 'recording')
            return;
        if (run.zoom) {
            this._zoomOff();
            return;
        }
        const [x, y] = global.get_pointer();
        run.zoom = true;
        this._send(zoomLine('on', x, y));
        this._zoomTimer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, ZOOM_MAX_MS, () => {
            this._zoomTimer = 0;
            this._zoomOff();
            return GLib.SOURCE_REMOVE;
        });
    }

    _zoomOff() {
        const run = this._run;
        if (this._zoomTimer)
            GLib.source_remove(this._zoomTimer);
        this._zoomTimer = 0;
        if (!run?.zoom)
            return;
        run.zoom = false;
        this._send(zoomLine('off'));
    }

    // One line to the recorder, after those before it; a line that was not made (not a number) is not sent
    _send(line) {
        const run = this._run;
        if (!line || !run?.input)
            return;
        const bytes = ENCODER.encode(line);
        run.writing = run.writing.then(() => run.input.write_all_async(bytes, GLib.PRIORITY_DEFAULT, null)).catch(() => {});
    }

    // --- Stopping -------------------------------------------------------------------------------------------------------

    async _stop(ui) {
        const run = this._run;
        if (!run || run.state === 'stopping')
            return;
        // GNOME sets this before it asks the recorder to stop, so that its indicator goes at once
        ui._setScreencastInProgress(false);
        run.state = 'stopping';
        this._unlisten();
        this._send(STOP_LINE);
        const finished = new Promise(resolve => {
            run.stopped = resolve;
        });
        const timer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, STOP_MS, () => {
            run.process.force_exit();
            return GLib.SOURCE_REMOVE;
        });
        await finished;
        GLib.source_remove(timer);
        // What was written has gone before the pipe is closed
        await run.writing;
        const path = run.finished ?? run.path;
        this._done(run);
        if (!path || !Gio.File.new_for_path(path).query_exists(null)) {
            Main.notifyError(_('The how-to could not be saved'), '');
            return;
        }
        ui._screencastPath = path;
        this._notice(ui, path);
    }

    // The notice that a recording was saved, GNOME's own, with Trim and Share besides its Show in Files
    _notice(ui, path) {
        const proto = MessageTray.Source.prototype;
        const add = proto.addNotification;
        const howto = this;
        // The notice is caught as GNOME hands it to its source, for the moment of the call only (Trim does the same)
        proto.addNotification = function (notification, ...rest) {
            try {
                howto._addActions(path, notification);
            } catch (e) {
                console.error(`Amethystora UI: the how-to's notice could not take its buttons: ${e.message}`);
            }
            return add.call(this, notification, ...rest);
        };
        try {
            ui._showNotification(_('How-to Recorded'));
        } finally {
            proto.addNotification = add;
        }
    }

    _addActions(path, notification) {
        if (!notification?.addAction)
            return;
        if (GLib.file_test(TRIM, GLib.FileTest.IS_EXECUTABLE) && !this._settings.get_boolean('recording-trim'))
            notification.addAction(_('Trim'), () => this._ext.modules?.get('screenshot')?.trim?.open(path));
        const share = this._ext.modules?.get('tools')?.share;
        if (share)
            notification.addAction(_('Share'), () => share.show([path]).catch(e => console.warn(`Amethystora UI: ${e.message}`)));
    }

    // --- Letting go ----------------------------------------------------------------------------------------------------

    _done(run) {
        if (this._run === run)
            this._run = null;
        this._unlisten();
        if (run.timer)
            GLib.source_remove(run.timer);
        run.timer = 0;
        // The reading is cancelled, and its stream is let go with the object (it closes its pipe then: a close now would meet the
        // read that is still ending); the recorder's input is closed, which is how it is told that the shell is done with it
        run.cancellable?.cancel();
        try {
            run.input?.close(null);
        } catch {}
        run.input = null;
    }

    // The module stops or the key goes off in the middle of a recording (a lock does that): the recorder is told by the end of its
    // input and finishes the file; GNOME's indicator is put right
    _abort() {
        const run = this._run;
        if (!run)
            return;
        run.state = 'stopping';
        this._done(run);
        this._ui?._setScreencastInProgress?.(false);
    }
}
