// Measure anything on the screen (R9-13, the screenshot key `measure`, on, with no key of its own). From the screenshot
// tool's Measure button, or "Measure" in search, the pointer becomes a ruler: lines run from it to the nearest edges
// around it and a label gives the space between them in screen pixels. Drag to measure a box; click to copy what the
// label says; Escape or a right click puts the ruler away.
//
// The edges are found in a still of the screen taken when the ruler opens (edges.js), held in memory only while it is
// open and dropped when it closes: never written, never logged. The copies made on the way (the encoded picture, the
// pixbuf) are let go at once, and the collector is asked to run when the ruler closes. Nothing runs while the ruler is
// closed. Screens coming or going put the ruler away: its still is of the screens as they were.

import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import Shell from 'gi://Shell';
import St from 'gi://St';
import System from 'system';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';

import {boxSize, edgesAt} from './edges.js';

Gio._promisify(Shell.Screenshot.prototype, 'screenshot_stage_to_content');
Gio._promisify(Shell.Screenshot, 'composite_to_stream');

// A press that moves less than this (logical pixels) is a click
const CLICK = 4;
// The label's place from the pointer
const LABEL_AT = [14, 18];

// The still of the whole stage as pixels, and how many of them make one logical pixel. texture/scale: what the
// screenshot tool already froze; without them a still is taken now.
export async function takeStill(texture = null, scale = 0) {
    if (!texture) {
        const [content, stageScale] = await new Shell.Screenshot().screenshot_stage_to_content();
        texture = content.get_texture();
        scale = stageScale;
    }
    // GNOME gives a still's pixels only through its composite, which also encodes it into the stream: that copy is
    // taken back from the stream and let go at once, and so is the pixbuf once its pixels are read
    const stream = Gio.MemoryOutputStream.new_resizable();
    let pixbuf = await Shell.Screenshot.composite_to_stream(texture, 0, 0, -1, -1, scale, null, 0, 0, 1, stream);
    stream.close(null);
    stream.steal_as_bytes();
    const still = {
        width: pixbuf.get_width(), height: pixbuf.get_height(), rowstride: pixbuf.get_rowstride(),
        channels: pixbuf.get_n_channels(), data: pixbuf.read_pixel_bytes().toArray(), scale: scale || 1,
    };
    pixbuf = null;
    System.gc();
    return still;
}

export class Ruler {
    // still: takeStill()'s; onClosed: called once, when the ruler is put away
    constructor(still, onClosed) {
        this._still = still;
        this._onClosed = onClosed;
        this._press = null;
        this._box = null;

        this.actor = new St.Widget({
            reactive: true, can_focus: true, style_class: 'amethystora-measure',
            x: 0, y: 0, width: global.stage.width, height: global.stage.height,
        });
        this._across = new St.Widget({style_class: 'amethystora-measure-line', height: 1});
        this._down = new St.Widget({style_class: 'amethystora-measure-line', width: 1});
        this._frame = new St.Widget({style_class: 'amethystora-measure-box', visible: false});
        this._label = new St.Label({style_class: 'amethystora-measure-label', text: ''});
        this._label.clutter_text.use_markup = false;
        for (const child of [this._frame, this._across, this._down, this._label])
            this.actor.add_child(child);
        Main.uiGroup.add_child(this.actor);
        try {
            this._grab = Main.pushModal(this.actor, {actionMode: Shell.ActionMode.POPUP});
        } catch (e) {
            this._grab = null;
        }
        if (!this._grab) {
            // Without the keyboard and the pointer the ruler could not be put away: it does not open
            console.error('Amethystora UI: Measure: the screen could not be held');
            this.close();
            return;
        }
        Main.layoutManager.connectObject('monitors-changed', () => this.close(), this);
        // The pointer is the ruler's cross while it is over it (the actor's own pointer, as GNOME 50 and 51 have it)
        this.actor.cursor_type = Clutter.CursorType.CROSSHAIR;
        this.actor.grab_key_focus();
        this.actor.connect('motion-event', (actor, event) => this._moved(event));
        this.actor.connect('button-press-event', (actor, event) => this._pressed(event));
        this.actor.connect('button-release-event', (actor, event) => this._released(event));
        this.actor.connect('key-press-event', (actor, event) => {
            if (event.get_key_symbol() === Clutter.KEY_Escape)
                this.close();
            return Clutter.EVENT_STOP;
        });
        const [x, y] = global.get_pointer();
        this._measure(x, y);
    }

