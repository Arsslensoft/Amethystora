// Your projects (the key `projects`, on in the developer image): after `project:` (or `projects:`), the records of
// `ame dev open` whose name has what you typed. Enter opens one in a terminal, where anything that changed since you said
// yes to it is asked about. The names come from `amethystora-dev-project open --list`; nothing is kept or logged.

import Gio from 'gi://Gio';
import St from 'gi://St';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';

import {output} from './run.js';

const HELPER = '/usr/libexec/amethystora-dev-project';
const ASK = /^\s*projects?\s*:\s*(.*)$/iu;
const NAME = /^[a-z0-9][a-z0-9_-]{0,39}$/;

export class ProjectsProvider {
    constructor() {
        this.id = 'amethystora-projects';
        this.isRemoteProvider = false;
        this.canLaunchSearch = false;
    }

    async getInitialResultSet(terms, cancellable) {
        const asked = ASK.exec(terms.join(' '));
        if (!asked)
            return [];
        const printed = await output([HELPER, 'open', '--list'], cancellable);
        if (cancellable?.is_cancelled() || printed === null)
            return [];
        const wanted = asked[1].trim().toLowerCase();
        return printed.split('\n').filter(name => NAME.test(name) && name.includes(wanted));
    }

    getSubsearchResultSet(previous, terms, cancellable) {
        return this.getInitialResultSet(terms, cancellable);
    }

    getResultMetas(ids) {
        return Promise.resolve(ids.map(id => ({
            id,
            name: id,
            description: _('Its services, terminals and names'),
            createIcon: size => new St.Icon({icon_name: 'folder-symbolic', icon_size: size}),
            hint: _('Enter opens the project'),
        })));
    }

    filterResults(ids, max) {
        return ids.slice(0, max);
    }

    activateResult(id) {
        if (!NAME.test(id))
            return;
        // The name is an argument of the shell's, never part of its text; the window stays when something went wrong
        try {
            Gio.Subprocess.new(['xdg-terminal-exec', 'bash', '-c', '"$0" open "$1" || read -r _', HELPER, id],
                Gio.SubprocessFlags.NONE);
        } catch (e) {
            console.warn(`Amethystora UI: the search could not open a project: ${e.message}`);
        }
    }
}
