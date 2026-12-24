// Amethystora's own, under the Apache License 2.0 (not part of Clipboard Indicator): the text actions of a history item
// (plans/ui-ideas/spec-tools.md, R6-13 and R6-14). An item's actions button opens "Make a new copy": the text as pretty
// JSON, in upper, lower or title case, with its spaces trimmed, on one line or with its web address decoded, each a
// new item of the history and what the clipboard holds, and a count of its characters and words. A text short enough
// can be shown as a QR code, which Amethystora UI's tools module draws (and hides while the screen is shared).
//
// Plain functions of the text already held: nothing is sent or run. Its words are in the image's own catalog,
// domain amethystora, and never set as markup.
//
// On the developer image, a copied token or base64 also offers Decode (the search's developer answers): what it gives is
// put on the clipboard named secret, and never becomes an item of the history.

import Clutter from 'gi://Clutter';
import GLib from 'gi://GLib';
import GObject from 'gi://GObject';
import Pango from 'gi://Pango';
import St from 'gi://St';
import Gettext from 'gettext';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as ModalDialog from 'resource:///org/gnome/shell/ui/modalDialog.js';

const Domain = Gettext.domain('amethystora');
const _ = Domain.gettext.bind(Domain);
const ngettext = Domain.ngettext.bind(Domain);

// Past this, only the count is offered: a change of a large text is not worth holding twice
const LONGEST = 1024 * 1024;
// Pretty JSON indents every item by how deep it is, so a small text of brackets nested deep, with many items at the
// bottom, becomes a text of gigabytes: it is offered to this depth only
const DEEPEST = 32;
const UI = 'amethystora-ui@arsslensoft.github.io';

function locale() {
    const name = GLib.get_language_names_with_category('LC_CTYPE')[0] ?? 'C';
    const tag = name.split(/[.@]/)[0].replace('_', '-');
    return tag === 'C' || tag === 'POSIX' ? undefined : tag;
}

function lines(text) {
    return text.split('\n').length;
}

// Whether JSON's brackets nest deeper than that, in one pass; a bracket in a string is not one
function nestsDeeper(json) {
    let depth = 0;
    let inString = false;
    for (let at = 0; at < json.length; at++) {
        const character = json[at];
        if (inString) {
            if (character === '\\')
                at++;
            else if (character === '"')
                inString = false;
        } else if (character === '"') {
            inString = true;
        } else if (character === '[' || character === '{') {
            if (++depth > DEEPEST)
                return true;
        } else if (character === ']' || character === '}') {
            depth--;
        }
    }
    return false;
}

