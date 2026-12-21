#!/usr/bin/python3 -I
"""key-collisions.py: does a key of this round land on another shortcut on some keyboard layout?

A shortcut is a keysym with modifiers, and Mutter turns it into a keycode with the layout in use: it walks the layout's
levels from the first and takes the keycodes of the first level where any key gives the keysym (a layout without Latin
letters gets the US layout as a second one), and indexes the shortcut by keycode and its own modifiers, never the level's
Shift (mutter 51 src/core/keybindings.c: add_keysym_keycodes_from_layout, index_binding). Two shortcuts on one
keycode and modifiers: the later one silently takes the key from the first. So Super+; on French, where `;` and `.`
share a key, is Super+. (the emoji picker), and nothing says so.

This reads every shortcut of the image, resolves each on every layout and variant of xkeyboard-config with libxkbcommon
(the same way), and fails when a shortcut of this round (--mine) shares a keycode and modifiers with another one, or
when a key with a second key (--alternates) has a layout where it collides that the second key's layouts do not list.

    key-collisions.py --bindings DUMP [--custom FILE...] --mine SCHEMA:KEY,... [--alternates JSON] [--known LAYOUT:KEY,...]
                      [--layouts all|us,fr+oss,...] [--report]

DUMP is `gsettings list-recursively` of the shortcut schemas, one `SCHEMA KEY VALUE` a line; each --custom is a dconf
file of the image (distro.d) holding custom keybindings' `binding='...'`. JSON is {"key": {"alt": "...", "primary":
"<Super>x", "layouts": ["fr"]}} as modules/lib/keylayout.js has it. Nothing here is run by the desktop: a test only.
"""
import argparse
import ast
import ctypes as C
import json
import re
import sys

MODS = {"super": "S", "alt": "A", "shift": "Sh", "control": "C", "ctrl": "C", "primary": "C", "mod4": "S", "mod1": "A",
        "meta": "M", "hyper": "H"}
RULES = "/usr/share/X11/xkb/rules/evdev.lst"

x = C.CDLL("libxkbcommon.so.0")


class Names(C.Structure):
    _fields_ = [("rules", C.c_char_p), ("model", C.c_char_p), ("layout", C.c_char_p), ("variant", C.c_char_p),
                ("options", C.c_char_p)]


x.xkb_context_new.restype = C.c_void_p
x.xkb_keymap_new_from_names.restype = C.c_void_p
x.xkb_keymap_new_from_names.argtypes = [C.c_void_p, C.POINTER(Names), C.c_int]
x.xkb_keymap_unref.argtypes = [C.c_void_p]
x.xkb_keymap_key_get_syms_by_level.argtypes = [C.c_void_p, C.c_uint32, C.c_uint32, C.c_uint32,
                                               C.POINTER(C.POINTER(C.c_uint32))]
x.xkb_keymap_num_levels_for_key.argtypes = [C.c_void_p, C.c_uint32, C.c_uint32]
x.xkb_keymap_min_keycode.argtypes = [C.c_void_p]
x.xkb_keymap_max_keycode.argtypes = [C.c_void_p]
x.xkb_keysym_from_name.argtypes = [C.c_char_p, C.c_int]
x.xkb_keysym_from_name.restype = C.c_uint32
CONTEXT = x.xkb_context_new(0)


def keymap(layout, variant=""):
    names = Names(b"evdev", b"pc105", layout.encode(), variant.encode(), b"")
    return x.xkb_keymap_new_from_names(CONTEXT, C.byref(names), 0)


class Layout:
    """One keymap: for each level, the keycodes giving each keysym there, and whether it lacks Latin letters"""

    def __init__(self, layout, variant=""):
        self.map = keymap(layout, variant)
        self.ok = bool(self.map)
        self.levels = []
        if not self.ok:
            return
        low, high = x.xkb_keymap_min_keycode(self.map), x.xkb_keymap_max_keycode(self.map)
        ptr = C.POINTER(C.c_uint32)()
        for kc in range(low, high + 1):
            for level in range(x.xkb_keymap_num_levels_for_key(self.map, kc, 0)):
                count = x.xkb_keymap_key_get_syms_by_level(self.map, kc, 0, level, C.byref(ptr))
                while len(self.levels) <= level:
                    self.levels.append({})
                for i in range(count):
                    self.levels[level].setdefault(ptr[i], []).append(kc)
        x.xkb_keymap_unref(self.map)
        letters = [x.xkb_keysym_from_name(c.encode(), 0) for c in "abcdefghijklmnopqrstuvwxyz"]
        self.needs_us = not all(any(sym in level for level in self.levels) for sym in letters)

    def codes(self, sym):
        """Mutter's: the keycodes of the first level that has the keysym"""
        for level in self.levels:
            if sym in level:
                return level[sym]
        return []


US = Layout("us")


def parse(accel):
    mods = frozenset(MODS.get(m.lower(), m.lower()) for m in re.findall(r"<([A-Za-z0-9_]+)>", accel))
    return mods, re.sub(r"<[^>]*>", "", accel)


def keysym(name):
    sym = x.xkb_keysym_from_name(name.encode(), 0)
    return sym or x.xkb_keysym_from_name(name.lower().encode(), 0)


def resolve(layout, accel):
    """The (keycode, modifiers) a shortcut is indexed by on this layout"""
    mods, name = parse(accel)
    sym = keysym(name)
    if not sym:
        return []
    codes = list(layout.codes(sym))
    if layout.needs_us:
        codes += [kc for kc in US.codes(sym) if kc not in codes]
    return [(kc, mods) for kc in codes]


