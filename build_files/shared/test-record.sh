#!/usr/bin/bash
# Record a how-to (R9-06, amethystora-record) against a test picture in place of the screen: what its lines and options accept, and
# what it makes. Rings, the zoom and the camera's circle are drawn into the recording's own pictures, so the test decodes some of
# them and looks at their pixels; no recording of a real screen, no PipeWire and no camera are used. The helper writes the file
# alone (0600, under .part until it is whole, never over another), and nothing else.
#
#   test-record.sh   HELPER names another copy of the helper
set -euo pipefail

HELPER="${HELPER:-/usr/libexec/amethystora-record}"
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
fail() { echo "test-record: $*" >&2; exit 1; }

# --- What needs no GStreamer: the lines, the options and the sums ----------------------------------------------------------
python3 -I - "${HELPER}" <<'PY' || fail "the helper's sums"
import importlib.machinery, importlib.util, sys
loader = importlib.machinery.SourceFileLoader('record', sys.argv[1])
record = importlib.util.module_from_spec(importlib.util.spec_from_loader('record', loader))
loader.exec_module(record)
bad = []
def same(what, got, want):
    if got != want:
        bad.append(f'{what}: expected {want!r}, got {got!r}')

same('a click', record.parse_command('click 10.5 200'), ('click', (10.5, 200.0)))
same('a negative place', record.parse_command('click -5 7'), ('click', (-5.0, 7.0)))
same('zoom on', record.parse_command('zoom on 1 2'), ('zoom-on', (1.0, 2.0)))
same('zoom move', record.parse_command('zoom move 1 2'), ('zoom-move', (1.0, 2.0)))
same('zoom off', record.parse_command('zoom off'), ('zoom-off', ()))
same('stop', record.parse_command('stop'), ('stop', ()))
for line in ['click', 'click 1', 'click 1 2 3', 'click a b', 'click 1e9 2', 'click 1234567 2', 'click 1.2345 2', 'zoom', 'zoom in 1 2',
             'stop now', 'STOP', ' stop', 'stop ', 'click 1 2\n', 'rm -rf /', 'click ١ ٢', 'x' * 65, '', 'click nan 1', 'click inf 1']:
    same(f'refused {line[:20]!r}', record.parse_command(line), None)
same('not text', record.parse_command(None), None)
same('a rectangle', record.parse_rect('0,0,1920,1080'), (0, 0, 1920, 1080))
same('a rectangle left of the origin', record.parse_rect('-1920,0,1920,1080'), (-1920, 0, 1920, 1080))
for text in ['0,0,0,0', '0,0,15,100', '0,0,20000,100', '0,0,100', '0,0,100,100,1', 'a,b,c,d', '0,0,-5,100', None, '0, 0, 100, 100']:
    same(f'refused rectangle {text!r}', record.parse_rect(text), None)
