// Record a how-to (R9-06), the shell's side that needs no screen: the corners, the lines sent to the recorder and what it says back.
//   node build_files/shared/test-howto.mjs
const UI = '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules';
const {CORNERS, nextCorner, isCorner, clickLine, zoomLine, STOP_LINE, parseSaid, rectArgument, pressed, moved, POLL_MS, inside} = await import(`${UI}/screenshot/howtologic.js`);

const say = globalThis.print ?? console.log;
const failures = [];
let count = 0;
function same(what, got, want) {
    count++;
    if (JSON.stringify(got) !== JSON.stringify(want))
        failures.push(`${what}: expected ${JSON.stringify(want)}, got ${JSON.stringify(got)}`);
}

same('the cycle goes round', CORNERS.map((c, i) => nextCorner(c) === CORNERS[(i + 1) % CORNERS.length]), CORNERS.map(() => true));
same('after the last, off', nextCorner('top-right'), 'off');
same('a word that is not a corner starts again at off', nextCorner('middle'), 'off');
same('a corner', isCorner('top-left'), true);
same('not a corner', isCorner('middle'), false);

same('a click', clickLine(10.5, 200), 'click 10.5 200\n');
same('a click rounds to three places', clickLine(1.23456, 2), 'click 1.235 2\n');
same('a click left of the origin', clickLine(-5, 7), 'click -5 7\n');
same('a click that is not a number', clickLine(NaN, 1), null);
same('a click at infinity', clickLine(Infinity, 1), null);
same('a click too far', clickLine(1e6, 1), null);
same('zoom on', zoomLine('on', 3, 4), 'zoom on 3 4\n');
same('zoom move', zoomLine('move', 3, 4), 'zoom move 3 4\n');
same('zoom off', zoomLine('off'), 'zoom off\n');
same('zoom of another kind', zoomLine('in', 3, 4), null);
same('stop', STOP_LINE, 'stop\n');
for (const line of [clickLine(1, 2), zoomLine('on', 1, 2), zoomLine('off'), STOP_LINE])
    same(`a line is short and ends once: ${line.trim()}`, line.length <= 64 && line.endsWith('\n') && !line.slice(0, -1).includes('\n'), true);

same('ready', parseSaid('ready'), {kind: 'ready'});
same('started', parseSaid('started /home/a/Videos/Screencasts/How-to.webm'), {kind: 'started', path: '/home/a/Videos/Screencasts/How-to.webm'});
same('stopped with a path', parseSaid('stopped /home/a/V/How-to (2).webm'), {kind: 'stopped', path: '/home/a/V/How-to (2).webm'});
same('stopped with a part', parseSaid('stopped /home/a/V/x.webm.part'), {kind: 'stopped', path: '/home/a/V/x.webm.part'});
same('stopped alone', parseSaid('stopped'), {kind: 'stopped'});
same('no camera', parseSaid('camera unavailable'), {kind: 'camera'});
same('an error', parseSaid('error the recording failed'), {kind: 'error', words: 'the recording failed'});
for (const line of ['started relative.webm', 'started /a/b.mp4', 'started /a/../b.webm', 'started /a/b\u0007.webm', 'error', 'error ' + 'x'.repeat(100),
                    'error rm -rf /;', 'started', 'ready now', '', 'x'.repeat(5000), 'stopped /a/b.webm\n', null, 42])
    same(`refused ${String(line).slice(0, 24)}`, parseSaid(line), null);

same('a rectangle', rectArgument(0, 0, 1920, 1080), '0,0,1920,1080');
same('a rectangle rounds', rectArgument(0.4, 10.6, 100.2, 99.9), '0,11,100,100');
same('a thin rectangle', rectArgument(0, 0, 5, 100), null);
same('not a number', rectArgument(NaN, 0, 100, 100), null);

same('a press', [pressed(false, true), pressed(true, true), pressed(true, false), pressed(false, false)], [true, false, false, false]);
same('a look is often enough for a click and cheap', POLL_MS >= 16 && POLL_MS <= 60, true);
same('moved from nowhere', moved(null, 5, 5), true);
same('moved less than a pixel', moved([5, 5], 5.4, 5.4), false);
same('moved a pixel', moved([5, 5], 6, 5), true);
same('an error with the disk', parseSaid('error disk full'), {kind: 'error', words: 'disk full'});

same('a click inside the area', inside([100, 100, 200, 100], 150, 150), true);
same('on its first pixel', inside([100, 100, 200, 100], 100, 100), true);
same('on its far edge (not in it)', [inside([100, 100, 200, 100], 300, 150), inside([100, 100, 200, 100], 150, 200)], [false, false]);
same('on the other screen', inside([100, 100, 200, 100], -500, 150), false);
same('no area', inside(null, 1, 1), false);

if (failures.length > 0)
    throw new Error(`${failures.length} of ${count} checks failed:\n${failures.join('\n')}`);
say(`test-howto: ${count} checks passed`);
