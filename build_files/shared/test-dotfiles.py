"""The checks of test-dotfiles.sh (python3 -I test-dotfiles.py HELPER SETUP FOLDER), the helper loaded as a module."""

import importlib.machinery
import importlib.util
import io
import json
import os
import random
import re
import stat
import subprocess
import sys

HELPER, SETUP, T = sys.argv[1:4]
HOME = os.environ["HOME"]


def fail(message):
    print("test-dotfiles:", message, file=sys.stderr)
    sys.exit(1)


loader = importlib.machinery.SourceFileLoader("dotfiles", HELPER)
mod = importlib.util.module_from_spec(importlib.util.spec_from_loader("dotfiles", loader))
loader.exec_module(mod)
mod.SETUP = SETUP


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as handle:
        handle.write(text)
    return path


# --- The fixtures, from the two formats' descriptions -----------------------------------------------------------------------------------------
BLOCK = """\
# a comment
set $mod Mod4
set $ws1 "1"
font pango:monospace 8
gaps inner 6
gaps outer 4
default_border pixel 2
client.focused #7be0b0 #285577 #ffffff #2e9ef4 #7be0b0
bindsym $mod+Return exec --no-startup-id kitty
bindsym $mod+Shift+q kill
bindsym $mod+Left focus left
bindsym $mod+h focus left
bindsym $mod+Shift+Left move left
bindsym $mod+1 workspace number 1
bindsym $mod+Shift+1 move container to workspace number 1
bindsym $mod+f fullscreen toggle
bindsym $mod+Shift+space floating toggle
bindsym $mod+d exec rofi -show drun
bindsym $mod+minus resize shrink width 10 px
bindsym --release $mod+x exec evil-program --please
bindcode 133 exec foo
bindsym $mod+Mod3+z focus left
mode "resize" {
    bindsym Left resize shrink width 10 px
    bindsym Escape mode "default"
}
bar {
    status_command i3status
}
for_window [class="Pavucontrol"] floating enable
exec --no-startup-id nextcloud --background
exec_always autotiling
output DP-1 mode 2560x1440@144Hz scale 1.25
workspace 2 output DP-1
include ~/.config/more.conf
"""
MORE = "bindsym Mod4+Shift+Right move right\ninclude ~/.config/block.conf\n"
KEYVALUE = """\
$mainMod = SUPER
monitor = DP-1, 2560x1440@144, 0x0, 1.25
general {
    gaps_in = 6
    gaps_out = 10
    border_size = 2
    col.active_border = rgba(7be0b0ee) rgb(00ff99) 45deg
}
input {
    kb_layout = us
}
bind = $mainMod, RETURN, exec, kitty
bind = $mainMod, Q, killactive
bind = $mainMod SHIFT, LEFT, movewindow, l
bind = $mainMod, left, movefocus, l
bind = $mainMod, 3, workspace, 3
bind = $mainMod SHIFT, 3, movetoworkspace, 3
bind = $mainMod, F, fullscreen, 0
bind = $mainMod, V, togglefloating,
bind = $mainMod, R, exec, wofi --show drun
binde = $mainMod CTRL, right, resizeactive, 30 0
bindm = $mainMod, mouse:272, movewindow
exec-once = nextcloud --background
windowrulev2 = float, class:^(pavucontrol)$
animations {
    enabled = yes
}
source = ~/.config/more-keys.conf
"""
write(os.path.join(HOME, ".config/block.conf"), BLOCK)
write(os.path.join(HOME, ".config/more.conf"), MORE)
write(os.path.join(HOME, ".config/kv.conf"), KEYVALUE)
write(os.path.join(HOME, ".config/more-keys.conf"), "bind = $mainMod SHIFT, RIGHT, movewindow, r\n")

# --- Reading ----------------------------------------------------------------------------------------------------------------------------------------
state = {"seen": set(), "count": 0, "unread": 0}
old = mod.parse(mod.with_includes(os.path.join(HOME, ".config/block.conf"), state))
if old.format != "block" or state["count"] != 2:
    fail(f"the first format was not read with its include and not looped: {old.format} {state}")
kinds = sorted({b[2] for b in old.binds})
if kinds != ["close", "exec", "float", "focus", "fullscreen", "move", "moveto", "resize", "workspace"]:
    fail(f"the first format's commands: {kinds}")
if old.inner != 6 or old.outer != 4 or old.border != 2 or old.color != "7be0b0":
    fail("the first format's gaps, frame or colour")
