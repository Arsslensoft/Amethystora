// The right size on every screen (R8-07, plans/ui-ideas/r8-r9/spec-screens.md): a screen connected for the first time is
// offered a scale made from its real size and kind, on one card on that screen: "Text this size?", Smaller, Keep, Larger.
// What is kept comes back with the screen, with no question. A part of Desks, apart from its own key: `screen-sizes`
// (on; ame desktop screen-sizes on|off). sizeslogic.js decides, sizesdbus.js talks to Mutter, and this file listens, remembers
// and shows.
//
// Cost, on a machine whose docks send bursts of monitors-changed for nothing: the signal only restarts a 400 ms timer; when
// it fires, the layout (each real screen's key and scale) is compared with the last one and, equal, nothing else happens;
// Mutter is asked (two async calls, never blocking) only when a screen has to be offered a size or brought back to one;
// the one actor is the card. Nothing is rebuilt per event, and with the key off nothing here exists.
//
// Writes to Mutter: only a temporary configuration (no countdown of GNOME's, nothing in monitors.xml), at most three in a
// minute that nobody asked for, and none when the layout cannot be kept valid (sizeslogic.js's planScales).
// Remembers in ~/.local/state/amethystora/screens.json (a hash of each screen, its scale and the day last seen; 0600; at most
// 64), read through lib/recentlist.js's safe reader and written whole, atomically.
//
// A screen that is there when the shell starts is learned as it is, never asked about. The person's own change of a
// screen's size (Settings) is learned too, so that nothing here undoes it.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

import {gettext as _} from 'resource:///org/gnome/shell/extensions/extension.js';

import {RecentList} from '../lib/recentlist.js';
import {makeCard} from './card.js';
import {apply, currentState, isStale, outputs} from './sizesdbus.js';
import {SETTLE_MS, classify, decide, hasSize, mayApply, parseKnown, planScales, readOutputs, readState, remember, same,
    screenKey, serializeKnown, signature, step, suggest} from './sizeslogic.js';

const FOLDER = GLib.build_filenamev([GLib.get_user_state_dir(), 'amethystora']);
const FILE = GLib.build_filenamev([FOLDER, 'screens.json']);
// The file is a few hundred bytes a screen: more than this is not ours
const MOST_BYTES = 64 * 1024;
// The card closes, keeping the size, when nobody answers for this long
const CARD_FOR = 60000;

const hash = text => GLib.compute_checksum_for_string(GLib.ChecksumType.SHA256, text, -1);
const today = () => Math.floor(GLib.get_real_time() / 86400e6);
const seconds = () => GLib.get_monotonic_time() / 1e6;
const percent = scale => `${Math.round(scale * 100)}%`;
const matches = (e, code) => !!e?.matches?.(Gio.IOErrorEnum, code);

// Kept while GNOME Shell runs, across the disable and enable of every lock: the layout last looked at (an unlock at the
// same screens is nothing), what was remembered and asked, what this part just set, and when it last wrote to Mutter
let lastSignature = null;
let lastKeys = null;
const asked = new Set();
const expected = new Map();
const appliedAt = [];
const memory = {known: null, loading: null, saving: Promise.resolve(), tried: false};

function makeFolder(path) {
    return new Promise((resolve, reject) => {
        Gio.File.new_for_path(path).make_directory_async(GLib.PRIORITY_DEFAULT, null, (file, result) => {
            try {
                file.make_directory_finish(result);
                resolve();
            } catch (e) {
                if (matches(e, Gio.IOErrorEnum.EXISTS))
                    resolve();
                else if (matches(e, Gio.IOErrorEnum.NOT_FOUND))
                    makeFolder(GLib.path_get_dirname(path)).then(() => makeFolder(path)).then(resolve, reject);
                else
                    reject(e);
            }
        });
    });
}

function replaceFile(text) {
    return new Promise((resolve, reject) => {
        Gio.File.new_for_path(FILE).replace_contents_bytes_async(new GLib.Bytes(new TextEncoder().encode(text)), null, false,
            Gio.FileCreateFlags.REPLACE_DESTINATION | Gio.FileCreateFlags.PRIVATE, null, (file, result) => {
                try {
                    file.replace_contents_finish(result);
                    resolve();
                } catch (e) {
                    reject(e);
                }
            });
    });
}

