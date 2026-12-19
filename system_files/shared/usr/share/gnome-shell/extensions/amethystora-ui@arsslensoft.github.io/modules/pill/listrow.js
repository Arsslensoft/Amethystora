// The heading and the row of the calendar's own groups (Later, Muted, Just dismissed): the one look, in the classes
// amethystora-pill-later-*.

import Clutter from 'gi://Clutter';
import Pango from 'gi://Pango';
import St from 'gi://St';

// In capitals, as the board's small headings
export function listHeading(text) {
    return new St.Label({style_class: 'amethystora-pill-later-heading', text: text.toLocaleUpperCase()});
}

// An icon, a title, a line of words (and a second, when there is one) and a button; run() when it is pressed. A null
// action makes a row without a button.
export function listRow(gicon, title, text, action, run, more = '') {
    const row = new St.BoxLayout({style_class: 'amethystora-pill-later-row', x_expand: true});
    row.add_child(new St.Icon({
        style_class: 'amethystora-pill-later-icon',
        icon_size: 26,
        ...(gicon ? {gicon} : {icon_name: 'application-x-executable-symbolic'}),
        y_align: Clutter.ActorAlign.CENTER,
    }));
    const words = new St.BoxLayout({orientation: Clutter.Orientation.VERTICAL, x_expand: true,
        y_align: Clutter.ActorAlign.CENTER});
    const first = new St.Label({style_class: 'amethystora-pill-later-title', text: title});
    first.clutter_text.ellipsize = Pango.EllipsizeMode.END;
    words.add_child(first);
    if (more) {
        const second = new St.Label({style_class: 'amethystora-pill-later-text', text: more});
        second.clutter_text.ellipsize = Pango.EllipsizeMode.END;
        words.add_child(second);
    }
    words.add_child(new St.Label({style_class: 'amethystora-pill-later-text', text}));
    row.add_child(words);
    if (action) {
        const link = new St.Button({
            style_class: 'amethystora-pill-later-link',
            label: action,
            can_focus: true,
            y_align: Clutter.ActorAlign.CENTER,
            accessible_name: `${action}: ${title}`,
        });
        link.connect('clicked', () => run());
        row.add_child(link);
    }
    return row;
}