def read_dump(path, custom):
    found = []
    with open(path, encoding="utf-8") as file:
        for line in file:
            match = re.match(r"(\S+) (\S+) (.*)", line.strip())
            if not match:
                continue
            value = match.group(3)
            if "] " in value:
                value = value.split("] ", 1)[0] + "]"
            try:
                values = ast.literal_eval(value.replace("@as ", ""))
            except (ValueError, SyntaxError):
                continue
            for accel in [values] if isinstance(values, str) else values if isinstance(values, list) else []:
                if isinstance(accel, str) and accel.startswith("<"):
                    found.append((match.group(1), match.group(2), accel))
    for path in custom:
        with open(path, encoding="utf-8") as file:
            name = path
            for line in file:
                line = line.strip()
                if line.startswith("["):
                    name = line.strip("[]")
                match = re.match(r"binding='(<[^']+)'", line)
                if match:
                    found.append(("custom", name.rsplit("/", 1)[-1], match.group(1)))
    return found


def layouts_of(wanted):
    names = []
    section = ""
    with open(RULES, encoding="utf-8") as file:
        for line in file:
            if line.startswith("!"):
                section = line.split()[1]
                continue
            parts = line.split()
            if section == "layout" and parts and parts[0] != "custom":
                names.append((parts[0], ""))
            elif section == "variant" and len(parts) > 1 and parts[1].endswith(":"):
                names.append((parts[1][:-1], parts[0]))
    if wanted != "all":
        pick = set(wanted.split(","))
        names = [(a, b) for a, b in names if (a + ("+" + b if b else "")) in pick]
    return names


def listed(layouts, base, label):
    """Whether a layout is one a second key lists: by its name (all its variants) or by name and variant"""
    return base in layouts or label in layouts


def main():
    arg = argparse.ArgumentParser()
    arg.add_argument("--bindings", required=True)
    arg.add_argument("--custom", nargs="*", default=[])
    arg.add_argument("--mine", required=True)
    arg.add_argument("--alternates", default="{}")
    arg.add_argument("--layouts", default="all")
    arg.add_argument("--known", default="", help="LAYOUT:KEY,... collisions that are known and left (said in the test)")
    arg.add_argument("--report", action="store_true")
    opts = arg.parse_args()
    alternates = json.loads(opts.alternates)
    mine = set(opts.mine.split(","))
    known = {item for item in opts.known.split(",") if item}
    bindings = read_dump(opts.bindings, opts.custom)
    alt_keys = {entry["alt"]: name for name, entry in alternates.items()}
    problems = []
    clashing = {name: set() for name in alternates}
    checked = 0
    for layout_name, variant in layouts_of(opts.layouts):
        layout = Layout(layout_name, variant)
        if not layout.ok:
            continue
        checked += 1
        base = layout_name
        label = layout_name + ("+" + variant if variant else "")
        # What is bound on this layout: a second key only where it is listed, and the first key not there, since the second stands in
        def is_primary(key, accel):
            entry = alternates.get(key)
            return bool(entry) and accel.lower() == entry["primary"].lower()

        def bound(key, accel):
            if key in alt_keys:
                return listed(alternates[alt_keys[key]]["layouts"], base, label)
            return not (is_primary(key, accel) and listed(alternates[key]["layouts"], base, label))

        index = {}
        steady = {}  # what is bound whichever of a key and its second key is: neither of them
        for schema, key, accel in bindings:
            for place in resolve(layout, accel):
                if bound(key, accel):
                    index.setdefault(place, []).append((schema, key, accel))
                if key not in alt_keys and not is_primary(key, accel):
                    steady.setdefault(place, []).append((schema, key, accel))
        for schema, key, accel in bindings:
            if f"{schema}:{key}" not in mine and key not in mine:
                continue
            # Where a key with a second key would collide were it the one bound: the layouts its second key has to list
            if is_primary(key, accel) and any(steady.get(place) for place in resolve(layout, accel)):
                clashing[key].add(label)
            if not bound(key, accel):
                continue
            for place in resolve(layout, accel):
                others = [o for o in index[place] if (o[0], o[1]) != (schema, key)]
                if not others or f"{label}:{key}" in known:
                    continue
                problems.append(f"{label}: {schema.rsplit('.', 1)[-1]} {key} {accel} shares a key with " +
                                "; ".join(f"{o[0].rsplit('.', 1)[-1]} {o[1]} {o[2]}" for o in others))
    for name, entry in alternates.items():
        missing = sorted(label for label in clashing[name] if not listed(entry["layouts"], label.split("+")[0], label))
        if missing:
            problems.append(f"{name} ({entry['primary']}) collides on layouts its second key ({entry['alt']}) does not list: "
                            + " ".join(missing))
    if opts.report:
        for name, entry in alternates.items():
            # What to list: a layout whose plain form collides stands for all its variants; a variant alone is listed as itself
            bases = sorted(label for label in clashing[name] if "+" not in label)
            alone = sorted(label for label in clashing[name] if "+" in label and label.split("+")[0] not in bases)
            print(f"{name} {entry['primary']}: " + json.dumps(bases + alone))
    print(f"key-collisions: {checked} layouts, {len(bindings)} shortcuts, {len(problems)} problems")
    for problem in sorted(set(problems)):
        print("  " + problem)
    return 1 if problems else 0


sys.exit(main())