same('a size', record.parse_size('1280x720'), (1280, 720))
same('no size', record.parse_size('1280*720'), None)
same('sides are even', [record.even(n) for n in (1, 2, 3, 1081, 1920)], [2, 2, 2, 1080, 1920])
same('a ring begins', record.ring_at(0, 1000)[1], 1.0)
same('a ring ends', record.ring_at(record.RING_NS, 1000), None)
same('a ring older than the click is as it began', record.ring_at(-5, 1000), record.ring_at(0, 1000))
r1, a1 = record.ring_at(record.RING_NS // 3, 1000)
r2, a2 = record.ring_at(record.RING_NS * 2 // 3, 1000)
same('a ring grows and fades', (r2 > r1, a2 < a1), (True, True))
same('no zoom is the whole picture', record.zoom_geometry(1.0, 500, 300, 1000, 600), (0, 0, 1000, 600))
same('zoom on the middle', record.zoom_geometry(2.0, 500, 300, 1000, 600), (-500, -300, 2000, 1200))
same('zoom at a corner stays at the corner', record.zoom_geometry(2.0, 0, 0, 1000, 600), (0, 0, 2000, 1200))
same('zoom at the far corner', record.zoom_geometry(2.0, 1000, 600, 1000, 600), (-1000, -600, 2000, 1200))
x, y, w, h = record.zoom_geometry(2.0, 123, 456, 1000, 600)
same('the zoomed picture always covers the output', (x <= 0, y <= 0, x + w >= 1000, y + h >= 600), (True, True, True, True))
same('a screen point in the picture', record.to_frame(150, 100, (100, 50, 200, 100), 400, 200), (100.0, 100.0))
same('a point outside is kept in (for a zoom)', record.to_frame(5000, -5, (0, 0, 100, 100), 100, 100), (99.0, 0.0))
same('a click inside the area', record.rect_has((100, 50, 200, 100), 150, 100), True)
same('a click outside it is not in the recording', [record.rect_has((100, 50, 200, 100), 300, 100), record.rect_has((100, 50, 200, 100), 50, 100), record.rect_has((0, 0, 100, 100), -5, 5)], [False, False, False])
same('the camera at the bottom right', record.camera_place('bottom-right', 1280, 720)[0] > 640, True)
same('the camera at the top left', record.camera_place('top-left', 1280, 720)[:2], (21, 21))
same('the camera is a whole even side', record.camera_place('top-left', 1280, 720)[2] % 2, 0)

for argv, ok in [(['--output', '/tmp/x', '--source', 'test'], True),
                 (['--output', '/tmp/x', '--rect', '0,0,100,100'], True),
                 (['--output', 'relative', '--source', 'test'], False),
                 (['--source', 'test'], False),
                 (['--output', '/tmp/x'], False),
                 (['--output', '/tmp/x', '--source', 'test', '--fps', '1'], False),
                 (['--output', '/tmp/x', '--source', 'test', '--fps', '61'], False),
                 (['--output', '/tmp/x', '--source', 'test', '--fps', 'x'], False),
                 (['--output', '/tmp/x', '--source', 'test', '--camera', 'middle'], False),
                 (['--output', '/tmp/x', '--source', 'test', '--camera', 'top-left'], True),
                 (['--output', '/tmp/x', '--source', 'movie'], False),
                 (['--output', '/tmp/x', '--source', 'test', '--nope', '1'], False),
                 (['--output', '/tmp/x', '--source', 'test', '--rect'], False),
                 (['--output', '/tmp/x', '--source', 'test', '--cursor'], True)]:
    same(f'options {argv}', record.parse_args(argv) is not None, ok)

d = record.description({'fps': 30, 'threads': 4, 'source': 'test', 'test_size': (640, 360), 'camera': True, 'camera_source': 'test'})
same('the pipeline writes through its own element, with no path in its text', 'location' in d, False)
same('the pipeline has the overlay and the compositor', all(word in d for word in ('cairooverlay name=rings', 'compositor name=comp')), True)
d = record.description({'fps': 30, 'threads': 4, 'source': 'screen', 'node': 77, 'camera': False})
same('the screen is the stream Mutter named', 'pipewiresrc name=screen path=77 ' in d, True)
same('no camera, no second chain', 'sink_1' in d, False)

# The file: no name while it is written (or .part made with O_EXCL), 0600, linked to STEM.webm (STEM (2).webm, ...) when it is finished,
# never over another file and never through a link
import os, tempfile
with tempfile.TemporaryDirectory() as folder:
    stem = os.path.join(folder, 'How-to')
    same('the first name', record.final_path(stem), stem + '.webm')
    descriptor, part = record.make_part(stem)
    same('the file is private', oct(os.fstat(descriptor).st_mode & 0o777), '0o600')
    same('the folder shows nothing while it is written (or only a .part)', [n for n in os.listdir(folder)] in ([], [os.path.basename(part)] if part else []), True)
    os.write(descriptor, b'one')
    same('it is linked to its name', record.link_final(descriptor, part, stem), stem + '.webm')
    same('nothing is left of the part', os.listdir(folder), ['How-to.webm'])
    same('a taken name gives the next', record.link_final(descriptor, None, stem), stem + ' (2).webm')
    same('the name is the file written', open(stem + '.webm', 'rb').read(), b'one')
    os.close(descriptor)
    # a link put in the next name is never followed or replaced
    os.symlink('/nonexistent-target', stem + ' (3).webm')
    other, part2 = record.make_part(stem)
    os.write(other, b'two')
    same('a link in the way is skipped', record.link_final(other, part2, stem), stem + ' (4).webm')
    same('and its target was not made', os.path.lexists('/nonexistent-target'), False)
    os.close(other)
    # the .part fallback never goes through a link either
    os.symlink('/etc/passwd', stem + 'Z.webm.part')
    try:
        if record.make_part(stem + 'Z')[1] is None:
            pass  # a folder that takes O_TMPFILE needs no name: nothing to follow
        else:
            bad.append('a part was made through a link')
    except OSError:
        pass
# a zoom crops the picture to what it shows, and fills the output
same('no zoom is the whole picture', record.zoom_crop(1.0, 500, 300, 1000, 600), (0, 0, 1000, 600))
same('zoom on the middle', record.zoom_crop(2.0, 500, 300, 1000, 600), (250, 150, 500, 300))
same('zoom at a corner stays at the corner', record.zoom_crop(2.0, 0, 0, 1000, 600), (0, 0, 500, 300))
same('zoom at the far corner', record.zoom_crop(2.0, 1000, 600, 1000, 600), (500, 300, 500, 300))
sx, sy, sw, sh = record.zoom_crop(2.0, 123, 456, 1000, 600)
same('the crop is inside the picture', (sx >= 0, sy >= 0, sx + sw <= 1000, sy + sh <= 600), (True, True, True, True))
if bad:
    print('\n'.join(bad)); sys.exit(1)
PY

# --- Usage: a wrong option is refused and makes nothing -------------------------------------------------------------------
for argv in "" "--output relative.webm --source test" "--output ${T}/x --source test --camera middle"; do
    set +e
    # shellcheck disable=SC2086
    python3 -I "${HELPER}" ${argv} >/dev/null 2>&1
    code=$?
    set -e
    [[ "${code}" == 64 ]] || fail "'${argv}' ended ${code}, not 64"
done
[[ -z "$(ls -A "${T}")" ]] || fail "a refused call made something"

# --- A recording of a test picture ----------------------------------------------------------------------------------------
command -v gst-launch-1.0 >/dev/null || fail "GStreamer is not here"
for element in cairooverlay compositor vp8enc webmmux aspectratiocrop videoflip videoscale videoconvert pipewiresrc; do
    gst-inspect-1.0 "${element}" >/dev/null 2>&1 || fail "the GStreamer element ${element} is not here"
done
record() { # CAMERA: what is said, a click and a zoom at known times from when it started, then stop
    local said="" line pipes to from pid
    pipes="$(mktemp -d)"
    mkfifo "${pipes}/to" "${pipes}/from"
    timeout 60 python3 -I -W ignore "${HELPER}" --source test --test-size 1280x720 --rect 0,0,1280,720 \
        --output "${T}/How-to" --camera-source test "$@" <"${pipes}/to" >"${pipes}/from" &
    pid=$!
    exec {to}>"${pipes}/to" {from}<"${pipes}/from"
    # The times count from its start, not from the command's: a busy builder can take seconds to get it going
    while IFS= read -r -t 30 line <&"${from}"; do
        said+="${line}"$'\n'
        [[ "${line}" == started* || "${line}" == error* ]] && break
    done
    {
        sleep 2
        printf 'click 300 200\n'
        sleep 0.4
        printf 'zoom on 900 500\n'
        sleep 1.5
        printf 'zoom off\n'
        sleep 1
        printf 'stop\n'
    } >&"${to}"
    while IFS= read -r -t 30 line <&"${from}"; do
        said+="${line}"$'\n'
        [[ "${line}" == stopped* || "${line}" == error* ]] && break
    done
    # The end of its input, after the stop, changes nothing; what it says after that is read to its end
    exec {to}>&-
    while IFS= read -r -t 30 line <&"${from}"; do said+="${line}"$'\n'; done
    exec {from}<&-
    wait "${pid}" || true
    rm -r "${pipes}"
    printf '%s' "${said}"
}
SAID="$(record --camera top-left)"
[[ "$(sed -n 1p <<<"${SAID}")" == ready ]] || fail "it did not say ready: ${SAID}"
[[ "$(sed -n 2p <<<"${SAID}")" == "started ${T}/How-to.webm" ]] || fail "it did not say where: ${SAID}"
[[ "$(sed -n 3p <<<"${SAID}")" == "stopped ${T}/How-to.webm" ]] || fail "it did not end as said: ${SAID}"
[[ "$(wc -l <<<"${SAID}")" == 3 ]] || fail "it said more than three things: ${SAID}"
[[ "$(find "${T}" -type f | sort)" == "${T}/How-to.webm" ]] || fail "it left more than the file: $(find "${T}" -type f)"
[[ "$(stat -c %a "${T}/How-to.webm")" == 600 ]] || fail "the recording is not private"
[[ "$(stat -c %s "${T}/How-to.webm")" -gt 10000 ]] || fail "the recording is empty"

# The file is finished, not just written: it has its duration and can be sought in (the muxer wrote them through the descriptor)
python3 -I - "${T}/How-to.webm" <<'PY' || fail "the file is not a finished WebM"
import sys, gi
gi.require_version('Gst', '1.0'); gi.require_version('GstPbutils', '1.0')
from gi.repository import Gst, GstPbutils
Gst.init(None)
info = GstPbutils.Discoverer.new(10 * Gst.SECOND).discover_uri('file://' + sys.argv[1])
if info.get_duration() < 3 * Gst.SECOND or not info.get_seekable():
    print(f'duration {info.get_duration() / Gst.SECOND} s, seekable {info.get_seekable()}')
    sys.exit(1)
PY

# A camera that fails does not end the recording of the screen: its branch is let go, the screen goes on, and the file is whole
python3 -I -W ignore - "${HELPER}" "${T}/Drop" <<'PY' >"${T}/drop.out" 2>&1 || fail "a camera that fails ended the recording: $(cat "${T}/drop.out")"
import importlib.machinery, importlib.util, sys
loader = importlib.machinery.SourceFileLoader('record', sys.argv[1])
record = importlib.util.module_from_spec(importlib.util.spec_from_loader('record', loader))
loader.exec_module(record)
import gi
gi.require_version('Gst', '1.0'); gi.require_version('GstBase', '1.0'); gi.require_foreign('cairo')
import cairo
from gi.repository import Gst, GstBase, GLib, Gio
Gst.init(None)
args = record.parse_args(['--source', 'test', '--camera-source', 'test', '--camera', 'top-left', '--output', sys.argv[2]])
recorder = record.Recorder(args, Gst, GstBase, GLib, Gio, cairo)
def fail_the_camera():
    camera = recorder.pipeline.get_by_name('cam_src')
    camera.post_message(Gst.Message.new_error(camera, GLib.Error('x', 'gst-resource-error-quark', 1), 'x'))
    return False
GLib.idle_add(lambda: (recorder.start(), False)[1])
GLib.timeout_add(2000, fail_the_camera)
GLib.timeout_add(4000, lambda: (recorder.stop(), False)[1])
recorder.loop.run()
if recorder.exit_code != 0 or recorder.pipeline.get_by_name('cam_src') is not None:
    sys.exit(1)
PY
[[ -s "${T}/Drop.webm" ]] || fail "the recording after a camera failed is missing"

# The pictures: the 2nd second (no ring yet), just after the click (a ring at 300,200), the middle of the zoom (the squares of the
# test picture are twice as wide), and the circle of the camera at the top left, whose corner outside the circle is the picture
mkdir "${T}/frames"
gst-launch-1.0 -q filesrc location="${T}/How-to.webm" ! matroskademux ! vp8dec ! videoconvert ! videorate ! video/x-raw,framerate=10/1 \
    ! pngenc ! multifilesink location="${T}/frames/f%02d.png" >/dev/null 2>&1
python3 -I - "${T}/frames" <<'PY' || fail "the pictures of the recording"
import gi, glob, sys
gi.require_version('GdkPixbuf', '2.0')
from gi.repository import GdkPixbuf
files = sorted(glob.glob(sys.argv[1] + '/f*.png'))
bad = []
if len(files) < 30:
    bad.append(f'only {len(files)} pictures')
def load(i):
    p = GdkPixbuf.Pixbuf.new_from_file(files[i])
    return p, p.get_pixels(), p.get_rowstride(), p.get_n_channels()
def pixel(frame, x, y):
    p, data, stride, n = frame
    o = y * stride + x * n
    return data[o], data[o + 1], data[o + 2]
def changed(frame, base, cx, cy, reach):
    # how many pixels of a square differ much from the same pixels of a picture without the ring (the test picture is still)
    count = 0
    for y in range(cy - reach, cy + reach):
        for x in range(cx - reach, cx + reach):
            a, b = pixel(frame, x, y), pixel(base, x, y)
            if abs(a[0] - b[0]) + abs(a[1] - b[1]) + abs(a[2] - b[2]) > 150:
                count += 1
    return count
def widest(frame, y, x0=300, n=400):
    # the longest run of one colour along a row: a square of the test picture, however it is cut at the ends
    best = w = 0
    last = pixel(frame, x0, y)
    for x in range(x0, x0 + n):
        r, g, _ = pixel(frame, x, y)
        if abs(r - last[0]) + abs(g - last[1]) > 120:
            best, w, last = max(best, w), 0, (r, g, 0)
        w += 1
    return max(best, w)
if not bad:
    p, _, _, _ = load(0)
    if (p.get_width(), p.get_height()) != (1280, 720):
        bad.append(f'the pictures are {p.get_width()}x{p.get_height()}')
    # Where the click and the zoom fall in the pictures depends on how fast the computer is, so they are found, not counted to
    frames = [load(i) for i in range(len(files))]
    # the first pictures may be black while the pipeline starts
    START = 6
    before = frames[START]
    plain = widest(before, 600)
    zoomed_at = [i for i, f in enumerate(frames) if i > START and widest(f, 600) >= 2 * plain - 3]
    if not (7 <= plain <= 9):
        bad.append(f'the squares of the test picture are {plain} wide')
    if not zoomed_at:
        bad.append('the zoom never zoomed')
    else:
        # the zoom ends before the end, and what comes after it is the whole picture again
        if frames and widest(frames[-3], 600) > plain + 2:
            bad.append('the picture stays zoomed after zoom off')
    first = zoomed_at[0] if zoomed_at else len(frames)
    # a picture in the middle of the zoom's change differs everywhere: only those with little changed are of the ring
    rings = [n if n < 3000 else 0 for n in (changed(f, before, 300, 200, 70) for f in frames[START + 1:first])]
    if not rings or max(rings) < 80:
        bad.append(f'no ring at the click (zoom from {first}, strongest {max(rings, default=0)} of {len(frames)} pictures)')
    else:
        elsewhere = changed(frames[START + 1 + rings.index(max(rings))], before, 900, 500, 70)
        if elsewhere > max(20, max(rings) // 4):
            bad.append(f'something changed where nothing was clicked ({elsewhere} against {max(rings)} at the click)')
    # The camera: a corner of its square is outside the circle, so it shows the screen (red or green squares); its middle shows the test card
    frame = load(len(files) - 12)
    near = pixel(frame, 22, 22)
    if not ((near[0] > 200 and near[1] < 60) or (near[1] > 200 and near[0] < 60)):
        bad.append(f'the camera square is not cut to a circle: the corner is {near}')
    middle = [pixel(frame, x, 100) for x in range(30, 250, 8)]
    if len({m for m in middle}) < 4:
        bad.append('the camera shows nothing in its circle')
if bad:
    print('\n'.join(bad))
    sys.exit(1)
PY

# A second recording under the same name is a second file, and nothing is replaced
SAID="$(record)"
[[ "$(sed -n 3p <<<"${SAID}")" == "stopped ${T}/How-to (2).webm" ]] || fail "the second recording replaced or lost its name: ${SAID}"
[[ -s "${T}/How-to.webm" && -s "${T}/How-to (2).webm" ]] || fail "a recording is missing"
[[ "$(find "${T}" -name '*.part' | wc -l)" == 0 ]] || fail "a .part file is left"

# The end of its input finishes the file as stop does, and so does SIGTERM
{ sleep 3; } | timeout 30 python3 -I -W ignore "${HELPER}" --source test --test-size 640x360 --output "${T}/Ends" >"${T}/said" 2>&1
[[ "$(tail -n 1 "${T}/said")" == "stopped ${T}/Ends.webm" && -s "${T}/Ends.webm" ]] || fail "the end of its input did not finish the file"
mkfifo "${T}/input"
python3 -I -W ignore "${HELPER}" --source test --test-size 640x360 --output "${T}/Term" >"${T}/said2" 2>&1 <"${T}/input" &
PID=$!
exec 9>"${T}/input"
sleep 3
kill -TERM "${PID}"
wait "${PID}" || true
exec 9>&-
[[ "$(tail -n 1 "${T}/said2")" == "stopped ${T}/Term.webm" && -s "${T}/Term.webm" ]] || fail "SIGTERM did not finish the file"
# A shell that went away (its pipe closed) ends the recorder, which finishes the file first: it must not linger
( set +e; timeout 40 python3 -I -W ignore "${HELPER}" --source test --test-size 640x360 --output "${T}/Gone" 2>/dev/null < <(sleep 3) | head -n 2 >/dev/null
  echo "${PIPESTATUS[0]}" >"${T}/gone.rc" ) &
wait || true
[[ -s "${T}/Gone.webm" ]] || fail "a recorder whose reader went away did not finish its file"
[[ "$(cat "${T}/gone.rc")" != 124 ]] || fail "a recorder whose reader went away did not end"
echo "test-record: ok"
