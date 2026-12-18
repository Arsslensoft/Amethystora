// Every icon the same shape (R8-20, offered and off: the appgrid key `plates`). An app's icon that the icon theme does
// not draw itself, and whose drawing is a full square, a wide or tall logo, a small drawing or a disc that fills its
// square (shape.js), sits on a soft plate in the accent's tint, its drawing a little smaller inside, at the size it had.
// That holds wherever the shell asks an app for its icon: the dock, the app grid, search, and the windows' icons of the
// overview and the strip. An icon the person chose (looks.js) is left as it is, and so is an icon that is its maker's
// mark (logos.js, the list the icon packs keep away from): a plate behind a logo is a frame round it.
//
// Decided once for each icon of each theme: the icon is looked up in the theme, loaded at a small size by the theme's
// own loader in a worker thread, and its pixels looked at once. The answers are kept until the theme changes. An icon
// asked for before its answer is in is shown as it is, and gets its plate when the answer comes. Nothing runs per
// frame, and with the key off nothing is wrapped or kept.

import Gio from 'gi://Gio';
import Shell from 'gi://Shell';
import St from 'gi://St';

import {InjectionManager} from 'resource:///org/gnome/shell/extensions/extension.js';

import {drawnByTheme, oddShape} from './shape.js';
import {isLogo} from './logos.js';

const KEY = 'plates';
const PLATE_CLASS = 'amethystora-icon-plate';
// The size the drawing is looked at, and its share of the plate
const LOOK_AT = 48;
const INSIDE = 0.76;
const RADIUS = 0.26;
// The most icons answered: more apps than any account has
const MOST = 1000;

export class Plates {
    // settings: the appgrid's; looks: the account's own icons (appgrid/looks.js), whose wrap this one goes over
    constructor(settings, looks) {
        this._settings = settings;
        this._looks = looks;
    }

    enable() {
        this._settings.connectObject(`changed::${KEY}`, () => this._sync(), this);
        this._sync();
    }

    disable() {
        this._settings?.disconnectObject(this);
        this._stop();
        this._settings = null;
        this._looks = null;
    }

    get on() {
        return !!this._injections;
    }

    // For the lab and the checklist: how many icons are answered, and how many of them have a plate
    get stats() {
        const answers = [...this._answers?.values() ?? []];
        return {on: this.on, answered: answers.filter(a => a !== null).length, plated: answers.filter(Boolean).length,
            waiting: this._waiting?.size ?? 0};
    }

    _sync() {
        const want = this._settings.get_boolean(KEY);
        if (want && !this._injections)
            this._start();
        else if (!want && this._injections)
            this._stop();
    }

    _start() {
        this._answers = new Map();
        this._waiting = new Map();
        this._cancellable = new Gio.Cancellable();
        this._theme = new St.IconTheme();
        // The theme's own folders, where its drawings are
        St.TextureCache.get_default().connectObject('icon-theme-changed', () => this._themeChanged(), this);
        this._injections = new InjectionManager();
        const plates = this;
        this._injections.overrideMethod(Shell.App.prototype, 'create_icon_texture', original => function (size) {
            const texture = original.call(this, size);
            try {
                plates._dress(this, texture, size);
            } catch (e) {
                console.error(`Amethystora UI: appgrid: an icon's plate: ${e.message}`);
            }
            return texture;
        });
        this._looks?._refresh?.();
    }

    _stop() {
        St.TextureCache.get_default().disconnectObject(this);
        this._cancellable?.cancel();
        this._cancellable = null;
        const wasOn = !!this._injections;
        this._injections?.clear();
        this._injections = null;
        this._forgetWaiting();
        this._answers = null;
        this._waiting = null;
        this._theme = null;
        // Every icon drawn again, without its plate
        if (wasOn)
            this._looks?._refresh?.();
    }

    _themeChanged() {
        this._cancellable?.cancel();
        this._cancellable = new Gio.Cancellable();
        this._forgetWaiting();
        this._answers = new Map();
        this._theme = new St.IconTheme();
        this._looks?._refresh?.();
    }

