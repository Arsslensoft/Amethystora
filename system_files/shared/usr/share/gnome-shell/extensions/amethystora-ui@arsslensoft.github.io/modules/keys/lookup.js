// Look it up (R9-04): one key (Super+Alt+U as the image ships it, the keys module's `look-up`) gives the meaning of the word that is
// selected, in a small card by the pointer: its kind, what it means, an example and words like it, from the dictionary that ships with
// the image (WordNet's, English only) and nowhere else. Nothing leaves the machine and nothing is kept.
//
// The selection is the primary selection, asked for only when the key is pressed (St.Clipboard hands it over on that call, and nothing
// watches it). It goes to /usr/libexec/amethystora-dictionary on that process's standard input, never a command line, and the answer
// comes back as one line: a short process, started by the press, gone with its answer, run asynchronously. The word and the meaning live
// in the card's labels while it is open: never in a file or a log (Memory), and the card is destroyed when it closes or the module stops.
//
// A modal grab holds the keyboard while the card is up: any key, or a click, closes it.

import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Pango from 'gi://Pango';
import Shell from 'gi://Shell';
import St from 'gi://St';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {readSelection} from '../agent/selection.js';

import {SHOWN_SENSES, asked, read} from './lookuplogic.js';

const HELPER = '/usr/libexec/amethystora-dictionary';
// An answer is waited for this long (ms): the dictionary answers in about 20
const PATIENCE = 3000;

Gio._promisify(Gio.Subprocess.prototype, 'communicate_utf8_async');

export class LookUp {
    // closed(): the card went away, so that its owner lets go of it
    constructor(closed) {
        this._closed = closed;
    }

    get open() {
        return !!this._root;
    }

    // The key: the card closes if it is up; else the selection is asked for and looked up. The selection is read through Mutter's own transfer with
    // a size (agent/selection.js: 16 KB at most, cleaned, a timeout), never whole: an app that owns it cannot make the shell read a book, or wait for ever
    press() {
        if (this._root) {
            this.close();
            return;
        }
        if (this._reading)
            return;
        const reading = new Gio.Cancellable();
        this._reading = reading;
        readSelection(reading).then(text => {
            if (this._reading !== reading)
                return;
            this._reading = null;
            const word = asked(text);
            if (word === null) {
                Main.osdWindowManager.showAll(Gio.ThemedIcon.new('accessories-dictionary-symbolic'),
                    text ? _('Select one word to look up') : _('Select a word first'));
                return;
            }
            this._look(word);
        }).catch(() => {
            this._reading = null;
        });
    }

    async _look(word) {
        // One at a time: a lookup still going is given up for this one
        this._cancellable?.cancel();
        const cancellable = new Gio.Cancellable();
        this._cancellable = cancellable;
        let process = null;
        let answer = null;
        let patience = GLib.timeout_add(GLib.PRIORITY_DEFAULT, PATIENCE, () => {
            patience = 0;
            cancellable.cancel();
            return GLib.SOURCE_REMOVE;
        });
        try {
            process = new Gio.Subprocess({argv: [HELPER],
                flags: Gio.SubprocessFlags.STDIN_PIPE | Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_SILENCE});
            process.init(null);
            const [out] = await process.communicate_utf8_async(word, cancellable);
            answer = read((out ?? '').trim());
        } catch {
            // No helper, or no dictionary, or too slow: told below, with nothing of the word
        } finally {
            if (patience)
                GLib.source_remove(patience);
            if (cancellable.is_cancelled())
                process?.force_exit();
        }
        if (this._cancellable !== cancellable)
            return;
        this._cancellable = null;
        if (answer === null) {
            Main.osdWindowManager.showAll(Gio.ThemedIcon.new('accessories-dictionary-symbolic'), _('The dictionary could not be read'));
            return;
        }
        this._show(answer);
    }

