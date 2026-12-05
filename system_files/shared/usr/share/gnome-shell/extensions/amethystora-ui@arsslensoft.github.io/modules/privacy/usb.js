// A USB device plugged in while USB protection blocks every new one (ame security usb on): a notification asks
// whether to allow it, says what the device claims to be (a stick that also says it is a keyboard can type by
// itself), and Allow asks for an administrator's password and lets it through, now and after a restart. Keep blocked
// changes nothing. Security lists every device (Settings, Devices), to block one again or forget it; the notification
// opens it.
//
// udev says when a USB device comes or goes (GUdev, on signals, nothing on a timer). Only then, and only while the
// protection is `on` (systemd's unit states, as the shield reads them), is /usr/libexec/amethystora-usb asked through
// pkexec which devices are blocked: the person at the machine is let through without a password, since it tells them
// no more than their own /sys (org.amethystora.usb.policy). In `locked` mode GNOME's own plugin speaks, and in `off`
// nothing is blocked. A screen lock stops the extension: what was asked about and the notices are kept at module scope,
// so that unlocking asks about what was plugged in meanwhile, once, and does not ask again about what is waiting
// unread. A device pulled out takes its notice with it.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

import {gettext as _, ngettext} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as MessageTray from 'resource:///org/gnome/shell/ui/messageTray.js';
import * as Util from 'resource:///org/gnome/shell/misc/util.js';

import {plain} from '../pill/text.js';
import * as Readings from './readings.js';

Gio._promisify(Gio.Subprocess.prototype, 'communicate_utf8_async');

const HELPER = '/usr/libexec/amethystora-usb';
const PKEXEC = '/usr/bin/pkexec';
const SECURITY = '/usr/bin/amethystora-security';
// udev's add comes before USBGuard has applied its policy: the devices are read this long after the last one
const SETTLE_MS = 1500;
// More at once than this (a dock) is one notice that opens Security
const MOST_ASKED = 3;
const HASH = /^[A-Za-z0-9+/]{20,86}={0,2}$/;
const NUMBER = /^[0-9]{1,9}$/;

// What outlives a lock: the devices asked about (USBGuard's number and hash, which a device plugged in again changes),
// the notices waiting, by the port the device is on, and their source
const asked = new Set();
const waiting = new Map();
let source = null;

// What a device says it is, in words: a list the notice reads after "It says it is"
function kindWords(kinds) {
    const words = {
        keyboard: _('a keyboard'),
        mouse: _('a mouse'),
        input: _('an input device'),
        storage: _('a USB stick or disk'),
        audio: _('a sound device'),
        camera: _('a camera'),
        printer: _('a printer'),
        hub: _('a hub'),
        smartcard: _('a smart card reader'),
        wireless: _('a wireless adapter'),
        communications: _('a modem or network adapter'),
        other: _('a device of its maker\'s own kind'),
    };
    return kinds.map(kind => words[kind]).filter(Boolean);
}

// Whether it can type: a keyboard, or any input device (a keyboard need not say it is one)
function types(kinds) {
    return kinds.includes('keyboard') || kinds.includes('input');
}

export function deviceName(device) {
    const name = plain(device?.name ?? '', 48);
    if (name)
        return name;
    return device?.vendor && device?.product ? `${device.vendor}:${device.product}` : _('A USB device');
}

// The notice's sentences: what it is, then how careful to be
export function deviceBody(device) {
    const kinds = Array.isArray(device?.kinds) ? device.kinds.filter(kind => typeof kind === 'string') : [];
    const said = kindWords(kinds);
    const lines = [_('It is blocked until you allow it.')];
    if (said.length > 0)
        // Translators: %s is a list of what a USB device says it is, such as "a keyboard, a USB stick or disk"
        lines.push(_('It says it is %s.').format(said.join(', ')));
    if (types(kinds) && kinds.some(kind => !['keyboard', 'mouse', 'input', 'hub'].includes(kind)))
        lines.push(_('A device that is a keyboard and something else can type by itself. Allow it only if you expected that.'));
    else if (types(kinds))
        lines.push(_('A keyboard can type on this computer. Allow it only if you plugged it in yourself.'));
    else
        lines.push(_('Allow it only if you plugged it in yourself.'));
    return lines.join('\n');
}

function openSecurity() {
    try {
        Util.spawn([SECURITY, 'settings/devices']);
    } catch (e) {
        console.warn(`Amethystora UI: Security did not open: ${e.message}`);
    }
}

