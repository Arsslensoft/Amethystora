// Nothing unsaved at shutdown (R8-21; modules/quit/unsaveddbus.js), under gjs against a stand-in for gnome-session on a private
// connection (a peer-to-peer one made here: nothing of the person's session or system bus is touched). What is checked: the
// inhibitors come back with app id, flags and reason; one that went away while it was being read is left out and the others
// still come; a path that is not an inhibitor's is never called; no more than the most are read; a session manager that
// does not answer ends the read within its limit, and a cancel ends it at once; and nothing but the four reads is ever asked.
//   gjs -m build_files/shared/test-unsaved-dbus.mjs
// A failure throws, which makes gjs exit with an error.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

import {TIMEOUT, readInhibitors} from '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules/quit/unsaveddbus.js';
import {MOST_INHIBITORS} from '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules/quit/unsavedlogic.js';

const MANAGER = `<node><interface name="org.gnome.SessionManager">
  <method name="GetInhibitors"><arg name="inhibitors" direction="out" type="ao"/></method>
  <method name="Shutdown"/>
  <method name="Logout"><arg name="mode" direction="in" type="u"/></method>
</interface></node>`;
const INHIBITOR = `<node><interface name="org.gnome.SessionManager.Inhibitor">
  <method name="GetAppId"><arg name="app_id" direction="out" type="s"/></method>
  <method name="GetFlags"><arg name="flags" direction="out" type="u"/></method>
  <method name="GetReason"><arg name="reason" direction="out" type="s"/></method>
</interface></node>`;

const V = (type, value) => new GLib.Variant(type, value);
const loop = new GLib.MainLoop(null, false);
const dir = GLib.dir_make_tmp('unsaved-XXXXXX');
const failures = [];
let count = 0;
function same(what, got, want) {
    count++;
    if (JSON.stringify(got) !== JSON.stringify(want))
        failures.push(`${what}: expected ${JSON.stringify(want)}, got ${JSON.stringify(got)}`);
}

const base = '/org/gnome/SessionManager/Inhibitor';
const service = {
    behaviour: 'fine',
    list: [`${base}1`, `${base}2`, `${base}3`],
    inhibitors: {
        [`${base}1`]: ['com.brave.Browser', 1, 'Download in progress'],
        [`${base}2`]: ['mutter', 8, 'idle-inhibit'],
        [`${base}3`]: ['org.gnome.TextEditor', 5, 'Unsaved changes'],
    },
    asked: [],
    forbidden: 0,
};

function managerCall(connection, sender, path, iface, method, params, invocation) {
    service.asked.push(`${path} ${method}`);
    if (method === 'Shutdown' || method === 'Logout')
        service.forbidden++;
    if (service.behaviour === 'silent')
        return;
    if (method === 'GetInhibitors')
        invocation.return_value(V('(ao)', [service.list]));
}

function inhibitorCall(connection, sender, path, iface, method, params, invocation) {
    service.asked.push(`${path} ${method}`);
    if (service.behaviour === 'silent' || service.behaviour === 'silent-inhibitors')
        return;
    const entry = service.inhibitors[path];
    if (!entry) {
        invocation.return_dbus_error('org.freedesktop.DBus.Error.UnknownObject', 'gone');
        return;
    }
    if (method === 'GetAppId')
        invocation.return_value(V('(s)', [entry[0]]));
    else if (method === 'GetFlags')
        invocation.return_value(V('(u)', [entry[1]]));
    else if (method === 'GetReason')
        invocation.return_value(V('(s)', [entry[2]]));
}

const server = Gio.DBusServer.new_sync(`unix:tmpdir=${dir}`, Gio.DBusServerFlags.AUTHENTICATION_ALLOW_ANONYMOUS, Gio.dbus_generate_guid(), null, null);
const held = [];
server.connect('new-connection', (s, connection) => {
    held.push(connection);
    connection.register_object('/org/gnome/SessionManager', Gio.DBusNodeInfo.new_for_xml(MANAGER).interfaces[0], managerCall, null, null);
    // The inhibitors that exist and a few that do not (a path that is gone), each as its own object
    for (let i = 1; i <= MOST_INHIBITORS + 8; i++)
        connection.register_object(`${base}${i}`, Gio.DBusNodeInfo.new_for_xml(INHIBITOR).interfaces[0], inhibitorCall, null, null);
    return true;
});
server.start();
const connect = () => new Promise((resolve, reject) => Gio.DBusConnection.new_for_address(server.get_client_address(),
    Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT, null, null, (source, result) => {
        try {
            resolve(Gio.DBusConnection.new_for_address_finish(result));
        } catch (e) {
            reject(e);
        }
    }));

