"""N12: everything that sends traffic through a proxy. A login in a proxy's address is never printed or kept."""

import re

from common import PROXY_TACTIC, LIMIT, Skip, env_files, expand, git_config, image_copy, ini, redact, tilde, variables, Report

PROXY_VARIABLES = [n for name in ("http_proxy", "https_proxy", "all_proxy", "ftp_proxy", "no_proxy") for n in (name, name.upper())]
# What the image policy of an organisation sets (amethystora-image-policy): read from the image's own copy under
# /usr/etc, which no account can change
POLICY = "usr/etc/environment.d/60-image-proxy.conf"


def policy_proxies(root):
    try:
        with open(f"{root or ''}/{POLICY}", encoding="utf-8") as handle:
            text = handle.read(LIMIT)
    except OSError:
        return set()
    return {redact(value).removeprefix("http://") for _, name, value in variables(text, PROXY_VARIABLES)}


class Proxy:
    def __init__(self, report, tree, system, root=""):
        self.report = report
        self.tree = tree
        self.system = system
        self.root = root
        self.policy = policy_proxies(root)

    def read(self, rel, limit=LIMIT):
        if self.system and image_copy(self.root, rel):
            return None
        return self.report.file(self.tree, rel, limit)

    def found(self, where, key, value, words=None, level="normal", date="", known=True, network=""):
        value = redact(value)[:300]
        if value.removeprefix("http://") in self.policy:
            return
        path = where if where.startswith(("/", "NetworkManager")) else self.tree.path(where)
        shown = tilde(path, self.report.home)
        text = words or f"{shown} sets {key} to {value}"
        if not known:
            text += ", which cannot be worked out without running it"
        if date:
            text += f" (file of {date})"
        self.report.add(f"{path}\0{key}\0{value}", text, level=level, allow=f"{path} {key} {value}", where=path, network=network)

    def environment(self):
        for rel in env_files(self.tree, self.system):
            got = self.read(rel)
            if got:
                for line, name, value in variables(got[0], PROXY_VARIABLES):
                    if value:
                        self.found(rel, name, value, level="quiet" if name.lower() == "no_proxy" else "normal", date=got[1],
                                   known=expand(value, "" if self.system else self.report.home)[1])

    def git(self):
        for rel, line, section, sub, key, value in git_config(self.report, self.tree, self.system):
            name = None
            if section == "http" and key == "proxy":
                name = f"http.{redact(sub)}.proxy" if sub else "http.proxy"
            elif section == "remote" and key == "proxy":
                name = f"remote.{redact(sub)}.proxy"
            elif section == "core" and key == "gitproxy":
                name = "core.gitProxy"
            if name and value:
                got = self.report.file(self.tree, rel)
                self.found(rel, name, value, date=got[1] if got else "")

    def keyed(self, rel, keys, limit=LIMIT):
        got = self.read(rel, limit)
        if got:
            for line, section, key, value in ini(got[0]):
                if key in keys and value:
                    self.found(rel, key, value, date=got[1])

    def json_file(self, rel):
        got = self.read(rel)
        if not got:
            return None, ""
        import json
        try:
            data = json.loads(got[0])
        except (ValueError, RecursionError):
            return None, ""
        return (data, got[1]) if isinstance(data, dict) else (None, "")

    def docker(self, rel, date_key="proxies"):
        data, date = self.json_file(rel)
        proxies = (data or {}).get("proxies")
        if not isinstance(proxies, dict):
            return
        for name, entry in list(proxies.items())[:20]:
            # ~/.docker/config.json nests them under a host ("default"), daemon.json does not
            entries = entry.items() if isinstance(entry, dict) else [(name, entry)]
            for key, value in entries:
                if str(key).lower().endswith("proxy") and str(key).lower() != "noproxy" and isinstance(value, str) and value:
                    self.found(rel, f"proxies.{redact(str(key))[:40]}", value, date=date)

    def containers(self, rel):
        got = self.read(rel)
        if not got:
            return
        for match in re.finditer(r"\b(https?_proxy|all_proxy)\s*=\s*([^\"'\s,\]]{1,300})", got[0], re.IGNORECASE):
            if match.group(2).lower() not in ("true", "false"):
                self.found(rel, match.group(1), match.group(2), date=got[1])

    # --- Browsers -------------------------------------------------------------------------------------------

    def firefox(self):
        for base in (".config/mozilla/firefox", ".mozilla/firefox", ".var/app/org.mozilla.firefox/.mozilla/firefox",
                     ".var/app/org.mozilla.firefox/.config/mozilla/firefox"):
            for profile in self.tree.list(base, 32):
                for name in ("prefs.js", "user.js"):
                    got = self.read(f"{base}/{profile}/{name}", 4 << 20)
                    if got:
                        self.firefox_prefs(f"{base}/{profile}/{name}", got)

    def firefox_prefs(self, rel, got):
        prefs = dict(re.findall(r'user_pref\("network\.proxy\.([a-z_]{1,40})",\s*("(?:[^"\\\n]|\\.){0,1000}"|-?\d{1,9}|true|false)\);',
                                got[0]))
        kind = prefs.get("type")
        value = lambda key: prefs.get(key, "").strip('"')
        if kind == "1":
            for scheme in ("http", "ssl", "socks"):
                if value(scheme):
                    self.found(rel, f"network.proxy.{scheme}", f"{value(scheme)}:{value(scheme + '_port')}", date=got[1])
        elif kind == "2" and value("autoconfig_url"):
            self.found(rel, "network.proxy.autoconfig_url", value("autoconfig_url"), date=got[1])
        elif kind == "4":
            self.found(rel, "network.proxy.type", "4",
                       f"{tilde(self.tree.path(rel), self.report.home)} has Firefox take a proxy from any network that offers one",
                       date=got[1])

    def launchers(self):
        folder = ".local/share/applications"
        for name in self.tree.list(folder, 100):
            if not name.endswith(".desktop"):
                continue
            got = self.read(f"{folder}/{name}", 1 << 16)
            if got:
                for match in re.finditer(r"^Exec=.*?--proxy-(server|pac-url)=(\"[^\"\n]*\"|\S+)", got[0], re.MULTILINE):
                    self.found(f"{folder}/{name}", f"--proxy-{match.group(1)}", match.group(2).strip('"'), date=got[1])

    def policies(self):
        """The system's browser policies, which any account reads and only an administrator writes."""
        for rel in ("etc/firefox/policies/policies.json",):
            data, date = self.json_file(rel)
            proxy = ((data or {}).get("policies") or {}).get("Proxy")
            if isinstance(proxy, dict) and proxy.get("Mode") not in (None, "none", "system"):
                self.found(rel, "Proxy", str(proxy.get("HTTPProxy") or proxy.get("AutoConfigURL") or proxy.get("Mode")), date=date)
        for folder in ("etc/chromium/policies/managed", "etc/opt/chrome/policies/managed"):
            for name in self.tree.list(folder, 30):
                if not name.endswith(".json"):
                    continue
                rel = f"{folder}/{name}"
                data, date = self.json_file(rel)
                for key in ("ProxyMode", "ProxyServer", "ProxyPacUrl", "ProxySettings"):
                    value = (data or {}).get(key)
                    if key == "ProxySettings" and isinstance(value, dict):
                        value = value.get("ProxyServer") or value.get("ProxyPacUrl") or value.get("ProxyMode")
                    if isinstance(value, str) and value not in ("", "direct", "system"):
                        self.found(rel, key, value, date=date)

    # --- GNOME ----------------------------------------------------------------------------------------------

    def gnome(self):
        """GNOME's own setting. Read with gsettings, and only where the account's settings database is a plain file;
        the login the settings may hold is never printed."""
        try:
            if self.tree.read(".config/dconf/user", 16 << 20) is None:
                return
        except Skip as skip:
            self.report.skipped(self.tree.path(".config/dconf/user"), skip.why)
            return
        import subprocess
        try:
            out = subprocess.run(["/usr/bin/gsettings", "list-recursively", "org.gnome.system.proxy"], capture_output=True,
                                 text=True, timeout=5).stdout
        except (OSError, subprocess.SubprocessError, UnicodeError):
            return
        settings = {}
        for line in out.splitlines():
            found = re.match(r"^org\.gnome\.system\.proxy(?:\.([a-z]+))? ([a-z-]+) (.*)$", line)
            if found:
                settings[(found.group(1) or "", found.group(2))] = found.group(3).strip("'")
        where = self.tree.path(".config/dconf/user")
        mode = settings.get(("", "mode"))
        if mode == "manual":
            for scheme in ("http", "https", "socks", "ftp"):
                host, port = settings.get((scheme, "host"), ""), settings.get((scheme, "port"), "0")
                if host:
                    value = redact(f"{host}:{port}")
                    self.found(where, f"org.gnome.system.proxy.{scheme}", value,
                               f"GNOME sends {scheme} traffic through the proxy {value}")
        elif mode == "auto":
            url = settings.get(("", "autoconfig-url"), "")
            if url:
                url = redact(url)
                self.found(where, "org.gnome.system.proxy.autoconfig-url", url, f"GNOME takes its proxy from the script at {url}")
            else:
                self.found(where, "org.gnome.system.proxy.mode", "auto",
                           "GNOME's proxy is automatic with no address: any network can name a proxy")

    def network_manager(self, profiles, wpad):
        """PROFILES: {uuid: (name, pac-url or '')} of the profiles with a proxy set to automatic; WPAD: {name: url} of
        the addresses a lease offered."""
        for uuid, (name, pac) in sorted(profiles.items()):
            self.found(f"NetworkManager/{uuid}", "proxy.pac-url", pac or "auto",
                       f"The network profile {name} takes a proxy from {redact(pac) if pac else 'the network'}", network=name)
        for name, url in sorted(wpad.items()):
            self.found(f"NetworkManager/{name}", "wpad", url, f"The network {name} offers a proxy script: {redact(url)}", network=name)

    def system_files(self):
        self.keyed("etc/dnf/dnf.conf", {"proxy"})
        for name in self.tree.list("etc/yum.repos.d"):
            if name.endswith(".repo"):
                self.keyed(f"etc/yum.repos.d/{name}", {"proxy"})
        self.keyed("etc/wgetrc", {"http_proxy", "https_proxy"})
        self.keyed("etc/wget2rc", {"http-proxy", "https-proxy"})
        self.keyed("etc/pip.conf", {"proxy"})
        self.docker("etc/docker/daemon.json")
        self.containers("etc/containers/containers.conf")
        for folder in ("etc/containers/containers.conf.d", "etc/systemd/system/docker.service.d"):
            for name in self.tree.list(folder):
                if name.endswith(".conf"):
                    self.containers(f"{folder}/{name}")
        self.policies()

    def run(self):
        self.environment()
        self.git()
        if self.system:
            self.system_files()
            return
        for rel in (".npmrc", ".config/pnpm/rc"):
            self.keyed(rel, {"proxy", "https-proxy", "http-proxy"})
        for rel in (".config/pip/pip.conf", ".pip/pip.conf"):
            self.keyed(rel, {"proxy"})
        for rel in (".curlrc", ".config/curlrc"):
            self.keyed(rel, {"proxy", "--proxy", "-x", "preproxy", "socks5", "socks5-hostname"})
        self.keyed(".wget2rc", {"http-proxy", "https-proxy"})
        self.keyed(".wgetrc", {"http_proxy", "https_proxy"})
        self.docker(".docker/config.json")
        self.containers(".config/containers/containers.conf")
        self.firefox()
        self.launchers()
        self.gnome()


def scan(tree, system, home="", root="", profiles=None, wpad=None):
    report = Report("net-proxy", home, PROXY_TACTIC)
    proxy = Proxy(report, tree, system, root)
    proxy.run()
    if system:
        proxy.network_manager(profiles or {}, wpad or {})
    return report
