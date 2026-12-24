#!/usr/bin/bash
# Who the shell's bus objects answer, over a bus (audit 2026-12-23, H-1): an object exported through the real hostOnly
# (test-bus-callers.js) answers a caller of the account's own, and refuses, without running the method, one whose root has
# /.flatpak-info, which is one of the ways lib/caller.js tells a Flatpak (the others, the scope's name, are test-share.mjs's),
# and one whose connection the bus gives another process the second time it is asked (the process is looked up again after
# /proc was read).
#
# The image has no dbus-daemon, and its dbus-broker needs systemd's journal and a machine ID, which a build has not. So the
# bus is a stand-in of a few lines: it greets, answers GetConnectionUnixProcessID from the socket's own credentials and
# passes the rest on. The sandboxed caller is a program that changes its root (chroot) once it is connected, since a build
# cannot make a sandbox.
#   bash test-bus-callers.sh [EXTENSION_DIR]

set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
T="$(mktemp -d)"
pids=()
trap 'kill "${pids[@]}" 2>/dev/null || true; rm -rf "${T}"' EXIT

fail() {
    echo "test-bus-callers: $*" >&2
    cat "${T}/server.log" >&2 2>/dev/null || true
    exit 1
}
waited() { # FILE
    for _ in $(seq 100); do
        [[ -s "$1" ]] && return 0
        sleep 0.1
    done
    return 1
}

cat >"${T}/bus.py" <<'PY'
import sys
from gi.repository import Gio, GLib

clients = {}
# The callers that asked to be given another process the second time, with how often each was looked up
moving = {}

def route(connection, message, incoming, name):
    if not incoming:
        return message
    message = message.copy()
    message.set_sender(name)
    to = message.get_destination()
    if to == 'org.freedesktop.DBus':
        reply = message.new_method_reply()
        if message.get_member() == 'Hello':
            reply.set_body(GLib.Variant('(s)', (name,)))
        elif message.get_member() == 'Moving':
            moving[name] = 0
        elif message.get_member() == 'GetConnectionUnixProcessID' and message.get_body().unpack()[0] in clients:
            target = message.get_body().unpack()[0]
            pid = clients[target].get_peer_credentials().get_unix_pid()
            if target in moving:
                moving[target] += 1
                pid += 1 - moving[target] % 2
            reply.set_body(GLib.Variant('(u)', (pid,)))
        else:
            reply = message.new_method_error_literal('org.freedesktop.DBus.Error.Failed', 'not here')
        reply.set_sender('org.freedesktop.DBus')
        reply.set_destination(name)
        connection.send_message(reply, Gio.DBusSendMessageFlags.NONE)
    elif to in clients:
        clients[to].send_message(message, Gio.DBusSendMessageFlags.PRESERVE_SERIAL)
    return None

def joined(server, connection):
    name = f':1.{len(clients) + 1}'
    clients[name] = connection
    connection.add_filter(route, name)
    return True

server = Gio.DBusServer.new_sync(f'unix:path={sys.argv[1]}', Gio.DBusServerFlags.NONE, Gio.dbus_generate_guid(), None, None)
server.connect('new-connection', joined)
server.start()
open(sys.argv[2], 'w').write('up')
GLib.MainLoop().run()
PY

# A caller of the object at NAME: from the root given, or from its own when none is; `moving` has the bus give it another
# process the second time. Prints what each method answered
cat >"${T}/call.py" <<'PY'
import os, sys
from gi.repository import Gio, GLib

name, root = sys.argv[1], sys.argv[2]
bus = Gio.bus_get_sync(Gio.BusType.SESSION)
if sys.argv[3:] == ['moving']:
    bus.call_sync('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus', 'Moving', None, None,
                  Gio.DBusCallFlags.NONE, 10000, None)
if root:
    os.chroot(root)
    os.chdir('/')
for method, parameters in [('Done', None), ('Yes', GLib.Variant('(s)', ('yes',))), ('Yes', GLib.Variant('(s)', ('no',))),
                           ('Throws', None), ('Untold', None), ('Ran', None)]:
    try:
        reply = bus.call_sync(name, '/org/amethystora/Test', 'org.amethystora.Test', method, parameters, None,
                              Gio.DBusCallFlags.NONE, 10000, None)
        print(method, reply.unpack())
    except GLib.Error as error:
        print(method, error.message)
PY

python3 "${T}/bus.py" "${T}/bus" "${T}/up" &
pids+=($!)
waited "${T}/up" || fail "the stand-in bus did not start"
export DBUS_SESSION_BUS_ADDRESS="unix:path=${T}/bus" GIO_USE_VFS=local
timeout 60 gjs -m "${HERE}/test-bus-callers.js" "${T}/name" "$@" >"${T}/server.log" 2>&1 &
pids+=($!)
waited "${T}/name" || fail "the object was not exported"
name="$(cat "${T}/name")"

mkdir "${T}/flatpak"
printf '[Application]\nname=org.example.Probe\n' >"${T}/flatpak/.flatpak-info"

same() { # WHAT GOT WANT
    [[ "$2" == "$3" ]] || fail "$1: expected
$3
got
$2"
}

denied="GDBus.Error:org.freedesktop.DBus.Error.AccessDenied: Not for an app in a sandbox"
all_refused="Done ${denied}
Yes ${denied}
Yes ${denied}
Throws ${denied}
Untold ${denied}
Ran ('',)"
# The refused callers first, so that what ran is nothing at all
same "a caller in a sandbox is refused, and no method runs" \
    "$(timeout 60 python3 "${T}/call.py" "${name}" "${T}/flatpak")" "${all_refused}"
same "a caller whose process is another by the second look is refused" \
    "$(timeout 60 python3 "${T}/call.py" "${name}" "" moving)" "${all_refused}"
same "a caller of the account's own is answered" "$(timeout 60 python3 "${T}/call.py" "${name}" "")" \
    "Done ()
Yes (True,)
Yes (False,)
Throws GDBus.Error:org.freedesktop.DBus.Error.Failed: no such guide
Untold ${denied}
Ran ('Done Yes Yes Throws',)"
grep -qF "a method asked for over the bus failed: no such guide" "${T}/server.log" ||
    fail "a method that threw was not said in the journal"

echo "test-bus-callers: passed"