if old.left.get("modes") != 2 or old.left.get("bar") != 1 or old.left.get("bindcode") != 1 or old.left.get("rules") != 1:
    fail(f"what is not brought over was not counted: {old.left}")
if not any(p == "nextcloud --background" for p in old.autostart) or not old.screens:
    fail("autostart and screens were not read")
if any(b[3] == "move" and False for b in old.binds):
    fail("unreachable")
state = {"seen": set(), "count": 0, "unread": 0}
kv = mod.parse(mod.with_includes(os.path.join(HOME, ".config/kv.conf"), state))
if kv.format != "keyvalue" or state["count"] != 2:
    fail("the second format was not read with its source")
if kv.inner != 12 or kv.outer != 10 or kv.border != 2 or kv.color != "7be0b0":
    fail(f"the second format's gaps: {kv.inner} {kv.outer} {kv.border} {kv.color}")
if sorted({b[2] for b in kv.binds}) != ["close", "exec", "float", "focus", "fullscreen", "move", "moveto", "resize", "workspace"]:
    fail(f"the second format's commands: {sorted({b[2] for b in kv.binds})}")
if kv.left.get("mouse") != 1 or kv.left.get("rules") != 1:
    fail(f"the second format's left: {kv.left}")
# An include outside the home is not followed, and counted
write(os.path.join(HOME, "outside.conf"), "include /etc/hostname\nbindsym Mod4+q kill\n")
state = {"seen": set(), "count": 0, "unread": 0}
mod.with_includes(os.path.join(HOME, "outside.conf"), state)
if state["count"] != 1 or state["unread"] != 1:
    fail("an include outside the home was followed")
for bad_text, why in ((b"\0\1\2binary", "binary"), (b"x" * (mod.MAX_FILE + 10), "large")):
    path = os.path.join(HOME, "bad")
    with open(path, "wb") as handle:
        handle.write(bad_text)
    try:
        mod.with_includes(path, {"seen": set(), "count": 0, "unread": 0})
        fail(f"a {why} file was read")
    except mod.Problem:
        pass
try:
    mod.parse(mod.lines_of("nothing here\nof any kind\n"))
    fail("a file with nothing in it was taken for a setup")
except mod.Problem:
    pass

# --- Garbage -------------------------------------------------------------------------------------------------------------------------------------------
rng = random.Random(1)
pieces = ["bindsym", "bind", "=", ",", "{", "}", "$mod", "$x", "Mod4+", "SUPER", "exec", "kill", "gaps", "inner", "outer", "set", "mode", "\\", "#",
          "workspace", "number", "movefocus", "l", "99999999999999999999", "-1", "\x00", "ü", "client.focused", "#zzzzzz", "rgba(", ")", "source", "include"]
for _round in range(400):
    text = "\n".join(" ".join(rng.choice(pieces) for _w in range(rng.randint(1, 8))) for _l in range(rng.randint(1, 40)))
    try:
        parsed = mod.parse(mod.lines_of(text))
        mod.plan(parsed, {}, [])
        mod.settings_of(parsed)
    except mod.Problem:
        pass
for text in ("{\n" * 5000, "}\n" * 5000, "bindsym " + "a+" * 5000 + "b kill\n", "set $a $a\nbindsym $a kill\n" * 200,
             "\n".join(f"bindsym Mod4+{i} workspace {i}" for i in range(30000)), "$a = $b\n$b = $a\nbind = $a, q, killactive\n"):
    try:
        parsed = mod.parse(mod.lines_of(text))
        mod.plan(parsed, {}, [])
    except mod.Problem:
        pass

# --- What a hostile file can cost ----------------------------------------------------------------------------------------------------------------
import resource
import time

# Variables of variables of variables: 2000 x 2000 x 2000 copies if each were expanded where it is used. In a child with a memory limit, which
# must come back within seconds with the limit unbroken.
bomb = "set $d xy\nset $c " + "$d" * 1000 + "\nset $b " + "$c" * 1000 + "\nset $a " + "$b" * 1000 + "\nbindsym Mod4+h exec $a\n" \
    + "$d = xy\n$c = " + "$d" * 1000 + "\n$b = " + "$c" * 1000 + "\n$a = " + "$b" * 1000 + "\nbind = SUPER, h, exec, $a\n"
pid = os.fork()
if pid == 0:
    resource.setrlimit(resource.RLIMIT_AS, (1 << 30, 1 << 30))
    began = time.monotonic()
    try:
        parsed = mod.parse(mod.lines_of(bomb))
        mod.plan(parsed, {}, [])
    except mod.Problem:
        pass
    os._exit(0 if time.monotonic() - began < 5 else 3)
