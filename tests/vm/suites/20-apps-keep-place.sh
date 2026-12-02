#!/usr/bin/bash
# An Amethystora app read again keeps its place (apps/common/src/keep.rs): Security, opened on its checks with every
# section open and scrolled down the page, is told that a setting changed elsewhere (security.conf written, as a
# terminal or Control writes it), reads everything again and draws the page again; the page is still scrolled where
# it was, and what was in the middle of the window is still there. Then Ctrl+R, which reads everything again the same.
# vmlab-paths: apps/common/* apps/security/* @sf/usr/libexec/amethystora-security-config @sf/usr/libexec/amethystora-security-status
source "$(dirname "$0")/lib.sh"

if ! has_session; then
    skip "no session for ${TEST_USER} (10-account.sh)"
    finish
fi
APP=amethystora-security
# atspi.py where the account can run it: the suites' own folder is root's
OWN=/run/vmlab-keep-place
install -d -m 0755 "${OWN}"
install -m 0644 "$(dirname "$0")/atspi.py" "${OWN}/"
atspi() { user_bus python3 "${OWN}/atspi.py" "${APP}" "$@"; }
CONFIG=/usr/libexec/amethystora-security-config
before="$("${CONFIG}" ON_BATTERY)"
other=run
[[ "${before}" == run ]] && other=skip
# However the suite ends, killed among it: the window closed, the setting as it was, atspi.py's copy gone
cleanup() {
    user_systemctl stop vmlab-keep-place >/dev/null 2>&1
    [[ "$("${CONFIG}" ON_BATTERY)" == "${before}" ]] || "${CONFIG}" set ON_BATTERY "${before}" >/dev/null 2>&1
    rm -rf "${OWN}"
}
trap cleanup EXIT
trap 'exit 143' TERM INT HUP

# place: the page's scroll, and the middle line of the window (its words and where it is from the window's top), as
# VALUE|WORDS|Y; scroll FRACTION: the page scrolled that far down its length first
place() {
    user_bus python3 - "${OWN}" "${APP}" "$@" <<'EOF'
import sys, time
sys.path.insert(0, sys.argv[1])
from atspi import Atspi, application, walk, words, on_screen
app = application(sys.argv[2])
if app is None:
    sys.exit("no window")
bars = []
for node, _ in walk(app):
    try:
        if node.get_role_name() == "scroll bar" and node.get_value_iface() is not None and on_screen(node):
            box = Atspi.Component.get_extents(node, Atspi.CoordType.WINDOW)
            if box.height > box.width:
                bars.append((box.height, node))
    except Exception:
        continue
if not bars:
    sys.exit("no vertical scroll bar with a value")
# The page's own: the tallest
bar = max(bars, key=lambda pair: pair[0])[1]
if len(sys.argv) > 4 and sys.argv[3] == "scroll":
    top, high = Atspi.Value.get_minimum_value(bar), Atspi.Value.get_maximum_value(bar)
    Atspi.Value.set_current_value(bar, top + (high - top) * float(sys.argv[4]))
    time.sleep(1)
window = Atspi.Component.get_extents(app.get_child_at_index(0), Atspi.CoordType.WINDOW)
middle = window.height / 2
best = None
for node, _ in walk(app):
    try:
        if node.get_role_name() != "label" or not on_screen(node):
            continue
        said = words(node)
        box = Atspi.Component.get_extents(node, Atspi.CoordType.WINDOW)
    except Exception:
        continue
    if said and box.height > 0 and abs(box.y - middle) < window.height / 3:
        if best is None or abs(box.y - middle) < abs(best[1] - middle):
            best = (said[0], box.y)
if best is None:
    sys.exit("no words in the middle of the window")
print(f"{Atspi.Value.get_current_value(bar):.0f}|{best[0]}|{best[1]}")
EOF
}
# The checks shown, the report read
checks_read() { atspi has "What is on across updates" && ! atspi has "Checking this machine"; }

user_bus systemd-run --user --unit=vmlab-keep-place --collect --quiet -- /usr/bin/amethystora-security checks >/dev/null 2>&1
if ! wait_for 120 checks_read; then
    not_ok "Security did not open on its checks" "$(atspi text 2>&1 | head -n 20)"
    finish
fi
atspi click "Expand all" >/dev/null 2>&1
sleep 2
if ! scrolled="$(place scroll 0.6 2>&1)" || [[ "${scrolled%%|*}" == 0 ]]; then
    skip "the checks could not be scrolled through the accessibility tree: ${scrolled}"
    finish
fi
IFS='|' read -r value line y <<<"${scrolled}"
echo "# scrolled to ${value}, '${line}' at ${y}"

# A setting changed elsewhere: the window reads everything again and draws the page again
"${CONFIG}" set ON_BATTERY "${other}" >/dev/null
sleep 20
after="$(place 2>&1)"
if [[ "${after}" == "${scrolled}" ]]; then
    ok "a setting changed elsewhere leaves the page where it was scrolled to"
else
    not_ok "a setting changed elsewhere moved the page" "before: ${scrolled}" "after: ${after}"
fi

# Ctrl+R: everything read again, the same
"${CONFIG}" set ON_BATTERY "${before}" >/dev/null
sleep 20
settled="$(place 2>&1)"
# The window has the keyboard: it was the last opened
python3 "$(dirname "$0")/keys.py" ctrl+r >/dev/null 2>&1
sleep 20
again="$(place 2>&1)"
if [[ "${again}" == "${settled}" ]]; then
    ok "reading everything again leaves the page where it was"
else
    not_ok "reading everything again moved the page" "before: ${settled}" "after: ${again}"
fi
finish