// Each action that changes the text: [id, label, detail, result]
export function actionsFor(text) {
    if (typeof text !== 'string' || text === '' || text.length > LONGEST)
        return [];
    const tag = locale();
    const found = [];
    const add = (id, label, result, detail = '') => {
        if (typeof result === 'string' && result !== '' && result !== text)
            found.push({id, label, detail, result});
    };
    const trimmed = text.trim();
    if (/^[[{]/.test(trimmed) && !nestsDeeper(trimmed)) {
        try {
            const pretty = JSON.stringify(JSON.parse(trimmed), null, 2);
            const count = lines(pretty);
            add('json', _('Pretty JSON'), pretty, ngettext('%d line', '%d lines', count).format(count));
        } catch {}
    }
    add('upper', _('UPPER CASE'), text.toLocaleUpperCase(tag));
    add('lower', _('lower case'), text.toLocaleLowerCase(tag));
    add('title', _('Title Case'), text.toLocaleLowerCase(tag).replace(/(^|[^\p{L}\p{M}\p{N}'’])(\p{L})/gu,
        (all, before, letter) => before + letter.toLocaleUpperCase(tag)));
    // No pattern on the text lets a run be taken again from each of its characters: on a long run of spaces or line breaks
    // that is the square of it in steps, in the compositor, on a copy somebody else made (audit 2026-12-23, H-2)
    add('trim', _('Trim spaces'), text.split('\n').map(line => line.replace(/[ \t ]+/g, ' ').trim()).join('\n')
        .replace(/^\n+|(?<!\n)\n+$/g, ''));
    add('line', _('One line'), text.replace(/\s+/g, run => run.includes('\n') ? ' ' : run).trim());
    if (/%[0-9A-Fa-f]{2}/.test(text)) {
        add('url', _('Decode a web address'), text.replace(/(?:%[0-9A-Fa-f]{2})+/g, run => {
            try {
                return decodeURIComponent(run);
            } catch {
                return run;
            }
        }));
    }
    return found;
}

// "41 characters · 3 words", with the lines when there are more than one
export function countOf(text) {
    const characters = [...text].length;
    const words = (text.match(/\S+/gu) ?? []).length;
    const parts = [ngettext('%d character', '%d characters', characters).format(characters),
        ngettext('%d word', '%d words', words).format(words)];
    const count = lines(text);
    if (count > 1)
        parts.push(ngettext('%d line', '%d lines', count).format(count));
    return parts.join(' · ');
}

function toolsModule() {
    return Main.extensionManager.lookup(UI)?.stateObj?.modules?.get('tools') ?? null;
}

function devAnswers() {
    return Main.extensionManager.lookup(UI)?.stateObj?.modules?.get('search')?.devAnswers ?? null;
}

export const TextActionsDialog = GObject.registerClass(
class TextActionsDialog extends ModalDialog.ModalDialog {
    // onCopy(text) makes the new item; onClose() runs once it is closed whatever was picked
    _init(text, onCopy, onClose) {
        super._init({styleClass: 'ci-text-actions-dialog', destroyOnClose: true});
        this._onCopy = onCopy;
        this.connect('closed', () => onClose?.());

        const title = new St.Label({style_class: 'ci-text-actions-title', text: _('Make a new copy')});
        this.contentLayout.add_child(title);
        const first = (text.split('\n').find(line => line.trim()) ?? text).trim().slice(0, 200);
        const preview = new St.Label({style_class: 'ci-text-actions-preview', text: first});
        preview.clutter_text.use_markup = false;
        preview.clutter_text.ellipsize = Pango.EllipsizeMode.END;
        this.contentLayout.add_child(preview);

        const list = new St.BoxLayout({style_class: 'ci-text-actions-list', orientation: Clutter.Orientation.VERTICAL});
        this.textActions = actionsFor(text);
        for (const action of this.textActions)
            list.add_child(this._row(action.label, action.detail, () => this._copy(action.result)));
        // What a copied token or base64 holds: never a new item of the history
        const dev = devAnswers();
        this.decoded = dev?.decode(text) ?? [];
        for (const answer of this.decoded) {
            list.add_child(this._row(_('Decode, kept out of the history'), answer.description.split(' · ')[0], () => {
                this.close();
                dev.copySecret(answer.copy);
            }));
        }
        const tools = toolsModule();
        if (tools?.canShowQrCode?.(text)) {
            list.add_child(this._row(_('Show as QR code'), '', () => {
                this.close();
                tools.showQrCode(text);
            }));
            this.qr = true;
        }
        // Share… (R9-05): the same sheet as Files' and a screenshot's, for a link or a note, while its key is on
        const share = tools?.share;
        if (share && text.trim() !== '') {
            list.add_child(this._row(_('Share…'), '', () => {
                this.close();
                const sent = /^https?:\/\/\S+$/.test(text.trim()) ? share.show([text.trim()]) : share.showText(text);
                sent.catch(e => console.warn(`Amethystora Clipboard: the share sheet did not open: ${e.message}`));
            }));
            this.share = true;
        }
        this.contentLayout.add_child(list);
        const count = new St.Label({style_class: 'ci-text-actions-count', text: countOf(text)});
        this.contentLayout.add_child(count);

        this.setButtons([{label: _('Close'), action: () => this.close(), key: Clutter.KEY_Escape, default: true}]);
    }

    _row(label, detail, action) {
        const row = new St.BoxLayout({x_expand: true});
        const name = new St.Label({text: label, x_expand: true, y_align: Clutter.ActorAlign.CENTER});
        row.add_child(name);
        if (detail)
            row.add_child(new St.Label({style_class: 'ci-text-actions-detail', text: detail, y_align: Clutter.ActorAlign.CENTER}));
        const button = new St.Button({style_class: 'ci-text-actions-row', child: row, can_focus: true, x_expand: true});
        button.accessible_name = label;
        button.connect('clicked', action);
        return button;
    }

    _copy(result) {
        this.close();
        this._onCopy(result);
    }
});
