"""The saved networks (N2) and "Is this network safe to use?" (N16), for test-net-config.sh: the classification of
profiles, the probe's and the check's parsers given frames, answers and garbage, and the site checks against servers
of this script's own on 127.0.0.1. Nothing here contacts anything else. Usage: test-net-check.py FOLDER, where FOLDER
holds a CA (ca.pem) and a certificate for localhost it signed (server.pem, server.key)."""

import contextlib
import importlib.machinery
import importlib.util
import io
import random
import socket
import ssl
import struct
import subprocess
import sys
import threading

sys.path.insert(0, "/usr/lib/amethystora/netconf")
from wifi import classify


def load(name, path):
    loader = importlib.machinery.SourceFileLoader(name, path)
    module = importlib.util.module_from_spec(importlib.util.spec_from_loader(name, loader))
    loader.exec_module(module)
    return module


probe = load("probe", "/usr/libexec/amethystora-network-probe")
check = load("check", "/usr/libexec/amethystora-network-check")
folder = sys.argv[1]


# --- Saved networks ----------------------------------------------------------------------------------------------

def profile(key=None, eap=None, autoconnect=True, hidden=False, mode="infrastructure"):
    settings = {"connection": {"type": "802-11-wireless", "autoconnect": autoconnect},
                "802-11-wireless": {"mode": mode, "hidden": hidden}}
    if key is not None:
        settings["802-11-wireless-security"] = {"key-mgmt": key}
    if eap is not None:
        settings["802-1x"] = eap
    return settings


checked = {"eap": ["peap"], "system-ca-certs": True, "domain-suffix-match": "radius.example.edu"}
for settings, want in (
        (profile(), ["open"]), (profile(autoconnect=False), []), (profile("owe"), ["open"]), (profile("wpa-psk"), []),
        (profile("sae"), []), (profile("none"), ["wep"]), (profile(mode="ap"), []), (profile("wpa-psk", hidden=True), ["hidden"]),
        (profile("wpa-eap", {"eap": ["peap"]}), ["unchecked"]),
        (profile("wpa-eap", {"eap": ["ttls"], "ca-cert": [1]}), ["unchecked"]),
        (profile("wpa-eap", {"eap": ["peap"], "system-ca-certs": True}), ["unchecked"]),
        (profile("wpa-eap", {"eap": ["peap"], "domain-match": ["x"]}), ["unchecked"]),
        (profile("wpa-eap", checked), []), (profile("wpa-eap", {"eap": ["pwd"]}), []),
        (profile("wpa-eap", {"eap": ["leap"], "ca-cert": [1], "domain-match": ["x"]}), ["unchecked"]),
        ({"connection": {"type": "802-3-ethernet"}}, [])):
    assert classify(settings) == want, (settings, classify(settings), want)

# --- The probe's parser ------------------------------------------------------------------------------------------

MINE, ROUTER, OTHER = b"\x02\x00\x00\x00\x00\x01", "10.0.0.1", b"\x02\x00\x00\x00\x00\x09"
XID = 0x11223344
TOKEN = probe.nbns_name("canaryname")


def state():
    return {"router_macs": set(), "dhcp_servers": set(), "canary": set()}


def parse(frame, seen):
    probe.parse(frame, seen, ROUTER, MINE, XID, "canaryname", "canaryname.local", TOKEN)


def ip_udp(source, sport, dport, payload, mac=OTHER):
    udp = struct.pack("!HHHH", sport, dport, 8 + len(payload), 0) + payload
    header = struct.pack("!BBHHHBBH4s4s", 0x45, 0, 20 + len(udp), 0, 0, 64, 17, 0, socket.inet_aton(source), b"\xff" * 4)
    return MINE + mac + b"\x08\x00" + header + udp


seen = state()
reply = MINE + OTHER + struct.pack("!HHHBBH", 0x0806, 1, 0x0800, 6, 4, 2) + OTHER + socket.inet_aton(ROUTER) + MINE \
    + socket.inet_aton("10.0.0.2")
parse(reply, seen)
assert seen["router_macs"] == {OTHER.hex(":")}
offer = struct.pack("!BBBBIHH", 2, 1, 6, 0, XID, 0, 0x8000) + b"\0" * 16 + MINE + b"\0" * 10 + b"\0" * 192 \
    + b"\x63\x82\x53\x63\x35\x01\x02\x36\x04" + socket.inet_aton("10.0.0.5") + b"\xff"
parse(ip_udp("10.0.0.5", 67, 68, offer), seen)
assert seen["dhcp_servers"] == {"10.0.0.5"}
# An answer to somebody else's discover, or a request, counts for nothing
parse(ip_udp("10.0.0.6", 67, 68, offer.replace(struct.pack("!I", XID), b"\0\0\0\0")), seen)
assert seen["dhcp_servers"] == {"10.0.0.5"}
answer = struct.pack("!HHHHHH", 1, 0x8000, 1, 1, 0, 0) + probe.dns_name("canaryname") + struct.pack("!HH", 1, 1)
parse(ip_udp("10.0.0.7", 5355, 4000, answer), seen)
assert seen["canary"] == {("LLMNR", "10.0.0.7")}
parse(ip_udp("10.0.0.8", 5355, 4000, probe.query(1, "canaryname")), seen)          # a question is no answer
parse(ip_udp("10.0.0.8", 5355, 4000, answer.replace(b"canaryname", b"otherthing")), seen)
assert len(seen["canary"]) == 1

rng = random.Random(7)
for _ in range(20000):
    seed = rng.choice((reply, ip_udp("10.0.0.5", 67, 68, offer), ip_udp("10.0.0.7", 5355, 4000, answer), b""))
    noise = bytearray(seed[:rng.randrange(len(seed) + 1)] if rng.random() < 0.5 else seed)
    for _bit in range(rng.randrange(8)):
        if noise:
            noise[rng.randrange(len(noise))] = rng.randrange(256)
    try:
        parse(bytes(noise), seen)
    except (struct.error, IndexError, ValueError, OSError):
        pass
