// Developer answers in search (D15, the key dev-answers, off; the developer image turns it on): devanswers.js reads what
// is typed, and Enter copies the row. What was decoded out of a token or the like is copied named secret, so that the
// shell's readers of the clipboard (Amethystora Clipboard's history, the phone link) refuse it; it is never kept here
// longer than the search.

import GLib from 'gi://GLib';
import St from 'gi://St';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';

import {localeTag, numericLocale} from './calc.js';
import {devAnswers} from './devanswers.js';

// Where the shell's readers of the clipboard find the text they must refuse (pill/code.js says why it is this way)
const SECRET = Symbol.for('amethystora.clipboard.secret');

const CHECKSUMS = {md5: GLib.ChecksumType.MD5, sha1: GLib.ChecksumType.SHA1, sha256: GLib.ChecksumType.SHA256, sha512: GLib.ChecksumType.SHA512};

// What devanswers.js needs of the session
export function devTools() {
    const env = Object.fromEntries(['LC_ALL', 'LC_NUMERIC', 'LANG'].map(name => [name, GLib.getenv(name)]));
    return {
        now: Date.now(),
        locale: localeTag(numericLocale(env)),
        hash: (kind, text) => GLib.compute_checksum_for_string(CHECKSUMS[kind], text, -1),
        uuid: () => GLib.uuid_string_random(),
        _,
    };
}

// Copies without the clipboard history or the phone taking it
export function copySecret(text) {
    globalThis[SECRET] = text;
    St.Clipboard.get_default().set_text(St.ClipboardType.CLIPBOARD, text);
}

export class DevProvider {
    constructor() {
        this.id = 'amethystora-dev-answers';
        this.isRemoteProvider = false;
        this.canLaunchSearch = false;
        this._found = [];
    }

    // The field's own text: GNOME splits at every space (answers.js)
    _text(terms) {
        const typed = Main.overview.searchEntry?.get_text()?.trim() ?? '';
        return typed.split(/\s+/u).join(' ') === terms.join(' ') ? typed : terms.join(' ');
    }

    getInitialResultSet(terms) {
        this._found = devAnswers(this._text(terms), devTools());
        return Promise.resolve(this._found.map((_answer, i) => `${i}`));
    }

    getSubsearchResultSet(previous, terms) {
        return this.getInitialResultSet(terms);
    }

    getResultMetas(ids) {
        return Promise.resolve(ids.map(id => {
            const answer = this._found[Number(id)];
            if (!answer)
                return {id, name: id};
            return {
                id, name: answer.name, description: answer.description, symbol: 'utilities-terminal-symbolic',
                // GNOME copies a result's clipboardText itself: a secret one has none, and activateResult copies it
                ...answer.secret ? {hint: _('Enter copies it, kept out of the history')}
                    : {clipboardText: answer.copy, hint: _('Enter copies it')},
            };
        }));
    }

    filterResults(ids, max) {
        return ids.slice(0, max);
    }

    activateResult(id) {
        const answer = this._found[Number(id)];
        if (answer?.secret)
            copySecret(answer.copy);
    }

    // For the clipboard's text actions: what a copied text decodes to, and the copy the history refuses
    decode(text) {
        return devAnswers(text, devTools()).filter(answer => answer.secret);
    }

    copySecret(text) {
        copySecret(text);
    }

    destroy() {
        this._found = [];
    }
}
