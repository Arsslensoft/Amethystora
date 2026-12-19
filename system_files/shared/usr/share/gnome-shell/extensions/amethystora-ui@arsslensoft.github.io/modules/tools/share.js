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

import {Callers} from '../lib/caller.js';
import {ShareSheet} from './sharesheet.js';
import {classify, classifyText, command, copiedFiles, fitsMail, fitsQr, pathAllowed, ways} from './shareways.js';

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
// A call on the bus is looked at at most this often (a program that calls in a loop is not answered), and a notice that nothing was
// usable is posted at most this often
const CALL_GAP_US = 1000 * 1000;
const NOTICE_GAP_US = 60 * 1000 * 1000;

// Whether a file is there, without waiting for the disk
async function exists(path) {
    try {
        await Gio.File.new_for_path(path).query_info_async('standard::type', Gio.FileQueryInfoFlags.NONE, GLib.PRIORITY_DEFAULT, null);
        return true;
    } catch {
        return false;
    }
}

// A folder's real path: each part of it that is a link is followed (at most so many links, so a loop ends), by asynchronous looks at the
// parts one after another; folders already resolved are kept for this call. Null when something cannot be read or the links go on.
const MAX_LINKS = 24;
async function realDirectory(dir, known) {
    if (known.has(dir))
        return known.get(dir);
    let hops = 0;
    let resolved = '';
    let rest = dir.split('/').filter(part => part !== '');
    while (rest.length > 0) {
        const part = rest.shift();
        const here = `${resolved}/${part}`;
        let info;
        try {
            info = await Gio.File.new_for_path(here).query_info_async('standard::is-symlink,standard::symlink-target',
                Gio.FileQueryInfoFlags.NOFOLLOW_SYMLINKS, GLib.PRIORITY_DEFAULT, null);
        } catch {
            return null;
        }
        if (!info.get_is_symlink()) {
            resolved = here;
            continue;
        }
        const target = info.get_symlink_target();
        if (++hops > MAX_LINKS || !target)
            return null;
        // The link's own place starts again from the folder it is in, or from the root for an absolute target; `..` and `.` are
        // settled on the way
        const start = target.startsWith('/') ? '' : resolved;
        const joined = GLib.canonicalize_filename([...target.split('/').filter(p => p !== ''), ...rest].join('/'), start === '' ? '/' : start);
        resolved = '';
        rest = joined.split('/').filter(p => p !== '');
    }
    const real = resolved === '' ? '/' : resolved;
    known.set(dir, real);
    return real;
}

