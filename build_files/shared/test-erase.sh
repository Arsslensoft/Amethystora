#!/usr/bin/bash
# Erase a drive for good (ame security erase), for 01-tests-dx.sh and tests/ci: what it refuses (a partition, a mounted, swapped,
# held or open drive, the system's drive, a USB drive swapped for another between the words and the erase), the words it asks for,
# the method it picks, and the overwrite and samples, all against a made-up sysfs, /proc and /dev whose "drives" are plain files in a
# temporary folder. No device of the machine is opened.
#   bash test-erase.sh [HELPER]

set -euo pipefail

HELPER="${1:-/usr/libexec/amethystora-erase}"
T="$(realpath "$(mktemp -d)")"
trap 'rm -rf "${T}"' EXIT
fail() { echo "test-erase: $*" >&2; exit 1; }

PYTHONDONTWRITEBYTECODE=1 python3 - "${HELPER}" "${T}" <<'PY'
import contextlib, errno, importlib.machinery, importlib.util, io, json, os, shutil, struct, sys

helper, work = sys.argv[1:]
loader = importlib.machinery.SourceFileLoader("erase", helper)
spec = importlib.util.spec_from_loader("erase", loader)
m = importlib.util.module_from_spec(spec)
loader.exec_module(m)


def fail(what):
    sys.exit(f"test-erase: {what}")


