// An object exported on the session bus through the real hostOnly and Callers (Amethystora UI's modules/lib/caller.js), for
// test-bus-callers.sh, which starts the bus and calls it. Writes its connection's name into the file given once the object
// is there; `Ran` answers which of the guarded methods ran.
//   gjs -m test-bus-callers.js NAME_FILE [EXTENSION_DIR]

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

const [nameFile, dir = '/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io'] = ARGV;
const {Callers, hostOnly} = await import(`file://${dir}/modules/lib/caller.js`);

const XML = `
<node>
  <interface name="org.amethystora.Test">
    <method name="Done"/>
    <method name="Yes">
      <arg type="s" direction="in" name="word"/>
      <arg type="b" direction="out" name="yes"/>
    </method>
    <method name="Throws"/>
    <method name="Untold"/>
    <method name="Ran">
      <arg type="s" direction="out" name="ran"/>
    </method>
  </interface>
</node>`;

const ran = [];
const callers = new Callers(16);
const object = Gio.DBusExportedObject.wrapJSObject(XML, {
    DoneAsync: hostOnly(callers, () => void ran.push('Done')),
    YesAsync: hostOnly(callers, word => {
        ran.push('Yes');
        return word === 'yes';
    }, '(b)'),
    ThrowsAsync: hostOnly(callers, () => {
        ran.push('Throws');
        throw new Error('no such guide');
    }),
    // A look at the caller that fails
    UntoldAsync: hostOnly({refused: () => Promise.reject(new Error('the bus is gone'))}, () => void ran.push('Untold')),
    // Plain, and so for anyone
    Ran: () => ran.join(' '),
});
object.export(Gio.DBus.session, '/org/amethystora/Test');
GLib.file_set_contents(nameFile, Gio.DBus.session.get_unique_name());
// runAsync, not run: a loop run inside a module's own turn never lets a promise settle, and hostOnly answers from one
await new GLib.MainLoop(null, false).runAsync();
