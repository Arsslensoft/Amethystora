"""N14: tools told to skip certificate, host-key or signature checks.

A setting that holds for every host is 'normal'; one limited to a host is 'quiet' and listed. 'fix' is how the
tool's own command unsets it (ame security checks fix): {"tool", "args"}, never built from anything but the key's
own name, a section checked against a pattern, and the file it was read from. Where there is none, the line to
remove is named. Nothing here edits a file.
"""

import re

from common import PROXY_TACTIC, TRUST_TACTIC, env_files, expand, git_config, image_copy, ini, redact, tilde, unquote, variables, Report

OFF = ("false", "no", "off", "0")
ON = ("true", "yes", "on", "1")

# Variables that switch a check off, with the values that do
VARIABLES = {
    "GIT_SSL_NO_VERIFY": lambda v: v != "" and v.lower() not in OFF,
    "NODE_TLS_REJECT_UNAUTHORIZED": lambda v: v == "0",
    "GOINSECURE": lambda v: v != "",
    "GOSUMDB": lambda v: v.lower() == "off",
    "PYTHONHTTPSVERIFY": lambda v: v == "0",
    "ANSIBLE_HOST_KEY_CHECKING": lambda v: v.lower() in OFF,
    "UV_INSECURE_HOST": lambda v: v != "",
    "MAVEN_OPTS": lambda v: "securitymode=insecure" in v.lower().replace("-d", ""),
}
# The variables of these switch a check off by one exact value, so one that only a shell can work out is said as such
BY_VALUE = ("NODE_TLS_REJECT_UNAUTHORIZED", "GOSUMDB", "PYTHONHTTPSVERIFY", "ANSIBLE_HOST_KEY_CHECKING")
SAFE_SECTION = re.compile(r"^[A-Za-z0-9._-]{1,100}$")


