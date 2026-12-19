// The share sheet (R9-05): one dialog, the same from Files, a screenshot, a recording and the clipboard's menu. It lists the
// ways that work now first, then the ones that need setting up, each as a button; what a button does is share.js's. The sheet
// is made when it is asked for and gone when it closes: nothing of it stays, and the names it shows are never logged.

import Clutter from 'gi://Clutter';
import GObject from 'gi://GObject';
import Pango from 'gi://Pango';
import St from 'gi://St';

import {gettext as _, ngettext} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as ModalDialog from 'resource:///org/gnome/shell/ui/modalDialog.js';

import {baseName} from './shareways.js';

const COLUMNS = 4;
// The icon of each way, from the icon theme; the words are a function so that they follow the language at the moment of use
const WAYS = {
    phone: {icon: 'phone-symbolic', label: () => _('Phone')},
    computer: {icon: 'computer-symbolic', label: () => _('Nearby computer')},
    tv: {icon: 'video-display-symbolic', label: () => _('TV')},
    mail: {icon: 'mail-send-symbolic', label: () => _('Mail')},
    anyone: {icon: 'send-to-symbolic', label: () => _('To anyone')},
    qr: {icon: 'view-grid-symbolic', label: () => _('QR code')},
    copy: {icon: 'edit-copy-symbolic', label: () => _('Copy')},
    save: {icon: 'document-save-symbolic', label: () => _('Save to…')},
};

// What a way that is not ready needs, in a few words: it is still shown, and a click on it starts setting it up
const NEEDS = {
    phone: () => _('Not connected'),
    computer: () => _('Not connected'),
    tv: () => _('Set up first'),
    mail: () => _('No mail app'),
    anyone: () => _('Asks first'),
    save: () => _('Unavailable'),
};

// The title: what is shared, in words, never a folder
function titleOf(thing) {
    if (thing.kind === 'files') {
        return thing.items.length === 1
            ? _('Share %s').format(baseName(thing.items[0]))
            : ngettext('Share %d file', 'Share %d files', thing.items.length).format(thing.items.length);
    }
    return thing.kind === 'link' ? _('Share this link') : _('Share this note');
}

// A line under the title: what a link or note starts with, and what was left out
function detailOf(thing) {
    const parts = [];
    if (thing.kind !== 'files')
        parts.push(thing.items[0].replace(/\s+/g, ' ').trim().slice(0, 120));
    else if (thing.items.length > 1)
        parts.push(thing.items.slice(0, 3).map(baseName).join(', ') + (thing.items.length > 3 ? '…' : ''));
    if (thing.left > 0)
        parts.push(ngettext('%d thing could not be shared', '%d things could not be shared', thing.left).format(thing.left));
    return parts.join(' · ');
}

export const ShareSheet = GObject.registerClass(
class ShareSheet extends ModalDialog.ModalDialog {
    // THING is {kind, items, left} (shareways.js); WAYS the list shareways.ways() gave; CHOSEN(id) runs when a way is picked
    _init(thing, ways, chosen) {
        super._init({styleClass: 'amethystora-tools-share-dialog', destroyOnClose: true});
        this._chosen = chosen;
        const title = new St.Label({style_class: 'amethystora-tools-share-title', text: titleOf(thing)});
        title.clutter_text.use_markup = false;
        // A long name is cut in the middle, where the kind of file shows at its end
        title.clutter_text.ellipsize = Pango.EllipsizeMode.MIDDLE;
        this.contentLayout.add_child(title);
        const detail = detailOf(thing);
        if (detail) {
            const line = new St.Label({style_class: 'amethystora-tools-share-detail', text: detail});
            line.clutter_text.use_markup = false;
            line.clutter_text.ellipsize = Pango.EllipsizeMode.END;
            this.contentLayout.add_child(line);
        }
        this.buttons = [];
        let row = null;
        for (const way of ways) {
            const spec = WAYS[way.id];
            if (!spec)
                continue;
            if (!row || row.get_n_children() === COLUMNS) {
                row = new St.BoxLayout({style_class: 'amethystora-tools-share-row', x_expand: true});
                this.contentLayout.add_child(row);
            }
            row.add_child(this._button(way, spec));
        }
        this.setButtons([{label: _('Cancel'), action: () => this.close(), key: Clutter.KEY_Escape}]);
    }

    _button(way, spec) {
        const box = new St.BoxLayout({orientation: Clutter.Orientation.VERTICAL, x_align: Clutter.ActorAlign.CENTER});
        box.add_child(new St.Icon({icon_name: spec.icon, style_class: 'amethystora-tools-share-icon', x_align: Clutter.ActorAlign.CENTER}));
        const label = new St.Label({text: spec.label(), style_class: 'amethystora-tools-share-label', x_align: Clutter.ActorAlign.CENTER});
        label.clutter_text.ellipsize = Pango.EllipsizeMode.END;
        box.add_child(label);
        // What a way lacks, in a few words; Send to anyone says that it asks, whether or not it is set up
        const lacks = way.why === 'long' ? _('Too long for a mail') : (!way.ready || way.id === 'anyone') && NEEDS[way.id] ? NEEDS[way.id]() : '';
        if (lacks) {
            const note = new St.Label({text: lacks, style_class: 'amethystora-tools-share-note', x_align: Clutter.ActorAlign.CENTER});
            note.clutter_text.ellipsize = Pango.EllipsizeMode.END;
            box.add_child(note);
        }
        const button = new St.Button({
            style_class: way.ready ? 'amethystora-tools-share-way' : 'amethystora-tools-share-way amethystora-tools-share-way-later',
            child: box, can_focus: true, reactive: true, track_hover: true,
        });
        button.accessible_name = lacks ? `${spec.label()}, ${lacks}` : spec.label();
        button.connect('clicked', () => {
            this.close();
            this._chosen(way.id);
        });
        this.buttons.push({id: way.id, ready: way.ready, button});
        return button;
    }
});
