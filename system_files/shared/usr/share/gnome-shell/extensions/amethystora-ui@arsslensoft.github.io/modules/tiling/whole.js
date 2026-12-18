// The whole strip at once (R9-15, whole-strip, on). Super+Alt+W, or four fingers pinched together on the touchpad, zooms
// the strip out until all of it fits on the screen, in its order, over the workspace's wallpaper. Click a window to go to
// it at full size; type to find one by its app or its title (Enter goes to the first found); the arrow keys move the
// choice; Escape, the key again or four fingers spread go back to where you were.
//
// It draws the strip's own windows again, smaller: a clone of each window's actor for the windows nearest the chosen one
// (LIVE of them, drawn as they change), and a still of the rest (one picture each, taken when the view opens; a still
// turns live under the pointer). A clone adds no texture, but while one is shown its app keeps drawing, so the far
// windows stay still. Nothing of it exists while it is closed: every clone and still goes with the view. What is typed
// into its find box is in memory only, for as long as it is open.

import Clutter from 'gi://Clutter';
import GLib from 'gi://GLib';
import Mtk from 'gi://Mtk';
import Shell from 'gi://Shell';
import St from 'gi://St';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Background from 'resource:///org/gnome/shell/ui/background.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {config} from './config.js';
import {backgroundActor} from './backgrounds.js';

// How many windows are drawn live, nearest the chosen one first; the rest are stills
export const LIVE = 12;
// The open and the close take the overview's own time
const OPEN_MS = 250;
const CLOSE_MS = 150;
// Room round the strip, and above it for the find box, as shares of the screen
const SIDE = 0.04;
const TOP = 0.14;

// The scale and the place that fit a strip `width` x `height` into a screen `screen` ({width, height}), never larger than
// it is: {scale, x, y}, x and y from the screen's corner
export function fit(width, height, screen) {
    const roomWidth = screen.width * (1 - 2 * SIDE);
    const roomHeight = screen.height * (1 - TOP - SIDE);
    const scale = Math.min(1, roomWidth / Math.max(1, width), roomHeight / Math.max(1, height));
    return {
        scale,
        x: Math.round((screen.width - width * scale) / 2),
        y: Math.round(screen.height * TOP + (roomHeight - height * scale) / 2),
    };
}

// The windows drawn live: the LIVE nearest the chosen one in the strip's order (the chosen one first)
export function liveOnes(count, chosen, live = LIVE) {
    const order = [...Array(count).keys()].sort((a, b) => Math.abs(a - chosen) - Math.abs(b - chosen) || a - b);
    return new Set(order.slice(0, live));
}

// Whether a window's app or title holds what is typed (any case); nothing typed matches all
export function matches(query, ...texts) {
    const q = query.trim().toLowerCase();
    return !q || texts.some(text => (text ?? '').toLowerCase().includes(q));
}

export class Whole {
    constructor(engine) {
        this._engine = engine;
        this._view = null;
    }

    get open() {
        return !!this._view;
    }

    toggle() {
        if (this._view)
            this.close();
        else
            this.show();
    }

