// Calls to the headset (R8-10, the key calls-to-headset, offered and off): whenever a headset is connected, a call's sound
// goes to it, while music stays where it is. A call is a stream whose role says communication, as the sound server
// files it; a headset is a real device that GNOME's slider would call one (a form factor of headset, headphone or
// hands-free, before any other Bluetooth output), the system's output first when it is one. A call already on a headset
// stays there.
//
// The shell's mixer says when an app's stream (not an event sound) or an output comes; only then is pactl asked, once,
// what the streams are (and, when a call is among them, the outputs), and a call not on a headset is moved there with `pactl move-sink-input`. A stream
// moved once is never moved again, through a lock too: a person who sends it back to the speakers keeps it there.
// Nothing is kept but those streams' numbers, in memory, until the key is turned off.
//
// WirePlumber remembers an output a stream was moved to, for its app (by its application.name: tried on a sound server
// of its own with WirePlumber 0.5's defaults; a stream with no such name goes by its role). So a call moved here keeps
// going to the headset, with the rest of that app's sound, while the headset is there. Turned off, this lets go of the
// calls it moved that are still on the headset it chose (pw-metadata -d, as quick settings' Default does), which also
// takes away what WirePlumber kept for their apps. What it kept for an app whose call ended before that stays until that
// app's Default is pressed in quick settings: WirePlumber offers no way to let go of a stream that is not there.
//
// Cost: two handlers on the mixer's signals while on; a pactl run when a stream or an output comes, and a second one for
// the outputs only when a call that was not moved is playing.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Gvc from 'gi://Gvc';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as Volume from 'resource:///org/gnome/shell/ui/status/volume.js';

import {callsToMove, parseCards, parseSinkInputs, parseSinks} from '../quick/sounding.js';

const PACTL = '/usr/bin/pactl';
const PW_METADATA = '/usr/bin/pw-metadata';
// A new stream says its role a moment after it is made: the streams are read this long after the last change (ms)
const SETTLE_MS = 500;
// A pactl that has not answered by then is ended (ms; the time tools/run.js allows)
const TIMEOUT_MS = 10000;

// pactl's answer: {ok, out}, ok being whether it ran and succeeded; out is '' when it did not answer
function pactl(argv, cancellable) {
    return new Promise(resolve => {
        let process;
        try {
            process = Gio.Subprocess.new([PACTL, ...argv], Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_SILENCE);
        } catch {
            resolve({ok: false, out: ''});
            return;
        }
        // Cancelled, the pactl that is running goes with it: it would otherwise still move a call. The handler is taken off
        // when it ends, so that none piles up on the cancellable
        const id = cancellable?.connect(() => process.force_exit()) ?? 0;
        // And a pactl that does not answer is ended after the time run.js gives the programs it runs, so that the checks, which
        // go one after the other, do not wait on it for good
        let timer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, TIMEOUT_MS, () => {
            timer = 0;
            process.force_exit();
            return GLib.SOURCE_REMOVE;
        });
        process.communicate_utf8_async(null, cancellable, (p, result) => {
            if (timer)
                GLib.source_remove(timer);
            if (id)
                cancellable.disconnect(id);
            try {
                const out = p.communicate_utf8_finish(result)[1] ?? '';
                resolve({ok: p.get_successful(), out});
            } catch {
                resolve({ok: false, out: ''});
            }
        });
    });
}

// The streams moved, by number: {node, sink} (the node's number and the sink's). At module scope: a lock stops the part
// and must not move again a call the person sent back
let moved = new Map();

// Lets go of the calls moved that are still where they were sent: they follow the system's output again
async function letGo(streams, pending) {
    // A check still in its moves ends first (it was cancelled: it stops at its next move), so that what it moved is seen
    await pending;
    const said = parseSinkInputs((await pactl(['-f', 'json', 'list', 'sink-inputs'], null)).out);
    for (const [index, {node, sink}] of streams) {
        const now = said.get(index);
        if (node === null || now?.node !== node || now.sink !== sink)
            continue;
        for (const key of ['target.object', 'target.node']) {
            try {
                Gio.Subprocess.new([PW_METADATA, '-d', String(node), key], Gio.SubprocessFlags.STDOUT_SILENCE |
                    Gio.SubprocessFlags.STDERR_SILENCE).wait_async(null, null);
            } catch {}
        }
    }
}

