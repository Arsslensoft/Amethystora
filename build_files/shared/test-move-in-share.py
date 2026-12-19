"""The share's checks, run by test-move-in-share.sh as a stand-in account (python3 -I test-move-in-share.py HELPER FOLDER).
The helper is loaded as a module for its pure parts and run in a terminal of its own, with stubs on PATH, for the rest."""

import hashlib
import importlib.machinery
import importlib.util
import json
import os
import pty
import re
import select
import signal
import socket
import stat
import subprocess
import sys
import time

SHARE, T = sys.argv[1], sys.argv[2]
LOG = os.path.join(T, "log")
HOME = os.environ["HOME"]
RUN = os.environ["XDG_RUNTIME_DIR"]
FOLDER = os.path.join(RUN, "amethystora", "move-in-share")


def fail(message):
    print("test-move-in-share:", message, file=sys.stderr)
    sys.exit(1)


loader = importlib.machinery.SourceFileLoader("share", SHARE)
spec = importlib.util.spec_from_loader("share", loader)
share = importlib.util.module_from_spec(spec)
loader.exec_module(share)


def alive(pid):
    try:
        with open(f"/proc/{pid}/stat", "rb") as handle:
            return handle.read().rsplit(b")", 1)[1].split()[0] != b"Z"
    except OSError:
        return False


def wait_until(check, seconds=20.0):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if check():
            return True
        time.sleep(0.05)
    return check()


def stray():
    """Processes still running from the helper or its configuration, other than this one"""
    found = []
    mine = set()
    pid = os.getpid()
    while pid > 1:
        mine.add(pid)
        try:
            pid = int(open(f"/proc/{pid}/stat", "rb").read().rsplit(b")", 1)[1].split()[1])
        except (OSError, ValueError, IndexError):
            break
    for name in os.listdir("/proc"):
        if not name.isdigit() or int(name) in mine:
            continue
        try:
            with open(f"/proc/{name}/cmdline", "rb") as handle:
                text = handle.read().replace(b"\0", b" ").decode(errors="replace")
        except OSError:
            continue
        if ("amethystora-move-in-share" in text or "smb.conf" in text) and alive(int(name)):
            found.append((name, text))
    return found


# --- The configuration -----------------------------------------------------------------------------------------------------------------
conf = share.make_conf("/run/user/1/amethystora/move-in-share", "sam", "eno1", ["192.168.1.0/24", "fe80::/64"], "/home/sam/Moved in")
for wanted in ("server min protocol = SMB3", "server smb encrypt = required", "map to guest = Never", "interfaces = eno1", "bind interfaces only = yes",
               "hosts allow = 192.168.1.0/24 fe80::/64", "hosts deny = ALL", "follow symlinks = no", "wide links = no", "smb ports = 44599",
               "valid users = sam", "guest ok = no", "registry shares = no", "usershare max shares = 0", "disable netbios = yes",
               "path = /home/sam/Moved in", "passdb backend = tdbsam:/run/user/1/amethystora/move-in-share/passdb.tdb"):
    if wanted not in conf.splitlines():
        fail(f"the configuration lacks {wanted!r}")
if conf.count("\n[") != 1 or "[Move-in]" not in conf:
    fail("the configuration shares more than one thing")
if re.search(r"password|secret|code", conf, re.I):
    fail("the configuration speaks of a password")
for bad in ("sa%m", "sa m;x", "a\nb", "a$b"):
    try:
        share.make_conf("/x", bad, "eno1", ["192.168.1.0/24"], "/h")
    except share.Problem:
        continue
    fail(f"a name with a character that is not safe in the settings was accepted: {bad!r}")

# --- A stale folder of a program that died is cleaned; one of a program that lives is not --------------------------------------------
os.makedirs(os.path.dirname(FOLDER), mode=0o700, exist_ok=True)
os.mkdir(FOLDER, 0o700)
with open(os.path.join(FOLDER, "owner"), "w") as handle:
    json.dump({"pid": 2 ** 22 + 5, "start": "1"}, handle)
open(os.path.join(FOLDER, "leftover"), "w").close()
share.make_folder()
if os.listdir(FOLDER):
    fail("a stale folder was not cleaned")
with open(os.path.join(FOLDER, "owner"), "w") as handle:
    json.dump({"pid": os.getpid(), "start": share.started_at(os.getpid())}, handle)
try:
    share.make_folder()
    fail("a folder of a program that is running was taken over")
