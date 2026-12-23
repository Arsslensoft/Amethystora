"""N13: every certificate authority this computer or an account trusts beyond what the image ships.

A browser's store (NSS's cert9.db) is read as bytes and opened from memory with SQLite, so nothing about it is
touched, a running browser included. Certificates are parsed by a few bounded lines of DER, and their names are
cleaned before they are shown. The id and the allow entry of an authority are its SHA-256 fingerprint in a store.
"""

import os
import re
import time
from _sha1 import sha1
from _sha2 import sha256
from binascii import Error as Base64Error, a2b_base64, b2a_base64

from common import TRUST_TACTIC, LIMIT, Skip, env_files, expand, git_config, image_copy, ini, tilde, variables, Report, clean

# The image's roots, and where an image's organisation declares its own (amethystora-image-policy): both under
# /usr, which nothing changes on a running machine
BUILTIN = ("usr/share/pki/ca-trust-source/ca-bundle.trust.p11-kit",)
BUILTIN_FOLDERS = ("usr/share/pki/ca-trust-source/anchors",)
EXPECTED = "usr/share/amethystora/trust.d"
# Bundles the system makes: a tool told to use one of them adds no trust
SYSTEM_BUNDLES = ("/etc/pki/", "/etc/ssl/", "/usr/share/pki/", "/usr/lib/ssl/")
CA_VARIABLES = ("NODE_EXTRA_CA_CERTS", "SSL_CERT_FILE", "SSL_CERT_DIR", "REQUESTS_CA_BUNDLE", "CURL_CA_BUNDLE",
                "GIT_SSL_CAINFO")
PEM = re.compile(rb"-----BEGIN (TRUSTED )?CERTIFICATE-----([A-Za-z0-9+/=\s]+)-----END (?:TRUSTED )?CERTIFICATE-----")


# --- DER ------------------------------------------------------------------------------------------------------

def tlv(data, at):
    """(tag, start of the value, end) of the element at AT; ValueError where it does not fit in DATA."""
    if at + 2 > len(data):
        raise ValueError("short")
    tag, length = data[at], data[at + 1]
    at += 2
    if length & 0x80:
        count = length & 0x7F
        if not 1 <= count <= 3 or at + count > len(data):
            raise ValueError("length")
        length = int.from_bytes(data[at:at + count], "big")
        at += count
    if at + length > len(data):
        raise ValueError("short")
    return tag, at, at + length


NAMES = {b"\x55\x04\x03": "CN", b"\x55\x04\x0a": "O", b"\x55\x04\x0b": "OU"}


def certificate(der):
    """(the DER of the certificate alone, its subject in words) or ValueError."""
    tag, start, end = tlv(der, 0)
    if tag != 0x30:
        raise ValueError("not a certificate")
    der = der[:end]
    tag, at, tbs_end = tlv(der, start)
    if tag != 0x30:
        raise ValueError("not a certificate")
    tag, _, after = tlv(der, at)
    if tag == 0xA0:     # version
        at = after
    for _ in range(4):  # serial, signature algorithm, issuer, validity
        at = tlv(der, at)[2]
    tag, at, subject_end = tlv(der, at)
    if tag != 0x30 or subject_end > tbs_end:
        raise ValueError("no subject")
    parts = []
    for _ in range(32):
        if at >= subject_end:
            break
        _, set_at, set_end = tlv(der, at)
        _, seq_at, _ = tlv(der, set_at)
        _, oid_at, oid_end = tlv(der, seq_at)
        kind, value_at, value_end = tlv(der, oid_end)
        label = NAMES.get(der[oid_at:oid_end])
        if label:
            encoding = "utf-16-be" if kind == 0x1E else "utf-8"
            parts.append(f"{label}={clean(der[value_at:value_end][:200].decode(encoding, 'replace'), 100)}")
        at = set_end
    return der, ", ".join(parts) or "no name"


def pem_certificates(raw, limit=200):
    """Each certificate of a PEM text, or of the DER file itself."""
    found = []
    for match in PEM.finditer(raw):
        try:
            found.append(certificate(a2b_base64(b"".join(match.group(2).split()), strict_mode=True)))
        except (ValueError, Base64Error):
            continue
        if len(found) >= limit:
            break
    if not found and raw[:1] == b"\x30":
        try:
            found.append(certificate(raw))
        except ValueError:
            pass
    return found


