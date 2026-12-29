#!/usr/bin/python3
"""marionette.py PORT [fingerprint] -- asks a running Firefox (started with --marionette --remote-allow-system-access, and, as
newer releases ask, MOZ_REMOTE_ALLOW_SYSTEM_ACCESS=1) what its
enterprise policies and data collection preferences are, and prints one JSON object. For 99-browser-privacy.sh.

With `fingerprint`, the preferences ame security anti-fingerprint sets instead, and what a web page can read of the machine: a page
of a server of this script's own on the loopback, so that Firefox treats it as any site. For 94-browser-fingerprint.sh.
"""
import http.server
import json
import socket
import sys
import threading
import time

SCRIPT = """
const pref = (name) => Services.prefs.getBoolPref(name, null);
const active = Services.policies.getActivePolicies() || {};
return {
  status: Services.policies.status,
  policies: Object.keys(active),
  upload: pref("datareporting.healthreport.uploadEnabled"),
  uploadLocked: Services.prefs.prefIsLocked("datareporting.healthreport.uploadEnabled"),
  usage: pref("datareporting.usage.uploadEnabled"),
  sponsoredTopSites: pref("browser.newtabpage.activity-stream.showSponsoredTopSites"),
  sponsoredStories: pref("browser.newtabpage.activity-stream.showSponsored"),
  sponsoredLocked: Services.prefs.prefIsLocked("browser.newtabpage.activity-stream.showSponsoredTopSites"),
  online: pref("browser.urlbar.quicksuggest.online.enabled"),
  shield: Services.policies.isAllowed("Shield"),
};
"""

# The preferences by name, each with its value and whether it is locked, and what the policy engine could not apply
FINGERPRINT_CHROME = """
const names = ["privacy.fingerprintingProtection", "privacy.fingerprintingProtection.pbmode",
  "privacy.fingerprintingProtection.overrides", "privacy.globalprivacycontrol.enabled", "dom.battery.enabled", "geo.enabled",
  "dom.gamepad.enabled", "media.peerconnection.enabled", "media.peerconnection.ice.default_address_only",
  "media.peerconnection.ice.no_host", "privacy.trackingprotection.enabled", "privacy.trackingprotection.fingerprinting.enabled",
  "privacy.trackingprotection.cryptomining.enabled", "privacy.trackingprotection.emailtracking.enabled"];
const read = (name) => {
  switch (Services.prefs.getPrefType(name)) {
    case Services.prefs.PREF_BOOL: return Services.prefs.getBoolPref(name);
    case Services.prefs.PREF_STRING: return Services.prefs.getStringPref(name);
    case Services.prefs.PREF_INT: return Services.prefs.getIntPref(name);
    default: return null;
  }
};
// The list about:policies marks its rows from: what the engine could not apply, by policy. Null where this Firefox has none, so
// that a list that cannot be read is never taken for an empty one
let errors = null;
try {
  errors = Object.entries(ChromeUtils.importESModule("resource://gre/modules/PoliciesHelpers.sys.mjs").PolicyFailures.getAll())
    .flatMap(([policy, said]) => said.map((message) => `${policy}: ${message}`));
} catch (error) {}
return {
  policies: Object.keys(Services.policies.getActivePolicies() || {}),
  failed: Services.policies.status === Services.policies.FAILED,
  prefs: Object.fromEntries(names.map((name) => [name, { value: read(name), locked: Services.prefs.prefIsLocked(name) }])),
  errors,
};
"""

# What the page sees, read by its own script: one Marionette runs has a Date and an Intl of its own, which no protection of the page's
# touches. The candidates are those of a call that never leaves the machine: a "host" one names an address of the local network
FINGERPRINT_PAGE = """<!doctype html><title>vmlab</title><script>
const done = (seen) => { document.documentElement.dataset.seen = JSON.stringify(seen); };
(async () => {
  const seen = {
    zone: Intl.DateTimeFormat().resolvedOptions().timeZone,
    offset: new Date(2026, 6, 1).getTimezoneOffset(),
    cores: navigator.hardwareConcurrency,
    dark: matchMedia("(prefers-color-scheme: dark)").matches,
    gpc: navigator.globalPrivacyControl ?? null,
    geolocation: "geolocation" in navigator,
    gamepads: "getGamepads" in navigator,
    rtc: typeof RTCPeerConnection,
    candidates: null,
  };
  if (typeof RTCPeerConnection === "function") {
    const call = new RTCPeerConnection();
    const found = [];
    const gathered = new Promise((resolve) => {
      call.onicecandidate = (event) => (event.candidate && event.candidate.candidate ? found.push(event.candidate.candidate) : event.candidate || resolve());
      setTimeout(resolve, 10000);
    });
    call.createDataChannel("x");
    await call.setLocalDescription(await call.createOffer());
    await gathered;
    seen.signaling = call.signalingState;
    seen.candidates = found;
    call.close();
  }
  done(seen);
})().catch((error) => done({ error: String(error) }));
</script>"""


class Page(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        body = FINGERPRINT_PAGE.encode()
        self.send_response(200)
        self.send_header('Content-Type', 'text/html')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_):
        pass


def fingerprint(conn):
    conn.call('Marionette:SetContext', {'value': 'chrome'})
    result = conn.call('WebDriver:ExecuteScript', {'script': FINGERPRINT_CHROME, 'args': []})['value']
    server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Page)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    conn.call('Marionette:SetContext', {'value': 'content'})
    conn.call('WebDriver:Navigate', {'url': f'http://127.0.0.1:{server.server_port}/'})
    for _ in range(60):
        seen = conn.call('WebDriver:ExecuteScript', {'script': 'return document.documentElement.dataset.seen || null;', 'args': []})['value']
        if seen:
            break
        time.sleep(0.5)
    result['page'] = json.loads(seen) if seen else None
    server.shutdown()
    return result


class Connection:
    def __init__(self, port):
        self.sock = socket.create_connection(('127.0.0.1', port), timeout=60)
        self.buffer = b''
        self.id = 0
        self.read()  # the greeting

    def read(self):
        while b':' not in self.buffer:
            self.buffer += self.sock.recv(65536)
        size, rest = self.buffer.split(b':', 1)
        while len(rest) < int(size):
            rest += self.sock.recv(65536)
        self.buffer = rest[int(size):]
        return json.loads(rest[:int(size)])

    def call(self, name, params):
        self.id += 1
        body = json.dumps([0, self.id, name, params]).encode()
        self.sock.sendall(str(len(body)).encode() + b':' + body)
        reply = self.read()
        if reply[2]:
            raise RuntimeError(f'{name}: {reply[2]}')
        return reply[3]


def main():
    port = int(sys.argv[1])
    for _ in range(60):
        try:
            conn = Connection(port)
            break
        except OSError:
            time.sleep(2)
    else:
        sys.exit('Marionette did not answer')
    conn.call('WebDriver:NewSession', {'capabilities': {}})
    if sys.argv[2:] == ['fingerprint']:
        print(json.dumps(fingerprint(conn)))
        return
    conn.call('Marionette:SetContext', {'value': 'chrome'})
    result = conn.call('WebDriver:ExecuteScript', {'script': SCRIPT, 'args': []})
    print(json.dumps(result['value'] if isinstance(result, dict) and 'value' in result else result))


main()
