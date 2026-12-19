// Hello, anything you plug in (R8-18, the key plugged of the pill schema, on): the first time a drawing tablet, a game controller or
// a camera is plugged in, one card says so and offers the one setting it needs: a tablet, which screen it draws on (when there is
// more than one) and the pen's buttons (GNOME's own settings for them); a controller, its battery and a test of its buttons; a
// camera, a mirror (the one a call's card offers). It extends Hello, headphones (hello.js), which is a glance; this is a card that
// stays until it is closed, for a device that has not been seen before.
//
// udev wakes it (GUdev on signals, nothing on a timer): a device that was added is looked at once its nodes have settled, and
// nothing runs between plugs. Which devices were seen is a count of each kind and its maker's numbers (vendor and product, never a
// name or a serial) in lib/tally.js, the shared counter. Nothing is said during a call, a recording, Focus or quiet hours (what
// the pill's glances follow), and a device that is pulled out takes its card with it. The card shows for thirty seconds.
//
// The controller's test reads the buttons of the controllers (libmanette) only while its card shows the test, and shows the last
// one pressed and nothing else: nothing is written or logged. The mirror runs only after its button, as a call's does.

import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Pango from 'gi://Pango';
import St from 'gi://St';
import UPower from 'gi://UPowerGlib';
import System from 'system';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {Callers} from '../lib/caller.js';
import {tally} from '../lib/tally.js';
import {reading} from '../power/devices.js';
import {Capture} from './capture.js';
import {MIRROR, endMirror} from './meeting.js';
import {COUNT_TYPES, SETTLE_MS, arrival, outputOf, sameDevice, tabletPath, wanted} from './pluggedlogic.js';

const TABLET_SCHEMA = 'org.gnome.desktop.peripherals.tablet';
const UPOWER = 'org.freedesktop.UPower';
const UPOWER_PATH = '/org/freedesktop/UPower';
const BUS_TIMEOUT = 2000;
const SHOW_MS = 30000;
const EDGE = 16;
// The properties of a udev device that are looked at, and only these
const PATH = '/org/amethystora/UI/Plugged';
const XML = `
<node>
  <interface name="org.amethystora.UI.Plugged">
    <method name="Forget"/>
  </interface>
</node>`;
const PROPERTIES = ['SUBSYSTEM', 'DEVNAME', 'ID_VENDOR_ID', 'ID_MODEL_ID', 'ID_MODEL', 'ID_MODEL_FROM_DATABASE', 'ID_INPUT_TABLET',
    'ID_INPUT_TABLET_PAD', 'ID_INPUT_JOYSTICK', 'ID_INPUT_ACCELEROMETER', 'ID_V4L_CAPABILITIES'];
const ICONS = {tablet: 'input-tablet-symbolic', controller: 'input-gaming-symbolic', camera: 'camera-web-symbolic'};
// At most this many cards at once
const MOST = 3;

Gio._promisify(Gio.DBusConnection.prototype, 'call', 'call_finish');

export class Plugged {
    // quiet: whether nothing may be said now
    constructor({quiet}) {
        this._quiet = quiet;
        this._cards = new Map();
    }

    enable() {
        this._cancellable = new Gio.Cancellable();
        this._counts = tally('plugged');
        this._pending = new Map();
        this._reserved = 0;
        this._stopped = false;
        // `ame desktop pill plugged forget`: the counts of what was plugged in are forgotten, by the shell that holds them (the file alone
        // would be written over again by the counter)
        this._callers = new Callers(16);
        this._dbus = Gio.DBusExportedObject.wrapJSObject(XML, {
            // For the person's own programs only: a sandboxed app that reaches the shell's connection is told no
            ForgetAsync: (params, invocation) => this._called(invocation),
        });
        this._dbus.export(Gio.DBus.session, PATH);
        this._listen().catch(e => console.warn(`Amethystora UI: a device being plugged in cannot be heard: ${e.message}`));
    }

    disable() {
        this._stopped = true;
        this._dbus?.unexport();
        this._dbus = null;
        this._callers = null;
        this._cancellable?.cancel();
        this._cancellable = null;
        this._client?.disconnectObject(this);
        this._client = null;
        if (this._settle)
            GLib.source_remove(this._settle);
        this._settle = 0;
        this._pending = null;
        if (this._gone)
            GLib.source_remove(this._gone);
        this._gone = 0;
        this._stopped = true;
        for (const card of [...this._cards.values()])
            card.close();
        this._cards.clear();
        this._layer?.destroy();
        this._layer = null;
        this._counts?.stop();
        this._counts = null;
    }

