// Quick settings at any screen height. GNOME means to cap the menu at the height of the work area (panelMenu.js puts a
// max-height on menu.actor), but for quick settings that actor is an empty holder of the menu, and the menu grows past
// the bottom of the screen: on a screen 768 high, with the tiles, Focus, the sliders and the theme block, the row of
// Screenshot, Lock, Settings and Power was below it. Here GNOME's grid goes into a scroll view, as high as the work
// area leaves room for, and the row of buttons is kept under it, outside, where nothing scrolls it away. Where the menu
// fits, nothing scrolls and nothing looks different.
//
// GNOME lays the menus of its tiles (Wi-Fi's networks, Power's choices) over the grid, at a place it works out again
// only when the grid moves (quickSettings.js, updateOffset on notify::y): a scroll moves the grid within the view without
// moving it as Clutter counts, so each scroll says the grid moved; a tile's menu opening scrolls to the top first, where
// GNOME draws it, and the grid does not scroll while it is open. A layer that follows the grid in the same way (arrange
// mode's handles) is clipped to what the view shows. The keyboard's focus is kept in sight. Everything goes back where
// GNOME had it when the module stops.

import Clutter from 'gi://Clutter';
import St from 'gi://St';

import {ensureActorVisibleInScrollView} from 'resource:///org/gnome/shell/misc/animationUtils.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

// What is left free under the menu, above the work area's end
const MARGIN = 8;
// The least the scroll view shows, on a screen too short for anything (two rows of tiles)
const LEAST = 120;

export class Fit {
    // MENU: GNOME's QuickSettingsMenu; SYSTEM: its SystemItem, the row of buttons
    constructor(menu, system) {
        this._menu = menu;
        this._grid = menu._grid;
        this._system = system;
        this._clipped = new Set();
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
        this._view = new St.BoxLayout({orientation: Clutter.Orientation.VERTICAL, x_expand: true});
        this._scroll.child = this._view;

        box.remove_child(this._grid);
        this._view.add_child(this._grid);
        box.insert_child_at_index(this._scroll, Math.max(this._gridIndex, 0));
        this._grid.remove_child(system);
        box.insert_child_above(system, this._scroll);
        system.add_style_class_name('amethystora-quick-footer');

        this._adjustment = this._scroll.vadjustment;
        this._adjustment.connectObject('notify::value', () => this._scrolled(), this);
        this._scroll.connectObject('notify::allocation', () => this._clip(), this);
        this._watched = new Set();
    }

    // Back to the top, as the menu opens and as a tile's menu does
    top() {
        if (this._adjustment && this._adjustment.value !== 0)
            this._adjustment.value = 0;
    }

    // While open, the keyboard's focus is kept in sight, and the tiles' menus are followed
    opened(open) {
        if (open) {
            this._limit();
            this.top();
            global.stage.connectObject('notify::key-focus', () => this._focusMoved(), this);
            for (const actor of [...this._grid.get_children(), this._system]) {
                if (!actor.menu || this._watched.has(actor.menu))
                    continue;
                this._watched.add(actor.menu);
                actor.menu.connectObject('open-state-changed', (menu, isOpen) => this._tileMenu(isOpen), this);
            }
        } else {
            global.stage.disconnectObject(this);
            this._unwatch();
            this._scroll.enable_mouse_scrolling = true;
        }
    }

    // A tile's menu is drawn where the grid's top is (as GNOME dims the grid), and stays put while it is open: a wheel
    // over the dimmed grid would carry it off
    _tileMenu(isOpen) {
        if (isOpen)
            this.top();
        this._scroll.enable_mouse_scrolling = !isOpen;
    }

    _unwatch() {
        for (const menu of this._watched)
            menu.disconnectObject(this);
        this._watched.clear();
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

    // As high as the work area under the top bar leaves room for: all of it, less what is around the grid (the menu's
    // padding and border, the row of buttons), which the menu's height less the scroll view's own is. The menu hangs
    // from the top of the work area (the top bar's bottom), on the top bar's monitor
    _limit() {
        const layout = Main.layoutManager;
        const area = layout.getWorkAreaForMonitor(layout.primaryIndex);
        const holder = this._menu._boxPointer ?? this._menu.box;
        const [, whole] = holder.get_preferred_height(-1);
        const [, scrolled] = this._scroll.get_preferred_height(-1);
        const room = Math.max(LEAST, Math.floor(area.height - MARGIN - (whole - scrolled)));
        const style = `max-height: ${room}px;`;
        if (this._scroll.style !== style)
            this._scroll.style = style;
    }

    _scrolled() {
        // GNOME works out where its tile menus and their layer go when the grid moves: a scroll moves it
        this._grid.notify('y');
        this._clip();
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
        global.stage.disconnectObject(this);
        this._adjustment?.disconnectObject(this);
        this._adjustment = null;
        this._scroll.disconnectObject(this);
        this._unwatch();
        for (const actor of this._clipped) {
            actor.disconnectObject(this);
            actor.remove_clip();
        }
        this._clipped.clear();

        const box = this._menu.box;
        const system = this._system;
        system.remove_style_class_name('amethystora-quick-footer');
        if (system.get_parent() === box)
            box.remove_child(system);
        if (!system.get_parent()) {
            this._grid.add_child(system);
            this._grid.layout_manager.child_set_property(this._grid, system, 'column-span', this._span);
            if (this._systemIndex >= 0)
                this._grid.set_child_at_index(system, this._systemIndex);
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