def p11kit_certificates(raw, limit=500):
    """The certificates of a p11-kit persist file that are trusted as authorities and not distrusted."""
    found = []
    for block in raw.split(b"[p11-kit-object-v1]")[1:][:limit * 2]:
        if re.search(rb"^x-distrusted:\s*true", block, re.MULTILINE) or re.search(rb"^class:\s*x-certificate-extension", block, re.MULTILINE):
            continue
        if not re.search(rb"^trusted:\s*true", block, re.MULTILINE):
            continue
        found += pem_certificates(block, 1)
        if len(found) >= limit:
            break
    return found


def fingerprint(der):
    return sha256(der).hexdigest()


def shown_fingerprint(digest):
    return ":".join(digest[i:i + 2] for i in range(0, 64, 2)).upper()


def read_root(root, rel, limit):
    try:
        with open(os.path.join(root or "/", rel), "rb") as handle:
            return handle.read(limit)
    except OSError:
        return b""


def builtin_roots(root):
    """The image's roots that are trusted, as one text of their base64, to look a certificate up in: parsing and
    hashing all of them would cost more than the rest of a reader's run."""
    bundles = [read_root(root, rel, 4 << 20) for rel in BUILTIN]
    for folder in BUILTIN_FOLDERS:
        try:
            names = sorted(os.listdir(os.path.join(root or "/", folder)))[:200]
        except OSError:
            continue
        bundles += [read_root(root, f"{folder}/{name}", LIMIT) for name in names]
    bodies = [b""]
    for raw in bundles:
        blocks = raw.split(b"[p11-kit-object-v1]")[1:] if b"[p11-kit-object-v1]" in raw else [raw]
        for block in blocks:
            if block is not raw and (not re.search(rb"^trusted:\s*true", block, re.MULTILINE)
                                     or re.search(rb"^x-distrusted:\s*true", block, re.MULTILINE)):
                continue
            bodies += [b"".join(match.group(2).split()) for match in PEM.finditer(block)]
    return b"|".join(bodies + [b""])


def expected_roots(root):
    """Authorities the image's organisation declared, one SHA-256 fingerprint a line."""
    digests = set()
    try:
        names = os.listdir(os.path.join(root or "/", EXPECTED))[:50]
    except OSError:
        return digests
    for name in names:
        digests |= set(re.findall(r"^[0-9a-f]{64}", read_root(root, f"{EXPECTED}/{name}", LIMIT).decode("ascii", "replace"),
                                  re.MULTILINE))
    return digests


# --- NSS ------------------------------------------------------------------------------------------------------

def be(value):
    return int.from_bytes(value[-4:], "big") if isinstance(value, bytes) else -1


def nss_authorities(data):
    """(DER, subject) of each certificate a store's trust objects make an authority for web servers or clients.
    Raises sqlite3.Error or ValueError where it is not a store."""
    # The C module under sqlite3, whose Python package costs a reader more than the query does
    import _sqlite3
    con = _sqlite3.connect(":memory:")
    try:
        con.deserialize(data)
        con.execute("PRAGMA trusted_schema=OFF")
        columns = {row[1] for row in con.execute("PRAGMA table_info(nssPublic)")}
        if not {"a0", "a11"} <= columns:
            return []
        certificates, trusted = {}, []
        wanted = [c for c in ("a0", "a11", "a81", "a82", "a62c", "a62d", "a635", "ace536358", "ace536359", "ace5363b4")
                  if c in columns]
        for values in con.execute(f"SELECT {','.join(wanted)} FROM nssPublic LIMIT 3000"):
            row = dict(zip(wanted, values))
            kind = be(row.get("a0"))
            if kind == 1 and isinstance(row.get("a11"), bytes):
                der = row["a11"]
                certificates[sha1(der).digest()] = der
                certificates[(row.get("a81"), row.get("a82"))] = der
            elif kind in (0xB, 0xCE534353):
                # PKCS#11 3.2's trust object (CKT_TRUST_ANCHOR is 2), or NSS's older one (TRUSTED_DELEGATOR)
                new = 2 in (be(row.get("a62c")), be(row.get("a62d")))
                old = 0xCE534352 in (be(row.get("ace536358")), be(row.get("ace536359")))
                if new or old:
                    trusted.append((row.get("a635") or row.get("ace5363b4"), (row.get("a81"), row.get("a82"))))
        found = []
        for digest, pair in trusted:
            der = certificates.get(digest) or certificates.get(pair)
            if der:
                try:
                    found.append(certificate(der))
                except ValueError:
                    continue
        return found
    finally:
        con.close()


