// Quick settings at any screen height. GNOME means to cap the menu at the height of the work area (panelMenu.js puts a
// max-height on menu.actor), but for quick settings that actor is an empty holder of the menu, and the menu grows past
// the bottom of the screen: on a screen 768 high, with the tiles, Focus, the sliders and the theme block, the row of
// Screenshot, Lock, Settings and Power was below it. Here GNOME's grid goes into a scroll view, as high as the screen
// leaves room for under the top bar, and the row of buttons is kept under it, outside, where nothing scrolls it away.
// Where the menu fits, nothing scrolls and nothing looks different. The scroll bar runs down the menu's right edge, in
// its padding, not over the tiles (quick.css moves that padding into the grid's view and the row of buttons).
//
// GNOME lays the menus of its tiles (Wi-Fi's networks, the sound outputs) over the grid, under their tile, at a place it
// works out again only when the grid moves (quickSettings.js, updateOffset on notify::y): a scroll moves the grid within
// the view without moving it as Clutter counts, so each scroll says the grid moved. A tile's menu is kept in sight as it
// opens, and the grid does not scroll while it is open. Power's menu, which GNOME hangs under the Power button, would
// hang from the grid's top now that the button is out of the grid: it goes in the room GNOME's grid makes at its end
// for a menu no row holds, just over the row of buttons, where it was when the row was the grid's last.
// A layer that follows the grid in the same way (arrange mode's handles) is clipped to what the view shows. The
// keyboard's focus is kept in sight. Everything goes back where GNOME had it when the module stops.

import Clutter from 'gi://Clutter';
import GObject from 'gi://GObject';
import Meta from 'gi://Meta';
import St from 'gi://St';

import {ensureActorVisibleInScrollView} from 'resource:///org/gnome/shell/misc/animationUtils.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

// What is left free under the menu, above the work area's end (logical pixels)
const MARGIN = 8;
// The least the scroll view shows, on a screen too short for anything (two rows of tiles; logical pixels)
const LEAST = 120;

export class Fit {
    // MENU: GNOME's QuickSettingsMenu; SYSTEM: its SystemItem, the row of buttons
    constructor(menu, system) {
        this._menu = menu;
        this._grid = menu._grid;
        this._system = system;
        this._clipped = new Set();
        this._watched = new Set();
        this._overflowing = false;
        // The open tile's menu and Power's that are followed, what their handlers are connected with, and what each
        // does when what may be scrolled to changes
        this._tile = null;
        this._tileOwner = {};
        this._tileUpper = null;
        this._power = null;
        this._powerOwner = {};
        this._powerUpper = null;
        this._later = 0;
        const box = menu.box;
        this._gridIndex = box.get_children().indexOf(this._grid);
        // The row's place in the grid and its span, to put it back as it was
        this._systemIndex = this._grid.get_children().indexOf(system);
        this._span = this._grid.layout_manager.nColumns ?? 2;

        this._scroll = new St.ScrollView({
            style_class: 'amethystora-quick-scroll',
            hscrollbar_policy: St.PolicyType.NEVER,
            vscrollbar_policy: St.PolicyType.AUTOMATIC,
            overlay_scrollbars: true,
            x_expand: true,
            y_expand: true,
        });
        this._view = new St.BoxLayout({
            style_class: 'amethystora-quick-view',
            orientation: Clutter.Orientation.VERTICAL,
            x_expand: true,
        });
        this._scroll.child = this._view;

        box.remove_child(this._grid);
        this._view.add_child(this._grid);
        box.insert_child_at_index(this._scroll, Math.max(this._gridIndex, 0));
        this._grid.remove_child(system);
        box.insert_child_above(system, this._scroll);
        system.add_style_class_name('amethystora-quick-footer');
        box.add_style_class_name('amethystora-quick-fit');

        // Connected by id, not tracked: St disposes of the adjustment before the view's destroy, and a tracker that
        // let go of it then would touch a disposed object
        const adjustment = this._adjustment = this._scroll.vadjustment;
        this._adjustmentIds = [
            adjustment.connect('notify::value', () => this._scrolled()),
            adjustment.connect('notify::upper', () => {
                this._resized();
                this._tileUpper?.();
                this._powerUpper?.();
            }),
            adjustment.connect('notify::page-size', () => this._resized()),
        ];
        this._scroll.connectObject('notify::allocation', () => this._clip(), this);

        // The tiles' menus, and Power's; a tile that comes later is watched as it comes
        for (const actor of this._grid.get_children())
            this._watch(actor);
        this._watch(system);
        this._grid.connectObject('child-added', (grid, actor) => this._watch(actor), this);
    }

    // Back to the top, as the menu opens
    top() {
        if (this._adjustment && this._adjustment.value !== 0)
            this._adjustment.value = 0;
    }