    async _listen() {
        let GUdev;
        try {
            ({default: GUdev} = await import('gi://GUdev'));
        } catch (e) {
            console.warn(`Amethystora UI: udev cannot be heard, so a device plugged in is not welcomed: ${e.message}`);
            return;
        }
        if (this._stopped)
            return;
        this._client = new GUdev.Client({subsystems: ['input', 'video4linux']});
        this._client.connectObject('uevent', (client, action, device) => this._uevent(action, device), this);
    }

    async _called(invocation) {
        let refused;
        try {
            refused = await this._callers?.refused(invocation.get_sender(), this._cancellable);
        } catch {
            refused = true;
        }
        if (refused || this._stopped) {
            invocation.return_dbus_error('org.freedesktop.DBus.Error.AccessDenied', 'Not for an app in a sandbox');
            return;
        }
        this._forget();
        invocation.return_value(new GLib.Variant('()', []));
    }

    // The counts of the three kinds are gone, now and in the file
    _forget() {
        for (const type of Object.values(COUNT_TYPES))
            this._counts?.forget(type);
        this._counts?.stop();
    }

    _uevent(action, device) {
        const props = {};
        for (const key of PROPERTIES)
            props[key] = device.get_property(key) ?? '';
        // An input device's own numbers, name and address (its parent's), for what udev gives no USB numbers: a Bluetooth pad
        const parent = props.SUBSYSTEM === 'input' ? device.get_parent() : null;
        if (parent) {
            props.PARENT_PRODUCT = parent.get_property('PRODUCT') ?? '';
            props.PARENT_NAME = parent.get_property('NAME') ?? '';
            props.PARENT_UNIQ = parent.get_property('UNIQ') ?? '';
        }
        const found = arrival(props);
        if (!found)
            return;
        const key = `${found.kind}:${found.id}`;
        if (action === 'remove') {
            // A device that is gone before its card was made gets none
            this._pending?.delete(key);
            this._cards.get(key)?.close();
            return;
        }
        if (action !== 'add' || !this._pending)
            return;
        this._pending.set(key, found);
        // The nodes of one device come one after another: one arrival once they have
        if (this._settle)
            GLib.source_remove(this._settle);
        this._settle = GLib.timeout_add(GLib.PRIORITY_DEFAULT, SETTLE_MS, () => {
            this._settle = 0;
            const all = [...this._pending.values()].slice(0, MOST);
            this._pending.clear();
            for (const one of all)
                this._offer(one).catch(e => console.warn(`Amethystora UI: a device's card did not open: ${e.message}`));
            return GLib.SOURCE_REMOVE;
        });
    }

    // A card for a device that was not seen before, unless it may not be said now (then it is not counted either: the next plug is
    // the first one it is told of)
    async _offer(found) {
        // The room is counted before anything is waited for: devices that settle together must not each find the room free
        if (this._stopped || this._quiet() || this._cards.size + this._reserved >= MOST)
            return;
        this._reserved++;
        try {
            await this._counts.ready();
            if (this._stopped)
                return;
            const type = COUNT_TYPES[found.kind];
            if (!wanted(found, this._counts.get(type, found.id), new Set(this._cards.keys())))
                return;
            this._counts.add(type, found.id);
            this._show(found);
        } finally {
            this._reserved--;
        }
    }

    _show(found) {
        if (!this._layer) {
            this._layer = new St.BoxLayout({style_class: 'amethystora-plugged-layer', orientation: Clutter.Orientation.VERTICAL,
                reactive: false, name: 'amethystoraPlugged'});
            Main.layoutManager.addTopChrome(this._layer);
        }
        const card = new PluggedCard(found, () => this._closed(found));
        this._cards.set(`${found.kind}:${found.id}`, card);
        this._layer.add_child(card.actor);
        this._place();
    }

    _closed(found) {
        this._cards.delete(`${found.kind}:${found.id}`);
        // The last card's layer goes after the card that is being destroyed has (a parent is not destroyed from inside its child's
        // destroy: Clutter refuses)
        if (this._cards.size === 0 && !this._gone && !this._stopped) {
            this._gone = GLib.idle_add(GLib.PRIORITY_DEFAULT_IDLE, () => {
                this._gone = 0;
                if (this._cards.size === 0 && this._layer) {
                    this._layer.destroy();
                    this._layer = null;
                }
                return GLib.SOURCE_REMOVE;
            });
        }
    }