if os.waitpid(pid, 0)[1] != 0:
    fail("a file of variables of variables was not read within a gigabyte and five seconds")
# A long chain made one step at a time is the same: each value is expanded once, when it is defined
chain = "set $v0 x\n" + "".join(f"set $v{i} $v{i - 1}$v{i - 1}\n" for i in range(1, 40)) + "bindsym Mod4+h exec $v39\n"
began = time.monotonic()
mod.parse(mod.lines_of(chain))
if time.monotonic() - began > 2:
    fail("a doubling chain of variables was slow")
# Ten thousand variables and as many keys
many = "".join(f"set $v{i:05d} x\n" for i in range(10000)) + "".join(f"bindsym Mod4+h exec $v{i:05d}\n" for i in range(9999))
began = time.monotonic()
mod.parse(mod.lines_of(many))
if time.monotonic() - began > 3:
    fail("ten thousand variables and keys were slow")
# Lines that continue for ever
began = time.monotonic()
if len(mod.lines_of("a \\\n" * 20000)) > 1 or time.monotonic() - began > 1:
    fail("continuation lines were joined slowly")
# Include patterns that reach for the whole disk are not walked, and cost no more than their lines
write(os.path.join(HOME, "wide.conf"), "include /usr/*/*/*/*\n" * 200 + "source = /etc/*\n")
began = time.monotonic()
state = {"seen": set(), "count": 0, "unread": 0}
mod.with_includes(os.path.join(HOME, "wide.conf"), state)
if time.monotonic() - began > 1 or state["count"] != 1 or state["unread"] < 50:
    fail(f"include patterns outside the home were walked: {state}")
if mod.glob_inside_home("/etc/*") or mod.glob_inside_home("/*/x") or mod.glob_inside_home(HOME + "/../*") or not mod.glob_inside_home(HOME + "/.config/*.conf"):
    fail("the home check of a pattern is wrong")
# Wildcards in a folder would walk the whole tree: only the last part of a path may have one, and a pattern that matches nothing costs a listing
many_dirs = os.path.join(HOME, "tree")
for first in range(8):
    for second in range(8):
        os.makedirs(os.path.join(many_dirs, f"a{first}", f"b{second}", "c"), exist_ok=True)
write(os.path.join(HOME, "deep.conf"), "include ~/tree/*/*/*/nomatch*\n" * 50 + "include ~/tree/a1/*/*\n" + f"include {many_dirs}/a1/b1/c/*.conf\n")
began = time.monotonic()
state = {"seen": set(), "count": 0, "unread": 0}
mod.with_includes(os.path.join(HOME, "deep.conf"), state)
if time.monotonic() - began > 0.5 or state["unread"] < 51:
    fail(f"a wildcard in a folder was walked: {state}, {time.monotonic() - began:.2f}s")
if mod.glob_inside_home("~/*/*/x") or mod.glob_inside_home(HOME + "/*/x.conf") or not mod.glob_inside_home(HOME + "/tree/a1/*.conf"):
    fail("the folders of a pattern must be plain names")
# Digits that are not digits, and escapes in what is shown
for odd in ("bind = SUPER, 1, workspace, \u00b2\n", "gaps inner \u00b2\ngaps outer \u0663\nbindsym Mod4+h focus left\n", "bindsym Mod4+2 workspace number \u0662\nbindsym Mod4+h focus left\n"):
    try:
        mod.parse(mod.lines_of(odd))
    except mod.Problem:
        pass
hostile = BLOCK + "exec_always foo \x1b]52;c;QUJD\x07 bar\noutput \x1b[2J\x1b]0;owned\x07 HDMI-A-1\nbindsym Mod4+t exec \x1b[8mhidden\nbindsym Mod4+u exec \u202egnp.exe\n"
parsed = mod.parse(mod.lines_of(hostile))
written, captured = [], io.StringIO()
real_out, sys.stdout = sys.stdout, captured
try:
    mod.report(parsed, mod.plan(parsed, {}, []), parsed.color)
finally:
    sys.stdout = real_out
shown_text = captured.getvalue()
if any(bad in shown_text for bad in ("\x1b", "\x07", "\u202e")) or "hidden" not in shown_text:
    fail(f"what the file holds reached the terminal with its controls: {shown_text!r}")

# --- This machine's keys, from the image's schemas ------------------------------------------------------------------------------------------------
keys, custom = mod.machine_keys()
tiling = "org.gnome.shell.extensions.amethystora-ui.tiling.keybindings"
if (tiling, "switch-left") not in keys or ("org.gnome.desktop.wm.keybindings", "close") not in keys:
    fail("the machine's keys were not read from the schemas")
