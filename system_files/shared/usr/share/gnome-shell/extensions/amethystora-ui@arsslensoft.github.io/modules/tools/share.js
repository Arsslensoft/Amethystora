// Share, one sheet (R9-05, the key share-sheet of the tools schema). One entry for every way of sending that the image has:
// Files' Scripts menu (Share…), the Share program (`amethystora-share`, also "Open with" for a Flatpak app), the screenshot's
// card and a recording's notice, and the clipboard's menu all open the same sheet on the same D-Bus method of the shell,
// org.amethystora.UI.Share on /org/amethystora/UI/Share. There is no share portal in the image, so an app that "asks the
// desktop to share" has nothing to call: it is offered the desktop file instead.
//
// The sheet adds no way of sending of its own. Each way is what already exists: the phone link's window, GNOME Network
// Displays, the mail application (xdg-email), Send to anyone's terminal, the QR code, the clipboard, and the file chooser portal
// to save a copy. Nothing is sent by the sheet itself: every way is a click, and Send to anyone asks again in its own terminal.
//
// Nothing runs while the key is off: the method is not exported. While it is on and no sheet is open, nothing runs either: no
// timer, no watch. What is shared (names, a link, a note) lives in the open sheet and is never logged or written.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Shell from 'gi://Shell';
import St from 'gi://St';

import {gettext as _, ngettext} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {ShareSheet} from './sharesheet.js';
import {classify, classifyText, command, copiedFiles, fitsQr, ways} from './shareways.js';

Gio._promisify(Gio.File.prototype, 'query_info_async');
Gio._promisify(Gio.File.prototype, 'copy_async', 'copy_finish');
Gio._promisify(Gio.DBusConnection.prototype, 'call', 'call_finish');

const PATH = '/org/amethystora/UI/Share';
const XML = `
<node>
  <interface name="org.amethystora.UI.Share">
    <method name="Show"><arg type="as" direction="in" name="items"/></method>
    <method name="ShowText"><arg type="s" direction="in" name="text"/></method>
  </interface>
</node>`;
const QUICK = 'org.gnome.shell.extensions.amethystora-ui.quick';
const NETWORK_DISPLAYS = 'org.gnome.NetworkDisplays.desktop';
const QRENCODE = '/usr/bin/qrencode';
const PHONE = '/usr/bin/amethystora-phone';
const TERMINAL = '/usr/libexec/amethystora-in-terminal';
const AME = '/usr/bin/ame';
const PORTAL = 'org.freedesktop.portal.Desktop';
const PORTAL_PATH = '/org/freedesktop/portal/desktop';
const SEND_ANYONE_SETUP = GLib.build_filenamev([GLib.get_user_config_dir(), 'amethystora', 'send-anyone']);
const ENCODER = new TextEncoder();

// Whether a file is there, without waiting for the disk
async function exists(path) {
    try {
        await Gio.File.new_for_path(path).query_info_async('standard::type', Gio.FileQueryInfoFlags.NONE, GLib.PRIORITY_DEFAULT, null);
        return true;
    } catch {
        return false;
    }
}

// Which of the files are regular files now (a folder, a device and a name that is gone cannot be sent), in the order given
async function regularOnly(paths) {
    const kept = [];
    await Promise.all(paths.map(async (path, at) => {
        try {
            const info = await Gio.File.new_for_path(path).query_info_async('standard::type', Gio.FileQueryInfoFlags.NONE,
                GLib.PRIORITY_DEFAULT, null);
            if (info.get_file_type() === Gio.FileType.REGULAR)
                kept[at] = path;
        } catch {}
    }));
    return kept.filter(path => path !== undefined);
}

// A program of the person's own, started and left: an argument vector, never a shell string, with nothing of ours on its
// standard streams. A program that is not there is said, and nothing else is.
function launch(argv) {
    try {
        Gio.Subprocess.new(argv, Gio.SubprocessFlags.STDOUT_SILENCE | Gio.SubprocessFlags.STDERR_SILENCE);
    } catch (e) {
        Main.notifyError(_('Sharing did not work'), _('%s could not be started').format(GLib.path_get_basename(argv[0])));
        console.warn(`Amethystora UI: ${argv[0]} did not start: ${e.message}`);
    }
}