class Checks:
    def __init__(self, report, tree, system, root=""):
        self.report = report
        self.tree = tree
        self.system = system
        self.root = root

    def read(self, rel):
        if self.system and image_copy(self.root, rel):
            return None
        return self.report.file(self.tree, rel)

    def found(self, rel, line, key, value, words, scoped=False, fix=None, date=""):
        path = self.tree.path(rel)
        shown = tilde(path, self.report.home)
        at = f"line {line}, " if line else ""
        self.report.add(f"{path}\0{key}\0{value}", f"{shown} {words} ({at}file of {date})",
                        level="quiet" if scoped else "normal", allow=f"{path} {key} {value}", fix=fix,
                        where=f"{path}:{line}" if line else path)

    def git(self):
        for rel, line, section, sub, key, value in git_config(self.report, self.tree, self.system):
            if section == "http" and key == "sslverify" and value.lower() in OFF:
                name = f"http.{sub}.sslVerify" if sub else "http.sslVerify"
                scope = f" for {redact(sub)}" if sub else " for every address"
                fix = {"tool": "git", "args": ["config", "--file", self.tree.path(rel), "--unset-all", name]}
                self.found(rel, line, f"http.{redact(sub)}.sslverify" if sub else "http.sslverify", value.lower(),
                           f"tells git not to check certificates{scope}", bool(sub), None if self.system else fix,
                           self.date(rel))

    def date(self, rel):
        got = self.report.file(self.tree, rel)
        return got[1] if got else ""

    def environment(self):
        for rel in env_files(self.tree, self.system):
            got = self.read(rel)
            if not got:
                continue
            for line, name, value in variables(got[0], list(VARIABLES)):
                if VARIABLES[name](value):
                    scoped = name in ("GOINSECURE", "UV_INSECURE_HOST") and "*" not in value
                    self.found(rel, line, name, redact(value)[:80],
                               f"sets {name}={redact(value)[:80]}, which skips a check", scoped, None, got[1])
                elif name in BY_VALUE and not expand(value, "" if self.system else self.report.home)[1]:
                    self.found(rel, line, name, redact(value)[:80], f"sets {name}={redact(value)[:80]}, which cannot be "
                               "worked out without running it: it may skip a check", False, None, got[1])

    def keyed(self, rel, keys, words, fix=None, scoped=lambda section, key: False):
        """An INI-like file: KEYS maps a key to the test of its value."""
        got = self.read(rel)
        if not got:
            return
        for line, section, key, value in ini(got[0]):
            if key in keys and keys[key](value):
                unset = fix(section, key) if fix and not self.system else None
                label = f"{section}.{key}" if section else key
                self.found(rel, line, label, redact(value)[:80], f"{words(key, redact(value)[:80])}",
                           scoped(section, key), unset, got[1])

    def regex(self, rel, pattern, key, words, scoped=False, fix=None):
        got = self.read(rel)
        if not got:
            return
        for line, text in enumerate(got[0].splitlines()[:5000], 1):
            if re.match(pattern, text, re.IGNORECASE):
                self.found(rel, line, key, "off", words, scoped, fix, got[1])

    def tools(self):
        def npm_fix(section, key):
            return {"tool": "npm", "args": ["config", "delete", "--userconfig", self.tree.path(".npmrc"), key]}

        def pip_fix(section, key):
            if not SAFE_SECTION.match(section):
                return None
            return {"tool": "pip3", "args": ["config", "--user", "unset", f"{section}.{key}"]}

        def says(tool):
            return lambda key, value: f"tells {tool} to skip a check ({key} = {value})" if value else f"tells {tool} to skip a check ({key})"

        false = lambda v: v.lower() in OFF
        for rel in (".npmrc", ".config/pnpm/rc"):
            self.keyed(rel, {"strict-ssl": false}, says("npm"), fix=npm_fix if rel == ".npmrc" else None)
        for rel in (".config/pip/pip.conf", ".pip/pip.conf"):
            self.keyed(rel, {"trusted-host": lambda v: v != ""}, says("pip"), pip_fix, lambda s, k: True)
        self.keyed(".curlrc", {"insecure": lambda v: True, "--insecure": lambda v: True, "-k": lambda v: True}, says("curl"))
        self.keyed(".config/curlrc", {"insecure": lambda v: True, "--insecure": lambda v: True, "-k": lambda v: True},
                   says("curl"))
        for rel in (".wget2rc", ".wgetrc"):
            self.keyed(rel, {"check-certificate": false, "check_certificate": false, "no-check-certificate": lambda v: v.lower() not in OFF},
                       says("wget"))
        self.keyed(".ansible.cfg", {"host_key_checking": false}, says("Ansible"))
        self.keyed(".config/go/env", {"gosumdb": lambda v: v.lower() == "off", "goinsecure": lambda v: v != ""},
                   says("Go"), lambda s, k: {"tool": "go", "args": ["env", "-u", k.upper()]},
                   lambda s, k: False)
        self.regex(".yarnrc.yml", r"^enableStrictSsl:\s*false\b", "enableStrictSsl", "tells Yarn to skip certificate checks")
        self.regex(".yarnrc", r"^\s*\"?strict-ssl\"?\s+false\b", "strict-ssl", "tells Yarn to skip certificate checks")
        self.regex(".condarc", r"^ssl_verify:\s*(false|no|off)\b", "ssl_verify", "tells conda to skip certificate checks")
        self.regex(".gemrc", r"^:ssl_verify_mode:\s*0\b", "ssl_verify_mode", "tells RubyGems to skip certificate checks")
        for rel in (".m2/settings.xml", ".m2/maven.config", ".mvn/maven.config", ".mavenrc"):
            self.regex(rel, r".*aether\.transport\.https\.securityMode(>|=)\s*insecure", "securityMode",
                       "tells Maven to skip certificate checks")
        self.toml_files()
        self.json_files()
        self.regex(".kube/config", r"^\s*insecure-skip-tls-verify:\s*true\b", "insecure-skip-tls-verify",
                   "tells kubectl to skip certificate checks for a cluster", True)

    def toml(self, rel):
        import tomllib
        got = self.read(rel)
        if not got:
            return None, ""
        try:
            return tomllib.loads(got[0]), got[1]
        except (ValueError, RecursionError):
            self.report.add(f"unread\0{self.tree.path(rel)}", f"{tilde(self.tree.path(rel), self.report.home)} could not be read as TOML, so it is not checked")
            return None, ""

    def toml_files(self):
        data, date = self.toml("etc/containers/registries.conf" if self.system else ".config/containers/registries.conf")
        rel = "etc/containers/registries.conf" if self.system else ".config/containers/registries.conf"
        self.registries(rel, data, date)
        if self.system:
            for name in self.tree.list("etc/containers/registries.conf.d"):
                if name.endswith(".conf"):
                    rel = f"etc/containers/registries.conf.d/{name}"
                    data, date = self.toml(rel)
                    self.registries(rel, data, date)
        else:
            data, date = self.toml(".config/uv/uv.toml")
            if data:
                hosts = data.get("allow-insecure-host") or (data.get("pip") or {}).get("allow-insecure-host")
                for host in hosts[:50] if isinstance(hosts, list) else []:
                    self.found(".config/uv/uv.toml", 0, "allow-insecure-host", redact(str(host))[:80],
                               f"tells uv not to check certificates of {redact(str(host))[:80]}", True, None, date)

    def registries(self, rel, data, date):
        if not isinstance(data, dict):
            return
        entries = data.get("registry")
        for entry in entries[:100] if isinstance(entries, list) else []:
            if isinstance(entry, dict) and entry.get("insecure") is True:
                name = redact(str(entry.get("location") or entry.get("prefix") or "a registry"))[:80]
                self.found(rel, 0, "insecure", name, f"lets containers fetch from {name} without a check", True, None, date)

    def json(self, rel):
        got = self.read(rel)
        if not got:
            return None, ""
        import json
        try:
            data = json.loads(got[0])
        except (ValueError, RecursionError):
            return None, ""
        return (data, got[1]) if isinstance(data, dict) else (None, "")

    def json_files(self):
        rel = "etc/docker/daemon.json" if self.system else ".config/docker/daemon.json"
        data, date = self.json(rel)
        registries = data.get("insecure-registries") if data else None
        for name in registries[:50] if isinstance(registries, list) else []:
            name = redact(str(name))[:80]
            self.found(rel, 0, "insecure-registries", name, f"lets Docker fetch from {name} without a check", True, None, date)
        if self.system:
            return
        data, date = self.json(".config/composer/config.json")
        config = (data or {}).get("config")
        if isinstance(config, dict):
            if config.get("disable-tls") is True:
                self.found(".config/composer/config.json", 0, "disable-tls", "true", "tells Composer not to use TLS", False, None, date)
            if config.get("secure-http") is False:
                self.found(".config/composer/config.json", 0, "secure-http", "false", "lets Composer use plain HTTP", False, None, date)

    def ssh(self):
        """StrictHostKeyChecking no or off, and UserKnownHostsFile /dev/null. Under Host * or before any Host it holds
        for every host; under one host it is scoped. accept-new still refuses a changed key, so it is not listed."""
        files = ["etc/ssh/ssh_config"] + [f"etc/ssh/ssh_config.d/{n}" for n in self.tree.list("etc/ssh/ssh_config.d")] \
            if self.system else [".ssh/config"]
        todo = [(rel, 0, True) for rel in files]
        seen = set()
        while todo and len(seen) < 40:
            rel, depth, everywhere = todo.pop(0)
            if rel in seen:
                continue
            seen.add(rel)
            got = self.read(rel)
            if not got:
                continue
            broad = everywhere
            for line, text in enumerate(got[0].splitlines()[:5000], 1):
                found = re.match(r"^\s*([A-Za-z]+)(?:\s+|\s*=\s*)(.*?)\s*$", text)
                if not found:
                    continue
                word, rest = found.group(1).lower(), found.group(2)
                if word == "host":
                    broad = "*" in rest.split()
                elif word == "match":
                    broad = rest.strip().lower() == "all"
                elif word == "include" and depth < 3 and not self.system:
                    for target in rest.split():
                        target = unquote(target)
                        if target.startswith("~/.ssh/"):
                            target = target[2:]
                        elif not target.startswith(("/", "~")):
                            target = ".ssh/" + target
                        else:
                            continue
                        folder, _, pattern = target.rpartition("/")
                        if "*" in pattern:
                            suffix = pattern.replace("*", "")
                            todo += [(f"{folder}/{n}", depth + 1, broad) for n in self.tree.list(folder) if suffix in n]
                        else:
                            todo.append((target, depth + 1, broad))
                elif word == "stricthostkeychecking" and unquote(rest).lower() in ("no", "off"):
                    self.found(rel, line, word, "off", "lets SSH connect to a host whose key changed or is unknown",
                               not broad, None, got[1])
                elif word == "userknownhostsfile" and "/dev/null" in rest.split():
                    self.found(rel, line, word, "/dev/null", "makes SSH forget every host's key", not broad, None, got[1])

    def system_packages(self):
        """dnf's certificate and signature checks, and a system Flatpak remote without them."""
        files = ["etc/dnf/dnf.conf"] + [f"etc/yum.repos.d/{n}" for n in self.tree.list("etc/yum.repos.d") if n.endswith(".repo")]
        for rel in files:
            got = self.read(rel)
            if not got:
                continue
            sections = {}
            for line, section, key, value in ini(got[0]):
                sections.setdefault(section, {})[key] = (line, value)
            for section, keys in sections.items():
                if section != "main" and keys.get("enabled", (0, "1"))[1].lower() in OFF:
                    continue
                for key in ("sslverify", "gpgcheck", "pkg_gpgcheck"):
                    if key in keys and keys[key][1].lower() in OFF:
                        name = redact(section)[:80]
                        words = "skips certificate checks" if key == "sslverify" else "skips signature checks"
                        self.found(rel, keys[key][0], f"{name}.{key}", "off",
                                   f"{words} in the package settings [{name}]", section != "main", None, got[1])
        self.flatpak("var/lib/flatpak/repo/config")

    def flatpak(self, rel):
        got = self.read(rel)
        if not got:
            return
        remote = ""
        for line, section, key, value in ini(got[0]):
            if key in ("gpg-verify", "gpg-verify-summary") and value.lower() == "false" and section.startswith("remote "):
                name = redact(section[7:].strip().strip('"'))[:80]
                if key == "gpg-verify":
                    self.found(rel, line, f"{name}.gpg-verify", "false",
                               f"keeps the Flatpak remote {name} with no signature check", False, None, got[1])

    def run(self):
        self.git()
        self.environment()
        self.ssh()
        if self.system:
            self.keyed("etc/pip.conf", {"trusted-host": lambda v: v != ""},
                       lambda k, v: f"tells pip to skip a check ({k} = {v})", None, lambda s, k: True)
            self.keyed("etc/wgetrc", {"check_certificate": lambda v: v.lower() in OFF},
                       lambda k, v: "tells wget to skip certificate checks")
            self.toml_files()
            self.json_files()
            self.system_packages()
        else:
            self.tools()
            self.flatpak(".local/share/flatpak/repo/config")


def scan(tree, system, home="", root=""):
    report = Report("net-checks", home, TRUST_TACTIC)
    Checks(report, tree, system, root).run()
    return report
