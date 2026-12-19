// Each app's own volume, under GNOME's volume slider in quick settings, while an app plays sound: a slider and a mute
// button per app, and which speakers or headphones the sound goes to.
//
// It uses the mixer GNOME's shell already has open (no second connection to the sound server) and changes only the
// volume and the muting of the account's own apps' streams. It is built when quick settings opens and taken down when
// it closes; nothing of it runs while quick settings is closed. While it is open, only an app's own stream coming or
// going changes the rows, and a row that stays is kept as it is, so a slider being dragged or focused is never made
// again under the pointer.
//
// With the key sounding-apps (on), the rows also say which app is really making sound: GNOME's mixer does not tell a
// paused stream from a playing one, so pactl is asked, while quick settings is open and never otherwise (quick/sounding.js).
//
// Each app its own speaker (R8-10, the key app-outputs, on): with more than one output, a row's output button shows the
// outputs on a line of their own under it; picking one sends that app's streams there (`pactl move-sink-input`), and WirePlumber's
// own stream restore remembers it for the app; Default lets go of it (`pw-metadata -d`), so the app follows the system's
// output again. The output each stream plays through is what pactl says, asked as for sounding-apps, only while open.

import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Gvc from 'gi://Gvc';
import Meta from 'gi://Meta';
import Pango from 'gi://Pango';
import Shell from 'gi://Shell';
import St from 'gi://St';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {Slider} from 'resource:///org/gnome/shell/ui/slider.js';
import * as Volume from 'resource:///org/gnome/shell/ui/status/volume.js';

import {parseSinkInputs, sorted} from './sounding.js';

// The most rows; with more apps a line says how many more there are and opens Sound Settings
const MOST_ROWS = 6;
// The output buttons shown at most; with more outputs the last is "More…"
const MOST_SEGMENTS = 3;
// The shell itself, and the volume controls GNOME's own input slider also leaves out (they show a level, not sound)
const SKIPPED = ['org.gnome.Shell', 'org.gnome.VolumeControl', 'org.PulseAudio.pavucontrol'];
const PACTL = ['/usr/bin/pactl', '-f', 'json', 'list', 'sink-inputs'];
const PW_METADATA = '/usr/bin/pw-metadata';
// A change of the streams is read this long after the last one (ms): a slider being dragged changes one many times
const ASK_SETTLE_MS = 400;

// An app's name as two letters, for one without an icon of its own
function monogram(name) {
    const letters = [...name.replace(/[^\p{L}\p{N}]/gu, '')];
    return (letters.slice(0, 2).join('') || '?').replace(/^./, c => c.toUpperCase());
}

// An app's own stream of sound: what the rows are made of
function isAppStream(stream) {
    return stream instanceof Gvc.MixerSinkInput && !stream.is_event_stream && !stream.is_virtual &&
        !SKIPPED.includes(stream.get_application_id() ?? '');
}

// An output as GNOME's own list names it: its description, and the card it is on when it says
function outputName(device) {
    return device.origin ? `${device.description} – ${device.origin}` : device.description;
}

// What tells each output's button from the others': their full names less the words at the start and the end that they
// all share (HDMI / DisplayPort 2 Output and 3 Output: 2 and 3, which a button's width would otherwise cut off), or, for
// names the same, a number after the name. The accessible name and the line under the rows keep the full name.
function outputLabels(names) {
    const lists = names.map(name => name.split(/\s+/));
    const shortest = Math.min(...lists.map(list => list.length));
    let start = 0;
    while (start < shortest && lists.every(list => list[start] === lists[0][start]))
        start++;
    let end = 0;
    while (end < shortest - start && lists.every(list => list.at(-1 - end) === lists[0].at(-1 - end)))
        end++;
    const parts = lists.map(list => list.slice(start, list.length - end).join(' '));
    return parts.every(part => part) ? parts : names.map((name, i) => `${name} ${i + 1}`);
}

