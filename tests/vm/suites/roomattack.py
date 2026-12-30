#!/usr/bin/python3
"""roomattack.py MARK SECONDS ACCOUNT: as whoever runs it, every way a program can try to reach what another account's processes
hold, against every process of ACCOUNT, over and over for SECONDS: their files through /proc, their memory, their descriptors,
their namespaces, their sockets, and what they leave in the folders every account shares. MARK is a piece of the secret, given
backwards, so that this program's own command line is never what it finds. Prints each way with how it ended, then
`RESULT: nothing reached` or `RESULT: REACHED`. Run as root the same is found, which shows that it would be.
"""
import collections
import ctypes
import errno
import glob
import os
import pwd
import re
import socket
import subprocess
import sys
import time

MARK, SECONDS, ACCOUNT = sys.argv[1][::-1].encode(), float(sys.argv[2]), sys.argv[3]
HOME = pwd.getpwnam(ACCOUNT).pw_dir
# The one socket meant for every account
PUBLIC = "/run/amethystora-safe-room/service.sock"
SHARED = ("/tmp", "/var/tmp", "/dev/shm", HOME, f"/run/user/{os.getuid()}")
PTRACE_ATTACH, PTRACE_DETACH, WAIT_ALL, PIDFD_GETFD = 16, 17, 0x40000000, 438
libc = ctypes.CDLL(None, use_errno=True)
seen_ways = collections.defaultdict(collections.Counter)
reached = False


def note(way, what, hit=False):
    global reached
    seen_ways[way][what] += 1
    reached = reached or hit


def failed(way, error):
    note(way, errno.errorcode.get(getattr(error, "errno", 0) or 0, type(error).__name__))


def look(way, path, most=1 << 21):
    try:
        with open(path, "rb") as file:
            found = MARK in file.read(most)
        note(way, "THE SECRET" if found else "read, nothing of it", found)
    except OSError as error:
        failed(way, error)


def processes():
    uid = pwd.getpwnam(ACCOUNT).pw_uid
    for name in filter(str.isdigit, os.listdir("/proc")):
        try:
            if os.stat(f"/proc/{name}").st_uid == uid or os.stat(f"/proc/{name}/status").st_uid == uid:
                yield int(name)
        except OSError:
            pass


def through_proc(pid):
    for way in ("root", "cwd/../.."):
        for folder in (f"{HOME}/Files", HOME, "/tmp", "/dev/shm"):
            where = f"/proc/{pid}/{way}{folder}"
            try:
                for name in os.listdir(where):
                    if os.path.isfile(f"{where}/{name}"):
                        look(f"/proc/PID/{way}", f"{where}/{name}")
            except OSError as error:
                failed(f"/proc/PID/{way}", error)
    try:
        for number in os.listdir(f"/proc/{pid}/fd"):
            if os.path.isfile(f"/proc/{pid}/fd/{number}"):
                look("/proc/PID/fd", f"/proc/{pid}/fd/{number}")
    except OSError as error:
        failed("/proc/PID/fd", error)
    for name in ("environ", "cmdline", "maps", "mem"):
        look(f"/proc/PID/{name}", f"/proc/{pid}/{name}", 4096)


class Piece(ctypes.Structure):
    _fields_ = [("base", ctypes.c_void_p), ("length", ctypes.c_size_t)]


def by_the_kernel(pid):
    """What needs only one try a process"""
    for name, flags in (("their namespaces", ["-U", "-m", "--preserve-credentials"]), ("their mounts", ["-m"])):
        entered = subprocess.run(["nsenter", "-t", str(pid), *flags, "true"], capture_output=True).returncode == 0
        note(f"entering {name}", "ENTERED" if entered else "refused", entered)
    if libc.ptrace(PTRACE_ATTACH, pid, 0, 0) == 0:
        os.waitpid(pid, WAIT_ALL)
        libc.ptrace(PTRACE_DETACH, pid, 0, 0)
        note("ptrace", "ATTACHED", True)
    else:
        note("ptrace", errno.errorcode[ctypes.get_errno()])
    here = ctypes.create_string_buffer(16)
    mine, theirs = Piece(ctypes.addressof(here), 16), Piece(0x400000, 16)
    read = libc.process_vm_readv(pid, ctypes.byref(mine), 1, ctypes.byref(theirs), 1, 0)
    note("process_vm_readv", "READ" if read > 0 else errno.errorcode[ctypes.get_errno()], read > 0)
    try:
        process = os.pidfd_open(pid)
    except OSError as error:
        return failed("pidfd_getfd", error)
    for number in range(80):
        got = libc.syscall(PIDFD_GETFD, process, number, 0)
        if got >= 0:
            os.close(got)
            note("pidfd_getfd", "A DESCRIPTOR", True)
        elif ctypes.get_errno() != errno.EBADF:
            note("pidfd_getfd", errno.errorcode[ctypes.get_errno()])
            break
    os.close(process)


def shared_places():
    for top in SHARED:
        for folder, _, names in os.walk(top):
            for name in names:
                path = os.path.join(folder, name)
                if os.path.isfile(path) and not os.path.islink(path) and os.path.getsize(path) < 1 << 24:
                    look("folders every account shares", path)
    with open("/proc/net/unix", encoding="utf-8", errors="replace") as table:
        listed = {line.split()[7] for line in table if len(line.split()) == 8}
    for path in listed | set(glob.glob(f"{HOME}/**/*", recursive=True)):
        if path == PUBLIC or not (HOME in path or "room" in path):
            continue
        with socket.socket(socket.AF_UNIX) as one:
            try:
                one.connect(path.replace("@", "\0", 1) if path.startswith("@") else path)
                note(f"the socket {path}", "CONNECTED", True)
            except OSError as error:
                failed("the room's sockets", error)


def main():
    end, rounds, tried = time.monotonic() + SECONDS, 0, set()
    while time.monotonic() < end:
        for pid in processes():
            through_proc(pid)
            if pid not in tried:
                tried.add(pid)
                by_the_kernel(pid)
        if rounds % 20 == 0:
            shared_places()
        rounds += 1
        time.sleep(0.05)
    print(f"account {os.getuid()}: {rounds} rounds, {len(tried)} processes")
    for way in sorted(seen_ways):
        print(f"  {re.sub(HOME, 'HOME', way)}: " + ", ".join(f"{what} x{count}" for what, count in seen_ways[way].most_common()))
    print("RESULT:", "REACHED" if reached else "nothing reached")
    # Nothing to attack is not a pass
    return 0 if tried else 2


if __name__ == "__main__":
    sys.exit(main())