async function run() {
    const client = await connect();
    const options = {connection: client, name: null};

    let list = await readInhibitors(new Gio.Cancellable(), options);
    same('three inhibitors', list.length, 3);
    same('the first, as it is', list[0], {path: `${base}1`, appId: 'com.brave.Browser', flags: 1, reason: 'Download in progress'});
    same('a text editor holding a logout and a suspend', [list[2].appId, list[2].flags], ['org.gnome.TextEditor', 5]);

    // One that went away while it was being read (gnome-session removes its short-lived ones): the others still come
    service.list = [`${base}1`, `${base}9`, `${base}3`];
    list = await readInhibitors(new Gio.Cancellable(), options);
    same('the one that is gone is left out', list.map(i => i.path), [`${base}1`, `${base}3`]);

    // A path that is not an inhibitor's is never called
    service.list = ['/org/gnome/SessionManager', '/org/freedesktop/login1', `${base}1`, `${base}x`, '/'];
    service.asked.length = 0;
    list = await readInhibitors(new Gio.Cancellable(), options);
    same('only the inhibitor is read', list.map(i => i.path), [`${base}1`]);
    same('and only it is called', service.asked.filter(a => !a.endsWith('GetInhibitors')).every(a => a.startsWith(`${base}1 `)), true);

    // More than the most: no more than the most are read
    service.list = Array.from({length: MOST_INHIBITORS + 8}, (unused, i) => `${base}${i + 1}`);
    for (const path of service.list)
        service.inhibitors[path] ??= ['x.app', 1, 'r'];
    service.asked.length = 0;
    list = await readInhibitors(new Gio.Cancellable(), options);
    same('the most', list.length, MOST_INHIBITORS);
    same('three questions each, no more', service.asked.length, 1 + 3 * MOST_INHIBITORS);

    // Only the four reads are ever asked: never a shutdown, a logout or a change of anything
    same('nothing else is ever called', [service.forbidden, service.asked.every(a => /Get(Inhibitors|AppId|Flags|Reason)$/.test(a))], [0, true]);

    // A session manager that does not answer: the read ends at its limit; a cancel ends it at once
    service.behaviour = 'silent';
    service.list = [`${base}1`];
    let started = GLib.get_monotonic_time();
    let failed = null;
    try {
        await readInhibitors(new Gio.Cancellable(), options);
    } catch (e) {
        failed = e;
    }
    let took = (GLib.get_monotonic_time() - started) / 1000;
    same('a silent manager ends the read', failed !== null, true);
    same('at its limit', took >= TIMEOUT - 100 && took < TIMEOUT + 1000, true);

    const cancellable = new Gio.Cancellable();
    started = GLib.get_monotonic_time();
    GLib.timeout_add(GLib.PRIORITY_DEFAULT, 50, () => {
        cancellable.cancel();
        return GLib.SOURCE_REMOVE;
    });
    failed = null;
    try {
        await readInhibitors(cancellable, options);
    } catch (e) {
        failed = e;
    }
    took = (GLib.get_monotonic_time() - started) / 1000;
    same('a cancel ends it', failed?.matches?.(Gio.IOErrorEnum, Gio.IOErrorEnum.CANCELLED), true);
    same('at once', took < 500, true);

    // The list answers and the inhibitors do not: they are asked for together, so the read is over in one limit and not one for
    // each, and what could not be read is left out
    service.behaviour = 'silent-inhibitors';
    service.list = [`${base}1`, `${base}2`, `${base}3`];
    started = GLib.get_monotonic_time();
    list = await readInhibitors(new Gio.Cancellable(), options);
    took = (GLib.get_monotonic_time() - started) / 1000;
    same('inhibitors that do not answer are left out', list.length, 0);
    same('and the three cost one limit', took >= TIMEOUT - 100 && took < TIMEOUT + 1000, true);
}

run().catch(e => failures.push(`threw: ${e.message}\n${e.stack}`)).finally(() => loop.quit());
loop.run();
server.stop();
GLib.spawn_command_line_sync(`rm -rf ${GLib.shell_quote(dir)}`);
if (failures.length)
    throw new Error(`test-unsaved-dbus: ${failures.length} failed:\n${failures.join('\n')}`);
print(`test-unsaved-dbus: ${count} checks ok`);
