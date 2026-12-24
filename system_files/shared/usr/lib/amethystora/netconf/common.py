"""What the checks of the proxy (N12), the certificate authorities (N13) and the switched-off checks (N14) share.

They read files an account can write, so: every file is opened without following a link at any step of its path
(a link is said, never read), a file is read no further than a limit, only so many files are read, nothing found
in one is run, and no credential is ever printed or kept (redact()). What they print is cleaned as
amethystora-security-text cleans it.
"""

import errno
import os
import re
import stat
import sys
import time
from _json import encode_basestring_ascii as quoted_json
# The hashes built into Python: hashlib would load OpenSSL for a few short strings, in a run that has 200 ms
from _sha2 import sha256

LIMIT = 1 << 20          # of one file
FILES = 400              # opened in one run
TOTAL = 24 << 20         # read in one run

# A tactic the watcher knows (ACCOUNT_TACTICS): a proxy is how traffic is led away, and a check or a new authority
# is what lets it be read (ATT&CK v19 splits the old Defense Evasion; this is its Defense Impairment)
PROXY_TACTIC = "Command and Control"
TRUST_TACTIC = "Defense Impairment"

_STRIP = re.compile("[\x00-\x1f\x7f-\x9f\u200e\u200f\u202a-\u202e\u2066-\u2069\u061c]")
_BREAK = re.compile("[\n\r\t\x85\u2028\u2029]+")


def clean(text, limit=300):
    text = _STRIP.sub("", _BREAK.sub(" ", str(text)))
    return text if len(text) <= limit else text[:limit] + "…"


def redact(value):
    """A proxy or a repository address without whatever login, query or fragment it holds."""
    value = str(value).strip()
    if "@" in value:
        scheme = re.match(r"^[A-Za-z][A-Za-z0-9+.-]{0,20}://", value)
        value = (scheme.group(0) if scheme else "") + "***@" + value.rsplit("@", 1)[1]
    if "://" in value:
        value = re.split(r"[?#]", value, maxsplit=1)[0]
    return value


def expand(value, home):
    """(VALUE with $HOME and a leading ~ put in, whether that is all it takes to know what it is). Nothing is run.
    HOME is "" for the system's files, which name no account."""
    if home:
        value = re.sub(r"^~(?=/|$)", lambda _: home, value)
        value = re.sub(r"\$(?:HOME(?![A-Za-z0-9_])|\{HOME\})", lambda _: home, value)
    return value, not ("$" in value or "`" in value or value.startswith("~"))


def tilde(path, home):
    return "~" + path[len(home):] if home and path.startswith(home + "/") else path


class Skip(Exception):
    """A file that was not read: why is 'link', 'long', 'notfile' or 'denied'."""

    def __init__(self, why):
        super().__init__(why)
        self.why = why


def of_the_image(path):
    """Whether a link leads to what the image ships (or to nothing at all), which no running machine changes: systemd
    and ca-certificates link their settings in /etc there. Where it leads is looked at, nothing is read through it."""
    target = os.path.realpath(path)
    return target == "/dev/null" or (target.startswith("/usr/") and not target.startswith("/usr/local/"))


class Tree:
    """The files under one folder, read without following a link below it. A link into the image counts as no file."""

    def __init__(self, base):
        self.base = base.rstrip("/") or "/"
        self.opened = 0
        self.total = 0
        try:
            self.fd = os.open(self.base, os.O_RDONLY | os.O_DIRECTORY | os.O_CLOEXEC)
        except OSError:
            self.fd = None

    def path(self, rel):
        return os.path.join(self.base, rel)

    def _walk(self, rel, directory):
        if self.fd is None:
            raise FileNotFoundError(rel)
        parts = [p for p in rel.split("/") if p not in ("", ".")]
        if not parts or ".." in parts:
            raise FileNotFoundError(rel)
        current = os.dup(self.fd)
        try:
            for index, part in enumerate(parts):
                last = index == len(parts) - 1
                flags = os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC | os.O_NONBLOCK
                if not last or directory:
                    flags |= os.O_DIRECTORY
                try:
                    following = os.open(part, flags, dir_fd=current)
                except OSError as error:
                    if error.errno in (errno.ELOOP, errno.ENOTDIR):
                        if stat.S_ISLNK(os.stat(part, dir_fd=current, follow_symlinks=False).st_mode):
                            if of_the_image(os.path.join(self.base, *parts)):
                                raise FileNotFoundError(rel) from None
                            raise Skip("link") from None
                        raise FileNotFoundError(rel) from None
                    if error.errno in (errno.EACCES, errno.EPERM):
                        raise Skip("denied") from None
                    raise
                os.close(current)
                current = following
            return current
        except BaseException:
            os.close(current)
            raise

    def read(self, rel, limit=LIMIT):
        """(bytes, modification time) of a plain file, or None where there is none. Raises Skip."""
        try:
            fd = self._walk(rel, False)
        except Skip:
            raise
        except OSError:
            return None
        try:
            info = os.fstat(fd)
            if not stat.S_ISREG(info.st_mode):
                raise Skip("notfile")
            self.opened += 1
            if info.st_size > limit or self.opened > FILES or self.total > TOTAL:
                raise Skip("long")
            chunks, size = [], 0
            while size <= limit:
                chunk = os.read(fd, min(65536, limit + 1 - size))
                if not chunk:
                    break
                chunks.append(chunk)
                size += len(chunk)
            if size > limit:
                raise Skip("long")
            self.total += size
            return b"".join(chunks), info.st_mtime
        except OSError:
            return None
        finally:
            os.close(fd)

    def list(self, rel, limit=200):
        """The names in a folder, sorted; a folder that is a link or is not there has none."""
        try:
            fd = self._walk(rel, True)
        except (Skip, OSError):
            return []
        try:
            names = []
            with os.scandir(fd) as entries:
                for entry in entries:
                    names.append(entry.name)
                    if len(names) >= limit:
                        break
            return sorted(names)
        except OSError:
            return []
        finally:
            os.close(fd)