if any(not mod.ACCEL.match(a) for accels in keys.values() for a in accels):
    fail("a key was read that is not an accelerator")
items = mod.plan(old, keys, custom)
by_key = {(i["key"], i["what"]): i for i in items}
left = next(i for i in items if i["what"].startswith("Move to the window on the left") and i["key"] == "Super+Left")
if left["status"] != "same":
    fail(f"the same key was not said to be the same: {left}")
terminal = next(i for i in items if i["key"] == "Super+Return")
if terminal["status"] != "shown" or "Super+Return" not in terminal["note"]:
    fail("the terminal's key was not left to Super+Return")
launcher = next(i for i in items if i["what"] == "Open rofi")
if launcher["status"] != "shown":
    fail("a key that starts a program was not only shown")
if any(i["what"].startswith("Open evil") for i in items) is False:
    fail("a release-only key that starts a program was not read")
if not any(i["status"] in ("add", "clash") for i in items):
    fail("no key of the old setup was new here")
if any(i["status"] == "clash" and not i.get("owners") for i in items):
    fail("a clash without who has the key")

# --- Making the file: a clash is asked, never overwritten ------------------------------------------------------------------------------------------
fake_keys = {("org.gnome.desktop.wm.keybindings", "close"): ["<Super>w"], ("org.gnome.desktop.wm.keybindings", "minimize"): ["<Super>h"],
             (tiling, "switch-left"): ["<Super>Left"], (tiling, "switch-right"): ["<Super>Right"], (tiling, "move-right"): []}
fake_items = mod.plan(old, fake_keys, ["<Super>Return"])
clash = next(i for i in fake_items if i["status"] == "clash")
if clash["key"] != "Super+h" or clash["owners"] != [["org.gnome.desktop.wm.keybindings", "minimize"]]:
    fail(f"the clash: {clash}")
now = {key: None for key in mod.GAP_KEYS}
new, before, anything = mod.build(old, fake_keys, [], now, {}, False)
if not anything or "<Super>h" in json.dumps(new["settings"]["keybindings"].get(tiling, {}).get("switch-left", [])):
    fail("a clash was taken without being asked")
if (tiling, "switch-left") in {(s, k) for s, v in new["settings"].get("keybindings", {}).items() for k in v} and \
        "<Super>h" in new["settings"]["keybindings"][tiling].get("switch-left", []):
    fail("a clash was taken unasked")
new, before, anything = mod.build(old, fake_keys, [], now, {(tiling, "switch-left", "<Super>h"): True}, True)
if new["settings"]["keybindings"][tiling]["switch-left"] != ["<Super>Left", "<Super>h"]:
    fail(f"the taken key was not added to the action's own list: {new['settings']['keybindings']}")
if new["settings"]["keybindings"]["org.gnome.desktop.wm.keybindings"]["minimize"] != []:
    fail("the key was not taken from the one that had it")
if before["settings"]["keybindings"]["org.gnome.desktop.wm.keybindings"]["minimize"] != ["<Super>h"] or \
        before["settings"]["keybindings"][tiling]["switch-left"] != ["<Super>Left"]:
    fail("the file that puts back does not hold what was replaced")
new, before, anything = mod.build(old, fake_keys, [], now, {(tiling, "switch-left", "<Super>h"): True}, True, "slate")
if before["settings"].get("look") != {"accent": "slate"} or new["settings"]["look"] != {"accent": "jade"}:
    fail(f"the file that puts back does not put the accent back: {before['settings'].get('look')}")
newer = {"version": 1, "settings": {"keybindings": {tiling: {"switch-left": ["<Super>x"], "switch-right": ["<Super>y"]}}, "tiling": {"window-gap": 9, "horizontal-margin": 3}, "look": {"accent": "sky"}}}
older = {"version": 1, "settings": {"keybindings": {tiling: {"switch-left": ["<Super>Left"]}}, "tiling": {"window-gap": 8}, "look": {"accent": "theme"}}}
merged = mod.merge_undo(older, newer)
if merged["settings"]["keybindings"][tiling] != {"switch-left": ["<Super>Left"], "switch-right": ["<Super>y"]} or merged["settings"]["tiling"] != {"window-gap": 8, "horizontal-margin": 3} \
        or merged["settings"]["look"] != {"accent": "theme"}:
    fail(f"a second run's undo did not keep the first run's originals: {merged}")
