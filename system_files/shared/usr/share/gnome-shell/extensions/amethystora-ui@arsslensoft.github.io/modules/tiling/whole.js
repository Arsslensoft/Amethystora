// The whole strip at once (R9-15, whole-strip, on). Super+Alt+W, or four fingers pinched together on the touchpad, zooms
// the strip out until all of it fits on the screen, in its order, over the workspace's wallpaper. Click a window to go to
// it at full size; type to find one by its app or its title (Enter goes to the first found); the arrow keys move the
// choice; Escape, the key again or four fingers spread go back to where you were.
//
// It draws the strip's own windows again, smaller: a clone of each window's actor for the windows nearest the chosen one
// (LIVE of them, drawn as they change), and a still of the rest (one picture each, as the screen shows it small, taken
// one window at a time once the view has opened, nearest the chosen one first, so no frame carries them all; a still is
// live under the pointer, and a still again when the pointer leaves it, so no more than one is live beyond the LIVE). A clone adds no texture, but while one is shown its app keeps drawing, so a far window has
// one for a single frame, just long enough to be seen and photographed (a window the strip has scrolled off is not
// drawn by itself, so a picture of the window's own actor would be empty). Nothing of it exists while it is closed: every clone and still goes with the view, and the keyboard goes back to the
// window with its input method. A window that closes while it is open loses its card; a change of screens or of
// workspace closes it. What is typed into its find box is in memory only, for as long as it is open. Four
// fingers spread close it: the pinch is read on the view, which holds the grab the stage's handler would never hear.

import Clutter from 'gi://Clutter';
import GLib from 'gi://GLib';
import Mtk from 'gi://Mtk';
import Shell from 'gi://Shell';
import St from 'gi://St';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Background from 'resource:///org/gnome/shell/ui/background.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {giveBackTextInput} from '../emoji/paste.js';
import {config} from './config.js';
import {backgroundActor} from './backgrounds.js';

