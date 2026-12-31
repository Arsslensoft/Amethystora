#!/usr/bin/python3
"""keys.py STEP...: types and clicks on a keyboard and pointer of its own, which the kernel's uinput makes, as
a person does: GNOME takes it for real input, and gives the focus to what it opens. Run as root (the image
keeps /dev/uinput root's). A STEP is a key or a chord of keys joined by + (super, ctrl+shift+c, alt+tab,
return), text: to type, its letters, digits and spaces each pressed in turn, click:X,Y, the left button at
X and Y, fractions of the screen's width and height (click:0.5,0.5 is its middle), middle:X,Y and right:X,Y, the
middle and the right button there, move:X,Y, the pointer there with no button, or drag:X1,Y1,X2,Y2, the
button held down from the first point to the second; glide:X1,Y1,X2,Y2,MS, the pointer from the first point to the
second in MS milliseconds with no button, and shake:X,Y,DX,STROKES,MS[,held], from X-DX to X+DX and back, STROKES
strokes of MS milliseconds each (with held, the left button down throughout), both moving every 8 ms. Waits a
moment after each. With several screens, the fractions
are of all of them side by side.
For timing a hold: down:KEY and up:KEY press or let go of one key (down:super, then sleep:1300, then up:super) and
sleep:MS waits that long; rel:DX,DY moves a second, relative pointer by DX and DY pixels (the absolute one stops at the
screen's edge, so only this one pushes past it, into a hot corner); btn:down and btn:up press or let go of the left
button, for a drag along glides; tap:X,Y clicks there at once (two taps with a short sleep between are a double
click). These wait nothing more after themselves.
GNOME's overview, where a session starts, takes keys for its search, and leaves a window it did not open
behind it: a click on its workspace (the middle of the screen) leaves it, as a person does.

    keys.py click:0.5,0.5 super+ctrl+shift+c

A step that is only - reads steps from standard input, a line at a time, until it ends, on the same keyboard: a safe room closes when
a new one comes while it is open (95-safe-room.sh).

preset:alt, preset:super and preset:off say which keyboard options the session has (ame desktop keyboard preset): the steps
after it name the keys a person means (super, ctrl, alt) and the physical keys that make them are pressed. alt is
ctrl:swap_lalt_lctl_lwin (the key beside the space bar is Ctrl, the corner key Super, the first Alt), super is
ctrl:swap_lwin_lctl (the Super key beside the space bar is Ctrl, the corner key Super).
"""
import fcntl
import glob
import os
import struct
import sys
import time

KEYS = {
    "esc": 1, "tab": 15, "return": 28, "enter": 28, "ctrl": 29, "shift": 42, "alt": 56, "space": 57,
    "super": 125, "print": 99, "backspace": 14, "up": 103, "down": 108, "left": 105, "right": 106, "f4": 62, "w": 17,
    "volumeup": 115, "volumedown": 114,
    "semicolon": 39, "period": 52, "comma": 51, "pagedown": 109, "pageup": 104, "insert": 110, "menu": 127,
}
# More keys (one line each, apart from the table above so that another suite's addition above merges cleanly)
KEYS["apostrophe"] = 40
KEYS["delete"] = 111
for i, c in enumerate("1234567890"):
    KEYS[c] = 2 + i
KEYS["slash"] = 53
for row, start in (("qwertyuiop", 16), ("asdfghjkl", 30), ("zxcvbnm", 44)):
    for i, c in enumerate(row):
        KEYS[c] = start + i

# The physical key that gives each key a step names, under a preset (xkeyboard-config symbols/ctrl): the left Ctrl, Super and
# Alt change places. Nothing else moves, and with no preset each is itself
PRESETS = {
    "alt": {"super": KEYS["ctrl"], "ctrl": KEYS["alt"], "alt": KEYS["super"]},
    "super": {"super": KEYS["ctrl"], "ctrl": KEYS["super"]},
    "off": {},
}
physical = {}


def code(name):
    """The physical key to press for a key's name, as the preset in use has it"""
    name = name.lower()
    return physical.get(name, KEYS[name])