assert all(len(seen[key]) <= 8 for key in seen)

done = subprocess.run(["/usr/libexec/amethystora-network-probe", "eth0"], capture_output=True)
assert done.returncode == 64 and not done.stdout, "the probe took an argument"

# --- Answers of a name server ------------------------------------------------------------------------------------

good = struct.pack("!HHHHHH", 5, 0x8180, 1, 1, 0, 0) + b"\x01a\x03com\x00" + struct.pack("!HH", 1, 1) \
    + b"\xc0\x0c" + struct.pack("!HHIH", 1, 1, 60, 4) + socket.inet_aton("10.1.2.3")
assert check.parse_dns(good, 5) == (0, ["10.1.2.3"])
for bad in (good[:11], good[:-2], struct.pack("!H", 6) + good[2:], good.replace(b"\xc0\x0c", b"\x3f\x0c")):
    try:
        got = check.parse_dns(bad, 5)
        assert got[1] in ([], ["10.1.2.3"]), got
    except (ValueError, struct.error, IndexError):
        pass
for _ in range(5000):
    try:
        check.parse_dns(struct.pack("!HH", 5, 0x8180) + bytes(rng.randrange(256) for _b in range(rng.randrange(60))), 5)
    except (ValueError, struct.error, IndexError):
        pass


# --- Secure sites and a plain page, against servers of this script ------------------------------------------------

asked = []      # every request these servers were sent


def serve(reply, tls=False):
    listener = socket.create_server(("127.0.0.1", 0))
    context = None
    if tls:
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(f"{folder}/server.pem", f"{folder}/server.key")

    def run():
        while True:
            connection, _peer = listener.accept()
            with contextlib.suppress(OSError, ssl.SSLError):
                if context:
                    connection = context.wrap_socket(connection, server_side=True)
                asked.append(connection.recv(4096))
                connection.sendall(reply)
                connection.close()

    threading.Thread(target=run, daemon=True).start()
    return listener.getsockname()[1]


port = serve(b"HTTP/1.1 200 OK\r\nDate: Thu, 01 Jan 1970 00:00:00 GMT\r\n\r\n", tls=True)
result, date = check.handshake("localhost", check.trusted_context(f"{folder}/ca.pem"), port)
assert result == "ok" and date.startswith("Thu, 01 Jan 1970"), (result, date)
distribution = check.distribution_bundle(folder)
assert distribution, "the distribution's roots could not be extracted"
assert check.handshake("localhost", check.trusted_context(distribution), port)[0] == "untrusted"
assert check.handshake("localhost", check.trusted_context(distribution), 1)[0] == "unreachable"

# Refused by the distribution's roots: with the computer trusting the signer it is named an added authority, and with
# nothing trusting it, a login page or someone in between. The computer's own store is read as it is, never changed
handshake, context_of, hosts = check.handshake, check.trusted_context, check.HOSTS
check.HOSTS = ("localhost",)
check.handshake = lambda host, context, _port=443: handshake(host, context, port)
for system, words in ((None, "nothing here trusts"), (f"{folder}/ca.pem", "told to trust")):
    check.trusted_context = lambda bundle=None, system=system: context_of(bundle or system)
    result = check.Result()
    assert check.secure_sites(result, folder) == []
    assert len(result.found) == 1 and words in result.found[0], (words, result.found, result.untested)
check.handshake, check.trusted_context, check.HOSTS = handshake, context_of, hosts

for answer_bytes, found in ((b"HTTP/1.1 200 OK\r\n\r\nOK\n", False), (b"HTTP/1.1 302 Found\r\nLocation: http://x/\r\n\r\n", True),
                            (b"HTTP/1.1 200 OK\r\n\r\n<html>OK, buy now</html>" + b"x" * 200, True), (b"garbage", True)):
    check.HOTSPOT = ("127.0.0.1", "/", b"OK")
    result = check.Result()
    check.plain_page(result, serve(answer_bytes))
    assert bool(result.found) == found, (answer_bytes, result.found, result.tested)

result = check.Result()
check.clock(result, ["Thu, 01 Jan 1970 00:00:00 GMT"])
assert result.found, "a clock years off was not said"
result = check.Result()
check.clock(result, ["", "nonsense"])
assert result.untested and not result.found

# What goes over the network does not say which system is testing it: the requests are NetworkManager's own for its
# connectivity check (no User-Agent), and no packet of the probe's names it or carries a host or vendor name
assert asked and all(b"amethystora" not in r.lower() and b"user-agent" not in r.lower() for r in asked), asked
assert b"GET / HTTP/1.1\r\nHost: 127.0.0.1\r\nAccept: */*\r\nConnection: close\r\n\r\n" in asked, asked
assert b"HEAD / HTTP/1.1\r\nHost: localhost\r\nAccept: */*\r\nConnection: close\r\n\r\n" in asked, asked
discover = probe.discover(MINE, XID)
assert b"amethystora" not in discover.lower()
# Ethernet, IPv4 and UDP headers, then BOOTP: no name (12), vendor class (60) or client identifier (61) among its options
assert sorted(probe.options(discover[14 + 20 + 8 + 240:])) == [53, 55], probe.options(discover[14 + 20 + 8 + 240:])

# What it says never calls a network safe
for result in (check.Result(), check.Result()):
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        result.found.append("x") if result.tested else result.tested.append("y")
        result.show("net")
    assert " safe" not in out.getvalue().lower(), out.getvalue()

print("test-net-check: the profiles, the probe, the name answers and the site checks hold")
