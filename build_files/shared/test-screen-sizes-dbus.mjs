// The right size on every screen (R8-07; modules/desks/sizesdbus.js), under gjs against a stand-in for Mutter's display
// configuration on a private connection (a peer-to-peer one made here: nothing of the person's session or system bus is
// touched, and the real DisplayConfig is never called). What is checked: the two reads come back in the shape sizeslogic.js
// reads, the configuration planScales makes goes out as the *temporary* method with every monitor of it and what each had
// set, a stale answer is told apart, a service that never answers ends the call at its limit, and a cancel ends it at once.
//   gjs -m build_files/shared/test-screen-sizes-dbus.mjs
// A failure throws, which makes gjs exit with an error.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

import {apply, currentState, isStale, outputs, TIMEOUT} from '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules/desks/sizesdbus.js';
import {Gate, changeScales} from '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules/desks/sizesapply.js';
import {planScales, readOutputs, readState} from '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules/desks/sizeslogic.js';

const XML = `<node><interface name="org.gnome.Mutter.DisplayConfig">
  <method name="GetCurrentState">
    <arg name="serial" direction="out" type="u"/>
    <arg name="monitors" direction="out" type="a((ssss)a(siiddada{sv})a{sv})"/>
    <arg name="logical_monitors" direction="out" type="a(iiduba(ssss)a{sv})"/>
    <arg name="properties" direction="out" type="a{sv}"/>
  </method>
  <method name="GetResources">
    <arg name="serial" direction="out" type="u"/>
    <arg name="crtcs" direction="out" type="a(uxiiiiiuaua{sv})"/>
    <arg name="outputs" direction="out" type="a(uxiausauaua{sv})"/>
    <arg name="modes" direction="out" type="a(uxuudu)"/>
    <arg name="max_screen_width" direction="out" type="i"/>
    <arg name="max_screen_height" direction="out" type="i"/>
  </method>
  <method name="ApplyMonitorsConfig">
    <arg name="serial" direction="in" type="u"/>
    <arg name="method" direction="in" type="u"/>
    <arg name="logical_monitors" direction="in" type="a(iiduba(ssa{sv}))"/>
    <arg name="properties" direction="in" type="a{sv}"/>
  </method>
</interface></node>`;

const V = (type, value) => new GLib.Variant(type, value);
const FRACTIONAL = [1, 1.25, 1.5, 1.75, 2];
const mode = (id, w, h, scales, current) => [id, w, h, 60, 1, scales, current ? {'is-current': V('b', true)} : {}];

const loop = new GLib.MainLoop(null, false);
const dir = GLib.dir_make_tmp('screen-sizes-XXXXXX');
const failures = [];
let count = 0;
function same(what, got, want) {
    count++;
    if (JSON.stringify(got) !== JSON.stringify(want))
        failures.push(`${what}: expected ${JSON.stringify(want)}, got ${JSON.stringify(got)}`);
}

// What the stand-in does for each call; `mode` is changed by the test
const service = {behaviour: 'fine', applied: [], last: null, leased: false, onState: null, stateCalls: 0};
function methodCall(connection, sender, path, iface, method, params, invocation) {
    if (service.behaviour === 'silent') {
        service.held = invocation;
        return;
    }
    if (method === 'GetCurrentState') {
        service.stateCalls++;
        service.onState?.();
        invocation.return_value(V('(ua((ssss)a(siiddada{sv})a{sv})a(iiduba(ssss)a{sv})a{sv})', [7, [
            [['eDP-1', 'BOE', '0x0998', '0x00000000'], [mode('2880x1800@120', 2880, 1800, [1, 2], true)], {'is-builtin': V('b', true)}],
            [['HDMI-1', 'GSM', 'LG FHD', '0x01010101'], [mode('1920x1080@60', 1920, 1080, FRACTIONAL, true), mode('1280x720@60', 1280, 720, [1], false)],
                {'is-underscanning': V('b', true), 'color-mode': V('u', 1), 'rgb-range': V('u', 2)}],
            ...(service.leased ? [[['DP-9', 'VR', 'Headset', 'x1'], [mode('2160x1200@90', 2160, 1200, [1], false)], {'is-for-lease': V('b', true)}]] : []),
        ], [
            [0, 0, 2, 0, true, [['eDP-1', 'BOE', '0x0998', '0x00000000']], {}],
            [1440, 0, 1, 0, false, [['HDMI-1', 'GSM', 'LG FHD', '0x01010101']], {}],
        ], {'layout-mode': V('u', 1), 'supports-changing-layout-mode': V('b', true)}]));
    } else if (method === 'GetResources') {
        const edid = new Uint8Array(256);
        edid[126] = 1;
        edid[128] = 2;
        invocation.return_value(V('(ua(uxiiiiiuaua{sv})a(uxiausauaua{sv})a(uxuudu)ii)', [7, [], [
            [1, 1, 1, [1], 'HDMI-1', [1], [], {'width-mm': V('i', 480), 'height-mm': V('i', 270), 'connector-type': V('s', 'HDMI-A'),
                edid: V('ay', edid)}],
            [2, 2, 2, [2], 'eDP-1', [2], [], {'width-mm': V('i', 340), 'height-mm': V('i', 190), 'connector-type': V('s', 'eDP')}],
        ], [], 8192, 8192]));
    } else if (method === 'ApplyMonitorsConfig') {
        if (service.behaviour === 'stale') {
            invocation.return_dbus_error('org.freedesktop.DBus.Error.InvalidArgs', 'The requested configuration is based on stale information');
            return;
        }
        service.applied.push(params.deepUnpack());
        service.last = params;
        invocation.return_value(null);
    }
}