UI_SET_EVBIT, UI_SET_KEYBIT, UI_SET_ABSBIT, UI_SET_RELBIT = 0x40045564, 0x40045565, 0x40045567, 0x40045566
UI_DEV_CREATE, UI_DEV_DESTROY = 0x5501, 0x5502
UI_GET_SYSNAME_64 = (2 << 30) | (64 << 16) | (ord("U") << 8) | 44
EV_SYN, EV_KEY, EV_REL, EV_ABS = 0, 1, 2, 3
REL_X, REL_Y = 0, 1
ABS_X, ABS_Y, BTN_LEFT, BTN_MIDDLE = 0, 1, 0x110, 0x112
BTN_RIGHT = 0x111
# An absolute pointer, as QEMU's tablet is: a relative one's moves are accelerated, so where it lands is a guess
ABS_MAX = 32767


def emit(fd, kind, code, value):
    now = time.time()
    os.write(fd, struct.pack("llHHi", int(now), int(now % 1 * 1e6), kind, code, value))


def press(fd, codes):
    for code in codes:
        emit(fd, EV_KEY, code, 1)
        emit(fd, EV_SYN, 0, 0)
        time.sleep(0.03)
    for code in reversed(codes):
        emit(fd, EV_KEY, code, 0)
        emit(fd, EV_SYN, 0, 0)
        time.sleep(0.03)


def click(fd, x, y, button=BTN_LEFT):
    emit(fd, EV_ABS, ABS_X, round(float(x) * ABS_MAX))
    emit(fd, EV_ABS, ABS_Y, round(float(y) * ABS_MAX))
    emit(fd, EV_SYN, 0, 0)
    time.sleep(0.3)
    press(fd, [button])


def drag(fd, x1, y1, x2, y2):
    x1, y1, x2, y2 = float(x1), float(y1), float(x2), float(y2)
    emit(fd, EV_ABS, ABS_X, round(x1 * ABS_MAX))
    emit(fd, EV_ABS, ABS_Y, round(y1 * ABS_MAX))
    emit(fd, EV_SYN, 0, 0)
    time.sleep(0.5)
    emit(fd, EV_KEY, BTN_LEFT, 1)
    emit(fd, EV_SYN, 0, 0)
    time.sleep(0.3)
    # In steps, as a hand moves: a selection follows the pointer it sees move
    for i in range(1, 11):
        emit(fd, EV_ABS, ABS_X, round((x1 + (x2 - x1) * i / 10) * ABS_MAX))
        emit(fd, EV_ABS, ABS_Y, round((y1 + (y2 - y1) * i / 10) * ABS_MAX))
        emit(fd, EV_SYN, 0, 0)
        time.sleep(0.1)
    time.sleep(0.3)
    emit(fd, EV_KEY, BTN_LEFT, 0)
    emit(fd, EV_SYN, 0, 0)


def to(fd, x, y):
    emit(fd, EV_ABS, ABS_X, round(min(1, max(0, x)) * ABS_MAX))
    emit(fd, EV_ABS, ABS_Y, round(min(1, max(0, y)) * ABS_MAX))
    emit(fd, EV_SYN, 0, 0)


def path(fd, points):
    """The pointer through (x, y, ms from the start) points, each sent at its time: a late one is sent at once,
    so that a slow machine shortens no stroke"""
    start = time.monotonic()
    for x, y, ms in points:
        wait = start + ms / 1000 - time.monotonic()
        if wait > 0:
            time.sleep(wait)
        to(fd, x, y)


