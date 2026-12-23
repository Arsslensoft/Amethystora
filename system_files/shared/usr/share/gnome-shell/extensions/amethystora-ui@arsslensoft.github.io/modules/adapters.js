// Network adapters held because they were plugged in while every screen was locked (ame security adapter-hold;
// amethystora-adapter-hold writes a record of each in /run/amethystora/adapter-hold/held). The extension starts at
// each unlock and login: one this machine has used before is used again at once, and a new one is asked about.
// Nothing runs otherwise, and with nothing held this reads one folder that is not there.

import Gio from 'gi://Gio';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as MessageTray from 'resource:///org/gnome/shell/ui/messageTray.js';

import {parseRecord} from './lib/heldadapter.js';

Gio._promisify(Gio.File.prototype, 'load_contents_async');
Gio._promisify(Gio.File.prototype, 'enumerate_children_async');
Gio._promisify(Gio.FileEnumerator.prototype, 'next_files_async');
Gio._promisify(Gio.Subprocess.prototype, 'communicate_utf8_async');

const HELD = '/run/amethystora/adapter-hold/held';
const NET = '/sys/class/net';
const APPLY = '/usr/libexec/amethystora-net-guard-apply';
// No more records than a machine has ports
const MOST = 8;

// The records the person chose to leave off, kept across a lock so that they are not asked again
const left = new Set();

export class Adapters {
    enable() {
        this._cancel = new Gio.Cancellable();
        this._shown = new Set();
        this._look().catch(e => {
            if (!e.matches?.(Gio.IOErrorEnum, Gio.IOErrorEnum.CANCELLED))
                console.error(`Amethystora UI: adapters: ${e.message}`);
        });
    }

    disable() {
        this._cancel?.cancel();
        this._cancel = null;
        this._source?.destroy();
        this._source = null;
        this._shown = null;
    }

    async _names(path) {
        const list = await Gio.File.new_for_path(path).enumerate_children_async('standard::name',
            Gio.FileQueryInfoFlags.NONE, 0, this._cancel);
        return (await list.next_files_async(256, 0, this._cancel)).map(info => info.get_name());
    }

    async _read(path) {
        const [bytes] = await Gio.File.new_for_path(path).load_contents_async(this._cancel);
        return bytes.length > 512 ? '' : new TextDecoder().decode(bytes);
    }

    // The interface that has this index now
    async _interface(index) {
        for (const name of await this._names(NET)) {
            try {
                if ((await this._read(`${NET}/${name}/ifindex`)).trim() === index)
                    return name;
            } catch {}
        }
        return null;
    }

    async _run(argv) {
        const process = Gio.Subprocess.new(argv, Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_SILENCE);
        const [out] = await process.communicate_utf8_async(null, this._cancel);
        return {ok: process.get_successful(), out: out ?? ''};
    }

    async _look() {
        let records;
        try {
            records = await this._names(HELD);
        } catch (e) {
            if (e.matches?.(Gio.IOErrorEnum, Gio.IOErrorEnum.NOT_FOUND))
                return;
            throw e;
        }
        for (const index of records.filter(name => /^[0-9]{1,9}$/.test(name)).slice(0, MOST)) {
            const text = await this._read(`${HELD}/${index}`);
            const record = parseRecord(text);
            const name = record && await this._interface(index);
            if (!name)
                continue;
            // Let go already, by an earlier answer or by the person's own nmcli
            if (!(await this._run(['nmcli', '-g', 'GENERAL.STATE', 'device', 'show', name])).out.startsWith('10 '))
                continue;
            if (record.known)
                await this._use(name);
            else if (!left.has(`${index} ${text}`))
                this._ask(name, record.label, `${index} ${text}`);
        }
    }

    // NetworkManager uses it from now on. It lets the person at the screen say so for an adapter udev held back
    async _use(name) {
        await this._run(['nmcli', 'device', 'set', name, 'managed', 'yes']);
    }

    // A new one, which the person says to use: through the net guard's helper where the image has it, which
    // remembers the adapter too, and NetworkManager itself where that is refused or missing
    async _accept(name) {
        if (Gio.File.new_for_path(APPLY).query_exists(null) &&
            (await this._run(['pkexec', APPLY, 'hold-release', name])).ok)
            return;
        await this._use(name);
    }

    _ask(name, label, key) {
        if (this._shown.has(key))
            return;
        this._shown.add(key);
        if (!this._source) {
            this._source = new MessageTray.Source({title: _('Network'), iconName: 'network-wired-symbolic'});
            this._source.connect('destroy', () => (this._source = null));
            Main.messageTray.add(this._source);
        }
        const what = label || _('A network adapter');
        const notification = new MessageTray.Notification({
            source: this._source,
            title: _('A network adapter was plugged in while locked'),
            body: _('%s is not used until you say so. Unplugging it and plugging it in again uses it too.').format(what),
            resident: true,
            urgency: MessageTray.Urgency.CRITICAL,
        });
        notification.addAction(_('Leave it off'), () => {
            left.add(key);
            notification.destroy();
        });
        notification.addAction(_('Use it'), () => {
            this._accept(name).catch(e => console.error(`Amethystora UI: adapters: ${e.message}`));
            notification.destroy();
        });
        this._source.addNotification(notification);
    }
}