// How many windows are drawn live, nearest the chosen one first; the rest are stills
export const LIVE = 12;
// How far four fingers pinch together to open the view, and spread apart to close it (a share of where they began)
export const PINCH_IN = 0.92;
export const SPREAD_OUT = 1.08;
// The frame of the chosen window, and its corners, in screen pixels (the board is scaled, so the card is told more)
const FRAME = 6;
const CORNER = 12;
// The most a picture's longer side is, in pixels, whatever the monitor's scale: its memory stays small
const STILL_MAX = 1200;
// How many steps a clone waits to be laid out before its window is left live
const ALLOCATION_TRIES = 8;
// Between one still and the next, in milliseconds: about a frame
const STILL_MS = 20;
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
        // How many windows are drawn live (a test sets it)
        this.live = LIVE;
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
        const live = liveOnes(windows.length, chosen, this.live);
        const tracker = Shell.WindowTracker.get_default();
        const cards = windows.map((window, i) => {
            const rect = geo.rects.get(window);
            const source = window.get_compositor_private();
            if (!rect || !source)
                return null;
            // The frame is the same size on the screen however far the strip is zoomed out, and it is drawn outside the
            // window: the card is larger by the frame on every side, so the window inside it is whole
            const frameWidth = Math.ceil(FRAME / place.scale);
            const card = new St.Button({
                style_class: 'amethystora-tiling-whole-card', reactive: true, can_focus: false,
                x: rect.x - left - frameWidth, y: rect.y - monitor.y - frameWidth,
                width: rect.width + 2 * frameWidth, height: rect.height + 2 * frameWidth,
                style: `border-width: ${frameWidth}px; border-radius: ${Math.ceil(CORNER / place.scale)}px;`,
            });
            const inner = new St.Widget({clip_to_allocation: true, width: rect.width, height: rect.height});
            card.set_child(inner);
            const frame = window.get_frame_rect();
            const buffer = window.get_buffer_rect();
            // The near windows are clones; the far ones are empty cards until their still is taken (_stills), so that
            // no far app is made to draw for the view for longer than that
            const entry = {
                window, card, inner, drawing: null, live: live.has(i), source, offset: [buffer.x - frame.x, buffer.y - frame.y],
                app: tracker.get_window_app(window)?.get_name() ?? '', title: window.get_title() ?? '', distance: Math.abs(i - chosen),
                far: !live.has(i), done: false, gone: false,
            };
            if (entry.live) {
                entry.drawing = this._clone(source);
                entry.drawing.set_position(...entry.offset);
                inner.add_child(entry.drawing);
            }
            card.connect('clicked', () => this.close(window));
            // A still turns live under the pointer, and is a still again when it leaves
            card.connect('notify::hover', () => {
                if (!entry.far)
                    return;
                if (card.hover)
                    this._liven(entry);
                else if (entry.live)
                    this._rest(entry);
            });
            board.add_child(card);
            entry.board = board;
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
        const view = {strip, actor, board, background, cards, find, grab, opened: false, chosen: cards.findIndex(c => c.window === strip.selected), scale: place.scale};
        this._view = view;
        // A window that closes loses its card
        for (const entry of cards)
            entry.window.connectObject('unmanaging', () => this._gone(entry), view);

        find.clutter_text.connect('text-changed', () => this._filter());
        // The view's keys before the find box has them: the rest is typed into it
        actor.connect('captured-event', (a, event) => {
            const type = event.type();
            if (type === Clutter.EventType.KEY_PRESS)
                return this._key(event);
            return type === Clutter.EventType.TOUCHPAD_PINCH ? this._pinch(event) : Clutter.EVENT_PROPAGATE;
        });
        // A click beside every window goes back (the wallpaper is under the windows, never their parent)
        ground.connect('button-release-event', () => {
            this.close();
            return Clutter.EVENT_STOP;
        });
        global.stage.set_key_focus(find.clutter_text);
        Main.overview.connectObject('showing', () => this.close(), this);
        // Another screen, or another workspace, is not what this view shows
        Main.layoutManager.connectObject('monitors-changed', () => this.close(), this);
        global.workspace_manager.connectObject('active-workspace-changed', () => this.close(), this);
        this._mark();

        // From the strip as it is to the whole of it: the wallpaper comes in as the windows get smaller
        actor.ease({opacity: 255, duration: OPEN_MS / 2, mode: Clutter.AnimationMode.EASE_OUT_QUAD});
        board.ease({
            x: place.x, y: place.y, scale_x: place.scale, scale_y: place.scale,
            duration: OPEN_MS, mode: Clutter.AnimationMode.EASE_OUT_QUAD,
            onComplete: () => {
                view.opened = true;
                this._stills(view);
            },
        });
        return true;
    }

    // The view is open: the windows beyond the live ones get one picture each, taken at the scale they are shown at. One
    // every STILL_MS: a clone is put in a card, the frame after it is photographed and taken away, and the next card's
    // clone put in. A timer exists only while there are cards to do.
    _stills(view) {
        if (this._view !== view)
            return;
        const waiting = view.cards.filter(entry => !entry.live).sort((a, b) => a.distance - b.distance);
        let next = 0, current = null, tries = 0;
        const step = () => {
            if (this._view !== view) {
                view.stills = 0;
                return GLib.SOURCE_REMOVE;
            }
            try {
                if (current && !current.gone && !current.live && !current.done) {
                    // A clone is photographed once it has been laid out: before that it paints nothing; one that is
                    // not after ALLOCATION_TRIES steps is left live
                    if (!(current.drawing.has_allocation() && current.inner.has_allocation())) {
                        if (++tries < ALLOCATION_TRIES)
                            return GLib.SOURCE_CONTINUE;
                        current.live = true;
                    } else {
                        this._photograph(current);
                    }
                }
                current = null;
                tries = 0;
                while (next < waiting.length && (waiting[next].live || waiting[next].done || waiting[next].gone))
                    next++;
                if (next >= waiting.length) {
                    view.stills = 0;
                    return GLib.SOURCE_REMOVE;
                }
                current = waiting[next++];
                current.drawing = this._clone(current.source);
                current.drawing.set_position(...current.offset);
                current.inner.add_child(current.drawing);
                return GLib.SOURCE_CONTINUE;
            } catch (e) {
                console.warn(`Amethystora UI: the whole strip's pictures stopped: ${e.message}`);
                view.stills = 0;
                return GLib.SOURCE_REMOVE;
            }
        };
        if (waiting.length)
            view.stills = GLib.timeout_add(GLib.PRIORITY_LOW, STILL_MS, step);
    }

    // The card's clone drawn small, as a picture in its place; the clone stays (the window live) when none can be had
    _photograph(entry) {
        const clone = entry.drawing;
        // As it is shown, not as a search has dimmed it
        const opacity = entry.card.opacity;
        entry.card.opacity = 255;
        const content = this._still(entry.inner);
        entry.card.opacity = opacity;
        if (!content) {
            entry.live = true;
            return;
        }
        entry.inner.add_child(content);
        clone.destroy();
        entry.drawing = content;
        entry.live = false;
        entry.done = true;
    }

    // A far card the pointer has left: its clone is photographed again, and goes
    _rest(entry) {
        const view = this._view;
        if (!view || entry.gone || !entry.drawing?.has_allocation())
            return;
        if (!view.opened) {
            // The view is still fading in: no picture of it now; the card goes back to waiting for its turn
            entry.drawing.destroy();
            entry.drawing = null;
            entry.live = false;
            return;
        }
        this._photograph(entry);
    }

    // The window of a card is closing: the card goes, and the choice with it
    _gone(entry) {
        const view = this._view;
        if (!view || entry.gone)
            return;
        entry.gone = true;
        entry.window.disconnectObject(view);
        const at = view.cards.indexOf(entry);
        view.cards.splice(at, 1);
        entry.card.destroy();
        if (!view.cards.length) {
            this.close();
            return;
        }
        if (at < view.chosen || view.chosen >= view.cards.length)
            view.chosen = Math.max(0, Math.min(view.chosen - 1, view.cards.length - 1));
        this._filter();
    }

    _clone(source) {
        return new Clutter.Clone({source});
    }

    // A picture of what the screen shows where `inner` is (a window drawn small, so a small picture), sized as `inner`;
    // null when it cannot be had
    _still(inner) {
        try {
            const [x, y] = inner.get_transformed_position();
            const [width, height] = inner.get_transformed_size();
            if (width < 1 || height < 1)
                return null;
            // At the monitor's scale, as the live ones beside it are drawn, and never a large picture
            const monitor = Main.layoutManager.monitors[this._view.strip.monitor];
            const scale = Math.min(monitor?.geometry_scale ?? 1, STILL_MAX / Math.max(width, height));
            const rect = new Mtk.Rectangle({x: Math.round(x), y: Math.round(y), width: Math.round(width), height: Math.round(height)});
            const content = global.stage.paint_to_content(rect, scale, global.stage.get_color_state?.() ?? null,
                Clutter.PaintFlag.NO_CURSORS);
            return content ? new Clutter.Actor({content, width: inner.width, height: inner.height}) : null;
        } catch (e) {
            console.warn(`Amethystora UI: the whole strip kept a window live: ${e.message}`);
            return null;
        }
    }

    _liven(entry) {
        if (!this._view || entry.live || entry.gone)
            return;
        const drawing = this._clone(entry.source);
        drawing.set_position(...entry.offset);
        entry.inner.add_child(drawing);
        entry.drawing?.destroy();
        entry.drawing = drawing;
        entry.live = true;
    }

    // Four fingers on the touchpad while the view is open: spread apart closes it; the rest of the gesture is the view's
    // (a gesture that opened it never closes it, and none reaches the windows or GNOME)
    _pinch(event) {
        const view = this._view;
        if (!view || event.get_touchpad_gesture_finger_count() !== 4)
            return Clutter.EVENT_PROPAGATE;
        const phase = event.get_gesture_phase();
        if (phase === Clutter.TouchpadGesturePhase.BEGIN)
            view.spread = config.gestures;
        else if (phase !== Clutter.TouchpadGesturePhase.UPDATE)
            view.spread = false;
        else if (view.spread && event.get_gesture_pinch_scale() >= SPREAD_OUT) {
            view.spread = false;
            this.close();
        }
        return Clutter.EVENT_STOP;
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
            if (i === view.chosen) {
                card.card.add_style_pseudo_class('checked');
                // Its frame is over the neighbours', which it reaches into when the strip is far zoomed out
                card.board?.set_child_above_sibling(card.card, null);
            } else {
                card.card.remove_style_pseudo_class('checked');
            }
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
        if (view.stills)
            GLib.source_remove(view.stills);
        view.stills = 0;
        Main.overview.disconnectObject(this);
        Main.layoutManager.disconnectObject(this);
        global.workspace_manager.disconnectObject(this);
        for (const entry of view.cards)
            entry.window.disconnectObject(view);
        try {
            Main.popModal(view.grab);
        } catch (e) {
            console.warn(`Amethystora UI: the whole strip's grab was not released: ${e.message}`);
        }
        // The find box held the keyboard: it goes to the window, and the window gets its input method back
        global.stage.set_key_focus(null);
        giveBackTextInput();
        this._engine.boxHidden--;
        if (window && this._engine.info(window)?.strip && !window.minimized) {
            // Picked here: no other app's jump (back.js)
            this._engine.steeredAt = GLib.get_monotonic_time() / 1000;
            Main.activateWindow(window);
        }
        else if (view.strip.selected && [...this._engine.strips?.() ?? []].includes(view.strip))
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