// The notices belong to the shell, not to the extension, so that a lock does not take them away unread
function notify(title, body, actions, {port = null, urgent = false} = {}) {
    if (!source) {
        source = new MessageTray.Source({title: _('USB devices'), iconName: 'media-removable-symbolic'});
        source.connect('destroy', () => {
            source = null;
            waiting.clear();
        });
        Main.messageTray.add(source);
    }
    const notification = new MessageTray.Notification({
        source,
        title,
        body,
        isTransient: false,
        urgency: urgent ? MessageTray.Urgency.HIGH : MessageTray.Urgency.NORMAL,
    });
    for (const [label, callback] of actions)
        notification.addAction(label, callback);
    notification.connect('activated', () => openSecurity());
    if (port) {
        waiting.get(port)?.destroy();
        waiting.set(port, notification);
        notification.connect('destroy', () => {
            if (waiting.get(port) === notification)
                waiting.delete(port);
        });
    }
    source.addNotification(notification);
    return notification;
}

// Through pkexec: `list` goes without a password for the person at the machine, a change asks for an administrator's
async function helper(args) {
    const process = Gio.Subprocess.new([PKEXEC, HELPER, ...args], Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_PIPE);
    const [stdout, stderr] = await process.communicate_utf8_async(null, null);
    return {code: process.get_exit_status(), stdout: stdout ?? '', stderr: stderr ?? ''};
}

// Allow asks for the password (pkexec), and says how it went; a password not given changes nothing and says nothing
async function allow(device) {
    const name = deviceName(device);
    const done = await helper(['allow', device.id, device.hash]);
    if (done.code === 0) {
        notify(_('%s is allowed').format(name),
            _('It works now and after a restart. If you change your mind, block it again in Security.'),
            [[_('Open Security'), () => openSecurity()]]);
    } else if (done.code !== 126 && done.code !== 127) {
        const said = plain(done.stderr.trim().split('\n').pop() ?? '', 160);
        notify(_('%s was not allowed').format(name), said || _('USB protection did not say why.'),
            [[_('Open Security'), () => openSecurity()]]);
    }
}

export class UsbQuestion {
    constructor(ext) {
        this._ext = ext;
    }

    async start() {
        this._stopped = false;
        this._last = null;
        let GUdev;
        try {
            ({default: GUdev} = await import('gi://GUdev'));
        } catch (e) {
            console.warn(`Amethystora UI: udev cannot be heard, so plugged-in USB devices are not asked about: ${e.message}`);
            return;
        }
        if (this._stopped)
            return;
        this._client = new GUdev.Client({subsystems: ['usb/usb_device']});
        this._client.connectObject('uevent', (client, action, device) => this._uevent(action, device), this);
        // What was plugged in while the screen was locked, or before this session
        this._later();
    }

    stop() {
        this._stopped = true;
        this._client?.disconnectObject(this);
        this._client = null;
        if (this._settle)
            GLib.source_remove(this._settle);
        this._settle = 0;
    }

    _uevent(action, device) {
        if (action === 'remove') {
            waiting.get(device.get_name())?.destroy();
            return;
        }
        if (action === 'add')
            this._later();
    }

    _later() {
        if (this._settle)
            GLib.source_remove(this._settle);
        this._settle = GLib.timeout_add(GLib.PRIORITY_DEFAULT, SETTLE_MS, () => {
            this._settle = 0;
            this.look().catch(e => console.warn(`Amethystora UI: the USB devices could not be read: ${e.message}`));
            return GLib.SOURCE_REMOVE;
        });
    }

    // The devices blocked and not yet asked about, each asked about once
    async look() {
        if (await Readings.usb(null) !== 'on' || this._stopped)
            return [];
        const done = await helper(['list']);
        if (this._stopped || done.code !== 0)
            return [];
        let listed;
        try {
            listed = JSON.parse(done.stdout);
        } catch {
            return [];
        }
        if (listed?.mode !== 'on' || !Array.isArray(listed.devices))
            return [];
        const fresh = listed.devices.filter(device => device?.plugged && device.target === 'block' && !device.root_hub &&
            NUMBER.test(device.id ?? '') && HASH.test(device.hash ?? '') && !asked.has(`${device.id}:${device.hash}`));
        for (const device of fresh)
            asked.add(`${device.id}:${device.hash}`);
        this._ask(fresh);
        return fresh;
    }

    _ask(devices) {
        if (devices.length === 0)
            return;
        if (devices.length > MOST_ASKED) {
            this._last = {count: devices.length};
            notify(ngettext('%d USB device is waiting', '%d USB devices are waiting', devices.length).format(devices.length),
                _('They are blocked until you allow them. Allow only what you plugged in yourself.'),
                [[_('Open Security'), () => openSecurity()]], {urgent: true});
            return;
        }
        for (const device of devices) {
            const name = deviceName(device);
            this._last = {name, port: device.port ?? ''};
            notify(_('Allow %s?').format(name), deviceBody(device), [
                [_('Keep blocked'), () => {}],
                [_('Allow…'), () => allow(device).catch(e => console.warn(`Amethystora UI: a USB device was not allowed: ${e.message}`))],
            ], {port: device.port || null, urgent: true});
        }
    }

    // --- For the VM suite ---------------------------------------------------------------------------------------------

    state() {
        return {listening: !!this._client, asked: asked.size, waiting: waiting.size, last: this._last};
    }
}