    show() {
        const engine = this._engine;
        if (!config.wholeStrip || this._view || Main.overview.visible || engine.session ||
            Main.actionMode !== Shell.ActionMode.NORMAL)
            return false;
        const strip = engine.activeStrip();
        const windows = strip?.windows.filter(w => !w.minimized) ?? [];
        if (windows.length === 0)
            return false;
        const monitor = Main.layoutManager.monitors[strip.monitor];
        if (!monitor)
            return false;
        // The strip from its start: each window where the strip puts it, less the scroll
        const geo = engine.geometry(strip);
        const left = geo.area.x + geo.scroll;
        let height = 0;
        for (const window of windows) {
            const rect = geo.rects.get(window);
            if (rect)
                height = Math.max(height, rect.y - monitor.y + rect.height);
        }
        const width = Math.max(geo.width, 1);
        const place = fit(width, height, monitor);

        const actor = new St.Widget({
            style_class: 'amethystora-tiling-whole', reactive: true, can_focus: true,
            x: monitor.x, y: monitor.y, width: monitor.width, height: monitor.height, opacity: 0,
        });
        // The workspace's wallpaper under the small strip, GNOME's own or the workspace's
        const ground = new St.Widget({reactive: true, width: monitor.width, height: monitor.height});
        actor.add_child(ground);
        const background = new Background.BackgroundManager({
            container: ground, monitorIndex: strip.monitor, controlPosition: false,
        });
        const own = backgroundActor(strip.workspace ?? global.workspace_manager.get_active_workspace());
        if (own) {
            own.set_size(monitor.width, monitor.height);
            ground.add_child(own);
        }
        ground.add_child(new St.Widget({
            style_class: 'amethystora-tiling-whole-shade', width: monitor.width, height: monitor.height,
        }));
        const board = new Clutter.Actor({x: left - monitor.x, y: 0, width, height});
        actor.add_child(board);

        const chosen = Math.max(0, windows.indexOf(strip.selected));
        const live = liveOnes(windows.length, chosen);
        const tracker = Shell.WindowTracker.get_default();
        const cards = windows.map((window, i) => {
            const rect = geo.rects.get(window);
            const source = window.get_compositor_private();
            if (!rect || !source)
                return null;
            const card = new St.Button({
                style_class: 'amethystora-tiling-whole-card', reactive: true, can_focus: false,
                x: rect.x - left, y: rect.y - monitor.y, width: rect.width, height: rect.height,
            });
            const inner = new St.Widget({clip_to_allocation: true, width: rect.width, height: rect.height});
            card.set_child(inner);
            const frame = window.get_frame_rect();
            const buffer = window.get_buffer_rect();
            // Every window is a clone while the view opens; the far ones become stills once it has (_settle)
            const drawing = this._clone(source);
            drawing.set_position(buffer.x - frame.x, buffer.y - frame.y);
            inner.add_child(drawing);
            const entry = {
                window, card, inner, drawing, live: live.has(i), source, offset: [buffer.x - frame.x, buffer.y - frame.y],
                app: tracker.get_window_app(window)?.get_name() ?? '', title: window.get_title() ?? '',
            };
            card.connect('clicked', () => this.close(window));
            // A still turns live under the pointer
            card.connect('notify::hover', () => {
                if (card.hover && !entry.live)
                    this._liven(entry);
            });
            board.add_child(card);
            return entry;
        }).filter(Boolean);

        const find = new St.Entry({
            style_class: 'amethystora-tiling-whole-find', can_focus: true,
            hint_text: _('Type to find a window'), x_expand: false,
        });
        find.set_width(Math.round(Math.min(monitor.width * 0.4, 560)));
        find.set_position(Math.round((monitor.width - find.width) / 2), Math.round(monitor.height * TOP * 0.35));
        actor.add_child(find);

        // Under the top bar, which stays in view meanwhile
        Main.layoutManager.uiGroup.insert_child_below(actor, Main.layoutManager.panelBox);
        // Its keys only while it is open; GNOME's own keys wait meanwhile, as they do for a popup
        const grab = Main.pushModal(actor, {actionMode: Shell.ActionMode.POPUP});
        engine.boxHidden++;
        engine.updateBox(strip);
        const view = {strip, actor, board, background, cards, find, grab, chosen: cards.findIndex(c => c.window === strip.selected)};
        this._view = view;

        find.clutter_text.connect('text-changed', () => this._filter());
        // The view's keys before the find box has them: the rest is typed into it
        actor.connect('captured-event', (a, event) => event.type() === Clutter.EventType.KEY_PRESS
            ? this._key(event) : Clutter.EVENT_PROPAGATE);
        // A click beside every window goes back (the wallpaper is under the windows, never their parent)
        ground.connect('button-release-event', () => {
            this.close();
            return Clutter.EVENT_STOP;
        });
        global.stage.set_key_focus(find.clutter_text);
        Main.overview.connectObject('showing', () => this.close(), this);
        this._mark();

        // From the strip as it is to the whole of it: the wallpaper comes in as the windows get smaller
        actor.ease({opacity: 255, duration: OPEN_MS / 2, mode: Clutter.AnimationMode.EASE_OUT_QUAD});
        board.ease({
            x: place.x, y: place.y, scale_x: place.scale, scale_y: place.scale,
            duration: OPEN_MS, mode: Clutter.AnimationMode.EASE_OUT_QUAD,
            onComplete: () => this._settle(view),
        });
        return true;
    }

    // The view is open: the windows beyond the live ones become one picture each, as they are drawn at its scale
    _settle(view) {
        if (this._view !== view)
            return;
        for (const entry of view.cards) {
            if (entry.live)
                continue;
            const still = this._still(entry.inner);
            if (!still)
                continue;
            entry.inner.add_child(still);
            entry.drawing.destroy();
            entry.drawing = still;
        }
    }

