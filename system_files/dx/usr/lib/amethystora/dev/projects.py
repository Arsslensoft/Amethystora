"""What a project is, for `ame dev clean`, `ame dev doctor` and the crash card: a folder with .git at or above the path in
question, under the account's home. An account can narrow it with `ame dev projects add|remove PATH`
(~/.config/amethystora/dev/projects, one folder a line): with a line there, only a project that is one of them, or lies in one,
counts. Imported by the helpers in /usr/libexec; it writes nothing but that file, and only when asked to."""

import os
import tempfile

# Folders a walk for projects never goes into: what a build makes, and folders of programs' own
SKIP = {"node_modules", "target", "vendor", "__pycache__", "venv", "build", "dist", "snap"}
# How much of the home a walk looks at, at most
MOST_FOLDERS = 40000
DEPTH = 6
MOST_LINES = 200
MOST_BYTES = 64 * 1024


def home():
    return os.path.realpath(os.environ.get("HOME", "/"))


def config_file():
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.environ.get("HOME", "/"), ".config")
    return os.path.join(base, "amethystora", "dev", "projects")


def narrowed():
    """The folders the account narrowed the projects to, or none"""
    try:
        fd = os.open(config_file(), os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    except OSError:
        return []
    try:
        data = os.read(fd, MOST_BYTES).decode("utf-8", "replace")
    finally:
        os.close(fd)
    return [line for line in data.splitlines()[:MOST_LINES] if line.startswith("/")]


def under(path, folder):
    return path == folder or path.startswith(folder.rstrip("/") + "/")


def allowed(top):
    """Whether a project counts, as the account narrowed it"""
    narrow = narrowed()
    return not narrow or any(under(top, folder) for folder in narrow)


def has_git(folder):
    return os.path.lexists(os.path.join(folder, ".git"))


def top_of(path):
    """The project a path lies in: the nearest folder at or above it that holds .git, under the home and not the home itself,
    which a dotfiles repository would make every folder's project. None when there is none, or it is not one the account
    counts"""
    base = home()
    here = os.path.realpath(path)
    while here != base and under(here, base):
        if has_git(here):
            return here if allowed(here) else None
        here = os.path.dirname(here)
    return None


def find(start=None):
    """Every project at or under START (the home without one), found by walking, never through a link or onto another disk"""
    base = home()
    start = os.path.realpath(start or base)
    if not under(start, base):
        return []
    if start != base:
        inside = top_of(start)
        if inside:
            return [inside]
    try:
        device = os.stat(start).st_dev
    except OSError:
        return []
    found = []
    seen = 0
    queue = [(start, 0)]
    while queue and seen < MOST_FOLDERS:
        folder, depth = queue.pop()
        seen += 1
        if folder != base and has_git(folder):
            if allowed(folder):
                found.append(folder)
            continue
        if depth >= DEPTH:
            continue
        try:
            with os.scandir(folder) as entries:
                for entry in entries:
                    if entry.name.startswith(".") or entry.name in SKIP:
                        continue
                    try:
                        if entry.is_dir(follow_symlinks=False) and entry.stat(follow_symlinks=False).st_dev == device:
                            queue.append((entry.path, depth + 1))
                    except OSError:
                        continue
        except OSError:
            continue
    return sorted(found)


def save(folders):
    path = config_file()
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    handle, temporary = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".new-")
    try:
        with os.fdopen(handle, "w", encoding="utf-8") as file:
            file.write("".join(f"{folder}\n" for folder in folders))
            file.flush()
            os.fsync(file.fileno())
        os.replace(temporary, path)
    except BaseException:
        try:
            os.unlink(temporary)
        except OSError:
            pass
        raise
