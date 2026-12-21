// Record a how-to (R9-06, the key howto): the screenshot bar's How-to button, beside the pointer button while the bar is in
// recording mode. With it on, the bar's Record starts /usr/libexec/amethystora-record in place of GNOME's recorder. That helper makes
// the same kind of file (WebM, in Screencasts) and draws three things into the recording only, in its own pipeline, never on the
// stage: a ring at every click, a zoom on the pointer, and the camera in a circle at a corner the person chose (a button of the
// bar goes through the corners). Whoever watches the recording sees them; the person recording sees nothing added to the screen.
//
// What the shell tells the helper, on its standard input, is a few short lines: where a button was pressed (a place and nothing
// else), where the pointer is while zoomed, and stop. While a how-to records, one timer looks at the pointer (global.get_pointer(),
// a button down or not and a place) every POLL_MS: a stage handler cannot hear clicks over an app's own window, since Mutter takes
// those events first. The timer exists only while a how-to records; the keyboard's bits of what it reads are thrown away at once.
// The zoom is a key of the person's (recording-zoom of the keys schema, Super+Alt+Z): pressed, it zooms in on the pointer and
// follows it; pressed again, or after twenty seconds, it goes back. (A key held cannot be known without reading keys, which this
// never does.)
//
// GNOME's own recording indicator and its stop button stay what they are. The UI's start, stop and failure are hooked through the one
// wrapper Trim shares (screenshot/recwrap.js) while this is on, and given back, exactly, when the last hook goes. Armed, the
// bar's Record starts the helper; not armed, locked down by the administrator (disable-save-to-disk) or in window mode it is
// GNOME's own. The notice at the end has Show in Files, Trim and Share. Nothing runs between recordings.

import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';
import Shell from 'gi://Shell';

import Gettext from 'gettext';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as MessageTray from 'resource:///org/gnome/shell/ui/messageTray.js';

import {MAX_SAID, POLL_MS, STOP_LINE, ZOOM_MAX_MS, clickLine, inside, isCorner, moved, nextCorner, parseSaid, pressed, rectArgument, zoomLine}
    from './howtologic.js';
import {recordingHooks} from './recwrap.js';

Gio._promisify(Gio.OutputStream.prototype, 'write_all_async', 'write_all_finish');
Gio._promisify(Gio.File.prototype, 'query_info_async');
// Another module may have promised this already, with the finish that gives bytes: both are read
Gio._promisify(Gio.DataInputStream.prototype, 'read_line_async', 'read_line_finish_utf8');
const DECODER = new TextDecoder();

const HELPER = '/usr/libexec/amethystora-record';
const TRIM = '/usr/bin/amethystora-trim';
const KEYS_SCHEMA = 'org.gnome.shell.extensions.amethystora-ui.keys';
const LOCKDOWN = 'org.gnome.desktop.lockdown';
const ZOOM_KEY = 'recording-zoom';
const FPS = 30;
// The recorder is waited for this long to say it began (the person may be answering the camera portal: its own wait is 20 s), and
// this long to finish the file
const START_MS = 30000;
const STOP_MS = 15000;
// A recorder that is let go of (a lock, the key off, a failed start) is ended by force if it is still there after this long
const KILL_MS = 15000;
const ENCODER = new TextEncoder();
const BUTTONS = Clutter.ModifierType.BUTTON1_MASK | Clutter.ModifierType.BUTTON2_MASK | Clutter.ModifierType.BUTTON3_MASK;
// The rank of this client among the hooks of the UI's recording: Trim's is lower, so it wraps this one's stop
const RANK = 20;
// GNOME's own words for the folder of recordings, in its own translations, as the recorder it replaces names it
const gnome = text => Gettext.dgettext('gnome-shell', text);

// Whether a file is there, without waiting for the disk
async function exists(path) {
    try {
        await Gio.File.new_for_path(path).query_info_async('standard::type', Gio.FileQueryInfoFlags.NONE, GLib.PRIORITY_DEFAULT, null);
        return true;
    } catch {
        return false;
    }
}

// A process is ended by force if it is still there after a while. Not the module's own timer: a lock stops the module, and the
// recorder must not wait for the unlock.
function backstop(process) {
    GLib.timeout_add(GLib.PRIORITY_DEFAULT, KILL_MS, () => {
        if (process.get_identifier() !== null)
            process.force_exit();
        return GLib.SOURCE_REMOVE;
    });
}

export class Howto {
    constructor(ui, settings, ext) {
        this._ui = ui;
        this._settings = settings;
        this._ext = ext;
        this._armed = false;
        this._run = null;
        this._registered = false;
        this._helper = false;
        this._trim = false;
        this._generation = 0;
    }

    enable() {
        this._lockdown = new Gio.Settings({schema_id: LOCKDOWN});
        this._settings.connectObject('changed::howto', () => this._apply(), this);
        this._apply();
    }