class Report:
    """What one run found. Each finding has an id that stays the same while the thing does."""

    def __init__(self, mode, home="", tactic="-"):
        self.mode = mode
        self.home = home
        self.tactic = tactic
        self.found = {}
        self.cache = {}

    def add(self, subject, text, level="normal", allow="", fix=None, where="", network=""):
        """SUBJECT is what makes this the same finding next time: it must not hold a credential. NETWORK is the network
        the words name, so that forgetting it takes the name out of the history."""
        digest = sha256(f"{self.mode}\0{subject}".encode("utf-8", "backslashreplace")).hexdigest()[:16]
        ident = f"{self.mode}:{digest}"
        if ident in self.found or len(self.found) >= 500:
            return
        record = {"id": ident, "level": level, "tactic": self.tactic, "text": clean(text, 500)}
        if allow:
            record["allow"] = clean(allow, 1000)
        if fix:
            record["fix"] = fix
        if where:
            record["where"] = clean(where)
        if network:
            record["network"] = clean(network)
        self.found[ident] = record

    def skipped(self, path, why):
        """A file that holds settings and was not read: said, so that hiding one behind a link is noticed."""
        words = {"link": "is a link, so what it holds is not checked",
                 "long": "is too long or too many to read, so it is not checked",
                 "notfile": "is not a plain file, so it is not checked",
                 "denied": "cannot be read without administrator rights"}[why]
        self.add(f"skipped\0{path}\0{why}", f"{tilde(path, self.home)} {words}",
                 level="quiet" if why == "denied" else "normal", allow=f"{path} {why}")

    def file(self, tree, rel, limit=LIMIT):
        """The text of a file of the tree and its date, or None; read once however often it is asked for."""
        path = tree.path(rel)
        if path not in self.cache:
            self.cache[path] = None
            try:
                data = tree.read(rel, limit)
            except Skip as skip:
                self.skipped(path, skip.why)
                return None
            if data is not None:
                raw, mtime = data
                self.cache[path] = raw.decode("utf-8", "replace"), time.strftime("%Y-%m-%d", time.localtime(mtime))
        return self.cache[path]

    def records(self):
        return [self.found[k] for k in sorted(self.found)]

    def emit(self, extra=None):
        for record in self.records():
            record = {k: v for k, v in record.items() if k != "fix"}     # a command may name a login
            record.update(extra or {})
            # A flat object of strings, written without the json module, which costs a fifth of a reader's time
            sys.stdout.write("{%s}\n" % ",".join(f"{quoted_json(k)}:{quoted_json(v)}" for k, v in record.items()))


def harden(seconds=10):
    """Run as an account by the watcher: no other process of the account may read this one or write into what it
    holds open, and it ends by itself."""
    import ctypes
    import signal
    if ctypes.CDLL(None).prctl(4, 0, 0, 0, 0) != 0:     # PR_SET_DUMPABLE
        sys.exit(70)
    signal.alarm(seconds)


# --- Parsers, each of one tool's own format -----------------------------------------------------------------

def unquote(value):
    value = value.strip()
    if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
        return value[1:-1]
    return value


def ini(text):
    """(line number, section, key, value) of an INI-like file; a key alone has the value ''."""
    section = ""
    for number, line in enumerate(text.splitlines()[:5000], 1):
        line = line.strip()
        if not line or line[0] in "#;":
            continue
        if line[0] == "[":
            section = line.strip("[] \t")
            continue
        found = re.match(r"^([^=:\s]{1,200})\s*(?:[=:\s]\s*(.*))?$", line)
        if found:
            yield number, section, found.group(1).lower(), unquote(re.split(r"\s+[#;]", found.group(2) or "")[0])