export class VolumeBlock {
    constructor(settings = null) {
        this._settings = settings;
        // What pactl said of each stream, by the sound server's number: {corked, app, binary}. Only while open.
        this._said = new Map();
        // By the app's key (its id, or its name for a stream without one)
        this._rows = new Map();
        this.block = new St.BoxLayout({
            style_class: 'amethystora-quick-apps',
            orientation: Clutter.Orientation.VERTICAL,
            x_expand: true,
            visible: false,
        });
        this.block._amethystoraQuickId = 'apps';

        this.block.add_child(new St.Widget({style_class: 'amethystora-quick-divider', x_expand: true}));
        // One above the other: two outputs with long names would leave the heading no room beside them
        const header = new St.BoxLayout({style_class: 'amethystora-quick-apps-header',
            orientation: Clutter.Orientation.VERTICAL, x_expand: true});
        header.add_child(new St.Label({style_class: 'amethystora-quick-heading',
            text: _('Playing now').toLocaleUpperCase(), y_align: Clutter.ActorAlign.CENTER, x_expand: true}));
        this._pickerBin = new St.Bin({x_align: Clutter.ActorAlign.START});
        header.add_child(this._pickerBin);
        this.block.add_child(header);
        this._rowBox = new St.BoxLayout({style_class: 'amethystora-quick-apps',
            orientation: Clutter.Orientation.VERTICAL, x_expand: true});
        this.block.add_child(this._rowBox);
        this._more = new St.Button({style_class: 'amethystora-quick-more', can_focus: true,
            x_align: Clutter.ActorAlign.START, visible: false});
        this._more.connect('clicked', () => {
            Main.overview.hide();
            Main.panel.closeQuickSettings();
            Shell.AppSystem.get_default().lookup_app('gnome-sound-panel.desktop')?.activate();
        });
        this.block.add_child(this._more);
        this._footer = new St.Label({style_class: 'amethystora-quick-footer', visible: false});
        this.block.add_child(this._footer);
    }

    get _output() {
        return Main.panel.statusArea.quickSettings?._volumeOutput?._output ?? null;
    }

    opened() {
        this._mixer = Volume.getMixerControl();
        this._mixer.connectObject(
            // Only an app's own stream changes the rows: event sounds, sources and outputs come and go too
            'stream-added', (mixer, id) => {
                if (isAppStream(mixer.lookup_stream_id(id))) {
                    this._queue();
                    this._askSoon();
                }
            },
            // A stream of a shown row, or any while some apps are only counted in "N more"
            'stream-removed', (mixer, id) => {
                if (this._more.visible || [...this._rows.values()].some(row => row.streams.some(stream => stream.id === id)))
                    this._queue();
            },
            'active-output-update', () => {
                this._queue();
                // The streams that follow the system moved with it
                if (this._appOutputs())
                    this._askSoon();
            },
            'output-added', () => this._queue(),
            'output-removed', () => this._queue(),
            this);
        // A stream paused or started: connected only while the key asks (it fires on every volume change)
        if (this._sounding()) {
            this._mixer.connectObject('stream-changed', (mixer, id) => {
                if (this._sounding() && mixer.lookup_stream_id(id) instanceof Gvc.MixerSinkInput)
                    this._askSoon();
            }, this);
            this._listen();
        }
        this._update();
        this._askSoon(0);
    }

    // The mixer says nothing when a stream is only paused (corked): while the menu is open, PipeWire's own events about
    // the apps' streams say when to ask again. Its lines are only counted, never kept
    _listen() {
        const listening = new Gio.Cancellable();
        this._listening = listening;
        let process;
        try {
            process = Gio.Subprocess.new(['/usr/bin/pactl', 'subscribe'], Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_SILENCE);
        } catch (e) {
            console.debug(`Amethystora UI: pactl did not start: ${e.message}`);
            return;
        }
        listening.connect(() => process.force_exit());
        const lines = new Gio.DataInputStream({base_stream: process.get_stdout_pipe(), close_base_stream: true});
        const next = () => lines.read_line_async(GLib.PRIORITY_DEFAULT, listening, (stream, result) => {
            let line;
            try {
                [line] = stream.read_line_finish_utf8(result);
            } catch {
                return;
            }
            if (line === null || this._listening !== listening)
                return;
            if (line.includes("'change' on sink-input"))
                this._askSoon();
            next();
        });
        next();
    }