// What is remembered, read once for this GNOME Shell's run: through the safe reader (a plain file, never a link, never
// over MOST_BYTES). A file that is not fit to read is not written over either.
function loadMemory(cancellable) {
    if (memory.known)
        return Promise.resolve(memory.known);
    if (!memory.loading) {
        let unfit = false;
        const list = new RecentList(Gio.File.new_for_path(FILE), () => {
            unfit = true;
        }, MOST_BYTES);
        memory.loading = list.load(cancellable).then(source => {
            // A cancelled or failed read leaves memory empty of it: the next evaluation reads again
            if (source === null && !unfit)
                return null;
            memory.known = parseKnown(source ?? '');
            // What cannot be read is not overwritten, whatever is learned meanwhile
            if (source === null)
                memory.known.readOnly = true;
            return memory.known;
        }, () => null).finally(() => {
            memory.loading = null;
        });
    }
    return memory.loading;
}

// Written whole after the writes before it, only when something changed
function saveMemory() {
    memory.saving = memory.saving.then(async () => {
        const known = memory.known;
        if (!known || known.readOnly)
            return;
        await makeFolder(FOLDER);
        await replaceFile(serializeKnown(known));
    }).catch(e => console.warn(`Amethystora UI: the screens' sizes could not be written: ${e.message}`));
    return memory.saving;
}

// Turned off by any route: what was remembered goes
export function forgetSizes() {
    memory.known = null;
    lastSignature = null;
    lastKeys = null;
    asked.clear();
    expected.clear();
    memory.saving = memory.saving.then(() => new Promise(resolve => {
        Gio.File.new_for_path(FILE).delete_async(GLib.PRIORITY_LOW, null, (file, result) => {
            try {
                file.delete_finish(result);
            } catch (e) {
                if (!matches(e, Gio.IOErrorEnum.NOT_FOUND))
                    console.warn(`Amethystora UI: the screens' sizes could not be forgotten: ${e.message}`);
            }
            resolve();
        });
    }));
    return memory.saving;
}

export class ScreenSizes {
    constructor(ext) {
        this._ext = ext;
    }

    enable() {
        this._token = (this._token ?? 0) + 1;
        this._cancellable = new Gio.Cancellable();
        this._cards = [];
        this._card = null;
        this._busy = false;
        global.backend.get_monitor_manager().connectObject('monitors-changed', () => this._queue(), this);
        // The screens as they are now: the first look, and after an unlock one that finds them as they were does nothing
        this._queue();
    }

    disable() {
        this._token++;
        global.backend.get_monitor_manager().disconnectObject(this);
        if (this._timer)
            GLib.source_remove(this._timer);
        this._timer = 0;
        this._closeCard();
        this._cancellable?.cancel();
        this._cancellable = null;
        this._cards = [];
        this._screens = null;
    }

    // ---- Each change of screens: a pause, then one look ----