export class CallsToHeadset {
    enable() {
        this._mixer = Volume.getMixerControl();
        this._cancellable = new Gio.Cancellable();
        this._on = true;
        this._mixer.connectObject(
            'stream-added', (mixer, id) => {
                const stream = mixer.lookup_stream_id(id);
                // GJS gives the property is-event-stream, not the method of the same name
                if (stream instanceof Gvc.MixerSinkInput && stream.is_event_stream !== true)
                    this._soon();
            },
            'output-added', () => this._soon(),
            this);
        this._soon();
    }

    disable() {
        this._cancellable?.cancel();
        this._cancellable = null;
        this._mixer?.disconnectObject(this);
        this._mixer = null;
        if (this._settleId)
            GLib.source_remove(this._settleId);
        this._settleId = 0;
        this._on = false;
        // Turned off (not a lock): what it moved lets go
        if (!Main.sessionMode.isLocked && moved.size > 0) {
            const streams = moved;
            moved = new Map();
            letGo(streams, this._running).catch(e => console.warn(`Amethystora UI: calls to the headset: ${e.message}`));
        }
    }

    _soon() {
        if (this._settleId)
            GLib.source_remove(this._settleId);
        this._settleId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, SETTLE_MS, () => {
            this._settleId = 0;
            // One check at a time: a slow pactl does not let a second begin on the same calls
            this._running = (this._running ?? Promise.resolve()).then(() => this.check())
                .catch(e => console.warn(`Amethystora UI: calls to the headset: ${e.message}`));
            return GLib.SOURCE_REMOVE;
        });
    }

    // Reads the streams and the outputs, and moves the calls that are not on the headset; returns the moves made
    async check() {
        const cancellable = this._cancellable;
        if (!cancellable)
            return [];
        // What the part keeps is this one map, even if the key goes off meanwhile (that map is then the one let go of)
        const into = moved;
        const said = parseSinkInputs((await pactl(['-f', 'json', 'list', 'sink-inputs'], cancellable)).out);
        if (cancellable.is_cancelled() || !this._on)
            return [];
        // Streams that ended are forgotten, so the set stays as small as the calls going on
        for (const index of [...into.keys()]) {
            if (!said.has(index))
                into.delete(index);
        }
        // No call that was not moved already: the outputs are not even asked (most streams that start are music)
        if (![...said].some(([index, one]) => one.call && !into.has(index)))
            return [];
        const [sinks, cards] = await Promise.all([
            pactl(['-f', 'json', 'list', 'sinks'], cancellable),
            pactl(['-f', 'json', 'list', 'cards'], cancellable),
        ]);
        if (cancellable.is_cancelled() || !this._on)
            return [];
        const list = parseSinks(sinks.out, parseCards(cards.out));
        const moves = callsToMove(said, list, this._mixer?.get_default_sink()?.get_name() ?? null)
            .filter(move => !into.has(move.stream));
        const done = [];
        for (const move of moves) {
            // Turned off meanwhile: no move is begun
            if (cancellable.is_cancelled() || !this._on)
                break;
            into.set(move.stream, {node: said.get(move.stream).node, sink: move.index});
            // By the output's number, never by a name
            const result = await pactl(['move-sink-input', String(move.stream), String(move.index)], cancellable);
            // A move that did not happen (pactl failed, or was ended by the lock or the key going off) is not remembered
            // as made: the call is tried again at the next check
            // Turned off meanwhile, `into` is the map handed to letGo: the entry stays, as the move may have landed before the
            // pactl was ended (letGo looks where the call is). A lock keeps this very map, and the entry goes.
            if (result.ok)
                done.push(move);
            else if (!cancellable.is_cancelled() || into === moved)
                into.delete(move.stream);
        }
        return done;
    }

    state() {
        return {moved: [...moved.keys()]};
    }
}
