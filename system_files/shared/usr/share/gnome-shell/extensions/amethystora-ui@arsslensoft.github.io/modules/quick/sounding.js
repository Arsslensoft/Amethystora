// What the sound server says of each app's stream, as data: nothing of the shell here, so that
// build_files/shared/test-devices.mjs reads the same code under node. From `pactl -f json list sink-inputs` it keeps three
// things per stream and drops the rest, what is playing above all: whether it is paused, the sandboxed app it belongs to
// (the id the portal writes for a sandboxed client; a program outside a sandbox can set any property of its own, so it
// goes by its own say-so, as it did by the id it sets) and the program's name. Never a level: nothing here listens.
// For each app's own output (R8-10) also the output it plays through now (the sink's number), whether it is a call (its
// role says communication) and its node's number, by which its own output is let go of again.

const APP_ID = /^[A-Za-z][A-Za-z0-9_-]*(\.[A-Za-z0-9_-]+)+$/;
const BINARY = /^[A-Za-z0-9._+-]{1,64}$/;

// The roles a call's stream says it has
const CALL_ROLES = ['Communication', 'phone'];

// A Map from the stream's number to {corked, app, binary, sink, call, node}; empty for anything that is not pactl's list
export function parseSinkInputs(text) {
    const said = new Map();
    let list;
    try {
        list = JSON.parse(text);
    } catch {
        return said;
    }
    if (!Array.isArray(list))
        return said;
    for (const stream of list) {
        if (!Number.isInteger(stream?.index))
            continue;
        const properties = stream.properties ?? {};
        const app = properties['pipewire.access.portal.app_id'];
        const binary = properties['application.process.binary'];
        said.set(stream.index, {
            corked: stream.corked === true,
            app: APP_ID.test(app ?? '') ? app : null,
            binary: BINARY.test(binary ?? '') ? binary : null,
            sink: Number.isInteger(stream.sink) && stream.sink >= 0 ? stream.sink : null,
            call: CALL_ROLES.includes(properties['media.role']),
            node: /^[0-9]{1,9}$/.test(properties['object.id'] ?? '') ? Number(properties['object.id']) : null,
        });
    }
    return said;
}

// The apps as the rows show them: with the key on, what is sounding first; each part by name, as they always were
export function sorted(apps, sounding) {
    const byName = (a, b) => a.name.localeCompare(b.name) || a.key.localeCompare(b.key);
    return [...apps].sort(sounding ? (a, b) => Number(!!a.paused) - Number(!!b.paused) || byName(a, b) : byName);
}

// A sink's name as pactl takes it: never one that starts with "-", which pactl would read as an option (it takes no "--")
export const SINK_NAME = /^[A-Za-z0-9_][A-Za-z0-9_.:@-]{0,199}$/;

// The forms of a headset, as GNOME's own slider names them (ui/status/volume.js)
const HEADSET_FORMS = ['headset', 'headphone', 'hands-free'];

// The sound devices that exist, from `pactl -f json list cards`: a Map from a card's object id to its API ("alsa" or
// "bluez5"); empty for anything that is not pactl's list. The cards are made by the sound server's own device monitors; an
// app can make an output node and give it any properties, but not a card.
export function parseCards(text) {
    const cards = new Map();
    let list;
    try {
        list = JSON.parse(text);
    } catch {
        return cards;
    }
    if (!Array.isArray(list))
        return cards;
    for (const card of list) {
        const id = card?.properties?.['object.id'];
        const api = card?.properties?.['device.api'];
        if (/^[0-9]{1,9}$/.test(id ?? '') && (api === 'alsa' || api === 'bluez5'))
            cards.set(id, api);
    }
    return cards;
}

// The outputs a call can go to, from `pactl -f json list sinks`: [{index, name, headset}] in pactl's order, headset being
// 2 for a device that says it is a headset (headphone, hands-free), 1 for another Bluetooth output, 0 for anything else.
// Only a real device counts: its node's device id must be that of a card (parseCards) of the same API, and the node not a
// virtual one. An app can make an output that says it is a headset, with any properties of its own, and it would then hear
// every call: it has no card. With no cards given nothing counts. Nothing else of a sink is kept.
export function parseSinks(text, cards = new Map()) {
    let list;
    try {
        list = JSON.parse(text);
    } catch {
        return [];
    }
    if (!Array.isArray(list))
        return [];
    return list.filter(sink => Number.isInteger(sink?.index) && SINK_NAME.test(sink?.name ?? '')).map(sink => {
        const properties = sink.properties ?? {};
        const real = typeof properties['device.api'] === 'string' && cards.get(properties['device.id']) === properties['device.api'] &&
            String(properties['node.virtual'] ?? 'false') !== 'true';
        const form = HEADSET_FORMS.includes(properties['device.form_factor'] ?? '');
        const bluetooth = properties['device.api'] === 'bluez5' || properties['device.bus'] === 'bluetooth';
        return {index: sink.index, name: sink.name, headset: !real ? 0 : form ? 2 : bluetooth ? 1 : 0};
    });
}

// The calls to move to the headset: [{stream, sink, index}] (the output's name and number) for each call's stream that plays through no headset. The headset is
// the system's output when that is one, else the first of the best kind pactl lists; none without a headset. A call
// already on any headset is left where it is.
export function callsToMove(streams, sinks, defaultName = null) {
    const headsets = sinks.filter(sink => sink.headset > 0);
    if (headsets.length === 0)
        return [];
    const best = Math.max(...headsets.map(sink => sink.headset));
    const target = headsets.find(sink => sink.name === defaultName) ?? headsets.find(sink => sink.headset === best);
    const on = new Set(headsets.map(sink => sink.index));
    const moves = [];
    for (const [index, said] of streams) {
        if (said.call && said.sink !== null && !on.has(said.sink))
            moves.push({stream: index, sink: target.name, index: target.index});
    }
    return moves;
}