    // While open, the keyboard's focus is kept in sight, and the height follows the work area
    opened(open) {
        if (open) {
            this._limit();
            this.top();
            // Measured again before the first frame: on the first open, what is around the grid is not all styled yet
            this._later ||= global.compositor.get_laters().add(Meta.LaterType.BEFORE_REDRAW, () => {
                this._later = 0;
                this._limit();
                return false;
            });
            global.stage.connectObject('notify::key-focus', () => this._focusMoved(), this);
            global.display.connectObject('workareas-changed', () => this._limit(), this);
            this._scroll.enable_mouse_scrolling = !this._anyOpen();
        } else {
            this._dropLater();
            global.stage.disconnectObject(this);
            global.display.disconnectObject(this);
            this._scroll.enable_mouse_scrolling = true;
        }
    }

    _dropLater() {
        if (this._later) {
            global.compositor.get_laters().remove(this._later);
            this._later = 0;
        }
    }

    _watch(actor) {
        const menu = actor.menu;
        if (!menu || this._watched.has(menu))
            return;
        this._watched.add(menu);
        menu.connectObject(
            'open-state-changed', (m, isOpen) => this._tileMenu(actor, menu, isOpen),
            'destroy', () => {
                menu.disconnectObject(this);
                this._watched.delete(menu);
            },
            this);
    }

    _anyOpen() {
        for (const menu of this._watched) {
            if (menu.isOpen)
                return true;
        }
        return false;
    }

    // A wheel over the dimmed grid would carry an open menu off: the grid stays put while any is open
    _tileMenu(actor, menu, isOpen) {
        this._scroll.enable_mouse_scrolling = !this._anyOpen();
        if (menu === this._system.menu) {
            if (isOpen)
                this._followPower(menu);
        } else if (isOpen) {
            this._followTile(actor, menu);
        } else if (this._tile === menu.actor) {
            this._unfollowTile();
        }
    }

    // As a tile's menu opens under it, the grid scrolls as much as it takes for the tile and the menu to show (as far
    // as they fit; the tile first)
    _followTile(actor, menu) {
        this._unfollowTile();
        const shown = menu.actor;
        this._tile = shown;
        const follow = () => this._reveal(actor, shown);
        shown.connectObject('notify::height', follow, this._tileOwner);
        // The grid's height, so what may be scrolled to, catches up with the menu's a layout later
        this._tileUpper = follow;
        follow();
    }

    _unfollowTile() {
        const shown = this._tile;
        if (!shown)
            return;
        this._tile = null;
        this._tileUpper = null;
        shown.disconnectObject(this._tileOwner);
    }

    // Power's menu sits at the grid's end, over the row of buttons, until it is hidden (it closes shrinking back into
    // the row); a tile's menu opened meanwhile leaves it where it is
    _followPower(menu) {
        const shown = menu.actor;
        if (this._power === shown)
            return;
        this._unfollowPower();
        this._power = shown;
        const place = () => this._rise(menu);
        shown.connectObject(
            'notify::height', place,
            'notify::visible', () => {
                if (!shown.visible)
                    this._unfollowPower();
            },
            this._powerOwner);
        this._grid.connectObject('notify::height', place, this._powerOwner);
        this._powerUpper = place;
        place();
    }

    _unfollowPower() {
        const shown = this._power;
        if (!shown)
            return;
        this._power = null;
        this._powerUpper = null;
        shown.disconnectObject(this._powerOwner);
        this._grid?.disconnectObject(this._powerOwner);
        if (shown.translation_y !== 0)
            shown.translation_y = 0;
    }

    _reveal(actor, shown) {
        const a = this._adjustment;
        if (!a || actor.get_parent() !== this._grid)
            return;
        const top = actor.y;
        const bottom = top + actor.height + shown.height;
        let value = a.value;
        if (bottom > value + a.page_size)
            value = bottom - a.page_size;
        if (top < value)
            value = top;
        if (value !== a.value)
            a.value = value;
    }

    // Power's menu at the end of the grid, in the room GNOME's grid makes for an open menu (its height counts the
    // menus' layer), and that end scrolled into sight while it is open (not as it closes: the menu may close after
    // quick settings did, and the next open starts at the top). A menu taller than the view keeps its top in sight
    _rise(menu) {
        const a = this._adjustment;
        if (!a)
            return;
        const shown = menu.actor;
        // Where GNOME puts the menu (a constraint, under the Power button), which the actor's y says only a layout later
        const source = menu.sourceActor;
        const under = source ? source.y + source.height : shown.y;
        const end = this._grid.height;
        if (menu.isOpen && end > a.value + a.page_size)
            a.value = end - a.page_size;
        const translation = Math.round(Math.max(end - shown.height, a.value) - under);
        if (shown.translation_y !== translation)
            shown.translation_y = translation;
    }