export class Share {
    constructor(ext) {
        this._ext = ext;
        this._cancellable = null;
    }

    enable() {
        this._cancellable = new Gio.Cancellable();
        this._dbus = Gio.DBusExportedObject.wrapJSObject(XML, {
            // Nothing is answered: the sheet opens when it is ready, and a caller does not wait for a person
            Show: items => {
                this.show(items).catch(e => console.warn(`Amethystora UI: the share sheet did not open: ${e.message}`));
            },
            ShowText: text => {
                this.showText(text).catch(e => console.warn(`Amethystora UI: the share sheet did not open: ${e.message}`));
            },
        });
        this._dbus.export(Gio.DBus.session, PATH);
    }

    disable() {
        this._cancellable?.cancel();
        this._cancellable = null;
        this._dbus?.unexport();
        this._dbus = null;
        this._sheet?.close();
        this._sheet = null;
    }

    // Whether the sheet is open now (for the suites)
    get open() {
        return !!this._sheet;
    }

    get sheet() {
        return this._sheet ?? null;
    }

    // Files, one link, or a mixture of what an app handed over: the first kind that is usable is shared, and what is of another
    // kind is said to have been left out
    async show(items) {
        const thing = classify(items, uri => {
            try {
                // A file on this computer only: an address with another computer's name is not one
                const [path, host] = GLib.filename_from_uri(uri);
                return !host || host === 'localhost' ? path : null;
            } catch {
                return null;
            }
        });
        if (thing?.kind === 'files') {
            const there = await regularOnly(thing.items);
            thing.left += thing.items.length - there.length;
            thing.items = there;
        }
        await this._open(thing?.items.length ? thing : null);
    }

    async showText(text) {
        await this._open(classifyText(text));
    }

    async _open(thing) {
        // Not at a lock screen
        if (Main.sessionMode.isLocked || !this._cancellable)
            return;
        if (!thing) {
            // What was handed over was nothing a sheet can share: a name that is gone, a folder, an address that is not a web one
            Main.notify(_('Nothing to share'), _('Share takes files, a web address or a note.'));
            return;
        }
        const cancellable = this._cancellable;
        const have = await this._have(thing, cancellable).catch(() => null);
        if (!have || cancellable.is_cancelled())
            return;
        this._sheet?.close();
        const list = ways(thing.kind, have);
        // The thing and what was found are the sheet's own: a way is picked as the sheet goes, which may be after it is destroyed
        const sheet = new ShareSheet(thing, list, id => this._choose(id, thing, have).catch(e =>
            Main.notifyError(_('Sharing did not work'), e.message ?? '')));
        sheet.connect('destroy', () => {
            if (this._sheet === sheet)
                this._sheet = null;
        });
        this._sheet = sheet;
        sheet.open();
    }

    // What this machine has now, asked once as the sheet opens
    async _have(thing, cancellable) {
        const connect = this._ext.modules?.get('connect');
        const phones = (connect?.sendable ?? []).map(device => ({id: device.id, type: device.type}));
        const quick = this._ext.getSettings(QUICK);
        const tvOffered = quick.settings_schema.has_key('send-to-tv') && quick.get_boolean('send-to-tv');
        quick.run_dispose();
        const [qr, anyone] = await Promise.all([exists(QRENCODE), exists(SEND_ANYONE_SETUP)]);
        if (cancellable.is_cancelled())
            return null;
        const tvInstalled = tvOffered && !!Shell.AppSystem.get_default().lookup_app(NETWORK_DISPLAYS);
        return {
            phones,
            tv: !tvOffered ? null : tvInstalled ? 'ready' : 'setup',
            mail: !!Gio.AppInfo.get_default_for_uri_scheme('mailto'),
            anyone: anyone ? 'ready' : 'setup',
            qr: qr && fitsQr(thing.kind, thing.items),
            save: true,
        };
    }