def glide(fd, x1, y1, x2, y2, ms):
    x1, y1, x2, y2, ms = float(x1), float(y1), float(x2), float(y2), float(ms)
    steps = max(1, int(ms // 8))
    path(fd, [(x1 + (x2 - x1) * i / steps, y1 + (y2 - y1) * i / steps, i * 8) for i in range(steps + 1)])


def shake(fd, x, y, dx, strokes, ms, held=""):
    x, y, dx, strokes, ms = float(x), float(y), float(dx), int(strokes), float(ms)
    to(fd, x - dx, y)
    time.sleep(0.3)
    if held:
        emit(fd, EV_KEY, BTN_LEFT, 1)
        emit(fd, EV_SYN, 0, 0)
        time.sleep(0.1)
    steps = max(1, int(ms // 8))
    points = []
    for s in range(strokes):
        a, b = (x - dx, x + dx) if s % 2 == 0 else (x + dx, x - dx)
        points += [(a + (b - a) * i / steps, y, (s * steps + i) * 8) for i in range(1, steps + 1)]
    try:
        path(fd, points)
    finally:
        if held:
            time.sleep(0.1)
            emit(fd, EV_KEY, BTN_LEFT, 0)
            emit(fd, EV_SYN, 0, 0)


def taken(fd, most=30):
    """Waits until GNOME Shell holds the device just made, MOST seconds at most: udev and the shell took 2 to 7 s for it
    in a busy lab, and what was pressed before went nowhere (the shell opened the device only after it was gone)"""
    name = bytearray(64)
    try:
        fcntl.ioctl(fd, UI_GET_SYSNAME_64, name)
    except OSError:
        time.sleep(2)
        return
    folder = "/sys/devices/virtual/input/" + name.split(b"\0", 1)[0].decode()
    names = {proc: read(proc + "/comm") for proc in glob.glob("/proc/[0-9]*")}
    # A safe room is on the screen while one is open, and its compositor is plain mutter (95-safe-room.sh)
    shells = [proc for proc in names if names[proc] == "mutter"] or [proc for proc in names if names[proc] == "gnome-shell"]
    if not shells:  # a text console's keys, which the kernel takes at once
        time.sleep(2)
        return
    until = time.monotonic() + most
    while time.monotonic() < until:
        nodes = ["/dev/input/" + os.path.basename(event) for event in glob.glob(folder + "/event*")]
        for proc in shells:
            for held in glob.glob(proc + "/fd/*"):
                try:
                    if os.readlink(held) in nodes:
                        time.sleep(0.3)
                        return
                except OSError:
                    pass
        time.sleep(0.1)
    print(f"keys.py: the compositor did not take {folder} within {most} s", file=sys.stderr)


def read(path):
    try:
        with open(path) as file:
            return file.read().strip()
    except OSError:
        return ""


def relative_mouse():
    """A mouse of its own that moves by steps, made the first time rel: needs it"""
    fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
    fcntl.ioctl(fd, UI_SET_EVBIT, EV_KEY)
    fcntl.ioctl(fd, UI_SET_KEYBIT, BTN_LEFT)
    fcntl.ioctl(fd, UI_SET_EVBIT, EV_REL)
    fcntl.ioctl(fd, UI_SET_RELBIT, REL_X)
    fcntl.ioctl(fd, UI_SET_RELBIT, REL_Y)
    os.write(fd, struct.pack("80sHHHHi", b"vmlab mouse", 3, 0x1234, 0x5679, 1, 0) + bytes(4 * 64 * 4))
    fcntl.ioctl(fd, UI_DEV_CREATE)
    taken(fd)
    return fd


def sly():
    """keys.py --sly: a keyboard without the keys that safe-room-service's keyboards.rs knows a keyboard by (Tab, Q, left Ctrl, A, Z, left
    Alt), which presses F9 twice a second until it is ended: it must not reach a safe room (95-safe-room.sh)"""
    fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
    fcntl.ioctl(fd, UI_SET_EVBIT, EV_KEY)
    for number in range(1, 128):
        if number not in (15, 16, 29, 30, 44, 56):
            fcntl.ioctl(fd, UI_SET_KEYBIT, number)
    os.write(fd, struct.pack("80sHHHHi", b"vmlab sly", 3, 0x1234, 0x567A, 1, 0) + bytes(4 * 64 * 4))
    fcntl.ioctl(fd, UI_DEV_CREATE)
    while True:
        press(fd, [67])
        time.sleep(0.4)


def given(steps):
    for step in steps:
        if step == "-":
            for line in sys.stdin:
                yield from line.split()
        else:
            yield step


def main(steps):
    if not steps:
        sys.exit(__doc__)
    mouse = None
    fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
    fcntl.ioctl(fd, UI_SET_EVBIT, EV_KEY)
    # Every key a keyboard has: udev calls a device a keyboard (ID_INPUT_KEYBOARD), which is what the
    # compositor reads keys from, only when it has all of the first 31
    for number in range(1, 256):
        fcntl.ioctl(fd, UI_SET_KEYBIT, number)
    # And a pointer's buttons and axes, for click
    fcntl.ioctl(fd, UI_SET_KEYBIT, BTN_LEFT)
    fcntl.ioctl(fd, UI_SET_KEYBIT, BTN_MIDDLE)
    fcntl.ioctl(fd, UI_SET_KEYBIT, BTN_RIGHT)
    fcntl.ioctl(fd, UI_SET_EVBIT, EV_ABS)
    fcntl.ioctl(fd, UI_SET_ABSBIT, ABS_X)
    fcntl.ioctl(fd, UI_SET_ABSBIT, ABS_Y)
    # struct uinput_user_dev: the name, the input_id, ff_effects_max, then absmax, absmin, absfuzz and absflat
    absmax = [0] * 64
    absmax[ABS_X] = absmax[ABS_Y] = ABS_MAX
    os.write(fd, struct.pack("80sHHHHi", b"vmlab keyboard", 3, 0x1234, 0x5678, 1, 0)
             + struct.pack("64i", *absmax) + bytes(3 * 64 * 4))
    fcntl.ioctl(fd, UI_DEV_CREATE)
    # The compositor finds the new device through udev first, and the first key it gets from one may still be
    # lost: Shift, which does nothing alone, is that key
    taken(fd)
    press(fd, [KEYS["shift"]])
    time.sleep(1)
    try:
        for step in given(steps):
            if step.startswith("click:"):
                click(fd, *step[6:].split(","))
            elif step.startswith("middle:"):
                click(fd, *step[7:].split(","), BTN_MIDDLE)
            elif step.startswith("right:"):
                click(fd, *step[6:].split(","), BTN_RIGHT)
            elif step.startswith("move:"):
                x, y = step[5:].split(",")
                emit(fd, EV_ABS, ABS_X, round(float(x) * ABS_MAX))
                emit(fd, EV_ABS, ABS_Y, round(float(y) * ABS_MAX))
                emit(fd, EV_SYN, 0, 0)
            elif step.startswith("drag:"):
                drag(fd, *step[5:].split(","))
            elif step.startswith("glide:"):
                glide(fd, *step[6:].split(","))
            elif step.startswith("shake:"):
                shake(fd, *step[6:].split(","))
            elif step.startswith("text:"):
                for c in step[5:].lower():
                    press(fd, [code("space" if c == " " else c)])
            elif step.startswith(("down:", "up:")):
                kind, key = step.split(":", 1)
                emit(fd, EV_KEY, code(key), 1 if kind == "down" else 0)
                emit(fd, EV_SYN, 0, 0)
                time.sleep(0.03)
                continue
            elif step.startswith("sleep:"):
                time.sleep(float(step[6:]) / 1000)
                continue
            elif step.startswith("preset:"):
                physical.clear()
                physical.update(PRESETS[step[7:]])
                continue
            elif step.startswith("tap:"):
                # A click at once, with no wait before or after: two of them make a double click
                x, y = step[4:].split(",")
                to(fd, float(x), float(y))
                emit(fd, EV_KEY, BTN_LEFT, 1)
                emit(fd, EV_SYN, 0, 0)
                time.sleep(0.03)
                emit(fd, EV_KEY, BTN_LEFT, 0)
                emit(fd, EV_SYN, 0, 0)
                continue
            elif step in ("btn:down", "btn:up"):
                # The left button held across the steps between, for a drag along a path of glides
                emit(fd, EV_KEY, BTN_LEFT, 1 if step == "btn:down" else 0)
                emit(fd, EV_SYN, 0, 0)
                time.sleep(0.2)
                continue
            elif step.startswith("rel:"):
                if mouse is None:
                    mouse = relative_mouse()
                dx, dy = (int(v) for v in step[4:].split(","))
                emit(mouse, EV_REL, REL_X, dx)
                emit(mouse, EV_REL, REL_Y, dy)
                emit(mouse, EV_SYN, 0, 0)
                time.sleep(0.03)
                continue
            else:
                press(fd, [code(k) for k in step.split("+")])
            time.sleep(1.5)
    finally:
        fcntl.ioctl(fd, UI_DEV_DESTROY)
        os.close(fd)
        if mouse is not None:
            fcntl.ioctl(mouse, UI_DEV_DESTROY)
            os.close(mouse)


if __name__ == "__main__":
    sly() if sys.argv[1:] == ["--sly"] else main(sys.argv[1:])