    _show(answer) {
        const monitor = Main.layoutManager.primaryMonitor;
        if (!monitor)
            return;
        const [pointerX, pointerY] = global.get_pointer();
        this._root = new St.Widget({name: 'amethystora-lookup', reactive: true, x: 0, y: 0, width: global.stage.width, height: global.stage.height});
        this._card = this._build(answer);
        this._root.add_child(this._card);
        Main.layoutManager.uiGroup.add_child(this._root);
        this._grab = Main.pushModal(this._root, {actionMode: Shell.ActionMode.POPUP});
        // Another grab holds the input: no card that nothing reaches
        if (this._grab.is_revoked()) {
            this.close();
            return;
        }
        this._root.connect('key-press-event', () => {
            this.close();
            return Clutter.EVENT_STOP;
        });
        this._root.connect('button-press-event', () => {
            this.close();
            return Clutter.EVENT_STOP;
        });
        this._root.connect('touch-event', (actor, event) => {
            if (event.type() === Clutter.EventType.TOUCH_BEGIN)
                this.close();
            return Clutter.EVENT_STOP;
        });
        this._grab.connect('notify::revoked', () => this.close());
        // Under the pointer, which is where the word was selected, kept inside the work area
        const area = Main.layoutManager.getWorkAreaForMonitor(global.display.get_current_monitor());
        const [, width] = this._card.get_preferred_width(-1);
        const [, height] = this._card.get_preferred_height(width);
        const x = Math.min(Math.max(area.x + 8, pointerX - 40), area.x + area.width - width - 8);
        const y = pointerY + 26 + height > area.y + area.height ? Math.max(area.y + 8, pointerY - 16 - height) : pointerY + 26;
        this._card.set_position(Math.round(x), Math.round(y));
    }

    close() {
        this._reading?.cancel();
        this._reading = null;
        if (this._cancellable) {
            this._cancellable.cancel();
            this._cancellable = null;
        }
        // The grab let go first: popping it announces its revoking, which comes back here
        const grab = this._grab;
        this._grab = null;
        if (grab)
            Main.popModal(grab);
        this._root?.destroy();
        this._root = null;
        this._card = null;
        const closed = this._closed;
        this._closed = null;
        closed?.();
    }

    _build(answer) {
        const card = new St.BoxLayout({style_class: 'amethystora-pill-mode', orientation: Clutter.Orientation.VERTICAL,
            accessible_name: _('Look it up')});
        const found = answer.found;
        const title = found === null ? answer.word : found !== answer.word ? `${answer.word} → ${found}` : found;
        card.add_child(new St.Label({style_class: 'amethystora-pill-mode-title', text: title}));
        if (found === null) {
            card.add_child(this._wrapped(_('No meaning found. The dictionary is English only.'), 'amethystora-pill-mode-body'));
        } else {
            for (const sense of answer.senses.slice(0, SHOWN_SENSES)) {
                const row = new St.BoxLayout({orientation: Clutter.Orientation.VERTICAL, style_class: 'amethystora-pill-mode-keys'});
                row.add_child(this._wrapped(`${sense.kind} · ${sense.meaning}`, 'amethystora-pill-mode-body'));
                if (sense.example)
                    row.add_child(this._wrapped(`“${sense.example}”`, 'amethystora-pill-mode-hint'));
                if (sense.also.length)
                    row.add_child(this._wrapped(_('Also: %s').format(sense.also.join(', ')), 'amethystora-pill-mode-hint'));
                card.add_child(row);
            }
        }
        card.add_child(new St.Label({style_class: 'amethystora-pill-mode-hint', text: _('WordNet, Princeton University · any key to close')}));
        return card;
    }

    _wrapped(text, styleClass) {
        const label = new St.Label({style_class: styleClass, text});
        label.clutter_text.line_wrap = true;
        label.clutter_text.line_wrap_mode = Pango.WrapMode.WORD_CHAR;
        label.clutter_text.ellipsize = Pango.EllipsizeMode.NONE;
        return label;
    }

    // For the suites: what the card shows
    state() {
        // Never the word itself (Memory): whether a card is up, and how long its title is
        return this._root ? {open: true, titleLength: this._card.get_first_child().text.length} : {open: false};
    }
}
