// The right size on every screen (R8-07): the talk with Mutter's display configuration, apart from sizes.js so that
// build_files/shared/test-screen-sizes-dbus.mjs can run it under gjs against a stand-in service on a private connection
// (nothing here imports the shell). Every call is asynchronous, with a time limit, and ends with its cancellable.
//
// Reads two things: the current state (modes, scales each mode supports, the logical monitors) and the outputs (the physical
// size and the EDID, which the state does not carry on GNOME 51: work/spikes.md). Writes one thing: a configuration made by
// sizeslogic.js's planScales, always as the temporary method, which Mutter applies without GNOME's keep-changes countdown and
// without writing monitors.xml. Nothing else of DisplayConfig is ever called.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

const NAME = 'org.gnome.Mutter.DisplayConfig';
const PATH = '/org/gnome/Mutter/DisplayConfig';
// A call that Mutter does not answer in this many milliseconds is given up (never -1: the default is 25 s)
export const TIMEOUT = 2000;

function call(method, parameters, replyType, cancellable, {connection = Gio.DBus.session, name = NAME} = {}) {
    return new Promise((resolve, reject) => {
        connection.call(name, PATH, NAME, method, parameters, replyType, Gio.DBusCallFlags.NONE, TIMEOUT, cancellable,
            (source, result) => {
                try {
                    resolve(source.call_finish(result));
                } catch (e) {
                    reject(e);
                }
            });
    });
}

// GetCurrentState, unpacked: [serial, monitors, logicalMonitors, properties] (sizeslogic.js's readState reads it)
export async function currentState(cancellable, options) {
    const reply = await call('GetCurrentState', null, null, cancellable, options);
    return reply.recursiveUnpack();
}

// GetResources' outputs, unpacked (sizeslogic.js's readOutputs reads them); the rest of the answer is not unpacked
export async function outputs(cancellable, options) {
    const reply = await call('GetResources', null, null, cancellable, options);
    return reply.get_child_value(2).recursiveUnpack();
}

// ApplyMonitorsConfig's methods are 0 verify, 1 temporary, 2 persistent: only the temporary one is ever sent
const TEMPORARY = 1;
const wrap = (type, value) => new GLib.Variant(type, value);

// The configuration planScales made, sent as it is (as the temporary method, whatever its `method` says): {serial, logicals, props}
export async function apply(plan, cancellable, options) {
    const logicals = plan.logicals.map(l => [l.x, l.y, l.scale, l.transform, l.primary, l.monitors.map(m => {
        const props = {};
        if (m.props.underscanning !== undefined)
            props.underscanning = wrap('b', m.props.underscanning);
        if (m.props.colorMode !== undefined)
            props['color-mode'] = wrap('u', m.props.colorMode);
        if (m.props.rgbRange !== undefined)
            props['rgb-range'] = wrap('u', m.props.rgbRange);
        return [m.connector, m.mode, props];
    })]);
    const props = {};
    if (plan.props.layoutMode !== undefined)
        props['layout-mode'] = wrap('u', plan.props.layoutMode);
    await call('ApplyMonitorsConfig', new GLib.Variant('(uua(iiduba(ssa{sv}))a{sv})', [plan.serial, TEMPORARY, logicals, props]),
        null, cancellable, options);
}

// Whether an error is the answer to a serial that is no longer the current one (another change came in between)
export function isStale(error) {
    return /stale|serial|out of date/i.test(error?.message ?? '');
}