except share.Problem:
    pass
share.clean_folder(FOLDER)
share.clean_folder("/etc")
if not os.path.isdir("/etc"):
    fail("clean_folder went outside its own folder")
if share.guard("/tmp") != 64 or share.guard(HOME) != 64:
    fail("the guard takes a folder that is not the share's")

# --- The code ---------------------------------------------------------------------------------------------------------------------------
codes = {share.new_code() for _ignored in range(200)}
if len(codes) != 200 or not all(re.fullmatch(r"[a-hjkmnp-z2-9]{4}-[a-hjkmnp-z2-9]{4}-[a-hjkmnp-z2-9]{4}", c) for c in codes):
    fail("the codes are not twelve random characters in threes")

# --- The time limit and the share ending by itself ----------------------------------------------------------------------------------------
# (standard input here is /dev/null, which cannot be waited on: a pipe of our own is put in its place)
sys.stdin = os.fdopen(os.pipe()[0])
a, b = subprocess.Popen(["sleep", "30"]), subprocess.Popen(["sleep", "30"])
wake_read, wake_write = socket.socketpair()
started = time.monotonic()
if share.wait_for_end(a, b, wake_read, 0.0005, []) != "The time is up." or time.monotonic() - started > 3:
    fail("the time limit did not end the wait")
a.kill()
a.wait()
if share.wait_for_end(a, b, wake_read, 1, []) != "The share stopped by itself.":
    fail("a stopped smbd did not end the wait")
b.kill()
b.wait()

# --- What was dropped ---------------------------------------------------------------------------------------------------------------------
os.environ["HOME"] = home2 = os.path.join(T, "home2")
dropped = os.path.join(home2, "Moved in")
for sub in ("sam/Documents/letters", "sam/Movies", "sam/Pictures", "sam/Library/Fonts", "sam/Desktop", "sam/Applications"):
    os.makedirs(os.path.join(dropped, sub))
os.makedirs(os.path.join(home2, "Documents"))
os.makedirs(os.path.join(home2, "Pictures"))


def put(path, text="x", when=None):
    with open(path, "w") as handle:
        handle.write(text)
    if when:
        os.utime(path, (when, when))


put(os.path.join(home2, "Documents", "report.txt"), "mine")
put(os.path.join(dropped, "sam/Documents/report.txt"), "theirs, different")
put(os.path.join(dropped, "sam/Documents/letters/a.txt"), "a letter")
put(os.path.join(dropped, "sam/Documents/.DS_Store"))
put(os.path.join(dropped, "sam/Documents/._report.txt"))
put(os.path.join(home2, "Pictures", "same.jpg"), "same bytes", 1_700_000_000)
put(os.path.join(dropped, "sam/Pictures/same.jpg"), "same bytes", 1_700_000_001)
put(os.path.join(dropped, "sam/Movies/film.mov"), "a film")
put(os.path.join(dropped, "sam/Desktop/todo.txt"), "todo")
put(os.path.join(dropped, "sam/Library/Fonts/Fine.ttf"), "font")
put(os.path.join(dropped, "sam/Library/Fonts/Big.OTF"), "font")
put(os.path.join(dropped, "sam/Library/Fonts/readme.txt"), "not a font")
put(os.path.join(dropped, "sam/Applications/notes.txt"), "not a known folder")
os.symlink("/etc/hostname", os.path.join(dropped, "sam/Documents/link-out"))
os.environ.pop("XDG_CONFIG_HOME", None)
counts = share.tidy(dropped)
read = lambda *parts: open(os.path.join(home2, *parts)).read()
if read("Documents", "report.txt") != "mine":
    fail("a file that was here was replaced")
if read("Documents", "report (from your old computer).txt") != "theirs, different":
    fail("the file that clashed did not land beside the one here")
if read("Documents", "letters", "a.txt") != "a letter" or read("Videos", "film.mov") != "a film" or read("Desktop", "todo.txt") != "todo":
    fail("a folder's files were not put in this computer's folder of the kind")
if os.path.exists(os.path.join(home2, "Pictures", "same (from your old computer).jpg")) or counts["same"] != 1:
    fail("a copy of the same file was kept")
fonts = os.path.join(home2, ".local", "share", "fonts", "Moved in")
if sorted(os.listdir(fonts)) != ["Big.OTF", "Fine.ttf"] or counts["fonts"] != 2:
    fail(f"the fonts were not installed, and only the fonts: {os.listdir(fonts)}")