    // The way picked on the sheet
    async _choose(id, thing, have) {
        const {kind, items} = thing;
        switch (id) {
        case 'copy':
            this._copy(kind, items);
            return;
        case 'qr':
            if (!this._ext.modules?.get('tools')?.showQrCode(items[0]))
                Main.notifyError(_('Sharing did not work'), _('The code could not be made'));
            return;
        case 'save':
            await this._save(items);
            return;
        case 'tv':
            this._tv(have.tv === 'ready');
            return;
        case 'phone':
        case 'computer':
            // Nothing connected: the phone app's own window, where a phone is paired
            if (!have.phones.some(device => (id === 'phone') === ['phone', 'tablet'].includes(device.type))) {
                launch([PHONE]);
                return;
            }
            break;
        case 'anyone':
        default:
            break;
        }
        const argv = command(id, kind, items, have.phones);
        if (argv)
            launch(argv);
    }

    _copy(kind, items) {
        const clipboard = St.Clipboard.get_default();
        if (kind === 'files')
            clipboard.set_content(St.ClipboardType.CLIPBOARD, 'x-special/gnome-copied-files', new GLib.Bytes(ENCODER.encode(copiedFiles(items))));
        else
            clipboard.set_text(St.ClipboardType.CLIPBOARD, items[0]);
        Main.osdWindowManager.showAll(Gio.ThemedIcon.new('edit-copy-symbolic'), _('Copied'));
    }

    // Network Displays when it is there, else the terminal that fetches it after a yes
    _tv(ready) {
        if (ready) {
            Shell.AppSystem.get_default().lookup_app(NETWORK_DISPLAYS)?.activate();
            return;
        }
        launch([TERMINAL, AME, 'desktop', 'send-to-tv', 'setup']);
    }

    // A folder chosen in the file chooser portal's own window, and a copy of each file there. Nothing is replaced: a name that is
    // taken is a failure that is said, and the others are still copied.
    async _save(paths) {
        const names = paths.map(path => GLib.path_get_basename(path));
        const uris = await this._chooseFolder(names);
        if (!uris)
            return;
        let saved = 0;
        for (let at = 0; at < paths.length && at < uris.length; at++) {
            try {
                await Gio.File.new_for_path(paths[at]).copy_async(Gio.File.new_for_uri(uris[at]), Gio.FileCopyFlags.NONE,
                    GLib.PRIORITY_DEFAULT, this._cancellable, null);
                saved++;
            } catch (e) {
                console.warn(`Amethystora UI: a copy was not saved: ${e.message}`);
            }
        }
        if (saved === paths.length)
            Main.notify(ngettext('Saved %d file', 'Saved %d files', saved).format(saved));
        else
            Main.notifyError(_('Not everything was saved'), ngettext('%d of %d file was saved', '%d of %d files were saved', paths.length).format(saved, paths.length));
    }

    // The portal's SaveFiles: its window asks for a folder, and the answer is an address for each name. Null when the person
    // closes it or the portal is not there.
    async _chooseFolder(names) {
        const bus = Gio.DBus.session;
        const token = `amethystora${GLib.random_int_range(0, 0x7fffffff)}`;
        const sender = bus.get_unique_name().slice(1).replaceAll('.', '_');
        const request = `${PORTAL_PATH}/request/${sender}/${token}`;
        const files = GLib.Variant.new_array(new GLib.VariantType('ay'),
            names.map(name => new GLib.Variant('ay', ENCODER.encode(`${name}\0`))));
        let subscription = 0;
        const answer = new Promise(resolve => {
            subscription = bus.signal_subscribe(PORTAL, 'org.freedesktop.portal.Request', 'Response', request, null,
                Gio.DBusSignalFlags.NONE, (c, s, p, i, n, params) => {
                    const [code, results] = params.deepUnpack();
                    const uris = results?.uris?.deepUnpack?.() ?? [];
                    resolve(code === 0 && Array.isArray(uris) && uris.length === names.length ? uris : null);
                });
        });
        try {
            await bus.call(PORTAL, PORTAL_PATH, 'org.freedesktop.portal.FileChooser', 'SaveFiles',
                new GLib.Variant('(ssa{sv})', ['', _('Save to…'), {
                    handle_token: GLib.Variant.new_string(token),
                    files,
                }]), null, Gio.DBusCallFlags.NONE, -1, this._cancellable);
            return await answer;
        } finally {
            if (subscription)
                bus.signal_unsubscribe(subscription);
        }
    }
}