const server = Gio.DBusServer.new_sync(`unix:tmpdir=${dir}`, Gio.DBusServerFlags.AUTHENTICATION_ALLOW_ANONYMOUS, Gio.dbus_generate_guid(), null, null);
const held = [];
server.connect('new-connection', (s, connection) => {
    held.push(connection);
    connection.register_object('/org/gnome/Mutter/DisplayConfig', Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0], methodCall, null, null);
    return true;
});
server.start();
// (Made asynchronously: the server above is in this same main loop, and a synchronous connect would wait for it for ever)
const connect = () => new Promise((resolve, reject) => Gio.DBusConnection.new_for_address(server.get_client_address(),
    Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT, null, null, (source, result) => {
        try {
            resolve(Gio.DBusConnection.new_for_address_finish(result));
        } catch (e) {
            reject(e);
        }
    }));
let client = null;

async function run() {
    client = await connect();
    // A peer-to-peer connection has no bus name to send to
    const options = {connection: client, name: null};
    // The reads come back in the shape the logic reads
    const raw = await currentState(new Gio.Cancellable(), options);
    const state = readState(raw);
    same('the state reads', state !== null && state.monitors.size === 2 && state.logicals.length === 2, true);
    same('a mode is current', state.monitors.get('HDMI-1').current.id, '1920x1080@60');
    same('the scales of the mode', state.monitors.get('HDMI-1').current.supported, FRACTIONAL);
    same('what a monitor set', [state.monitors.get('HDMI-1').underscanning, state.monitors.get('HDMI-1').colorMode, state.monitors.get('HDMI-1').rgbRange], [true, 1, 2]);
    same('the layout mode', [state.layoutMode, state.canChangeLayoutMode], [1, true]);
    const sizes = readOutputs(await outputs(new Gio.Cancellable(), options));
    same('the size and a CEA block', sizes.get('HDMI-1'), {widthMm: 480, heightMm: 270, connectorType: 'HDMI-A', cea: true});
    same('the panel has no CEA block', sizes.get('eDP-1').cea, false);

    // A plan goes out as the temporary method, with the monitors and what each had set
    const plan = planScales(state, new Map([['HDMI-1', 1.5]]));
    same('a plan is made', plan !== null, true);
    await apply(plan, new Gio.Cancellable(), options);
    same('one call', service.applied.length, 1);
    const [serial, method, logicals, props] = service.applied[0];
    same('the serial it was made from', serial, 7);
    same('the method is the temporary one', method, 1);
    same('the first logical monitor is as it was', logicals[0].slice(0, 5), [0, 0, 2, 0, true]);
    same('the second is at its new scale', logicals[1].slice(0, 5), [1440, 0, 1.5, 0, false]);
    same('its monitor, mode and what it had set', [logicals[1][5][0][0], logicals[1][5][0][1]], ['HDMI-1', '1920x1080@60']);
    same('the properties kept', Object.keys(logicals[1][5][0][2]).sort(), ['color-mode', 'rgb-range', 'underscanning']);
    same('the layout mode is passed back', Object.keys(props), ['layout-mode']);
    // A plan whose method says persistent is still sent as the temporary one
    await apply({...plan, method: 2}, new Gio.Cancellable(), options);
    same('never the persistent method', service.applied.map(a => a[1]), [1, 1]);

    // ---- Every rule of changeScales, against the stand-in ----
    const lg = {vendor: 'GSM', product: 'LG FHD', serial: '0x01010101'};
    let clock = 1000;
    const rules = {now: () => clock, cancellable: new Gio.Cancellable(), options, isCancelled: e => e?.matches?.(Gio.IOErrorEnum, Gio.IOErrorEnum.CANCELLED)};
    const want = (scale, ident = lg, connector = 'HDMI-1') => new Map([[connector, {scale, ident}]]);
    const sent = () => service.applied.length;
    service.behaviour = 'fine';
    service.applied.length = 0;
    let gate = new Gate();
    same('a counted change is sent', [(await changeScales(want(1.5), {...rules, gate, count: true})).ok, sent(), gate.sent.length], [true, 1, 1]);

    // GNOME's "keep these display settings?" is waiting: nothing is sent, counted or not, and the countdown is left alone
    gate.confirmAsked(clock);
    same('held: a counted change is not sent', [(await changeScales(want(1.25), {...rules, gate, count: true})).why, sent()], ['held', 1]);
    same('held: a press of Smaller is not sent either', [(await changeScales(want(1.25), {...rules, gate})).why, sent()], ['held', 1]);
    clock += 25;
    same('after the countdown it is sent again', [(await changeScales(want(1.25), {...rules, gate})).ok, sent()], [true, 2]);
    same('a change in the minutes after the question is a person\'s', [gate.personal(clock), gate.personal(clock + 200)], [true, false]);

    // The question is asked while the state is being read: nothing is sent
    gate = new Gate();
    service.onState = () => gate.confirmAsked(clock);
    same('asked mid-flight: not sent', [(await changeScales(want(1.5), {...rules, gate, count: true})).why, sent()], ['held', 2]);
    service.onState = null;

    // The cap: three counted in a minute, the fourth waits, a person\'s press is never counted, a minute later it goes again
    gate = new Gate();
    const before = sent();
    const results = [];
    for (let i = 0; i < 4; i++) {
        clock += 1;
        results.push((await changeScales(want(i % 2 ? 1.5 : 1.25), {...rules, gate, count: true})).why ?? 'ok');
    }
    same('the cap', [results, sent() - before], [['ok', 'ok', 'ok', 'capped'], 3]);
    same('a press is not counted', [(await changeScales(want(2), {...rules, gate})).ok, sent() - before], [true, 4]);
    clock += 61;
    same('a minute on it is sent again', (await changeScales(want(1.5), {...rules, gate, count: true})).ok, true);

    // The connector is another monitor now: nothing is sent to it
    const other = {vendor: 'SAM', product: 'Odyssey G5', serial: 'HNAYC00148'};
    const n = sent();
    same('moved', [(await changeScales(want(1.5, other), {...rules, gate: new Gate(), count: true})).why, sent() - n], ['moved', 0]);

    // A scale the mode lacks, and a monitor offered for lease (an apply would take its lease away)
    same('a scale the mode does not have', [(await changeScales(want(1.3333), {...rules, gate: new Gate()})).why, sent() - n], ['impossible', 0]);
    service.leased = true;
    same('a monitor for lease: nothing is sent', [(await changeScales(want(1.5), {...rules, gate: new Gate()})).why, sent() - n], ['impossible', 0]);
    service.leased = false;

    // A state Mutter moved on from is read again once, and only once
    service.behaviour = 'stale';
    const calls = service.stateCalls;
    same('stale: read twice, then given up', [(await changeScales(want(1.5), {...rules, gate: new Gate()})).why, service.stateCalls - calls], ['failed', 2]);
    service.behaviour = 'fine';

    // A stale answer is told apart from another failure
    service.behaviour = 'stale';
    let error = null;
    try {
        await apply(plan, new Gio.Cancellable(), options);
    } catch (e) {
        error = e;
    }
    same('a stale apply fails', error !== null, true);
    same('and says so', isStale(error), true);
    same('another error is not stale', isStale(new Error('Cannot grab pointer')), false);

    // A service that does not answer: the call ends at its limit, and a cancel ends it at once
    service.behaviour = 'silent';
    const started = GLib.get_monotonic_time();
    let timedOut = null;
    try {
        await currentState(new Gio.Cancellable(), options);
    } catch (e) {
        timedOut = e;
    }
    const took = (GLib.get_monotonic_time() - started) / 1000;
    same('a silent service ends the call', timedOut !== null, true);
    same('at its limit', took >= TIMEOUT - 100 && took < TIMEOUT + 1500, true);
    const cancellable = new Gio.Cancellable();
    const t = GLib.get_monotonic_time();
    GLib.timeout_add(GLib.PRIORITY_DEFAULT, 50, () => {
        cancellable.cancel();
        return GLib.SOURCE_REMOVE;
    });
    let cancelled = null;
    try {
        await currentState(cancellable, options);
    } catch (e) {
        cancelled = e;
    }
    same('a cancel ends it', cancelled?.matches?.(Gio.IOErrorEnum, Gio.IOErrorEnum.CANCELLED), true);
    same('at once', (GLib.get_monotonic_time() - t) / 1000 < 500, true);
}

run().catch(e => failures.push(`threw: ${e.message}\n${e.stack}`)).finally(() => loop.quit());
loop.run();
server.stop();
GLib.spawn_command_line_sync(`rm -rf ${GLib.shell_quote(dir)}`);
if (failures.length)
    throw new Error(`test-screen-sizes-dbus: ${failures.length} failed:\n${failures.join('\n')}`);
print(`test-screen-sizes-dbus: ${count} checks ok`);