    // ACTOR, which follows the grid, shows only what the scroll view does (ON false: all of it again)
    clip(actor, on) {
        if (on) {
            this._clipped.add(actor);
            actor.connectObject('destroy', () => this._clipped.delete(actor), this);
            this._clip();
        } else if (this._clipped.delete(actor)) {
            actor.disconnectObject(this);
            actor.remove_clip();
        }
    }

    // Whether the menu is taller than it may be: what scrolls is more than what shows
    get overflowing() {
        const a = this._adjustment;
        return !!a && a.upper - a.lower > a.page_size + 0.5;
    }

    get scroll() {
        return this._scroll;
    }

    // As high as the screen leaves room for, between the bar the menu hangs from and the work area's other end, on the
    // bar's monitor: under a top bar from its bottom (which may be over the work area when the bar hides by itself) to
    // the work area's end; over a bottom bar from the work area's top to the bar's top. All of that, less what is
    // around the grid (the menu's padding and border, the row of buttons), which the menu's height less the scroll
    // view's own is. Sizes are in the stage's pixels, the max-height in logical ones
    _limit() {
        if (!this._scroll)
            return;
        const layout = Main.layoutManager;
        const source = this._menu.sourceActor;
        const index = source ? layout.findIndexForActor(source) : -1;
        const area = layout.getWorkAreaForMonitor(index >= 0 ? index : layout.primaryIndex);
        let start = area.y;
        let end = area.y + area.height;
        if (source?.mapped) {
            const [, y] = source.get_transformed_position();
            const [, height] = source.get_transformed_size();
            if (Number.isFinite(y) && Number.isFinite(height)) {
                if (this._menu._boxPointer?.arrowSide === St.Side.BOTTOM)
                    end = Math.min(end, y);
                else
                    start = Math.max(start, y + height);
            }
        }
        const holder = this._menu._boxPointer ?? this._menu.box;
        const [, whole] = holder.get_preferred_height(-1);
        const [, scrolled] = this._scroll.get_preferred_height(-1);
        const scale = St.ThemeContext.get_for_stage(global.stage).scale_factor || 1;
        const free = end - start - (whole - scrolled);
        const room = Math.max(LEAST, Math.floor(free / scale) - MARGIN);
        const style = `max-height: ${room}px;`;
        if (this._scroll.style !== style)
            this._scroll.style = style;
    }

    _scrolled() {
        // GNOME works out where its tile menus and their layer go when the grid moves: a scroll moves it
        this._grid.notify('y');
        this._clip();
    }

    // The edges fade only while there is more to scroll to (the fade draws the view off screen first)
    _resized() {
        const overflowing = this.overflowing;
        if (overflowing === this._overflowing)
            return;
        this._overflowing = overflowing;
        if (overflowing)
            this._scroll.add_style_class_name('amethystora-quick-overflow');
        else
            this._scroll.remove_style_class_name('amethystora-quick-overflow');
    }

    _clip() {
        if (!this._clipped.size || !this._adjustment)
            return;
        const top = this._adjustment.value;
        const height = this._adjustment.page_size || this._scroll.height;
        for (const actor of this._clipped)
            actor.set_clip(-actor.width, top - 1, 3 * actor.width, height + 2);
    }

    _focusMoved() {
        const focus = global.stage.key_focus;
        if (focus && this._grid.contains(focus))
            ensureActorVisibleInScrollView(this._scroll, focus);
    }

    destroy() {
        this._dropLater();
        global.stage.disconnectObject(this);
        global.display.disconnectObject(this);
        this._unfollowTile();
        this._unfollowPower();
        for (const id of this._adjustmentIds) {
            if (GObject.signal_handler_is_connected(this._adjustment, id))
                this._adjustment.disconnect(id);
        }
        this._adjustmentIds = [];
        this._adjustment = null;
        this._scroll.disconnectObject(this);
        this._grid.disconnectObject(this);
        for (const menu of this._watched)
            menu.disconnectObject(this);
        this._watched.clear();
        for (const actor of this._clipped) {
            actor.disconnectObject(this);
            actor.remove_clip();
        }
        this._clipped.clear();

        const box = this._menu.box;
        const system = this._system;
        box.remove_style_class_name('amethystora-quick-fit');
        system.remove_style_class_name('amethystora-quick-footer');
        if (system.get_parent() === box)
            box.remove_child(system);
        if (!system.get_parent()) {
            this._grid.add_child(system);
            this._grid.layout_manager.child_set_property(this._grid, system, 'column-span', this._span);
            if (this._systemIndex >= 0)
                this._grid.set_child_at_index(system, Math.min(this._systemIndex, this._grid.get_n_children() - 1));
        }
        const at = box.get_children().indexOf(this._scroll);
        this._view.remove_child(this._grid);
        box.insert_child_at_index(this._grid, at >= 0 ? at : Math.max(this._gridIndex, 0));
        this._scroll.destroy();
        this._scroll = null;
        this._view = null;
        this._grid.notify('y');
        this._menu = null;
        this._grid = null;
        this._system = null;
    }
}