# The variables of a shell's start-up file or an environment file that the two checks read
def variables(text, names):
    """(line number, name, value) of each assignment of one of NAMES, in POSIX shells', fish's and systemd's forms.
    Nothing is expanded or run."""
    pattern = re.compile(r"(?<![\w$\-.])(" + "|".join(map(re.escape, names)) + r")=(\"[^\"\n]*\"|'[^'\n]*'|[^\s;&|\"']*)")
    fish = re.compile(r"^set\s+(?:-{1,2}[\w-]+\s+)*(" + "|".join(map(re.escape, names)) + r")\s+(.+)$")
    for number, line in enumerate(text.splitlines()[:5000], 1):
        line = line.strip()
        if not line or line.startswith("#") or len(line) > 4096:
            continue
        found = fish.match(line)
        if found:
            yield number, found.group(1), unquote(found.group(2).split(" #")[0])
            continue
        for match in pattern.finditer(line):
            yield number, match.group(1), unquote(match.group(2))


ENV_FILES = (".bashrc", ".bash_profile", ".bash_login", ".profile", ".zshrc", ".zshenv", ".zprofile", ".zlogin",
             ".config/fish/config.fish", ".pam_environment")
ENV_FOLDERS = ((".config/environment.d", ".conf"), (".bashrc.d", ""), (".config/fish/conf.d", ".fish"))
ROOT_ENV_FILES = ("etc/environment", "etc/profile", "etc/bashrc", "etc/zshrc", "etc/zshenv", "etc/zprofile")
ROOT_ENV_FOLDERS = (("etc/environment.d", ".conf"), ("etc/profile.d", ".sh"), ("etc/profile.d", ".fish"),
                    ("etc/fish/conf.d", ".fish"))


def env_files(tree, system):
    files = list(ROOT_ENV_FILES if system else ENV_FILES)
    for folder, suffix in ROOT_ENV_FOLDERS if system else ENV_FOLDERS:
        files += [f"{folder}/{name}" for name in tree.list(folder) if name.endswith(suffix)]
    return files


def git_config(report, tree, system):
    """(rel, line number, section, subsection, key, value) of the account's (or the system's) git settings, with what
    they include from inside the same tree, followed four deep. Parsed here: git is not run."""
    todo = [("etc/gitconfig", 0)] if system else [(".gitconfig", 0), (".config/git/config", 0)]
    seen = set()
    while todo and len(seen) < 24:
        rel, depth = todo.pop(0)
        if rel in seen:
            continue
        seen.add(rel)
        got = report.file(tree, rel)
        if not got:
            continue
        section = subsection = ""
        for number, line in enumerate(got[0].replace("\\\n", "").splitlines()[:5000], 1):
            line = line.strip()
            if not line or line[0] in "#;":
                continue
            header = re.match(r'^\[\s*([A-Za-z0-9.-]+)(?:\s+"((?:[^"\\]|\\.)*)")?\s*\]\s*(.*)$', line)
            if header:
                section, subsection = header.group(1).lower(), re.sub(r"\\(.)", r"\1", header.group(2) or "")
                if header.group(2) is None and "." in section:
                    section, subsection = section.split(".", 1)
                line = header.group(3).strip()
                if not line or line[0] in "#;":
                    continue
            found = re.match(r"^([A-Za-z][A-Za-z0-9-]*)\s*(?:=\s*(.*))?$", line)
            if not found:
                continue
            key = found.group(1).lower()
            value = found.group(2)
            value = "true" if value is None else unquote(re.split(r"\s+[#;]", value)[0].strip())
            yield rel, number, section, subsection, key, value
            if section in ("include", "includeif") and key == "path" and depth < 4:
                target = value
                if target.startswith("~/"):
                    target = target[2:]
                elif target.startswith("/"):
                    if not target.startswith(tree.base.rstrip("/") + "/"):
                        continue
                    target = target[len(tree.base.rstrip("/")) + 1:]
                else:
                    target = os.path.join(os.path.dirname(rel), target)
                target = os.path.normpath(target)
                if not target.startswith(".."):
                    todo.append((target, depth + 1))


def image_copy(root, rel):
    """True where /etc's file is the image's own, unchanged: what the image ships is expected."""
    if not rel.startswith("etc/"):
        return False
    try:
        with open(os.path.join(root or "/", rel), "rb") as here, open(os.path.join(root or "/", "usr", rel), "rb") as shipped:
            return here.read(LIMIT) == shipped.read(LIMIT)
    except OSError:
        return False