    _queue() {
        if (this._timer)
            GLib.source_remove(this._timer);
        this._timer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, SETTLE_MS, () => {
            this._timer = 0;
            this._evaluate().catch(e => console.warn(`Amethystora UI: the screens' sizes: ${e.message}`));
            return GLib.SOURCE_REMOVE;
        });
    }

    // The real screens that are on, each with its key and scale, from what the shell already knows
    _snapshot() {
        const manager = global.backend.get_monitor_manager();
        const screens = [];
        for (const monitor of manager.get_monitors()) {
            if (monitor.is_virtual() || !monitor.is_active())
                continue;
            const connector = monitor.get_connector();
            const index = manager.get_monitor_for_connector(connector);
            if (index < 0)
                continue;
            screens.push({
                key: screenKey({connector, vendor: monitor.get_vendor(), product: monitor.get_product(), serial: monitor.get_serial()}, hash),
                connector, index, builtin: monitor.is_builtin(), scale: global.display.get_monitor_scale(index),
            });
        }
        return screens;
    }

    async _evaluate() {
        // One look at a time: a change that comes during one is looked at after it
        if (this._busy) {
            this._again = true;
            return;
        }
        const token = this._token;
        const screens = this._snapshot();
        const sig = signature(screens);
        if (sig === lastSignature) {
            // The screens are as they were: a card on one of them is put where its screen is now
            this._card?.place?.();
            return;
        }
        this._busy = true;
        try {
            await this._look(screens, sig, token);
        } finally {
            this._busy = false;
            if (this._again && token === this._token) {
                this._again = false;
                this._queue();
            }
        }
    }

    async _look(screens, sig, token) {
        const known = await loadMemory(this._cancellable);
        if (token !== this._token || !known)
            return;
        lastSignature = sig;
        this._screens = screens;
        // A card whose screen is gone is gone with it; one that stays is put where its screen is now
        if (this._shown && !screens.some(s => s.key === this._shown.key)) {
            asked.delete(this._shown.key);
            this._closeCard();
        }
        this._card?.place?.();
        const previous = lastKeys;
        lastKeys = new Set(screens.map(s => s.key));
        const {learn, apply: back, ask} = decide({screens, previous, known, expected});
        let changed = false;
        for (const [key, scale] of learn)
            changed = remember(known, key, scale, today()) || changed;
        const fresh = ask.filter(s => !asked.has(s.key));
        const connectorOf = new Map(screens.map(s => [s.key, s]));
        if (back.length || fresh.length) {
            const read = await this._read(token, fresh.length > 0);
            if (token !== this._token)
                return;
            changed = (await this._bring(read, back, connectorOf, known, token)) || changed;
            if (token !== this._token)
                return;
            changed = this._offer(read, fresh, known) || changed;
        }
        if (changed)
            saveMemory();
        this._nextCard();
    }

    // Mutter's state, and the outputs' sizes when a screen is to be offered one; null when it cannot be read
    async _read(token, withSizes) {
        try {
            const [rawState, rawOutputs] = await Promise.all([currentState(this._cancellable),
                withSizes ? outputs(this._cancellable) : null]);
            if (token !== this._token)
                return null;
            const state = readState(rawState);
            return state ? {state, sizes: rawOutputs ? readOutputs(rawOutputs) : new Map()} : null;
        } catch (e) {
            if (!matches(e, Gio.IOErrorEnum.CANCELLED))
                console.warn(`Amethystora UI: the screens' sizes could not be read: ${e.message}`);
            return null;
        }
    }

    // Screens come back to the size they were kept at, in one change; what cannot be brought back is learned as it is
    async _bring(read, back, screens, known, token) {
        if (back.length === 0)
            return false;
        const wanted = new Map();
        for (const [key, scale] of back) {
            const screen = screens.get(key);
            if (screen)
                wanted.set(screen.connector, scale);
        }
        let done = false;
        if (read && mayApply(appliedAt, seconds())) {
            appliedAt.push(seconds());
            done = await this._apply(wanted, read.state);
            if (token !== this._token)
                return false;
        }
        let changed = false;
        if (done) {
            for (const [key, scale] of back)
                expected.set(key, scale);
        } else {
            // Not brought back: this size is what the screen keeps, and nothing is tried again over it
            for (const [key] of back) {
                const screen = screens.get(key);
                if (screen)
                    changed = remember(known, key, screen.scale, today()) || changed;
            }
        }
        return changed;
    }

    // A change of scales as one temporary configuration; one new read when Mutter says the state moved on. True when it was made.
    async _apply(wanted, state = null) {
        for (let attempt = 0; attempt < 2; attempt++) {
            try {
                if (!state)
                    state = readState(await currentState(this._cancellable));
                const plan = planScales(state, wanted);
                if (!plan)
                    return false;
                await apply(plan, this._cancellable);
                return true;
            } catch (e) {
                if (matches(e, Gio.IOErrorEnum.CANCELLED))
                    return false;
                if (attempt === 0 && isStale(e)) {
                    state = null;
                    continue;
                }
                console.warn(`Amethystora UI: a screen's size could not be changed: ${e.message}`);
                return false;
            }
        }
        return false;
    }

    // Screens never seen, connected now: a card for each that has a better size than it has, the rest remembered as they are
    _offer(read, fresh, known) {
        let changed = false;
        // Nothing to go by (Mutter did not answer): not asked, not remembered, tried again at the next change of screens
        if (!read)
            return false;
        for (const screen of fresh) {
            asked.add(screen.key);
            const monitor = read.state.monitors.get(screen.connector);
            const mode = monitor?.current;
            // The outputs' size; the state's own, where a Mutter that has it there gives one and the outputs none
            let size = read.sizes.get(screen.connector) ?? {widthMm: 0, heightMm: 0, connectorType: '', cea: false};
            if (!hasSize(size.widthMm, size.heightMm) && monitor && hasSize(monitor.widthMm, monitor.heightMm))
                size = {...size, widthMm: monitor.widthMm, heightMm: monitor.heightMm};
            const info = mode ? classify({builtin: screen.builtin, widthMm: size.widthMm, heightMm: size.heightMm,
                connectorType: size.connectorType, cea: size.cea, modeWidth: mode.width}) : null;
            const scale = info && !read.state.globalScale ? suggest(mode, info) : null;
            if (scale === null || same(scale, screen.scale)) {
                changed = remember(known, screen.key, screen.scale, today()) || changed;
                continue;
            }
            this._cards.push({key: screen.key, connector: screen.connector, builtin: screen.builtin, mode, info, scale, original: screen.scale});
        }
        return changed;
    }

    // ---- The card ----

    // One at a time: the next screen's size is applied (the preview) and its card shown
    async _nextCard() {
        if (this._card || this._opening || !this._cards.length)
            return;
        this._opening = true;
        const token = this._token;
        try {
            const item = this._cards.shift();
            const screen = this._screens?.find(s => s.key === item.key);
            if (!screen) {
                asked.delete(item.key);
                return;
            }
            const done = await this._apply(new Map([[item.connector, item.scale]]));
            if (token !== this._token)
                return;
            const known = memory.known;
            if (!done) {
                // This screen's arrangement cannot take another size from here: it is left as it is, and not asked again
                if (known && remember(known, item.key, item.original, today()))
                    saveMemory();
                return;
            }
            expected.set(item.key, item.scale);
            this._shown = {...item, scale: item.scale};
            this._card = makeCard({
                title: _('Text this size?'),
                has: this._kindWords(item.info),
                rows: [[_('Scale'), percent(item.scale)]],
                buttons: [
                    [_('Smaller'), false, () => this._nudge(-1)],
                    [_('Keep'), true, () => this._keep()],
                    [_('Larger'), false, () => this._nudge(1)],
                ],
                note: '',
                monitor: screen.index,
            });
            this._smaller = this._card.buttons[0];
            this._larger = this._card.buttons[2];
            this._refresh();
            this._armCard();
            this._glass();
        } finally {
            this._opening = false;
            if (!this._card && token === this._token && this._cards.length)
                this._nextCard();
        }
    }

    _kindWords(info) {
        if (info.kind === 'laptop')
            return _('Laptop screen');
        if (info.kind === 'tv')
            return info.inches ? _('%d-inch TV').format(info.inches) : _('TV');
        return info.inches ? _('%d-inch monitor').format(info.inches) : _('Monitor');
    }

    // Smaller and Larger are there while there is a size on that side
    _refresh() {
        const shown = this._shown;
        if (!shown || !this._card)
            return;
        this._card.setValue(0, percent(shown.scale));
        for (const [button, direction] of [[this._smaller, -1], [this._larger, 1]]) {
            const there = step(shown.mode, shown.scale, direction) !== null;
            button.reactive = there;
            button.opacity = there ? 255 : 110;
        }
    }

    _armCard() {
        if (this._cardTimer)
            GLib.source_remove(this._cardTimer);
        // Left unanswered, the size stays and the card goes
        this._cardTimer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, CARD_FOR, () => {
            this._cardTimer = 0;
            this._keep();
            return GLib.SOURCE_REMOVE;
        });
    }

    async _nudge(direction) {
        const shown = this._shown;
        if (!shown || this._nudging)
            return;
        const next = step(shown.mode, shown.scale, direction);
        if (next === null)
            return;
        this._nudging = true;
        const token = this._token;
        try {
            const done = await this._apply(new Map([[shown.connector, next]]));
            if (token !== this._token || this._shown !== shown)
                return;
            if (done) {
                shown.scale = next;
                expected.set(shown.key, next);
                this._card?.setNote('');
                this._refresh();
            } else {
                this._card?.setNote(_('This arrangement of screens cannot take that size from here. Settings can.'));
            }
            this._armCard();
        } finally {
            this._nudging = false;
        }
    }

    // Keep: the size the screen has now is what it keeps
    _keep() {
        const shown = this._shown;
        this._closeCard();
        const known = memory.known;
        if (shown && known && remember(known, shown.key, shown.scale, today()))
            saveMemory();
        this._nextCard();
    }

    _closeCard() {
        if (this._cardTimer)
            GLib.source_remove(this._cardTimer);
        this._cardTimer = 0;
        const had = !!this._card;
        this._card?.destroy();
        this._card = null;
        this._shown = null;
        this._smaller = null;
        this._larger = null;
        if (had)
            this._glass();
    }

    _glass() {
        this._ext.modules?.get('glass')?.surfacesChanged?.();
    }

    glassSurfaces() {
        return this._card ? [{actor: this._card, material: 'glass', radius: 22}] : [];
    }

    // For the harness and the suites
    get card() {
        return this._card ?? null;
    }

    state() {
        return {
            card: !!this._card,
            waiting: this._cards?.length ?? 0,
            screens: this._screens?.length ?? 0,
            remembered: memory.known ? Object.keys(memory.known.screens).length : null,
            timer: !!this._timer,
        };
    }
}