    // At the right, under the top bar, as the board has it
    _place() {
        if (!this._layer)
            return;
        const monitor = Main.layoutManager.primaryMonitor;
        const [width] = this._layer.get_preferred_width(-1);
        const rtl = Clutter.get_default_text_direction() === Clutter.TextDirection.RTL;
        this._layer.set_position(rtl ? monitor.x + EDGE : monitor.x + monitor.width - width - EDGE, monitor.y + Main.panel.height + EDGE);
    }

    // For the harness: as if this device was plugged in now
    arriveForTest(found) {
        this._show(found);
        return this._cards.get(`${found.kind}:${found.id}`) ?? null;
    }

    get cards() {
        return [...this._cards.values()];
    }
}

// One card: the device's name and the one thing it needs, and Done
export class PluggedCard {
    constructor(found, closed) {
        this._found = found;
        this._closed = closed;
        this.kind = found.kind;
        this.actor = new St.BoxLayout({style_class: 'amethystora-plugged-card', orientation: Clutter.Orientation.VERTICAL,
            reactive: true});
        this.actor.connect('destroy', () => this._cleanup());
        const head = new St.BoxLayout({style_class: 'amethystora-plugged-head'});
        head.add_child(new St.Icon({icon_name: ICONS[found.kind], icon_size: 18, y_align: Clutter.ActorAlign.CENTER}));
        const subject = found.name || {tablet: _('Drawing tablet'), controller: _('Game controller'), camera: _('Camera')}[found.kind];
        const title = new St.Label({style_class: 'amethystora-plugged-title', y_align: Clutter.ActorAlign.CENTER, x_expand: true,
            text: _('%s connected').format(subject)});
        title.clutter_text.ellipsize = Pango.EllipsizeMode.END;
        head.add_child(title);
        this.actor.add_child(head);
        this._body = new St.BoxLayout({style_class: 'amethystora-plugged-body', orientation: Clutter.Orientation.VERTICAL});
        this.actor.add_child(this._body);
        this._cancellable = new Gio.Cancellable();
        ({tablet: () => this._tablet(), controller: () => this._controller(), camera: () => this._camera()})[found.kind]();
        const done = this._button(_('Done'), () => this.close());
        done.add_style_class_name('amethystora-plugged-done');
        this.actor.add_child(done);
        this._timer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, SHOW_MS, () => {
            this._timer = 0;
            this.close();
            return GLib.SOURCE_REMOVE;
        });
    }

    _line(text) {
        const label = new St.Label({style_class: 'amethystora-plugged-text', text});
        label.clutter_text.line_wrap = true;
        this._body.add_child(label);
        return label;
    }

    _button(text, action) {
        const button = new St.Button({style_class: 'amethystora-plugged-button', label: text, can_focus: true, x_align: Clutter.ActorAlign.START});
        button.connect('clicked', action);
        return button;
    }

    // --- A drawing tablet: which screen, and the pen's buttons ---------------------------------------------------------

    _tablet() {
        const manager = global.backend.get_monitor_manager();
        const screens = manager.get_monitors().filter(m => !m.is_virtual()).map(m => ({
            name: m.get_display_name() || m.get_connector(),
            output: outputOf({vendor: m.get_vendor() ?? '', product: m.get_product() ?? '', serial: m.get_serial() ?? ''}),
        })).filter(screen => screen.output !== null);
        const path = tabletPath(this._found.id);
        if (screens.length > 1 && path) {
            this._line(_('Draws on'));
            for (const screen of screens)
                this._body.add_child(this._button(screen.name, () => this._drawOn(path, screen)));
        } else {
            this._line(_('It draws on your screen.'));
        }
        this._line(_('The pen\'s buttons are set in Settings.'));
        this._body.add_child(this._button(_('Pen buttons…'), () => {
            this._launch(['gnome-control-center', 'wacom']);
            this.close();
        }));
    }

    // The tablet draws on one screen: GNOME's own setting for that tablet, the screen's maker, product and serial
    _drawOn(path, screen) {
        try {
            const settings = new Gio.Settings({schema_id: TABLET_SCHEMA, path});
            settings.set_strv('output', screen.output);
            settings.run_dispose();
        } catch (e) {
            console.warn(`Amethystora UI: the tablet's screen was not set: ${e.message}`);
        }
        this.close();
    }

    // --- A game controller: its battery, and a test ----------------------------------------------------------------------

    _controller() {
        this._battery = this._line(_('Looking at its battery…'));
        this._look().catch(() => {});
        this._testLine = null;
        this._testButton = this._button(_('Test the buttons'), () => this._test());
        this._body.add_child(this._testButton);
    }

    // The first game controller UPower says has a battery
    async _look() {
        const bus = Gio.DBus.system;
        const [devices] = (await bus.call(UPOWER, UPOWER_PATH, UPOWER, 'EnumerateDevices', null, new GLib.VariantType('(ao)'),
            Gio.DBusCallFlags.NO_AUTO_START, BUS_TIMEOUT, this._cancellable)).deepUnpack();
        let found = null;
        for (const path of devices.slice(0, 40)) {
            try {
                const [props] = (await bus.call(UPOWER, path, 'org.freedesktop.DBus.Properties', 'GetAll',
                    new GLib.Variant('(s)', [`${UPOWER}.Device`]), new GLib.VariantType('(a{sv})'), Gio.DBusCallFlags.NO_AUTO_START,
                    BUS_TIMEOUT, this._cancellable)).recursiveUnpack();
                const r = reading(path, props);
                // This controller's own battery, and no other's: matched by its name or its address
                if (r?.kind === UPower.DeviceKind.GAMING_INPUT &&
                    sameDevice(this._found, {model: props.Model, serial: props.Serial, nativePath: props.NativePath})) {
                    found = r;
                    break;
                }
            } catch (e) {
                if (e.matches?.(Gio.IOErrorEnum, Gio.IOErrorEnum.CANCELLED))
                    return;
            }
        }
        if (!this._battery)
            return;
        this._battery.text = found ? _('Battery %d%%').format(Math.round(found.percent)) : _('Its battery is not known.');
    }

    // Press a button: the last one pressed shows here, for as long as this card does
    async _test() {
        if (this._monitor)
            return;
        let Manette;
        try {
            ({default: Manette} = await import('gi://Manette'));
        } catch {
            this._line(_('The buttons cannot be tested here.'));
            return;
        }
        if (!this._cancellable)
            return;
        this._monitor = new Manette.Monitor();
        this._testLine = this._line(_('Press a button.'));
        const listen = device => {
            device.connectObject('button-press-event', (d, event) => {
                const [ok, button] = event.get_button();
                if (ok && this._testLine)
                    this._testLine.text = _('Button %d').format(button);
            }, this);
            this._devices.push(device);
        };
        this._devices = [];
        const iterator = this._monitor.iterate();
        for (let next = iterator.next(); next[0]; next = iterator.next())
            listen(next[1]);
        this._monitor.connectObject('device-connected', (m, device) => listen(device), this);
        this._testButton.visible = false;
    }

    // --- A camera: the mirror a call's card offers ---------------------------------------------------------------------

    _camera() {
        this._line(_('A look at yourself, before a call.'));
        const capture = new Capture();
        const unlisten = capture.listen(() => {});
        const shared = capture.active;
        unlisten();
        if (shared) {
            this._line(_('It is not offered while the screen is shared.'));
            return;
        }
        this._body.add_child(this._button(_('Mirror'), () => this._mirror()));
    }

    _mirror() {
        if (this._process)
            return;
        try {
            this._process = Gio.Subprocess.new(MIRROR, Gio.SubprocessFlags.NONE);
        } catch (e) {
            console.warn(`Amethystora UI: the mirror did not start: ${e.message}`);
            return;
        }
        const process = this._process;
        // The card stays while the mirror does
        if (this._timer)
            GLib.source_remove(this._timer);
        this._timer = 0;
        process.wait_async(null, () => {
            if (this._process === process) {
                this._process = null;
                this.close();
            }
        });
    }

    // --- Away ----------------------------------------------------------------------------------------------------------

    _launch(argv) {
        try {
            Gio.Subprocess.new(argv, Gio.SubprocessFlags.STDOUT_SILENCE | Gio.SubprocessFlags.STDERR_SILENCE);
        } catch (e) {
            console.warn(`Amethystora UI: ${argv[0]} did not start: ${e.message}`);
        }
    }

    close() {
        if (this._gone)
            return;
        this._gone = true;
        this.actor.destroy();
    }

    _cleanup() {
        this._gone = true;
        if (this._timer)
            GLib.source_remove(this._timer);
        this._timer = 0;
        this._cancellable?.cancel();
        this._cancellable = null;
        for (const device of this._devices ?? [])
            device.disconnectObject(this);
        this._devices = null;
        this._monitor?.disconnectObject(this);
        this._testLine = this._battery = null;
        // The controllers' reading is let go: libmanette has no call to stop a monitor, so what holds its devices is dropped and the
        // collector is asked once, now, rather than left to run whenever (the pads' events would wake the shell until it did)
        const tested = !!this._monitor;
        this._monitor = null;
        if (tested)
            System.gc();
        const process = this._process;
        this._process = null;
        // The mirror goes with its card: its camera is put down, and ended if it does not
        if (process)
            endMirror(process);
        this._closed?.();
    }
}