    disable() {
        this._generation++;
        this._settings?.disconnectObject(this);
        this._abort();
        this._unregister();
        this._armed = false;
        // Disposed now rather than by the collector (dock.js says why)
        this._lockdown?.run_dispose();
        this._lockdown = null;
    }

    // Whether the bar offers the button: the key is on, the helper is there and the administrator allows saving to disk
    get offered() {
        return this._registered && this._helper && !this._locked;
    }

    get armed() {
        return this._armed && this.offered;
    }

    set armed(on) {
        this._armed = Boolean(on);
        // Arming is when a hook that was taken off from under the wrapper (by something else) is put back
        if (this._registered)
            recordingHooks(this._ui).verify();
    }

    get recording() {
        return this._run !== null;
    }

    // The administrator's lockdown: GNOME's recorder refuses to save, and so does this (the bar's Record is then GNOME's own, which
    // says why)
    get _locked() {
        return this._lockdown?.get_boolean('disable-save-to-disk') ?? false;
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

    // The key changed: on, it asks (without waiting) whether the helper and Trim are there, and then hooks the UI; off, it lets go
    _apply() {
        const generation = ++this._generation;
        if (!this._settings.get_boolean('howto')) {
            this._abort();
            this._unregister();
            this._armed = false;
            return;
        }
        Promise.all([exists(HELPER), exists(TRIM)]).then(([helper, trim]) => {
            if (generation !== this._generation || !this._settings)
                return;
            this._helper = helper;
            this._trim = trim;
            if (helper)
                this._register();
        }).catch(() => {});
    }

    // --- GNOME's start, stop and failure, through the shared wrapper -------------------------------------------------------

    _register() {
        if (this._registered)
            return;
        const ui = this._ui;
        const needed = ['_startScreencast', 'stopScreencast', '_getSelectedGeometry', '_setScreencastInProgress', '_showNotification'];
        if (needed.some(name => typeof ui?.[name] !== 'function') || !ui._screencastAreaIndicator?.setSelectionRect)
            return;
        this._registered = true;
        const howto = this;
        recordingHooks(ui).register('howto', RANK, {
            _startScreencast: (self, next) => {
                if (!howto.armed || howto._run || self._windowButton.checked)
                    return next();
                return howto._start(self).catch(e => {
                    console.error(`Amethystora UI: a how-to did not start: ${e.message}`);
                    howto._failed(self);
                });
            },
            stopScreencast: (self, next) => {
                if (!howto._run)
                    return next();
                return howto._stop(self).catch(e => console.error(`Amethystora UI: a how-to did not stop: ${e.message}`));
            },
            // GNOME takes the service's going away (it quits a moment after the last recording) for a crash of a recording it knows
            // of: while a how-to records, that is not what happened, and its indicator must stay
            _screencastFailed: (self, next) => (howto._run ? undefined : next()),
        });
    }

    _unregister() {
        if (!this._registered)
            return;
        this._registered = false;
        recordingHooks(this._ui).unregister('howto');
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
            rect: [x, y, w, h],
            finished: null,
            errorWords: null,
            state: 'starting',
            zoom: false,
            waiting: null,
            // The recorder's words are read to their end and the process ends: both are waited for before a recording is said over
            open: 2,
            aborted: false,
            notified: false,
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
        this._read(run).catch(e => console.error(`Amethystora UI: the recorder's words could not be read: ${e.message}`))
            .finally(() => this._closedOne(run));
        process.wait_async(null, () => this._closedOne(run));
        await run.started;
        if (run.timer)
            GLib.source_remove(run.timer);
        run.timer = 0;
        // A stop that came while it was starting has been heard: what began is ended and nothing is listened to
        if (run.state === 'stopping' || this._run !== run)
            return;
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
                if (!run.aborted)
                    Main.notify(_('The camera is not available'), _('The how-to goes on without it.'));
            } else if (said.kind === 'error') {
                run.errorWords = said.words;
                run.waiting?.reject(new Error('the recorder failed'));
                run.waiting = null;
            } else if (said.kind === 'stopped') {
                run.finished = said.path ?? null;
                run.stopped?.();
            }
        }
    }

    // One of the two ends of a recorder's life (its words read to the end, its process gone); the second makes it over
    _closedOne(run) {
        run.open--;
        run.stopped?.();
        if (run.open > 0)
            return;
        run.waiting?.reject(new Error('the recorder ended'));
        run.waiting = null;
        if (this._run !== run || run.state === 'stopping')
            return;
        // Not asked for: the recording is over (the disk was full, the recorder failed or was killed); the file the recorder finished
        // is kept, and said
        this._done(run);
        this._ui?._setScreencastInProgress?.(false);
        this._unexpected(run).catch(() => {});
    }

    async _unexpected(run) {
        if (run.aborted || run.notified)
            return;
        run.notified = true;
        const path = run.finished ?? null;
        const full = run.errorWords === 'disk full';
        if (path && await exists(path)) {
            this._ui._screencastPath = path;
            this._notice(this._ui, path, full ? _('How-to stopped: the disk is full') : _('How-to stopped by itself'));
        } else if (run.path || run.errorWords) {
            Main.notifyError(full ? _('The how-to stopped: the disk is full') : _('The how-to stopped'), _('Nothing was saved.'));
        } else {
            Main.notifyError(_('The how-to could not start'), _('Nothing was recorded.'));
        }
    }

    // A start that did not work: GNOME's indicator is put right and the helper is let go
    _failed(ui) {
        const run = this._run;
        const silent = !run || run.aborted || run.notified || Main.sessionMode.isLocked;
        if (run) {
            run.notified = true;
            // The recorder is told by the end of its input; if it is still there after a while it is ended by force
            backstop(run.process);
            this._done(run);
        }
        ui._setScreencastInProgress?.(false);
        if (!silent)
            Main.notifyError(_('The how-to could not start'), _('Nothing was recorded.'));
    }

    // --- While it records -----------------------------------------------------------------------------------------------

    // The pointer is looked at, and the zoom's key is bound, only for as long as this one recording lasts
    _listen() {
        this._down = false;
        this._lastSent = null;
        this._poll = GLib.timeout_add(GLib.PRIORITY_DEFAULT, POLL_MS, () => this._look());
        this._keys = this._ext.getSettings(KEYS_SCHEMA);
        if (this._keys.settings_schema.has_key(ZOOM_KEY) && this._keys.get_strv(ZOOM_KEY).some(accelerator => accelerator !== '')) {
            const id = Main.wm.addKeybinding(ZOOM_KEY, this._keys, Meta.KeyBindingFlags.IGNORE_AUTOREPEAT,
                Shell.ActionMode.NORMAL | Shell.ActionMode.OVERVIEW | Shell.ActionMode.POPUP, () => this._toggleZoom());
            this._bound = id !== Meta.KeyBindingAction.NONE;
        }
    }

    _unlisten() {
        if (this._poll)
            GLib.source_remove(this._poll);
        this._poll = 0;
        if (this._bound)
            Main.wm.removeKeybinding(ZOOM_KEY);
        this._bound = false;
        this._keys?.run_dispose();
        this._keys = null;
        if (this._zoomTimer)
            GLib.source_remove(this._zoomTimer);
        this._zoomTimer = 0;
        this._lastSent = null;
    }

    // One look at the pointer: a button that went down is a click; while zoomed, a pointer that moved is sent on. Only whether a
    // button is down and where the pointer is: the keyboard's bits are masked away here and kept nowhere.
    _look() {
        const run = this._run;
        if (!run || run.state !== 'recording') {
            this._poll = 0;
            return GLib.SOURCE_REMOVE;
        }
        const [x, y, mods] = global.get_pointer();
        const down = (mods & BUTTONS) !== 0;
        // A click outside the recorded area is not in the recording
        if (pressed(this._down, down) && inside(run.rect, x, y))
            this._send(clickLine(x, y));
        this._down = down;
        if (run.zoom && moved(this._lastSent, x, y)) {
            this._lastSent = [x, y];
            this._send(zoomLine('move', x, y));
        }
        return GLib.SOURCE_CONTINUE;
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
        this._lastSent = [x, y];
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
        this._lastSent = null;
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
        let timer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, STOP_MS, () => {
            timer = 0;
            run.process.force_exit();
            return GLib.SOURCE_REMOVE;
        });
        await finished;
        if (timer)
            GLib.source_remove(timer);
        // What was written has gone before the pipe is closed
        await run.writing;
        const path = run.finished ?? run.path;
        const full = run.errorWords === 'disk full';
        this._done(run);
        if (!path || !await exists(path)) {
            Main.notifyError(full ? _('The how-to stopped: the disk is full') : _('The how-to could not be saved'), '');
            return;
        }
        ui._screencastPath = path;
        this._notice(ui, path, full ? _('How-to stopped: the disk is full') : _('How-to Recorded'));
    }

    // The notice that a recording was saved, GNOME's own, with Trim and Share besides its Show in Files
    _notice(ui, path, title) {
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
            ui._showNotification(title);
        } finally {
            proto.addNotification = add;
        }
    }

    _addActions(path, notification) {
        if (!notification?.addAction)
            return;
        if (this._trim && !this._settings.get_boolean('recording-trim'))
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
    // input and finishes the file, and is ended by force if it does not; GNOME's indicator is put right. Nothing is said to the person.
    _abort() {
        const run = this._run;
        if (!run)
            return;
        run.state = 'stopping';
        run.aborted = true;
        // A start that was waiting for the recorder is let go quietly (it sees the state and returns)
        run.waiting?.resolve();
        run.waiting = null;
        backstop(run.process);
        this._done(run);
        this._ui?._setScreencastInProgress?.(false);
    }
}