if older["settings"]["tiling"] != {"window-gap": 8}:
    fail("merging changed the earlier file")
broken = os.path.join(HOME, "broken-undo.json")
write(broken, "{not json")
if mod.earlier_undo(broken) is not None or os.path.exists(broken) or not os.path.exists(broken + ".unreadable"):
    fail("an unreadable undo file was not moved aside")
if new["settings"]["tiling"] != {"window-gap": 6, "horizontal-margin": 4, "vertical-margin": 4, "vertical-margin-bottom": 4, "selection-border-size": 2}:
    fail(f"the gaps: {new['settings'].get('tiling')}")
if new["settings"]["look"] != {"accent": "jade"}:
    fail(f"the accent: {new['settings'].get('look')}")
if kv.inner != 12 or mod.settings_of(kv)["window-gap"] != 12:
    fail("the second format's inner gap is twice what a window keeps")
huge = mod.Old()
huge.inner, huge.outer, huge.border = 100000, -5, 99999
if mod.settings_of(huge) != {"window-gap": 200, "horizontal-margin": 0, "vertical-margin": 0, "vertical-margin-bottom": 0, "selection-border-size": 100}:
    fail("a gap outside the schema's range was not brought into it")
# Nothing of a command reaches the file
text = json.dumps(new)
for word in ("kitty", "rofi", "evil", "nextcloud", "autotiling", "exec", "i3status"):
    if word in text:
        fail(f"a command of the old file is in the setup file: {word}")
for accels in [a for v in new["settings"]["keybindings"].values() for a in v.values()]:
    if any(not mod.ACCEL.match(a) for a in accels):
        fail("an accelerator in the file is not one")

# --- The command: nothing is written without Apply, and what is written is a setup file the setup tool takes -----------------------------------------
config = os.path.join(HOME, ".config", "amethystora")


def command(*args, answers=None):
    out, err = io.StringIO(), io.StringIO()
    real = sys.stdout, sys.stderr, sys.stdin
    sys.stdout, sys.stderr = out, err
    if answers is not None:
        sys.stdin = io.StringIO("".join(a + "\n" for a in answers))
        sys.stdin.isatty = lambda: True
        sys.stdout.isatty = lambda: True
    try:
        status = mod.main(["amethystora-dotfiles", *args])
    finally:
        sys.stdout, sys.stderr, sys.stdin = real
    return status, out.getvalue(), err.getvalue()


path = os.path.join(HOME, ".config/block.conf")
status, out, err = command(path, "--json")
parsed = json.loads(out)
if status != 0 or parsed["version"] != 1 or parsed["settings"]["window-gap"] != 6 or os.path.exists(config):
    fail(f"--json: {status} {err} {os.path.exists(config)}")
status, out, err = command(path)
if status == 0 or os.path.exists(config):
    fail("without a terminal or --yes it asked nothing and wrote")
# A person who says no
answers = ["n"] * 40
status, out, err = command(path, answers=answers)
if os.path.exists(os.path.join(config, "setup-from-old.json")):
    fail("a no wrote the file")
# --yes: keeps what is here on a clash, and the setup tool takes what was written
# (without a frame colour: applying an accent needs a theme set, which this stand-in machine has none of; the accent is checked above)
plain = write(os.path.join(HOME, ".config/plain.conf"), BLOCK.replace("client.focused", "# client.focused").replace("include ~/.config/more.conf", ""))
status, out, err = command(plain, "--yes")
target, undo = os.path.join(config, "setup-from-old.json"), os.path.join(config, "setup-before-old.json")
if status != 0 or not os.path.exists(target):
    fail(f"--yes wrote nothing: {err}")
for file in (target, undo):
    if stat.S_IMODE(os.stat(file).st_mode) != 0o600:
        fail(f"{file} is not 0600")
written = json.load(open(target))
if written["version"] != 1 or set(written["settings"]) - {"keybindings", "tiling", "look"}:
    fail(f"the setup file holds what it should not: {list(written['settings'])}")
diff = subprocess.run([SETUP, "diff", "--json", target], capture_output=True, text=True, check=False)
if diff.returncode != 0:
    fail(f"the setup tool refused the file: {diff.stdout[-300:]} {diff.stderr[-300:]}")
if not json.loads(diff.stdout):
    fail("the setup tool finds nothing to do for a file that sets something")
diff = subprocess.run([SETUP, "diff", "--json", undo], capture_output=True, text=True, check=False)
if diff.returncode != 0:
    fail(f"the setup tool refused the file that puts back: {diff.stderr[-300:]}")
print("test-dotfiles.py: ok")