if os.path.exists(os.path.join(dropped, "sam/Documents/letters")):
    fail("a folder that was emptied was left")
if not os.path.islink(os.path.join(dropped, "sam/Documents/link-out")) or os.path.exists(os.path.join(home2, "Documents", "link-out")):
    fail("a link was followed or moved")
if not os.path.exists(os.path.join(dropped, "sam/Applications/notes.txt")) or not os.path.exists(os.path.join(dropped, "sam/Library/Fonts/readme.txt")):
    fail("what is not known was not left where it was")
# Dropped at the top: the folders themselves, no home folder around them
os.environ["HOME"] = home3 = os.path.join(T, "home3")
top = os.path.join(home3, "Moved in")
os.makedirs(os.path.join(top, "Music"))
put(os.path.join(top, "Music", "song.mp3"))
put(os.path.join(top, ".DS_Store"))
counts = share.tidy(top)
if not os.path.exists(os.path.join(home3, "Music", "song.mp3")) or counts["moved"] != 1:
    fail("folders dropped at the top of the share were not put away")
if os.path.exists(top) and os.listdir(top) and os.listdir(top) != [".DS_Store"]:
    fail("what is left of the share is not only droppings")
os.environ["HOME"] = HOME


# --- The helper, in a terminal of its own -----------------------------------------------------------------------------------------------------
def clear_log():
    for name in os.listdir(LOG):
        if name != "firewall.log":
            os.unlink(os.path.join(LOG, name))


def start(*extra):
    pid, master = pty.fork()
    if pid == 0:
        os.execv(SHARE, [SHARE, *extra])
    return pid, master


def read_until(master, text, seconds=25.0):
    out = b""
    end = time.monotonic() + seconds
    while time.monotonic() < end and text.encode() not in out:
        if select.select([master], [], [], 0.2)[0]:
            try:
                chunk = os.read(master, 4096)
            except OSError:
                break
            if not chunk:
                break
            out += chunk
    return out.decode(errors="replace")


def finish(pid, master):
    out = b""
    status = None
    end = time.monotonic() + 30
    while time.monotonic() < end:
        done, status = os.waitpid(pid, os.WNOHANG)
        if select.select([master], [], [], 0.1)[0]:
            try:
                out += os.read(master, 4096)
            except OSError:
                pass
        if done:
            break
    else:
        os.kill(pid, signal.SIGKILL)
        fail("the helper did not end")
    return out.decode(errors="replace"), os.waitstatus_to_exitcode(status)


def logged(name):
    path = os.path.join(LOG, name)
    return open(path, "rb").read() if os.path.exists(path) else None


if stray() or os.path.exists(os.path.join(LOG, "smbd.pid")):
    fail("something ran before it was asked for")
os.environ["HOME"] = HOME

