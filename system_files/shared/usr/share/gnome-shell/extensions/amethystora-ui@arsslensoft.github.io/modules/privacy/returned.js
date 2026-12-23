// While you were away (WHILE_AWAY in /etc/amethystora/security.conf, off; the developer image): at each unlock, what
// happened while the screen was locked, and at login, what changed in how the computer started. Nothing runs while locked:
// the lock's time is kept, and at the unlock /usr/libexec/amethystora-while-away reads the journal once. A notification
// only when it found something, with Open Security. It switches nothing.
//
// The switch is read here only so that off starts no process at all; the helper asks amethystora-security-config itself.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as MessageTray from 'resource:///org/gnome/shell/ui/messageTray.js';
import * as Util from 'resource:///org/gnome/shell/misc/util.js';

const HELPER = '/usr/libexec/amethystora-while-away';
const CONF = '/etc/amethystora/security.conf';
const SECURITY = '/usr/bin/amethystora-security';

// Kept across a lock, which disables the extension and enables it again
let lockedAt = 0;
let startupAsked = false;

// The lines of the helper's answer, each bounded
export function linesOf(text) {
    try {
        const {lines} = JSON.parse(text);
        return Array.isArray(lines) ? lines.filter(line => typeof line === 'string').slice(0, 8).map(line => line.slice(0, 300)) : [];
    } catch {
        return [];
    }
}

export function isOn(conf) {
    const values = conf.split('\n').map(line => line.match(/^\s*WHILE_AWAY\s*=\s*(\S+)/)?.[1]).filter(Boolean);
    return values.at(-1) === 'on';
}

export class Returned {
    constructor({helper = HELPER, conf = CONF} = {}) {
        this._helper = helper;
        this._conf = conf;
    }

    start() {
        // Only the developer image has it
        if (!GLib.file_test(this._helper, GLib.FileTest.IS_EXECUTABLE))
            return;
        let args = null;
        if (lockedAt)
            args = ['since', `${lockedAt}`];
        else if (!startupAsked)
            args = ['startup'];
        lockedAt = 0;
        startupAsked = true;
        if (args) {
            this._cancellable = new Gio.Cancellable();
            this._ask(args, this._cancellable).catch(e => {
                if (!e.matches?.(Gio.IOErrorEnum, Gio.IOErrorEnum.CANCELLED))
                    console.error(`Amethystora UI: While you were away failed: ${e.message}`);
            });
        }
    }

    stop() {
        if (Main.sessionMode.isLocked)
            lockedAt = Math.floor(Date.now() / 1000);
        this._cancellable?.cancel();
        this._cancellable = null;
    }

    async _ask(args, cancellable) {
        const bytes = await new Promise((resolve, reject) => {
            Gio.File.new_for_path(this._conf).load_contents_async(cancellable, (file, result) => {
                try {
                    resolve(file.load_contents_finish(result)[1]);
                } catch (e) {
                    reject(e);
                }
            });
        });
        if (!isOn(new TextDecoder().decode(bytes)))
            return;
        const output = await new Promise((resolve, reject) => {
            const process = Gio.Subprocess.new([this._helper, ...args],
                Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_SILENCE);
            process.communicate_utf8_async(null, cancellable, (p, result) => {
                try {
                    resolve(p.communicate_utf8_finish(result)[1]);
                } catch (e) {
                    reject(e);
                }
            });
        });
        const lines = linesOf(output);
        if (lines.length > 0)
            this._say(args[0] === 'since' ? _('While you were away') : _('Since the last start'), lines);
    }

    // The notice belongs to the shell, so that a lock does not take it away unread
    _say(title, lines) {
        const source = new MessageTray.Source({title: _('Security'), iconName: 'security-medium-symbolic'});
        Main.messageTray.add(source);
        const notification = new MessageTray.Notification({source, title, body: lines.join('\n'), isTransient: false});
        const open = () => Util.spawn([SECURITY]);
        notification.addAction(_('Open Security'), open);
        notification.connect('activated', open);
        source.addNotification(notification);
    }
}