NSS_BASES = (".local/share/pki/nssdb", ".pki/nssdb")
NSS_PROFILES = (".config/mozilla/firefox", ".mozilla/firefox", ".thunderbird")


def nss_stores(tree):
    """The folders of the account's NSS stores, at most 60 of them."""
    folders = list(NSS_BASES)
    for base in NSS_PROFILES:
        folders += [f"{base}/{p}" for p in tree.list(base, 24)]
    for app in tree.list(".var/app", 100):
        folders += [f".var/app/{app}/{p}" for p in (".pki/nssdb", "data/pki/nssdb")]
        for base in (".mozilla/firefox", ".config/mozilla/firefox", ".thunderbird"):
            folders += [f".var/app/{app}/{base}/{p}" for p in tree.list(f".var/app/{app}/{base}", 8)]
    return folders[:300]


class Trust:
    def __init__(self, report, tree, system, root=""):
        self.report = report
        self.tree = tree
        self.system = system
        self.root = root
        self.builtin = None
        self.expected = expected_roots(root)

    def authority(self, der, subject, store, date="", shipped=False):
        digest = fingerprint(der)
        if digest in self.expected:
            return
        if self.builtin is None:
            self.builtin = builtin_roots(self.root)
        if b"|" + b2a_base64(der, newline=False) + b"|" in self.builtin:
            return
        shown = tilde(store, self.report.home)
        when = f", file of {date}" if date else ""
        self.report.add(f"{store}\0{digest}",
                        f"An authority that can vouch for websites is trusted in {shown}: {subject} "
                        f"(SHA-256 {shown_fingerprint(digest)}{when})", allow=digest, where=store)

    def anchors(self):
        """The system's own: what an administrator added under /etc/pki/ca-trust/source and /etc/pki/nssdb."""
        base = "etc/pki/ca-trust/source"
        files = [(f"{base}/anchors/{n}", True) for n in self.tree.list(f"{base}/anchors")]
        files += [(f"{base}/{n}", False) for n in self.tree.list(base) if n not in ("anchors", "blocklist", "README")]
        for rel, anchor in files:
            if image_copy(self.root, rel):
                continue
            try:
                got = self.tree.read(rel, 4 << 20)
            except Skip as skip:
                if skip.why != "notfile":
                    self.report.skipped(self.tree.path(rel), skip.why)
                continue
            if not got:
                continue
            raw, mtime = got
            if b"[p11-kit-object-v1]" in raw:
                certificates = p11kit_certificates(raw)
            elif anchor:
                certificates = pem_certificates(raw)
            else:
                # Outside anchors/ a plain certificate grants nothing; OpenSSL's TRUSTED form does
                certificates = [c for c in pem_certificates(raw)] if b"BEGIN TRUSTED CERTIFICATE" in raw else []
            date = date_of(mtime)
            for der, subject in certificates:
                self.authority(der, subject, self.tree.path(rel), date)
        self.nss("etc/pki/nssdb")

    def nss(self, folder):
        rel = f"{folder}/cert9.db"
        try:
            got = self.tree.read(rel, 16 << 20)
        except Skip as skip:
            self.report.skipped(self.tree.path(rel), skip.why)
            return
        if not got:
            return
        raw, mtime = got
        import _sqlite3
        try:
            found = nss_authorities(raw)
        except (_sqlite3.Error, ValueError, MemoryError, OverflowError):
            self.report.add(f"unread\0{self.tree.path(rel)}",
                            f"{tilde(self.tree.path(rel), self.report.home)} could not be read as a certificate store, so it is not checked",
                            allow=f"{self.tree.path(rel)} unread")
            return
        for der, subject in found:
            self.authority(der, subject, self.tree.path(folder), date_of(mtime))

    def policies(self):
        """Browser policies that add an authority."""
        import json as js
        paths = [("etc/firefox/policies/policies.json", "firefox")]
        for folder in ("etc/chromium/policies/managed", "etc/opt/chrome/policies/managed"):
            paths += [(f"{folder}/{n}", "chromium") for n in self.tree.list(folder, 30) if n.endswith(".json")]
        for rel, kind in paths:
            got = None if image_copy(self.root, rel) else self.report.file(self.tree, rel)
            if not got:
                continue
            try:
                data = js.loads(got[0])
            except (ValueError, RecursionError):
                continue
            if not isinstance(data, dict):
                continue
            path = self.tree.path(rel)
            if kind == "firefox":
                certificates = ((data.get("policies") or {}).get("Certificates") or {})
                if isinstance(certificates, dict):
                    if certificates.get("ImportEnterpriseRoots") is True:
                        self.report.add(f"{path}\0enterprise", f"{path} has Firefox take the system's added authorities (ImportEnterpriseRoots)",
                                        level="quiet", allow=f"{path} enterprise")
                    for name in certificates.get("Install", [])[:50] if isinstance(certificates.get("Install"), list) else []:
                        name = clean(name, 200)
                        self.report.add(f"{path}\0install\0{name}", f"{path} has Firefox trust the authority in {name} (file of {got[1]})",
                                        allow=f"{path} {name}")
            else:
                for key in ("CACertificates", "CACertificatesWithConstraints"):
                    for entry in data.get(key, [])[:50] if isinstance(data.get(key), list) else []:
                        value = entry.get("certificate") if isinstance(entry, dict) else entry
                        try:
                            der, subject = certificate(a2b_base64(str(value)[:100000], strict_mode=True))
                        except (ValueError, Base64Error):
                            continue
                        self.authority(der, subject, path, got[1])

    def told(self, store, key, value, date):
        """A tool told to trust a file besides the system's."""
        value = clean(value, 300)
        if not value:
            return
        real, known = expand(value, "" if self.system else self.report.home)
        if known and all((os.path.normpath(p) + "/").startswith(SYSTEM_BUNDLES) for p in real.split(":") if p):
            return
        shown = tilde(store, self.report.home)
        words = f"the authorities in {tilde(real, self.report.home)}" if known else \
            f"authorities from {value}, which cannot be worked out without running it"
        self.report.add(f"{store}\0{key}\0{value}", f"{shown} tells a tool to trust {words} ({key}, file of {date})",
                        allow=f"{store} {key} {value}", where=store)

    def tools(self):
        for rel in env_files(self.tree, self.system):
            if self.system and image_copy(self.root, rel):
                continue
            got = self.report.file(self.tree, rel)
            if got:
                for _, name, value in variables(got[0], CA_VARIABLES):
                    self.told(self.tree.path(rel), name, value, got[1])
        for rel, _, section, sub, key, value in git_config(self.report, self.tree, self.system):
            if section == "http" and key in ("sslcainfo", "sslcapath"):
                got = self.report.file(self.tree, rel)
                self.told(self.tree.path(rel), f"http.{key}", value, got[1] if got else "")
        files = (("etc/pip.conf", ("cert",)), ("etc/wgetrc", ("ca_certificate", "ca_directory"))) if self.system else \
            ((".npmrc", ("cafile", "ca")), (".config/pnpm/rc", ("cafile", "ca")), (".config/pip/pip.conf", ("cert",)),
             (".pip/pip.conf", ("cert",)), (".curlrc", ("cacert", "--cacert", "capath")), (".config/curlrc", ("cacert", "--cacert")),
             (".wgetrc", ("ca_certificate", "ca_directory")), (".wget2rc", ("ca-certificate", "ca-directory")))
        for rel, keys in files:
            if self.system and image_copy(self.root, rel):
                continue
            got = self.report.file(self.tree, rel)
            if got:
                for _, _, key, value in ini(got[0]):
                    if key in keys:
                        self.told(self.tree.path(rel), key, value, got[1])

    def run(self):
        self.tools()
        if self.system:
            self.anchors()
            self.policies()
        else:
            for folder in nss_stores(self.tree):
                self.nss(folder)


def date_of(mtime):
    return time.strftime("%Y-%m-%d", time.localtime(mtime))


def scan(tree, system, home="", root=""):
    report = Report("net-trust", home, TRUST_TACTIC)
    Trust(report, tree, system, root).run()
    return report
