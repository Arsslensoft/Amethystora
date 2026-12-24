// Ask before an app connects (CONNECT_ASK=ask in security.conf; ame security ask-before-connect), the shell's part: the
// question in the live pill, "<App> wants to reach <host>", with Allow once, Always and Block.
//
// amethystora-outbound.service holds the connection and asks. It takes an answer only from this process: the kernel
// says who connected to its socket, and it must be GNOME Shell of the account whose app is asked about. Nothing is
// written here. A lock stops the extension, which closes the socket: the service then lets what waits pass, and asks
// again after the unlock. With the live pill off nothing connects, so nothing is held.
//
// The socket is there only while the service runs. Off, this looks for it once at each login and unlock and holds
// nothing: no watch, no settings signal. ame security settings calls Look (org.amethystora.UI.Connect) when it has
// changed the switch, so that asking starts at once.

import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Pango from 'gi://Pango';
import St from 'gi://St';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {Callers, hostOnly} from './lib/caller.js';
import {buttonRow, cardButton, retire} from './pill/clock.js';
import {plain} from './pill/text.js';
import {answerLine, parseLine, reduce} from './outbound/model.js';

const FOLDER = '/run/amethystora-outbound';
const SOCKET = `${FOLDER}/socket`;
const PATH = '/org/amethystora/UI/Connect';
const XML = '<node><interface name="org.amethystora.UI.Connect"><method name="Look"/></interface></node>';
// Milliseconds a new question's Allow and Always ignore a click, so that one meant for what was there is not taken
const SETTLE = 700;

Gio._promisify(Gio.SocketClient.prototype, 'connect_async');
Gio._promisify(Gio.OutputStream.prototype, 'write_all_async');

// The next line, or null at the end or when let go of. Not Gio._promisify: the first to wrap read_line_async in the
// shell's process decides for everyone what a line comes back as
function nextLine(input, cancellable) {
    return new Promise(resolve => {
        input.read_line_async(GLib.PRIORITY_DEFAULT, cancellable, (stream, result) => {
            try {
                const [line] = stream.read_line_finish_utf8(result);
                resolve(line);
            } catch {
                resolve(null);
            }
        });
    });
}

export class Outbound {
    constructor(ext) {
        this._ext = ext;
    }

    enable() {
        this.id = 'connect';
        this.plate = 'agent-ask';
        this._questions = [];
        this._gicon = new Gio.ThemedIcon({name: 'network-transmit-receive-symbolic'});
        // For the account's own programs (`ame security`): an app in a sandbox is refused (lib/caller.js)
        this._dbus = Gio.DBusExportedObject.wrapJSObject(XML, {LookAsync: hostOnly(new Callers(16), () => this._look())});
        this._dbus.export(Gio.DBus.session, PATH);
        this._look();
    }

    disable() {
        this._dbus?.unexport();
        this._dbus = null;
        this._looking?.cancel();
        this._looking = null;
        this._off();
        this._gicon = null;
    }

    // Is the service there? With it off this one look is all that happens
    _look() {
        this._looking?.cancel();
        const looking = this._looking = new Gio.Cancellable();
        Gio.File.new_for_path(SOCKET).query_info_async('standard::type', Gio.FileQueryInfoFlags.NOFOLLOW_SYMLINKS,
            GLib.PRIORITY_DEFAULT, looking, (file, result) => {
                let there = true;
                try {
                    file.query_info_finish(result);
                } catch {
                    there = false;
                }
                // A later look, or the module switched off meanwhile, has the say
                if (this._looking !== looking)
                    return;
                this._looking = null;
                if (there)
                    this._on();
                else
                    this._off();
            });
    }

