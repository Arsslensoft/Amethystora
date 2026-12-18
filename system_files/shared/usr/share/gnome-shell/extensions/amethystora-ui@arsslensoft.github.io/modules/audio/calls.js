// Calls to the headset (R8-10, the key calls-to-headset, offered and off): whenever a headset is connected, a call's sound
// goes to it, while music stays where it is. A call is a stream whose role says communication, as the sound server
// files it; a headset is a real device that GNOME's slider would call one (a form factor of headset, headphone or
// hands-free, before any other Bluetooth output), the system's output first when it is one; a call already on a headset
// stays there. WirePlumber's own stream restore then keeps that choice for calls, as it keeps any output picked for an app.
//
// The shell's mixer says when an app's stream or an output comes; only then is pactl asked, once, what the streams and
// the outputs are, and a call not on the headset is moved there with `pactl move-sink-input`. A stream moved once is
// never moved again: a person who sends it back to the speakers keeps it there. Nothing is kept but those streams'
// numbers, in memory, while the key is on.
//
// Cost: two handlers on the mixer's signals while on; a pactl run when a stream or an output comes.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Gvc from 'gi://Gvc';

import * as Volume from 'resource:///org/gnome/shell/ui/status/volume.js';

import {callsToMove, parseSinkInputs, parseSinks} from '../quick/sounding.js';

const PACTL = '/usr/bin/pactl';
// A new stream says its role a moment after it is made: the streams are read this long after the last change (ms)
const SETTLE_MS = 500;

// pactl's answer, or '' when it did not answer
function pactl(argv, cancellable) {
    return new Promise(resolve => {
        let process;
        try {
            process = Gio.Subprocess.new([PACTL, ...argv], Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_SILENCE);
        } catch {
            resolve('');
            return;
        }
        process.communicate_utf8_async(null, cancellable, (p, result) => {
            try {
                resolve(p.communicate_utf8_finish(result)[1] ?? '');
            } catch {
                resolve('');
            }
        });
    });
}

export class CallsToHeadset {
    enable() {
        this._mixer = Volume.getMixerControl();
        this._cancellable = new Gio.Cancellable();
        this._moved = new Set();
        this._mixer.connectObject(
            'stream-added', (mixer, id) => {
                if (mixer.lookup_stream_id(id) instanceof Gvc.MixerSinkInput)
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
        this._moved = null;
    }

    _soon() {
        if (this._settleId)
            GLib.source_remove(this._settleId);
        this._settleId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, SETTLE_MS, () => {
            this._settleId = 0;
            this.check().catch(e => console.warn(`Amethystora UI: calls to the headset: ${e.message}`));
            return GLib.SOURCE_REMOVE;
        });
    }

    // Reads the streams and the outputs, and moves the calls that are not on the headset; returns the moves made
    async check() {
        const cancellable = this._cancellable;
        if (!cancellable)
            return [];
        const [streams, sinks] = await Promise.all([
            pactl(['-f', 'json', 'list', 'sink-inputs'], cancellable),
            pactl(['-f', 'json', 'list', 'sinks'], cancellable),
        ]);
        if (cancellable.is_cancelled() || !this._moved)
            return [];
        const said = parseSinkInputs(streams);
        // Streams that ended are forgotten, so the set stays as small as the calls going on
        for (const index of [...this._moved]) {
            if (!said.has(index))
                this._moved.delete(index);
        }
        const moves = callsToMove(said, parseSinks(sinks), this._mixer?.get_default_sink()?.get_name() ?? null)
            .filter(move => !this._moved.has(move.stream));
        for (const move of moves) {
            this._moved.add(move.stream);
            await pactl(['move-sink-input', String(move.stream), move.sink], cancellable);
        }
        return moves;
    }

    state() {
        return {moved: [...(this._moved ?? [])]};
    }
}