    _clone(source) {
        return new Clutter.Clone({source});
    }

    // A picture of what the screen shows where `inner` is (a window drawn small, so a small picture), sized as `inner`;
    // null when it cannot be had. A window the strip has scrolled off the screen is not drawn by itself, so the picture
    // is taken of its clone, from the stage.
    _still(inner) {
        try {
            const [x, y] = inner.get_transformed_position();
            const [width, height] = inner.get_transformed_size();
            if (width < 1 || height < 1)
                return null;
            const rect = new Mtk.Rectangle({x: Math.round(x), y: Math.round(y), width: Math.round(width), height: Math.round(height)});
            const content = global.stage.paint_to_content(rect, 1, global.stage.get_color_state?.() ?? null,
                Clutter.PaintFlag.NO_CURSORS);
            return content ? new Clutter.Actor({content, width: inner.width, height: inner.height}) : null;
        } catch (e) {
            console.warn(`Amethystora UI: the whole strip kept a window live: ${e.message}`);
            return null;
        }
    }

    _liven(entry) {
        if (!this._view)
            return;
        const drawing = this._clone(entry.source);
        drawing.set_position(...entry.offset);
        entry.inner.add_child(drawing);
        entry.drawing.destroy();
        entry.drawing = drawing;
        entry.live = true;
    }

    _found() {
        const view = this._view;
        const q = view.find.get_text();
        return view.cards.filter(card => matches(q, card.app, card.title));
    }

    _filter() {
        const view = this._view;
        if (!view)
            return;
        const found = new Set(this._found());
        for (const card of view.cards)
            card.card.opacity = found.has(card) ? 255 : 60;
        if (!found.has(view.cards[view.chosen]))
            view.chosen = view.cards.indexOf([...found][0] ?? view.cards[view.chosen]);
        this._mark();
    }

    _mark() {
        const view = this._view;
        view.cards.forEach((card, i) => {
            if (i === view.chosen)
                card.card.add_style_pseudo_class('checked');
            else
                card.card.remove_style_pseudo_class('checked');
        });
    }

    _key(event) {
        const view = this._view;
        if (!view)
            return Clutter.EVENT_PROPAGATE;
        const symbol = event.get_key_symbol();
        if (symbol === Clutter.KEY_Escape || this._engine.tiling.keys?.actionFor(event) === 'whole-strip') {
            this.close();
            return Clutter.EVENT_STOP;
        }
        if (symbol === Clutter.KEY_Return || symbol === Clutter.KEY_KP_Enter) {
            this.close(view.cards[view.chosen]?.window ?? null);
            return Clutter.EVENT_STOP;
        }
        const step = {[Clutter.KEY_Left]: -1, [Clutter.KEY_Right]: 1, [Clutter.KEY_Up]: -1, [Clutter.KEY_Down]: 1}[symbol];
        if (step) {
            const found = this._found();
            const at = found.indexOf(view.cards[view.chosen]);
            const next = found[Math.max(0, Math.min(found.length - 1, at + step))];
            if (next)
                view.chosen = view.cards.indexOf(next);
            this._mark();
            return Clutter.EVENT_STOP;
        }
        return Clutter.EVENT_PROPAGATE;
    }

    // Closes the view; to `window` at full size when one was picked, else back where the strip was
    close(window = null) {
        const view = this._view;
        if (!view)
            return;
        this._view = null;
        Main.overview.disconnectObject(this);
        try {
            Main.popModal(view.grab);
        } catch (e) {
            console.warn(`Amethystora UI: the whole strip's grab was not released: ${e.message}`);
        }
        this._engine.boxHidden--;
        if (window && this._engine.info(window)?.strip && !window.minimized) {
            // Picked here: no other app's jump (back.js)
            this._engine.steeredAt = GLib.get_monotonic_time() / 1000;
            Main.activateWindow(window);
        }
        else if (view.strip.selected)
            this._engine.updateBox(view.strip);
        view.actor.reactive = false;
        view.actor.ease({
            opacity: 0, duration: CLOSE_MS, mode: Clutter.AnimationMode.EASE_OUT_QUAD,
            onStopped: () => {
                view.background.destroy();
                view.actor.destroy();
            },
        });
    }

    // The tiling stops: the view goes at once (its fade's end takes the actors with it)
    destroy() {
        const view = this._view;
        this.close();
        view?.actor.remove_all_transitions();
    }
}
