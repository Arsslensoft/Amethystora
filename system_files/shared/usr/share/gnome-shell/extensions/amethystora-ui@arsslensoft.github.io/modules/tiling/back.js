// Back to where you were (R8-09, back-after-jump, on as shipped). When the keyboard goes to a window that was wholly off the
// screen and the strip jumps to it (a link raised the browser, a notification its app, a file opened from a chat), the pill
// offers "Back to Text Editor" for a minute, and Super+Alt+Backspace (jump-back) does the same: the strip goes back to the
// window and the place it was in. Going back is a jump too, so the key a second time returns.
//
// Not a jump: moving along the strip with its keys (a navigation, or any of the tiling's own keys: Super+End to a window
// far along), a window picked in the whole strip, a window the person could see, a change made in the overview, and one
// chosen in a switcher or menu that holds the keyboard (Alt+Tab). One window and one strip place are kept, in memory, for
// KEEP_S; nothing runs meanwhile but the pill's own minute.

import GLib from 'gi://GLib';
import Shell from 'gi://Shell';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {config} from './config.js';

// How long the way back is offered, in seconds
export const KEEP_S = 60;
// A focus this soon after one of the tiling's own keys (or a pick in the whole strip) is that key's doing
export const STEERED_MS = 1000;

// Whether a change of the keyboard's window is a jump the strip made for another app: from a window the strip showed to one
// it did not show at all, outside a navigation and the overview
export function isJump({from, to, hidden, navigating, overview}) {
    return !!from && !!to && from !== to && hidden && !navigating && !overview;
}

export class Back {
    constructor(engine) {
        this._engine = engine;
        this._last = null;
    }

    // The keyboard is going to `window`, on `strip`, from `from`, the window the strip showed; `hidden`: it was off the screen
    focusing(window, strip, from, hidden) {
        if (!config.jumpBack || this._returning === window) {
            this._returning = null;
            return;
        }
        this._returning = null;
        const steered = GLib.get_monotonic_time() / 1000 - (this._engine.steeredAt ?? -Infinity) < STEERED_MS;
        const navigating = !!this._engine.session || steered || Main.modalCount > 0;
        if (!isJump({from, to: window, hidden, navigating, overview: Main.overview.visible}))
            return;
        const fromInfo = this._engine.info(from);
        if (!fromInfo?.strip)
            return;
        this._last = {window: from, strip: fromInfo.strip, scroll: fromInfo.strip.scroll, until: GLib.get_monotonic_time() + KEEP_S * 1e6};
        // A line saying a window waits (arrivals.js) is not replaced: the key still goes back
        const pill = this._engine.arrivals?.anyTold() ? null : this._engine.tiling._ext.modules?.get('pill');
        const name = Shell.WindowTracker.get_default().get_window_app(from)?.get_name() || _('the window you were in');
        this._notice = pill?.notice?.(_('Back to %s').format(name), 'go-previous-symbolic', KEEP_S, '', () => this.back()) ?? null;
    }

    _endNotice() {
        this._engine.tiling._ext.modules?.get('pill')?.endNotice?.(this._notice);
        this._notice = null;
    }

    // Super+Alt+Backspace, or the pill: to the window and the strip's place before the jump
    back() {
        const last = this._last;
        this._last = null;
        this._endNotice();
        if (!last || GLib.get_monotonic_time() > last.until)
            return false;
        const window = last.window;
        const info = this._engine.info(window);
        if (!info?.strip || window.minimized)
            return false;
        // Where the strip stood, so that the window comes back at the place it had
        if (info.strip === last.strip) {
            last.strip.scroll = last.scroll;
            info.lastX = null;
        }
        // The way back is itself a jump, offered by the key only: no second line in the pill
        this._returning = window;
        const before = global.display.focus_window;
        // Already the window with the keyboard: no change of focus follows, and nothing is waiting for one
        if (before === window)
            this._returning = null;
        Main.activateWindow(window);
        if (before && before !== window && this._engine.info(before)?.strip) {
            const strip = this._engine.info(before).strip;
            this._last = {window: before, strip, scroll: strip.scroll, until: GLib.get_monotonic_time() + KEEP_S * 1e6};
        }
        return true;
    }

    // The tiling stops: the line in the pill goes, and the way back with it
    disable() {
        this._last = null;
        this._returning = null;
        this._endNotice();
    }

    forget(window) {
        if (this._last?.window === window) {
            this._last = null;
            this._endNotice();
        }
    }
}