    _on() {
        if (!this._monitor) {
            this._pillSettings = this._ext.getSettings('org.gnome.shell.extensions.amethystora-ui.pill');
            this._pillSettings.connectObject('changed::live', () => this._later(), this);
            // The socket is moved into the folder when the service is ready, and again after each restart of it
            try {
                this._monitor = Gio.File.new_for_path(FOLDER).monitor_directory(Gio.FileMonitorFlags.WATCH_MOVES, null);
                this._monitor.connect('changed', (m, file, other) => {
                    if (file.get_path() === SOCKET || other?.get_path() === SOCKET)
                        this._later();
                });
            } catch (e) {
                console.warn(`Amethystora UI: the folder of ask before connect cannot be watched: ${e.message}`);
            }
        }
        this._later();
    }

    _off() {
        if (this._idle)
            GLib.source_remove(this._idle);
        this._idle = 0;
        this._monitor?.cancel();
        this._monitor = null;
        this._pillSettings?.disconnectObject(this);
        this._pillSettings?.run_dispose();
        this._pillSettings = null;
        this._drop();
    }

    // Once the pill module has settled what a key change means
    _later() {
        this._idle ||= GLib.idle_add(GLib.PRIORITY_DEFAULT_IDLE, () => {
            this._idle = 0;
            this._attach().catch(e => console.warn(`Amethystora UI: ask before connect: ${e.message}`));
            return GLib.SOURCE_REMOVE;
        });
    }

    get _pill() {
        return this._ext.modules?.get('pill') ?? null;
    }

    // With the pill to ask in, the service is connected to; with no socket there, the connection fails and that is all
    async _attach() {
        // A socket moved into place is a new service: the old connection is let go of
        this._drop();
        if (!this._pill?.canAsk?.())
            return;
        const cancellable = this._cancellable = new Gio.Cancellable();
        let connection;
        try {
            connection = await new Gio.SocketClient().connect_async(new Gio.UnixSocketAddress({path: SOCKET}), cancellable);
            await connection.get_output_stream().write_all_async(new TextEncoder().encode('{"op":"shell"}\n'),
                GLib.PRIORITY_DEFAULT, cancellable);
        } catch (e) {
            // No socket, or one left by a service that stopped: nothing is asked
            if (!e.matches?.(Gio.IOErrorEnum, Gio.IOErrorEnum.CANCELLED))
                console.debug(`Amethystora UI: ask before connect is not listening: ${e.message}`);
            return;
        }
        if (this._cancellable !== cancellable) {
            connection.close(null);
            return;
        }
        this._connection = connection;
        await this._read(connection, cancellable);
    }

    async _read(connection, cancellable) {
        const input = new Gio.DataInputStream({base_stream: connection.get_input_stream()});
        for (;;) {
            // eslint-disable-next-line no-await-in-loop
            const line = await nextLine(input, cancellable);
            if (this._connection !== connection)
                return;
            if (line === null) {
                this._drop();
                return;
            }
            const message = parseLine(line);
            if (message) {
                const before = this._questions.length;
                this._questions = reduce(this._questions, message, GLib.get_monotonic_time());
                this._show();
                if (this._questions.length > before)
                    this._pill?.clock?.flash();
            }
        }
    }

    _drop() {
        this._cancellable?.cancel();
        this._cancellable = null;
        try {
            this._connection?.close(null);
        } catch {}
        this._connection = null;
        this._questions = [];
        this._show();
    }

    _answer(question, verdict) {
        // A click right after the question came is one meant for what was under the pointer before it
        if (!question || verdict !== 'block' && (GLib.get_monotonic_time() - question.since) / 1000 < SETTLE)
            return;
        const connection = this._connection;
        if (!connection)
            return;
        connection.get_output_stream().write_all_async(new TextEncoder().encode(answerLine(question.id, verdict)),
            GLib.PRIORITY_DEFAULT, this._cancellable).catch(e => console.warn(`Amethystora UI: the answer was not sent: ${e.message}`));
        this._questions = reduce(this._questions, {kind: 'gone', id: question.id}, 0);
        if (this._questions.length === 0)
            this._api?.close();
        this._show();
    }

    // --- The live pill ------------------------------------------------------------------------------------------------

    _name(question) {
        return plain(question.name, 60) || _('A program');
    }

    get text() {
        const question = this._questions[0];
        return question ? _('%s wants to connect').format(this._name(question)) : '';
    }