    _forgetWaiting() {
        for (const textures of this._waiting?.values() ?? []) {
            for (const texture of textures)
                texture.disconnectObject(this);
        }
        this._waiting?.clear();
    }

    // The icon a texture of the app shows, and what it is known by: its file, or its names in the theme
    _iconOf(app) {
        const gicon = app.get_icon?.();
        if (gicon instanceof Gio.ThemedIcon)
            return {gicon, key: `n:${gicon.get_names().join(',')}`, names: gicon.get_names()};
        if (gicon instanceof Gio.FileIcon) {
            const name = gicon.get_file().get_basename()?.replace(/\.(png|svg|xpm)$/i, '') ?? '';
            return {gicon, key: `f:${gicon.get_file().get_uri()}`, names: [name]};
        }
        return null;
    }

    _dress(app, texture, size) {
        if (!(texture instanceof St.Icon) || !(size > 0))
            return;
        const id = app.get_id?.();
        // The person's own choice of icon stays as it is
        if (id && this._looks?._icons?.has(id))
            return;
        const icon = this._iconOf(app);
        if (!icon)
            return;
        // A maker's mark keeps its own shape, with nothing behind it
        if (isLogo(id, icon.names))
            return;
        const answer = this._answers.get(icon.key);
        if (answer === true) {
            plate(texture, size);
        } else if (answer === undefined) {
            let textures = this._waiting.get(icon.key);
            if (!textures) {
                textures = new Set();
                this._waiting.set(icon.key, textures);
                this._ask(icon);
            }
            textures.add(texture);
            texture.connectObject('destroy', () => textures.delete(texture), this);
            texture._amethystoraPlateSize = size;
        }
    }

    // Looked at once: the theme's file for the icon, loaded small in a worker thread, and its pixels
    _ask({gicon, key}) {
        if (this._answers.size >= MOST) {
            this._answer(key, false);
            return;
        }
        this._answers.set(key, null);
        const info = this._theme.lookup_by_gicon(gicon, LOOK_AT, St.IconLookupFlags.FORCE_SIZE);
        if (!info) {
            this._answer(key, false);
            return;
        }
        const file = info.get_filename();
        const themeName = St.Settings.get().gtk_icon_theme;
        if (file && drawnByTheme(file, themeName, this._theme.get_search_path())) {
            this._answer(key, false);
            return;
        }
        const cancellable = this._cancellable;
        info.load_icon_async(cancellable, (source, result) => {
            if (cancellable.is_cancelled() || this._cancellable !== cancellable)
                return;
            let odd = null;
            try {
                const pixbuf = source.load_icon_finish(result);
                odd = oddShape({
                    width: pixbuf.get_width(), height: pixbuf.get_height(), rowstride: pixbuf.get_rowstride(),
                    channels: pixbuf.get_n_channels(), alpha: pixbuf.get_has_alpha(),
                    data: pixbuf.read_pixel_bytes().toArray(),
                });
            } catch {
                odd = null;
            }
            this._answer(key, odd !== null);
        });
    }

    _answer(key, odd) {
        this._answers.set(key, odd);
        const textures = this._waiting.get(key);
        this._waiting.delete(key);
        for (const texture of textures ?? []) {
            texture.disconnectObject(this);
            if (odd)
                plate(texture, texture._amethystoraPlateSize);
            delete texture._amethystoraPlateSize;
        }
    }
}

// The plate: the texture keeps its outer size, its drawing smaller inside, on the accent's tint (stylesheets/appgrid.css)
function plate(texture, size) {
    const inner = Math.max(1, Math.round(size * INSIDE));
    const pad = Math.floor((size - inner) / 2);
    texture.add_style_class_name(PLATE_CLASS);
    texture.set_style(`padding: ${pad}px; border-radius: ${Math.round(size * RADIUS)}px;`);
    texture.icon_size = size - 2 * pad;
}