    closed() {
        this._listening?.cancel();
        this._listening = null;
        this._mixer?.disconnectObject(this);
        this._mixer = null;
        if (this._askTimer)
            GLib.source_remove(this._askTimer);
        this._askTimer = 0;
        this._asks?.cancel();
        this._asks = null;
        this._said.clear();
        this._askedFor = null;
        if (this._later) {
            global.compositor.get_laters().remove(this._later);
            this._later = 0;
        }
        for (const key of [...this._rows.keys()])
            this._dropRow(key);
        this._pickerBin.set_child(null);
        this._pickerKey = null;
        this.block.visible = false;
    }

    _sounding() {
        return this._settings?.get_boolean('sounding-apps') ?? false;
    }

    _appOutputs() {
        return this._settings?.get_boolean('app-outputs') ?? false;
    }

    // pactl is asked for either: which app sounds, or, while there are apps and outputs to choose between, which output
    // each app plays through
    _asking() {
        return this._sounding() || (this._appOutputs() && this._rows.size > 0 && (this._outputs()?.length ?? 0) >= 2);
    }

    // Asks pactl what each stream is, in a moment, one at a time. It names the streams and says which are paused; the
    // answer is kept in memory only as those three things, and only until quick settings closes.
    _askSoon(delay = ASK_SETTLE_MS) {
        if (!this._asking() || !this._mixer)
            return;
        if (this._askTimer)
            GLib.source_remove(this._askTimer);
        this._askTimer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, delay, () => {
            this._askTimer = 0;
            this._ask();
            return GLib.SOURCE_REMOVE;
        });
    }

    _ask() {
        this._asks?.cancel();
        const asks = new Gio.Cancellable();
        this._asks = asks;
        let process;
        try {
            process = Gio.Subprocess.new(PACTL, Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_SILENCE);
        } catch (e) {
            console.debug(`Amethystora UI: pactl did not start: ${e.message}`);
            return;
        }
        // A newer ask, or the menu closing, ends a pactl that has not answered
        asks.connect(() => process.force_exit());
        process.communicate_utf8_async(null, asks, (p, result) => {
            let stdout = '';
            try {
                [, stdout] = p.communicate_utf8_finish(result);
            } catch {
                return;
            }
            if (this._asks !== asks || !this._mixer)
                return;
            this._said = parseSinkInputs(stdout);
            this._queue();
        });
    }

    // Several changes at once (an app opening two streams) make one update, before the next frame
    _queue() {
        if (this._later)
            return;
        this._later = global.compositor.get_laters().add(Meta.LaterType.BEFORE_REDRAW, () => {
            this._later = 0;
            if (this._mixer)
                this._update();
            return false;
        });
    }

    // The apps playing now, one entry per app, sorted by name
    _apps() {
        const apps = new Map();
        const system = Shell.AppSystem.get_default();
        for (const stream of this._mixer.get_sink_inputs()) {
            if (!isAppStream(stream))
                continue;
            // What pactl said names and pauses rows only while sounding-apps asks for it
            const said = this._sounding() ? this._said.get(stream.index) ?? null : null;
            // The id the portal wrote for a sandboxed app (a program outside a sandbox could write any, as it could set its
            // own id), else the one the stream says, and the launcher of the program that plays when neither is there
            const appId = said?.app || stream.get_application_id() || '';
            const app = (appId ? system.lookup_app(`${appId}.desktop`) : null) ??
                (said?.binary ? system.lookup_desktop_wmclass(said.binary) : null);
            // The mixer calls the app's own name the stream's name, and what it plays its description
            const name = app?.get_name() || stream.name || stream.description || appId;
            if (!name)
                continue;
            const key = appId ? `id:${appId}` : `name:${name}`;
            if (!apps.has(key))
                apps.set(key, {key, name, app, streams: [], corked: 0});
            const entry = apps.get(key);
            entry.streams.push(stream);
            if (said?.corked)
                entry.corked++;
        }
        // Paused: every stream of the app, as far as the sound server has said
        for (const entry of apps.values())
            entry.paused = entry.corked === entry.streams.length;
        return sorted([...apps.values()], this._sounding());
    }

    _update() {
        const apps = this._apps();
        const shown = apps.slice(0, MOST_ROWS);
        const keys = new Set(shown.map(app => app.key));
        for (const key of [...this._rows.keys()]) {
            if (!keys.has(key))
                this._dropRow(key);
        }
        shown.forEach((app, i) => {
            const row = this._rows.get(app.key);
            if (row)
                this._setStreams(row, app.streams);
            else
                this._rows.set(app.key, this._row(app));
            this._setPaused(this._rows.get(app.key), app.paused);
            const outer = this._rows.get(app.key).outer;
            if (this._rowBox.get_child_at_index(i) !== outer)
                this._rowBox.set_child_at_index(outer, i);
        });
        this._more.visible = apps.length > MOST_ROWS;
        if (this._more.visible)
            this._more.label = _('%d more in Sound Settings').format(apps.length - MOST_ROWS);
        this.block.visible = apps.length > 0;
        if (!this.block.visible)
            return;
        // The outputs are listed once for the picker and every row
        const outputs = this._outputs() ?? [];
        this._updatePicker(outputs);
        for (const row of this._rows.values())
            this._syncRowOutput(row, outputs);
        // A stream pactl has not been asked about yet: asked once, so that its row says where it plays
        if (this._appOutputs()) {
            this._askedFor ??= new Set();
            const fresh = apps.flatMap(app => app.streams.map(stream => stream.index)).filter(index => !this._askedFor.has(index));
            if (fresh.length > 0) {
                fresh.forEach(index => this._askedFor.add(index));
                this._askSoon();
            }
        }
        const current = this._currentOutput();
        this._footer.visible = Boolean(current);
        if (current)
            this._footer.text = _('Playing through %s.').format(outputName(current));
    }

    _row(app) {
        const box = new St.BoxLayout({style_class: 'amethystora-quick-app', x_expand: true});
        let icon;
        if (app.app) {
            icon = app.app.create_icon_texture(30);
            icon.add_style_class_name('amethystora-quick-app-icon');
        } else {
            icon = new St.Bin({style_class: 'amethystora-quick-app-mark',
                child: new St.Label({text: monogram(app.name), x_align: Clutter.ActorAlign.CENTER,
                    y_align: Clutter.ActorAlign.CENTER})});
        }
        icon.y_align = Clutter.ActorAlign.CENTER;
        const named = new St.BoxLayout({style_class: 'amethystora-quick-app-named'});
        named.add_child(icon);
        box.add_child(named);

        // An app's name is text, never markup (St.Label's default)
        const label = new St.Label({style_class: 'amethystora-quick-app-name', text: app.name,
            y_align: Clutter.ActorAlign.CENTER});
        label.clutter_text.ellipsize = Pango.EllipsizeMode.END;
        let said = null;
        if (this._sounding()) {
            // Under the name, only while it says something; with the key off the row is what it always was
            const words = new St.BoxLayout({orientation: Clutter.Orientation.VERTICAL, y_align: Clutter.ActorAlign.CENTER});
            said = new St.Label({style_class: 'amethystora-quick-app-said', text: _('Paused'), visible: false});
            words.add_child(label);
            words.add_child(said);
            named.add_child(words);
        } else {
            named.add_child(label);
        }

        const slider = new Slider(0);
        slider.add_style_class_name('amethystora-quick-app-slider');
        slider.accessible_name = _('Volume of %s').format(app.name);
        slider.y_align = Clutter.ActorAlign.CENTER;
        box.add_child(slider);

        const muteIcon = new St.Icon({icon_name: 'audio-volume-high-symbolic', icon_size: 16});
        const mute = new St.Button({style_class: 'amethystora-quick-mute', child: muteIcon, can_focus: true,
            y_align: Clutter.ActorAlign.CENTER});
        box.add_child(mute);

        // The row's line, and under it, while its output button is pressed, the outputs
        const outer = new St.BoxLayout({orientation: Clutter.Orientation.VERTICAL, x_expand: true});
        outer.add_child(box);
        const row = {key: app.key, name: app.name, streams: [], outer, box, slider, mute, muteIcon, setting: false, said};
        if (this._appOutputs())
            this._addRowOutput(row);
        const max = () => this._mixer?.get_vol_max_norm() ?? 65536;
        row.sync = () => {
            const [first] = row.streams;
            if (!first)
                return;
            row.setting = true;
            slider.value = Math.min(1, first.volume / max());
            row.setting = false;
            const muted = row.streams.every(stream => stream.is_muted);
            muteIcon.icon_name = muted ? 'audio-volume-muted-symbolic' : 'audio-volume-high-symbolic';
            mute.accessible_name = (muted ? _('Unmute %s') : _('Mute %s')).format(app.name);
            if (muted)
                mute.add_style_pseudo_class('checked');
            else
                mute.remove_style_pseudo_class('checked');
        };
        slider.connect('notify::value', () => {
            if (row.setting)
                return;
            // No amplification for an app: from silence to the sound server's full volume
            const volume = Math.round(slider.value * max());
            for (const stream of row.streams) {
                if (stream.set_volume(volume))
                    stream.push_volume();
            }
        });
        row.toggleMute = () => {
            const muted = row.streams.every(stream => stream.is_muted);
            for (const stream of row.streams)
                stream.change_is_muted(!muted);
        };
        mute.connect('clicked', () => row.toggleMute());
        this._setStreams(row, app.streams);
        this._rowBox.add_child(outer);
        return row;
    }

    _setPaused(row, paused) {
        if (!row.said || row.said.visible === paused)
            return;
        row.said.visible = paused;
        row.box.opacity = paused ? 153 : 255;
    }

    // A row follows the streams of its app now, and no other
    _setStreams(row, streams) {
        const same = streams.length === row.streams.length && streams.every(stream => row.streams.includes(stream));
        if (same)
            return;
        for (const stream of row.streams)
            stream.disconnectObject(row);
        row.streams = streams;
        for (const stream of streams)
            stream.connectObject('notify::volume', row.sync, 'notify::is-muted', row.sync, row);
        row.sync();
    }

    _dropRow(key) {
        const row = this._rows.get(key);
        if (!row)
            return;
        for (const stream of row.streams)
            stream.disconnectObject(row);
        row.outer.destroy();
        this._rows.delete(key);
    }

    // --- Each app its own speaker ----------------------------------------------------------------------------------

    // The output button after the mute button, and the outputs on a line of their own under the row while it is checked
    _addRowOutput(row) {
        const icon = new St.Icon({icon_name: 'audio-speakers-symbolic', icon_size: 16});
        const button = new St.Button({style_class: 'amethystora-quick-mute amethystora-quick-app-output', child: icon,
            can_focus: true, toggle_mode: true, y_align: Clutter.ActorAlign.CENTER, visible: false});
        const choices = new St.BoxLayout({style_class: 'amethystora-quick-outputs amethystora-quick-app-outputs',
            x_expand: true, visible: false});
        row.outer.add_child(choices);
        row.box.add_child(button);
        button.connect('notify::checked', () => {
            choices.visible = button.checked;
        });
        row.output = {button, icon, choices, key: null};
    }

    // The output an app's first stream plays through now, as pactl said: a device of GNOME's list, or null
    _rowDevice(row, outputs) {
        const sink = this._said.get(row.streams[0]?.index)?.sink ?? null;
        if (sink === null)
            return null;
        return outputs.find(device => this._mixer.get_stream_from_device(device)?.index === sink) ?? null;
    }

    _syncRowOutput(row, outputs = this._outputs() ?? []) {
        if (!row.output)
            return;
        const {button, icon, choices} = row.output;
        button.visible = outputs.length >= 2;
        if (!button.visible) {
            button.checked = false;
            return;
        }
        const device = this._rowDevice(row, outputs);
        const key = JSON.stringify([outputs.map(each => [each.get_id(), outputName(each)]), device?.get_id() ?? null]);
        if (key === row.output.key)
            return;
        row.output.key = key;
        // The device's icon in its symbolic form, as the rest of quick settings draws them; a speaker when it has none
        const names = device?.get_gicon?.()?.get_names?.() ?? [];
        icon.gicon = new Gio.ThemedIcon({names: [...names.map(name => name.endsWith('-symbolic') ? name : `${name}-symbolic`),
            'audio-speakers-symbolic']});
        button.accessible_name = device
            ? _('Output of %s: %s').format(row.name, outputName(device))
            : _('Output of %s').format(row.name);
        choices.destroy_all_children();
        const labels = outputLabels(outputs.map(outputName));
        for (const [i, each] of outputs.entries()) {
            const choice = new St.Button({style_class: 'amethystora-quick-output', label: labels[i],
                accessible_name: outputName(each), can_focus: true});
            choice.get_child()?.clutter_text?.set({ellipsize: Pango.EllipsizeMode.END});
            if (each === device)
                choice.add_style_pseudo_class('checked');
            const id = each.get_id();
            choice.connect('clicked', () => this._sendApp(row, id));
            choices.add_child(choice);
        }
        // Lets go of the app's own output: it follows the system's again
        const free = new St.Button({style_class: 'amethystora-quick-output', label: _('Default'),
            accessible_name: _('%s follows the system\'s output').format(row.name), can_focus: true});
        free.connect('clicked', () => this._freeApp(row));
        choices.add_child(free);
    }

    _run(argv) {
        return new Promise(resolve => {
            try {
                const process = Gio.Subprocess.new(argv, Gio.SubprocessFlags.STDOUT_SILENCE | Gio.SubprocessFlags.STDERR_SILENCE);
                process.wait_async(null, (p, result) => {
                    try {
                        resolve(p.wait_finish(result) && p.get_successful());
                    } catch {
                        resolve(false);
                    }
                });
            } catch (e) {
                console.debug(`Amethystora UI: ${argv[0]} did not start: ${e.message}`);
                resolve(false);
            }
        });
    }

    // Each stream of the app to that output; the sound server's stream restore remembers it for the app
    async _sendApp(row, id) {
        const device = this._mixer?.lookup_output_id(id);
        // By the output's number: pactl is never given a name, which it could read as an option or as a number
        const sink = device ? this._mixer.get_stream_from_device(device)?.index : null;
        if (!Number.isInteger(sink) || sink < 0)
            return false;
        const done = await Promise.all(row.streams.map(stream =>
            this._run(['/usr/bin/pactl', 'move-sink-input', String(stream.index), String(sink)])));
        // The row may have gone meanwhile (the app stopped, the menu closed)
        if (row.output && [...(this._rows?.values() ?? [])].includes(row))
            row.output.button.checked = false;
        this._askSoon(0);
        return done.every(Boolean);
    }

    // The app's own output let go of: its streams follow the system's output again
    async _freeApp(row) {
        const nodes = row.streams.map(stream => this._said.get(stream.index)?.node).filter(node => node !== null && node !== undefined);
        // Pressed before pactl has said what the streams are (a moment after the menu opens): ask now, and keep the choices
        // open, so that the second press does what this one could not
        if (nodes.length === 0 && !row.streams.some(stream => this._said.has(stream.index))) {
            this._askSoon(0);
            return false;
        }
        const done = await Promise.all(nodes.flatMap(node => ['target.object', 'target.node'].map(key =>
            this._run([PW_METADATA, '-d', String(node), key]))));
        if (row.output && [...(this._rows?.values() ?? [])].includes(row))
            row.output.button.checked = false;
        this._askSoon(0);
        return nodes.length > 0 && done.some(Boolean);
    }

    // GNOME's own outputs, as its volume slider lists them, and the one sound goes to now
    _outputs() {
        const items = this._output?._deviceItems;
        if (!(items instanceof Map) || !this._mixer)
            return null;
        const outputs = [];
        for (const id of items.keys()) {
            const device = this._mixer.lookup_output_id(id);
            const stream = device ? this._mixer.get_stream_from_device(device) : null;
            if (device && !stream?.get_name()?.startsWith('amethystora-preset-'))
                outputs.push(device);
        }
        return outputs;
    }

    _currentOutput() {
        const sink = this._mixer?.get_default_sink();
        return sink ? this._mixer.lookup_device_from_stream(sink) : null;
    }

    // The buttons are made again only when the outputs or the one in use changed
    _updatePicker(outputs = this._outputs() ?? []) {
        const currentId = this._currentOutput()?.get_id();
        const pickerKey = JSON.stringify([outputs.map(device => [device.get_id(), outputName(device)]), currentId]);
        if (pickerKey === this._pickerKey)
            return;
        this._pickerKey = pickerKey;
        this._pickerBin.set_child(null);
        if (outputs.length < 2)
            return;
        let shown = outputs;
        if (outputs.length > MOST_SEGMENTS) {
            shown = outputs.slice(0, MOST_SEGMENTS - 1);
            const active = outputs.find(device => device.get_id() === currentId);
            if (active && !shown.includes(active))
                shown[shown.length - 1] = active;
        }
        const box = new St.BoxLayout({style_class: 'amethystora-quick-outputs', y_align: Clutter.ActorAlign.CENTER});
        const labels = outputLabels(shown.map(outputName));
        for (const [i, device] of shown.entries()) {
            const button = new St.Button({style_class: 'amethystora-quick-output', label: labels[i],
                accessible_name: outputName(device), can_focus: true});
            button.get_child()?.clutter_text?.set({ellipsize: Pango.EllipsizeMode.END});
            if (device.get_id() === currentId)
                button.add_style_pseudo_class('checked');
            const id = device.get_id();
            button.connect('clicked', () => this._pick(id));
            box.add_child(button);
        }
        if (outputs.length > MOST_SEGMENTS) {
            const more = new St.Button({style_class: 'amethystora-quick-output', label: _('More…'), can_focus: true});
            more.connect('clicked', () => this._output?.menu?.open());
            box.add_child(more);
        }
        this._pickerBin.set_child(box);
    }

    // As GNOME's own output menu does
    _pick(id) {
        const device = this._mixer?.lookup_output_id(id);
        if (device)
            this._mixer.change_output(device);
    }

    // --- For the tests: rows and outputs by the names they show ---------------------------------------------------

    _rowNamed(name) {
        return [...this._rows.values()].find(row => row.name === name) ?? null;
    }

    rows() {
        return [...this._rows.values()].map(row => row.name);
    }

    // The rows as they are shown, in order: {name, paused}
    shownRows() {
        return [...this._rows.values()]
            .sort((a, b) => this._rowBox.get_children().indexOf(a.outer) - this._rowBox.get_children().indexOf(b.outer))
            .map(row => ({name: row.name, paused: !!row.said?.visible}));
    }

    setRowVolume(name, fraction) {
        const row = this._rowNamed(name);
        if (!row)
            return false;
        row.slider.value = Math.max(0, Math.min(1, fraction));
        return true;
    }

    mute(name) {
        const row = this._rowNamed(name);
        row?.toggleMute();
        return Boolean(row);
    }

    outputs() {
        return (this._outputs() ?? []).map(outputName);
    }

    pickOutput(name) {
        const device = (this._outputs() ?? []).find(each => outputName(each) === name);
        if (device)
            this._pick(device.get_id());
        return Boolean(device);
    }

    // The output an app's row says it plays through, and sending it elsewhere, by the names they show
    appOutput(name) {
        const row = this._rowNamed(name);
        if (!row?.output)
            return null;
        const device = this._rowDevice(row, this._outputs() ?? []);
        return {button: row.output.button.visible, output: device ? outputName(device) : null,
            choices: row.output.choices.get_children().map(choice => choice.accessible_name)};
    }

    sendApp(name, output) {
        const row = this._rowNamed(name);
        const device = (this._outputs() ?? []).find(each => outputName(each) === output);
        return row && device ? this._sendApp(row, device.get_id()) : Promise.resolve(false);
    }

    footer() {
        return this._footer.visible ? this._footer.text : '';
    }

    destroy() {
        this.closed();
        this.block.destroy();
    }
}
