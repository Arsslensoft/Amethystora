// Why did it crash? (D1, the key crash-card, off; the developer image turns it on): a program of one of your projects that
// dies with a dump is named in the pill, with the top of its stack, and its stack trace and a debugger one click away.
//
// While the key is on, one journalctl follows the account's own journal for crashes and prints their process numbers, and
// nothing else: a crash entry also holds the program's environment and command line, which the shell never reads.
// amethystora-dev-crash says whether the crashed program is one of your projects', and what to show. Everything is in
// memory; the card goes after ten minutes.

import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import St from 'gi://St';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';

import {buttonRow, cardButton, retire} from './clock.js';

Gio._promisify(Gio.DataInputStream.prototype, 'read_line_async', 'read_line_finish_utf8');
Gio._promisify(Gio.Subprocess.prototype, 'communicate_utf8_async');

const HELPER = '/usr/libexec/amethystora-dev-crash';
const IN_TERMINAL = '/usr/libexec/amethystora-in-terminal';
const SHOW_SECONDS = 600;
const FOLLOW = ['journalctl', '--user', '--follow', '--lines=0', '--quiet', '--output=json', '--output-fields=COREDUMP_PID',
    'MESSAGE_ID=fc2e22bc6ee647b6b90729ab34a250b1'];

export class Crash {
    // follow and helper: for the suites, programs that stand in
    constructor(activities, {follow = FOLLOW, helper = HELPER} = {}) {
        this._activities = activities;
        this._argv = follow;
        this._helper = helper;
        this.id = 'crash';
        this.beside = false;
    }

    enable() {
        this._cancel = new Gio.Cancellable();
        const uid = new Gio.Credentials().get_unix_user();
        const argv = this._argv === FOLLOW ? [...FOLLOW, `COREDUMP_UID=${uid}`] : this._argv;
        this._process = Gio.Subprocess.new(argv, Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_SILENCE);
        this._follow(new Gio.DataInputStream({base_stream: this._process.get_stdout_pipe()}), this._cancel);
    }

    disable() {
        this._cancel?.cancel();
        this._cancel = null;
        this._process?.force_exit();
        this._process = null;
        this._end();
    }

    async _follow(stream, cancel) {
        try {
            for (;;) {
                const [line] = await stream.read_line_async(GLib.PRIORITY_LOW, cancel);
                if (line === null)
                    return;
                let pid = '';
                try {
                    pid = JSON.parse(line).COREDUMP_PID;
                } catch {
                    continue;
                }
                // A field that is no UTF-8 comes as a list of numbers: only a string is a process number
                if (typeof pid !== 'string' || !/^[0-9]{1,10}$/.test(pid))
                    continue;
                // One crash that cannot be looked at does not end the following
                try {
                    await this._look(pid, cancel);
                } catch (e) {
                    if (!cancel.is_cancelled())
                        console.warn(`Amethystora UI: a crash was not shown: ${e.message}`);
                }
            }
        } catch (e) {
            if (!cancel.is_cancelled())
                console.error(`Amethystora UI: the crash card stopped following the journal: ${e.message}`);
        }
    }

    // What the helper says of this crash; nothing for a program that is not a project's
    async _look(pid, cancel) {
        const process = Gio.Subprocess.new([this._helper, 'card', pid],
            Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_SILENCE);
        const [out] = await process.communicate_utf8_async(null, cancel);
        let crash = null;
        try {
            crash = JSON.parse(out);
        } catch {
            return;
        }
        if (!cancel.is_cancelled())
            this._show(crash);
    }

    // Also for the suites: as if this crash had happened now
    _show(crash) {
        if (!Number.isInteger(crash?.pid) || typeof crash.program !== 'string')
            return;
        // The same program again: the newest dump is the one to look at, counted
        const times = this._crash?.program === crash.program && this._crash?.project === crash.project ? this._times + 1 : 1;
        this._end();
        this._crash = crash;
        this._times = times;
        this.pill();
        this._activities.set('crash', this);
        this._timer = GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, SHOW_SECONDS, () => {
            this._timer = 0;
            this._end();
            return GLib.SOURCE_REMOVE;
        });
    }

    _end() {
        if (this._timer)
            GLib.source_remove(this._timer);
        this._timer = 0;
        this._crash = null;
        if (this._activities.get('crash') === this)
            this._activities.set('crash', null);
        retire(this._content);
        this._content = null;
    }

    _open(what) {
        const pid = this._crash?.pid;
        if (!pid)
            return;
        try {
            Gio.Subprocess.new([IN_TERMINAL, this._helper, what, `${pid}`], Gio.SubprocessFlags.NONE);
        } catch (e) {
            console.error(`Amethystora UI: the crash card could not open a terminal: ${e.message}`);
        }
        this._end();
    }

    get text() {
        return this._crash ? _('%s crashed').format(this._crash.program) : '';
    }

    get accessible() {
        return this._crash ? _('%s of your project %s crashed. Open it to see where.').format(this._crash.program, this._crash.project) : '';
    }

    get row() {
        return {icon: 'computer-fail-symbolic', text: this.text};
    }

    pill() {
        if (!this._content) {
            this._content = new St.BoxLayout({style_class: 'amethystora-pill-content amethystora-pill-crash'});
            this._content.add_child(new St.Icon({icon_name: 'computer-fail-symbolic', icon_size: 14, y_align: Clutter.ActorAlign.CENTER}));
            this._content.add_child(new St.Label({text: this.text, y_align: Clutter.ActorAlign.CENTER}));
        }
        return this._content;
    }

    card(api) {
        const crash = this._crash;
        const body = new St.BoxLayout({style_class: 'amethystora-pill-card-body', orientation: Clutter.Orientation.VERTICAL});
        body.add_child(new St.Label({style_class: 'amethystora-pill-card-label', text: this.text}));
        const lines = [_('%s, signal %s').format(crash.project, crash.signal)];
        if (this._times > 1)
            lines.push(_('%d times since this card opened').format(this._times));
        lines.push(...(crash.frames ?? []).slice(0, 3).map(frame => `• ${frame}`));
        for (const text of lines) {
            const label = new St.Label({style_class: 'amethystora-pill-card-text', text});
            label.clutter_text.line_wrap = true;
            body.add_child(label);
        }
        body.add_child(buttonRow([
            cardButton(_('Dismiss'), () => {
                this._end();
                api.close();
            }),
            cardButton(_('Debugger'), () => {
                this._open('debug');
                api.close();
            }),
            cardButton(_('Stack trace'), () => {
                this._open('trace');
                api.close();
            }, {primary: true}),
        ]));
        return body;
    }

    // For the suites
    get shown() {
        return this._crash;
    }
}