    get accessible() {
        return this.text;
    }

    get row() {
        return {icon: this._gicon, text: this.text};
    }

    pill() {
        if (!this._content) {
            this._content = new St.BoxLayout({style_class: 'amethystora-pill-content amethystora-agent-pill'});
            this._content.add_child(new St.Icon({gicon: this._gicon, icon_size: 13, y_align: Clutter.ActorAlign.CENTER}));
            this._label = new St.Label({text: this.text, y_align: Clutter.ActorAlign.CENTER});
            this._label.clutter_text.use_markup = false;
            this._content.add_child(this._label);
        }
        return this._content;
    }

    _show() {
        const pill = this._pill;
        const active = this._questions.length > 0;
        if (active !== !!this._shown) {
            this._shown = active;
            pill?.setConnect?.(active ? this : null);
            if (!active) {
                if (this._content)
                    pill?.clock?.forget(this._content);
                retire(this._content);
                this._content = null;
                this._label = null;
            }
        }
        if (active) {
            if (this._label)
                this._label.text = this.text;
            pill?.connectChanged?.();
            this._fill();
        }
    }

    card(api) {
        this._api = api;
        const body = new St.BoxLayout({style_class: 'amethystora-pill-card-body amethystora-agent-card',
            orientation: Clutter.Orientation.VERTICAL});
        this._body = body;
        body.connect('destroy', () => {
            if (this._body === body)
                this._body = null;
        });
        this._fill();
        return body;
    }

    _line(text, style = 'amethystora-agent-act-how') {
        const label = new St.Label({style_class: style, text, x_expand: true});
        label.clutter_text.use_markup = false;
        label.clutter_text.line_wrap = true;
        label.clutter_text.line_wrap_mode = Pango.WrapMode.WORD_CHAR;
        return label;
    }

    // What is certain about the name, and what is not
    _certainty(question) {
        switch (question.note) {
        case 'sandbox': return _('A Flatpak app (%s), told apart by its sandbox. A program outside a sandbox could pretend to be it.').format(plain(question.program, 80));
        case 'mismatch': return _('Started under the name “%s”, but its program is not that app\'s.').format(plain(question.claimed, 60));
        case 'writable': return _('A program file your account can change. Its name is the file\'s.');
        default: return _('The name comes from how it was started, which another program of yours could imitate.');
        }
    }

    _fill() {
        const body = this._body;
        const question = this._questions[0];
        if (!body || !question)
            return;
        body.destroy_all_children();
        const host = plain(question.host, 80);
        const address = plain(question.address, 45);
        body.add_child(this._line(_('%s wants to reach %s').format(this._name(question), host), 'amethystora-agent-card-title'));
        const where = [_('Port %d, %s').format(question.port, question.udp ? 'UDP' : 'TCP')];
        if (address !== host)
            where.push(address);
        body.add_child(this._line(where.join(' · ')));
        if (question.note !== 'sandbox')
            body.add_child(this._line(plain(question.program, 120)));
        body.add_child(this._line(this._certainty(question)));
        body.add_child(this._line(_('It waits 30 seconds, then connects.')));
        const row = buttonRow([
            cardButton(_('Block'), () => this._answer(question, 'block'), {small: true}),
            cardButton(_('Allow once'), () => this._answer(question, 'once'), {small: true}),
            cardButton(_('Always'), () => this._answer(question, 'always'), {small: true, primary: true}),
        ]);
        row.add_style_class_name('amethystora-agent-card-buttons');
        body.add_child(row);
        if (this._questions.length > 1)
            body.add_child(this._line(_('More apps are waiting: %d').format(this._questions.length - 1)));
    }

    // --- For the suites ------------------------------------------------------------------------------------------------

    state() {
        return {connected: !!this._connection, watching: !!this._monitor, signals: !!this._pillSettings, questions: this._questions.map(q => ({id: q.id, name: q.name, host: q.host, note: q.note})),
            text: this.text, card: !!this._body};
    }
}