def put(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as out:
        out.write(text)


class Fake(m.Machine):
    """A machine whose drives are files of 1 MiB."""

    def __init__(self, root):
        self.sys, self.proc, self.dev = (os.path.join(root, d) for d in ("sys", "proc", "dev"))
        self.info, self.ran, self.busy, self.seq = {}, [], set(), {}
        for folder in (self.sys + "/class/block", self.proc + "/1", self.proc + "/self", self.dev):
            os.makedirs(folder, exist_ok=True)
        put(self.proc + "/swaps", "Filename Type Size Used Priority\n")

    def drive(self, name, number, model="Stick", serial="SN123456", tran="usb", parts=(), size=1 << 20):
        put(f"{self.sys}/class/block/{name}/dev", number)
        put(f"{self.sys}/class/block/{name}/size", str(size // 512))
        put(f"{self.sys}/class/block/{name}/ro", "0")
        put(f"{self.sys}/class/block/{name}/diskseq", number.replace(":", ""))
        os.makedirs(f"{self.sys}/class/block/{name}/holders", exist_ok=True)
        with open(f"{self.dev}/{name}", "wb") as out:
            out.write(b"secret data " * (size // 12))
            out.write(b"\0" * (size - 12 * (size // 12)))
        children = []
        for index, part in enumerate(parts, 1):
            node = f"{name}{index}" if not name[-1].isdigit() else f"{name}p{index}"
            put(f"{self.sys}/class/block/{node}/dev", f"{number.split(':')[0]}:{int(number.split(':')[1]) + index}")
            put(f"{self.sys}/class/block/{name}/{node}/partition", str(index))
            put(f"{self.sys}/class/block/{node}/partition", str(index))
            os.makedirs(f"{self.sys}/class/block/{node}/holders", exist_ok=True)
            put(f"{self.dev}/{node}", "")
            children.append({"name": node, "fstype": part[0], "label": part[1], "size": 512})
        self.info[name] = {"name": name, "model": model, "serial": serial, "tran": tran, "rm": True, "ro": False,
                           "wwn": None, "size": size, "children": children}

    def is_block(self, path):
        return os.path.exists(path) and os.path.dirname(path) == self.dev

    def number(self, path):
        real = os.path.realpath(path)
        if os.path.dirname(real) != self.dev:
            return None
        return self.read(f"{self.sys}/class/block/{os.path.basename(real)}/dev") or None

    def open(self, path, flags):
        name = os.path.basename(path)
        if flags & os.O_EXCL and name in self.busy:
            raise OSError(errno.EBUSY, "busy")
        fd = os.open(path, flags & ~os.O_EXCL)
        self.seq[fd] = name
        return fd

    def diskseq(self, fd):
        return int(self.read(f"{self.sys}/class/block/{self.seq[fd]}/diskseq"))

    def fd_number(self, fd):
        return self.read(f"{self.sys}/class/block/{self.seq[fd]}/dev")

    def ioctl(self, fd, request, argument=0):
        if request == m.BLKSECDISCARD:
            raise OSError(errno.EOPNOTSUPP, "no")
        return 0

    def lsblk(self, path):
        return self.info.get(os.path.basename(path))

    def run(self, argv, **_kwargs):
        self.ran.append(argv)

        class Done:
            returncode, stdout, stderr = 0, "", ""
        return Done()


def refused(machine, path, words):
    try:
        m.check(machine, path)
    except m.Refused as why:
        if words not in str(why):
            fail(f"{path} refused for '{why}', not '{words}'")
        return
    fail(f"{path} was not refused ({words})")


f = Fake(os.path.join(work, "a"))
f.drive("sda", "8:0", parts=[("ext4", "data")])
f.drive("sdb", "8:16", serial="OTHER999")
f.drive("sdc", "8:32", serial="")
refused(f, f.dev + "/sda1", "not a whole drive")
refused(f, f.dev + "/loop0", "not a whole drive")
refused(f, "/etc/passwd", "not a whole drive")
refused(f, f.dev + "/sdc", "no model or serial")
if m.check(f, f.dev + "/sdb")["serial"] != "OTHER999":
    fail("a free drive")
# Mounted, by number and by source; the system's drive through a LUKS mapping; btrfs members; swap; held; open
put(f.proc + "/1/mountinfo", "30 1 8:1 / /mnt/x rw - ext4 /dev/whatever rw\n")
refused(f, f.dev + "/sda", "mounted")
put(f.proc + "/1/mountinfo", f"30 1 0:40 / /mnt/x rw - btrfs {f.dev}/sda1 rw\n")
refused(f, f.dev + "/sda", "mounted")
put(f.proc + "/1/mountinfo", f"30 1 0:40 / / rw - btrfs {f.dev}/dm-0 rw\n")
put(f.sys + "/class/block/dm-0/dev", "253:0")
put(f.sys + "/class/block/dm-0/slaves/sda1/x", "")
put(f.dev + "/dm-0", "")
refused(f, f.dev + "/sda", "running system")
put(f.proc + "/1/mountinfo", f"30 1 0:40 / /data rw - btrfs {f.dev}/sdb rw\n")
put(f.sys + "/fs/btrfs/uuid/devices/sdb/x", "")
put(f.sys + "/fs/btrfs/uuid/devices/sda/x", "")
refused(f, f.dev + "/sda", "mounted")
shutil.rmtree(f.sys + "/fs")
put(f.proc + "/1/mountinfo", "")
put(f.proc + "/swaps", f"Filename Type Size Used Priority\n{f.dev}/sda1 partition 1 0 -2\n")
refused(f, f.dev + "/sda", "swap")
put(f.proc + "/swaps", "Filename Type Size Used Priority\n")
put(f.sys + "/class/block/sda1/holders/dm-1", "")
refused(f, f.dev + "/sda", "held")
os.remove(f.sys + "/class/block/sda1/holders/dm-1")
os.makedirs(f.proc + "/4242/fd")
os.symlink(f.dev + "/sda", f.proc + "/4242/fd/3")
put(f.proc + "/4242/comm", "qemu\n")
refused(f, f.dev + "/sda", "open in qemu")
shutil.rmtree(f.proc + "/4242")
f.busy.add("sda1")
refused(f, f.dev + "/sda", "in use")
f.busy.clear()
# Every namespace of an NVMe controller counts
f.drive("nvme0n1", "259:0", tran="nvme")
f.drive("nvme0n2", "259:1", tran="nvme")
put(f.proc + "/1/mountinfo", "30 1 259:1 / /mnt/y rw - ext4 /dev/whatever rw\n")
refused(f, f.dev + "/nvme0n1", "nvme0n2 is mounted")
put(f.proc + "/1/mountinfo", "")


def erase_one(answers, machine=f, device="sdb", swap=None):
    records = os.path.join(work, "records")
    shutil.rmtree(records, ignore_errors=True)
    given = list(answers)

    def line(_q):
        if swap and len(given) == 1:
            swap()
        return given.pop(0)

    with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
        m.run(machine, f"{machine.dev}/{device}", "20260101-000000", ask_line=line, records=records)
    with open(records + "/20260101-000000.json") as handle:
        return json.load(handle)


content = lambda: open(f.dev + "/sdb", "rb").read()
before = content()
for answers, what in ((["wrong", "R999"], "another model"), (["Stick", "0000"], "another serial")):
    try:
        erase_one(answers)
    except m.Refused:
        pass
    else:
        fail(f"erased with {what}")
    if content() != before:
        fail(f"{what} touched the drive")


def swap():
    put(f.sys + "/class/block/sdb/diskseq", "999")


try:
    erase_one(["Stick", "r999"], swap=swap)
except m.Refused as why:
    if "changed" not in str(why):
        fail(f"a swapped drive: {why}")
else:
    fail("a drive swapped after its words was erased")
if content() != before:
    fail("a swapped drive was touched")
put(f.sys + "/class/block/sdb/diskseq", "816")

record = erase_one(["Stick", "r999"])
if content() != bytes(len(before)):
    fail("the overwrite left data")
if (record["method"], record["nist_800_88"], record["result"]) != ("overwrite", "clear", "pass"):
    fail(f"the record: {record}")
if record["samples"]["held_data"] == 0 or record["samples"]["unchanged"]:
    fail(f"the samples: {record['samples']}")
if "secret" in json.dumps(record):
    fail("the record holds the drive's content")

# The method
drive = lambda tran, name="sda": {"transport": tran, "name": name, "path": f"{f.dev}/{name}"}
f.info["x"] = {}
if m.plan(f, drive("usb"))[0] != "overwrite" or "wear" not in m.plan(f, drive("usb"))[2]:
    fail("a USB drive")


def nvme(identity):
    class Done:
        returncode, stdout, stderr = 0, json.dumps(identity), ""
    f.run = lambda argv, **k: Done()
    return m.plan(f, drive("nvme", "nvme0n1"))[:2]


for identity, want in (({"sanicap": 1}, ("nvme-sanitize-crypto", "purge")), ({"sanicap": 2}, ("nvme-sanitize-block", "purge")),
                       ({"oacs": 2, "fna": 4}, ("nvme-format-crypto", "purge")), ({"oacs": 2}, ("nvme-format-user", "clear")),
                       ({}, ("overwrite", "clear"))):
    if nvme(identity) != want:
        fail(f"nvme {identity}: {nvme(identity)}")

HDPARM = "ATA\nSecurity: \n\tMaster password revision code = 1\n\t\tsupported\n\tnot\tenabled\n\tnot\tlocked\n\t\tfrozen\n\tnot\texpired\n\t\tsupported: enhanced erase\n\t2min for SECURITY ERASE UNIT. 8min for ENHANCED SECURITY ERASE UNIT.\nChecksum: correct\n"


class Hd:
    returncode, stdout, stderr = 0, HDPARM, ""


f.run = lambda argv, **k: Hd()
state = m.ata_security(f, drive("sata"))
if state != {"supported": True, "enabled": False, "frozen": True, "enhanced": True, "minutes": 8}:
    fail(f"hdparm: {state}")
if m.plan(f, drive("sata"))[:2] != ("ata-enhanced", "purge"):
    fail("an ATA drive")

# Nothing but root at a terminal erases
if os.geteuid() != 0:
    with contextlib.redirect_stderr(io.StringIO()):
        if m.main([f.dev + "/sdb"], f) != 77:
            fail("an account erased")
PY
echo "test-erase: ok"