for scenario in ("enter", "hangup", "killed"):
    clear_log()
    for sub in ("sam/Documents", "sam/Library/Fonts"):
        os.makedirs(os.path.join(HOME, "Moved in", sub), exist_ok=True)
    pid, master = start()
    shown = read_until(master, "at the latest")
    code = re.search(r"Password:\s+(\S+)", shown)
    if not code:
        fail(f"no code was shown ({scenario}): {shown!r}")
    code = code.group(1)
    if not re.fullmatch(r"[a-z0-9]{4}-[a-z0-9]{4}-[a-z0-9]{4}", code):
        fail("the code is not in threes")
    if shown.count(code) != 1:
        fail("the code was shown more than once")
    smbd, helper = int(logged("smbd.pid")), int(logged("helper.pid"))
    if not (alive(smbd) and alive(helper)):
        fail("smbd or its daemon is not running while the share is open")
    if "smb://" not in shown or "127.0.0.1" not in shown:
        fail(f"the address was not shown: {shown!r}")
    # The code: on pdbedit's standard input only
    if hashlib.sha256(code.encode()).hexdigest() != logged("pdbedit.code-sha").decode().strip():
        fail("the code shown is not the one given to pdbedit")
    needle = code.encode()
    if not wait_until(lambda: logged("avahi.argv") is not None, 5):
        fail("the share was not announced")
    for name in ("smbd.argv", "smbd.environ", "pdbedit.argv", "pkexec.argv", "avahi.argv"):
        data = logged(name)
        if data is None or needle in data:
            fail(f"the code is in {name}")
    for process in os.listdir("/proc"):
        if process.isdigit():
            for name in ("cmdline", "environ"):
                try:
                    if needle in open(f"/proc/{process}/{name}", "rb").read():
                        fail(f"the code is in /proc/{process}/{name}")
                except OSError:
                    pass
    for here, _folders, files in os.walk(FOLDER):
        for name in files:
            if needle in open(os.path.join(here, name), "rb").read():
                fail(f"the code is in a file of the share's folder: {name}")
    for here, _folders, files in os.walk(T):
        for name in files:
            path = os.path.join(here, name)
            if "/log/" in path or os.path.islink(path) or not os.path.isfile(path):
                continue
            if needle in open(path, "rb").read():
                fail(f"the code is in a file: {path}")
    if stat.S_IMODE(os.stat(FOLDER).st_mode) != 0o700 or stat.S_IMODE(os.stat(os.path.join(FOLDER, "smb.conf")).st_mode) != 0o600:
        fail("the share's folder or configuration is readable by others")
    if stat.S_IMODE(os.stat(os.path.join(HOME, "Moved in")).st_mode) != 0o700:
        fail("the folder that is shared is readable by others")
    if not os.readlink(f"/proc/{smbd}/fd/0").startswith("pipe:"):
        fail("smbd's standard input is not a pipe of ours")
    if "_smb._tcp 44599" not in logged("avahi.argv").decode():
        fail("the share was not announced")
    if logged("pkexec.argv").decode().strip() != "/usr/libexec/amethystora-hardening hold-port move-in-share":
        fail("the firewall helper was not asked for as the policy names it")
    if logged("hold.closed") is not None:
        fail("the firewall was closed while the share is open")
    # A second window is refused while this one is open
    second = subprocess.run([SHARE], capture_output=True, text=True, check=False)
    if second.returncode == 0:
        fail("a second share was opened")
    if not alive(smbd):
        fail("a second window took the first one's share down")
    for name in ("sam/Documents/dropped.txt", "sam/Library/Fonts/Font.ttf"):
        put(os.path.join(HOME, "Moved in", name), "dropped")
    if scenario == "enter":
        os.write(master, b"\n")
        output, status = finish(pid, master)
    elif scenario == "hangup":
        os.close(master)
        output, status = "", None
        end = time.monotonic() + 30
        while time.monotonic() < end:
            done, st = os.waitpid(pid, os.WNOHANG)
            if done:
                status = os.waitstatus_to_exitcode(st)
                break
            time.sleep(0.05)
        if status is None:
            os.kill(pid, signal.SIGKILL)
            fail("the helper did not end on a hangup")
    else:
        os.kill(pid, signal.SIGKILL)
        os.waitpid(pid, 0)
        status = 0
        output = ""
    if not wait_until(lambda: not alive(smbd) and not alive(helper)):
        fail(f"smbd or its daemon still runs after {scenario}")
    if not wait_until(lambda: not os.path.exists(FOLDER)):
        fail(f"the share's folder is still there after {scenario}")
    if not wait_until(lambda: logged("hold.closed") is not None):
        fail(f"the firewall helper's pipe was not closed after {scenario}")
    if not wait_until(lambda: not stray()):
        fail(f"something still runs after {scenario}: {stray()}")
    if status != 0:
        fail(f"the helper's exit status after {scenario} was {status}")
    if scenario != "killed":
        if not os.path.exists(os.path.join(HOME, "Documents", "dropped.txt")) and not os.path.exists(os.path.join(HOME, "Documents", "dropped (from your old computer).txt")):
            fail(f"what was dropped was not put away after {scenario}")
        if not os.path.exists(os.path.join(HOME, ".local", "share", "fonts", "Moved in", "Font.ttf")) and not os.path.exists(
                os.path.join(HOME, ".local", "share", "fonts", "Moved in", "Font (from your old computer).ttf")):
            fail("the font was not installed")
        if "files were put" not in output and scenario == "enter":
            fail(f"the end was not said: {output!r}")
    else:
        # A killed helper puts nothing away: what was dropped is still in the share's folder, for the next time
        if not os.path.exists(os.path.join(HOME, "Moved in", "sam/Documents/dropped.txt")):
            fail("a killed helper lost what was dropped")

if not share.in_memory(RUN):
    fail("the stand-in folder is not in memory")
print("test-move-in-share.py: ok")