    get open() {
        return !!this.actor;
    }

    // For the checklist and the lab: what the label says now
    get text() {
        return this._label?.text ?? '';
    }

    close() {
        if (!this.actor)
            return;
        Main.layoutManager.disconnectObject(this);
        if (this._grab)
            Main.popModal(this._grab);
        this._grab = null;
        this.actor.destroy();
        this.actor = null;
        // The still goes with the ruler, and the collector is asked to let its memory go now
        this._still = null;
        System.gc();
        const onClosed = this._onClosed;
        this._onClosed = null;
        onClosed?.();
    }

    _moved(event) {
        const [x, y] = event.get_coords();
        if (this._press) {
            if (Math.abs(x - this._press.x) >= CLICK || Math.abs(y - this._press.y) >= CLICK)
                this._press.dragged = true;
            if (this._press.dragged)
                this._drawBox(this._press.x, this._press.y, x, y);
        } else if (!this._box) {
            this._measure(x, y);
        } else {
            this._moveLabel(x, y);
        }
        return Clutter.EVENT_STOP;
    }

    _pressed(event) {
        if (event.get_button() === Clutter.BUTTON_SECONDARY) {
            this.close();
            return Clutter.EVENT_STOP;
        }
        const [x, y] = event.get_coords();
        this._press = {x, y, dragged: false};
        return Clutter.EVENT_STOP;
    }

    _released(event) {
        const press = this._press;
        this._press = null;
        if (!press || event.get_button() !== Clutter.BUTTON_PRIMARY)
            return Clutter.EVENT_STOP;
        const [x, y] = event.get_coords();
        if (press.dragged) {
            // The box stays until the next click, which copies it
            this._drawBox(press.x, press.y, x, y);
            return Clutter.EVENT_STOP;
        }
        this._copy();
        // A click after a box goes back to the lines
        if (this._box) {
            this._box = null;
            this._frame.visible = false;
            this._measure(x, y);
        }
        return Clutter.EVENT_STOP;
    }

    _copy() {
        const text = this._size;
        if (!text)
            return;
        St.Clipboard.get_default().set_text(St.ClipboardType.CLIPBOARD, text);
        this._label.text = _('Copied: %s').format(text);
    }

    // The lines to the nearest edges around (x, y), in the stage's logical pixels
    _measure(x, y) {
        const scale = this._still.scale;
        const edges = edgesAt(this._still, x * scale, y * scale);
        if (!edges)
            return;
        this._across.visible = this._down.visible = true;
        this._across.set_position(edges.left / scale, Math.floor(y));
        this._across.width = Math.max(1, (edges.right + 1 - edges.left) / scale);
        this._down.set_position(Math.floor(x), edges.top / scale);
        this._down.height = Math.max(1, (edges.bottom + 1 - edges.top) / scale);
        this._show(edges.right - edges.left + 1, edges.bottom - edges.top + 1, x, y);
    }

    _drawBox(x0, y0, x1, y1) {
        const scale = this._still.scale;
        this._box = {x0, y0, x1, y1};
        this._across.visible = this._down.visible = false;
        this._frame.visible = true;
        this._frame.set_position(Math.min(x0, x1), Math.min(y0, y1));
        this._frame.set_size(Math.max(1, Math.abs(x1 - x0)), Math.max(1, Math.abs(y1 - y0)));
        const {width, height} = boxSize(x0 * scale, y0 * scale, x1 * scale, y1 * scale);
        this._show(width, height, x1, y1);
    }

    _show(width, height, x, y) {
        this._size = _('%d × %d px').format(width, height);
        this._label.text = this._size;
        this._moveLabel(x, y);
    }

    // Beside the pointer, inside the screen
    _moveLabel(x, y) {
        const w = this._label.width, h = this._label.height;
        const left = Math.min(x + LABEL_AT[0], global.stage.width - w - 4);
        const top = Math.min(y + LABEL_AT[1], global.stage.height - h - 4);
        this._label.set_position(Math.max(0, Math.round(left)), Math.max(0, Math.round(top)));
    }
}
