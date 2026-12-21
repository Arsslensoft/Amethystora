// Search results you can act on (R8-24, the search key `actions`, on). In the search box, Tab on a result, or in the
// field for the result Enter would open, shows what that result can do, without a second trip:
//
//   an app        GNOME's own menu of the app: its launcher's actions (New Window, New Private Window...), Quit
//   a file        Open with each app the file's type is given to, Show in folder, Copy path, and Send to phone while a
//                 phone can take it
//   an open window  Bring here, when it is on another workspace, and Close
//   a setting     its other values, set right there, and Open in Control
//
// The actions come from what is already known: the launchers' own, the providers' own and the file's type. Arrows
// choose, Enter does it, Escape, Left or Tab again goes back to the result. Nothing is kept: the menu is made when it
// opens and destroyed when it closes. Every command is an argument vector, never a shell; a file's name is never markup.

import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import St from 'gi://St';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';
import * as Util from 'resource:///org/gnome/shell/misc/util.js';
import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';

import {fileOf} from './glance.js';

const PHONE_APP = '/usr/bin/amethystora-phone';
// The apps offered for a file, at most
const OPEN_WITH = 3;
const CLOSE_KEYS = [Clutter.KEY_Left, Clutter.KEY_Tab, Clutter.KEY_ISO_Left_Tab, Clutter.KEY_KP_Left];

export class ResultActions {
    // box: the search box, whose menus may open over it; ext: the extension, for the phone link
    constructor(box, ext) {
        this._box = box;
        this._ext = ext;
        this._manager = new PopupMenu.PopupMenuManager(box);
        this._menu = null;
        this._result = null;
    }

    destroy() {
        this.close();
        this._manager = null;
        this._box = null;
    }

    get isOpen() {
        return !!this._menu?.isOpen;
    }

    // Shows what result can do; false when it can do nothing more than open
    open(result) {
        this.close();
        // An app: GNOME's own menu, as the menu key opens it
        if (result?.app && typeof result.popupMenu === 'function') {
            result.popupMenu();
            result._menu?.actor.navigate_focus(null, St.DirectionType.TAB_FORWARD, false);
            return true;
        }
        const actions = this._actionsOf(result);
        if (!actions.length)
            return false;
        const menu = new PopupMenu.PopupMenu(result, 0.1, St.Side.TOP);
        menu.actor.add_style_class_name('amethystora-search-actions');
        for (const {label, run} of actions) {
            const item = new PopupMenu.PopupMenuItem(label);
            item.label.clutter_text.use_markup = false;
            item.connect('activate', () => {
                try {
                    run();
                } catch (e) {
                    console.error(`Amethystora UI: a search result's action: ${e.message}`);
                }
            });
            menu.addMenuItem(item);
        }
        // Left and Tab go back to the result; Escape too (the menu's own)
        menu.actor.connect('key-press-event', (actor, event) => {
            if (!CLOSE_KEYS.includes(event.get_key_symbol()))
                return Clutter.EVENT_PROPAGATE;
            menu.close();
            return Clutter.EVENT_STOP;
        });
        menu.connect('open-state-changed', (m, open) => {
            if (open)
                return;
            // After the menu's own closing is done: back to the result, if it is still in the box (a new search may
            // have destroyed it meanwhile)
            let gone = false;
            const destroyId = result.connect('destroy', () => {
                gone = true;
            });
            GLib.idle_add(GLib.PRIORITY_DEFAULT, () => {
                if (!gone)
                    result.disconnect(destroyId);
                if (this._menu === menu)
                    this._destroyMenu();
                try {
                    if (!gone && result.get_stage?.() && this._box?.contains(result))
                        result.grab_key_focus();
                } catch (e) {
                    // The result was let go meanwhile: nothing to go back to
                }
                return GLib.SOURCE_REMOVE;
            });
        });
        Main.uiGroup.add_child(menu.actor);
        this._manager.addMenu(menu);
        this._menu = menu;
        this._result = result;
        menu.open(true);
        menu.actor.navigate_focus(null, St.DirectionType.TAB_FORWARD, false);
        return true;
    }

    close() {
        if (this._menu?.isOpen)
            this._menu.close();
        this._destroyMenu();
    }

    _destroyMenu() {
        const menu = this._menu;
        this._menu = null;
        this._result = null;
        if (!menu)
            return;
        this._manager?.removeMenu(menu);
        menu.destroy();
    }

    // What a result of a provider can do, as {label, run}
    _actionsOf(result) {
        const uri = fileOf(result);
        if (uri)
            return this._fileActions(uri);
        const provider = result?.provider;
        const id = result?.metaInfo?.id;
        if (typeof provider?.actionsFor === 'function' && typeof id === 'string')
            return provider.actionsFor(id) ?? [];
        return [];
    }

    _fileActions(uri) {
        const file = Gio.File.new_for_uri(uri);
        const path = file.get_path();
        if (!path)
            return [];
        const actions = [];
        // The apps the file's type is given to, by its name alone: nothing is read from the disk here
        const [type] = Gio.content_type_guess(file.get_basename(), null);
        let apps = [];
        try {
            apps = Gio.AppInfo.get_recommended_for_type(type).filter(app => app.should_show());
        } catch {}
        for (const app of apps.slice(0, OPEN_WITH)) {
            actions.push({
                label: _('Open with %s').format(app.get_name()),
                run: () => app.launch_uris_async([uri], global.create_app_launch_context(0, -1), null, (a, res) => {
                    try {
                        a.launch_uris_finish(res);
                    } catch (e) {
                        console.warn(`Amethystora UI: Open with: ${e.message}`);
                    }
                }),
            });
        }
        actions.push({label: _('Show in folder'), run: () => showInFolder(uri)});
        actions.push({
            label: _('Copy path'),
            run: () => St.Clipboard.get_default().set_text(St.ClipboardType.CLIPBOARD, path),
        });
        const phones = this._ext?.modules?.get('connect')?.sendable ?? [];
        if (phones.length) {
            const one = phones.length === 1 ? ['--now', `--device=${phones[0].id}`] : [];
            actions.push({label: _('Send to phone'), run: () => Util.spawn([PHONE_APP, 'send', ...one, '--', path])});
        }
        return actions;
    }
}

// Files, at the file, through the file manager's own D-Bus call (freedesktop's FileManager1)
function showInFolder(uri) {
    Gio.DBus.session.call('org.freedesktop.FileManager1', '/org/freedesktop/FileManager1',
        'org.freedesktop.FileManager1', 'ShowItems', new GLib.Variant('(ass)', [[uri], '']), null,
        Gio.DBusCallFlags.NONE, -1, null, (connection, res) => {
            try {
                connection.call_finish(res);
            } catch (e) {
                console.warn(`Amethystora UI: Show in folder: ${e.message}`);
            }
        });
}