// Which of the files can be shared now, in the order given: regular files, not links (a link is a way to show one file under another's
// name: it is looked at without being followed, and refused), ones this account can read, and ones whose real place (the folders
// that are links resolved) is not one the path rule refuses. A folder, a device and a name that is gone cannot be sent.
async function regularOnly(paths) {
    const kept = [];
    const known = new Map();
    const runtime = GLib.get_user_runtime_dir();
    const user = GLib.get_user_name();
    await Promise.all(paths.map(async (path, at) => {
        try {
            const info = await Gio.File.new_for_path(path).query_info_async('standard::type,standard::is-symlink,access::can-read',
                Gio.FileQueryInfoFlags.NOFOLLOW_SYMLINKS, GLib.PRIORITY_DEFAULT, null);
            if (info.get_file_type() !== Gio.FileType.REGULAR || info.get_is_symlink() || !info.get_attribute_boolean('access::can-read'))
                return;
            const slash = path.lastIndexOf('/');
            const real = await realDirectory(slash <= 0 ? '/' : path.slice(0, slash), known);
            if (real !== null && pathAllowed(`${real === '/' ? '' : real}/${path.slice(slash + 1)}`, runtime, user))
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
        this._last = -CALL_GAP_US;
        this._noticed = -NOTICE_GAP_US;
        this._busy = false;
        this._callers = new Callers();
        // The method does something for whoever calls, so each call is looked at before it is answered (_called)
        this._dbus = Gio.DBusExportedObject.wrapJSObject(XML, {
            ShowAsync: (params, invocation) => this._called(invocation, () => this.show(params[0])),
            ShowTextAsync: (params, invocation) => this._called(invocation, () => this.showText(params[0])),
        });
        this._dbus.export(Gio.DBus.session, PATH);
    }

    disable() {
        this._cancellable?.cancel();
        this._cancellable = null;
        this._callers = null;
        this._dbus?.unexport();
        this._dbus = null;
        this._closeRequest();
        this._sheet?.close();
        this._sheet = null;
    }

    // A call on the bus. The caller is looked at first: a sandboxed app, or one that cannot be told, is refused (AccessDenied) without
    // touching the gate, so that an app that keeps calling cannot keep the gate shut for the person's own programs (a Flatpak app that
    // may talk to any name the shell's connection holds reaches this object, and a sheet on a file named by a stranger is a way to
    // share files under false names). Only calls let through are counted: a sheet already open, another call being served or one
    // within a second of the last gets LimitsExceeded. Answered once let through; the sheet opens when it is ready, and a caller does
    // not wait for a person.
    async _called(invocation, run) {
        const refuse = (name, words) => invocation.return_dbus_error(name, words);
        const cancellable = this._cancellable;
        if (!cancellable)
            return refuse('org.freedesktop.DBus.Error.ServiceUnknown', 'The share sheet is off');
        let refused;
        try {
            refused = await this._callers.refused(invocation.get_sender(), cancellable);
        } catch {
            refused = true;
        }
        if (refused)
            return refuse('org.freedesktop.DBus.Error.AccessDenied', 'The share sheet is not for an app in a sandbox');
        const now = GLib.get_monotonic_time();
        if (!this._cancellable || this._busy || this._sheet || now - this._last < CALL_GAP_US)
            return refuse('org.freedesktop.DBus.Error.LimitsExceeded', 'A sheet is open, or the last call was a moment ago');
        this._last = now;
        this._busy = true;
        try {
            invocation.return_value(new GLib.Variant('()', []));
            await run();
        } catch (e) {
            console.warn(`Amethystora UI: the share sheet did not open: ${e.message}`);
        } finally {
            this._busy = false;
        }
        return null;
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
        }, GLib.get_user_runtime_dir(), GLib.get_user_name());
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
            // What was handed over was nothing a sheet can share: a name that is gone, a folder, a link, an address that is not a web
            // one. Said, but not over and over.
            const now = GLib.get_monotonic_time();
            if (now - this._noticed >= NOTICE_GAP_US) {
                this._noticed = now;
                Main.notify(_('Nothing to share'), _('Share takes files, a web address or a note.'));
            }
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
            mailFits: fitsMail(thing.kind, thing.items),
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
        else
            Main.notifyError(_('Sharing did not work'), _('That cannot be sent in this way.'));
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
            // The module stopped while the copies ran: nothing more is made
            if (!this._cancellable || this._cancellable.is_cancelled())
                return;
            try {
                await Gio.File.new_for_path(paths[at]).copy_async(Gio.File.new_for_uri(uris[at]), Gio.FileCopyFlags.NOFOLLOW_SYMLINKS,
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
    // closes it, the module stops first or the portal is not there. The request is kept while it is open, so that turning the key off
    // (or a lock) closes the portal's window and lets go of the answer: nothing is copied after the module is gone.
    async _chooseFolder(names) {
        const bus = Gio.DBus.session;
        const token = `amethystora${GLib.random_int_range(0, 0x7fffffff)}`;
        const sender = bus.get_unique_name().slice(1).replaceAll('.', '_');
        const request = `${PORTAL_PATH}/request/${sender}/${token}`;
        const files = GLib.Variant.new_array(new GLib.VariantType('ay'),
            names.map(name => new GLib.Variant('ay', ENCODER.encode(`${name}\0`))));
        this._closeRequest();
        const open = {bus, path: request, subscription: 0, resolve: null};
        this._request = open;
        const answer = new Promise(resolve => {
            open.resolve = resolve;
            open.subscription = bus.signal_subscribe(PORTAL, 'org.freedesktop.portal.Request', 'Response', request, null,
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
        } catch (e) {
            // A call that was cancelled is a stop, not a failure to say
            if (!this._cancellable || e.matches?.(Gio.IOErrorEnum, Gio.IOErrorEnum.CANCELLED))
                return null;
            throw e;
        } finally {
            if (this._request === open) {
                if (open.subscription)
                    bus.signal_unsubscribe(open.subscription);
                this._request = null;
            }
        }
    }

    // The portal's window is closed, and its answer let go: the module stops, or another save begins
    _closeRequest() {
        const open = this._request;
        if (!open)
            return;
        this._request = null;
        if (open.subscription)
            open.bus.signal_unsubscribe(open.subscription);
        open.resolve?.(null);
        open.bus.call(PORTAL, open.path, 'org.freedesktop.portal.Request', 'Close', null, null, Gio.DBusCallFlags.NONE, 2000, null)
            .catch(() => {});
    }
}
