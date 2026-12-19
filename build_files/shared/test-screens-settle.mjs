// The dock and the glass are made again once the screens have settled, and only if they really changed (Amethystora
// UI's modules/settle.js): Mutter sends monitors-changed several times for one change, often with the screens as they
// were, and making the glass's pictures again on each of them ran the GPU out of memory. Run by 20-tests.sh:
//   node test-screens-settle.mjs [EXTENSION_DIR]
import assert from 'node:assert/strict';
import path from 'node:path';
import {pathToFileURL} from 'node:url';

const dir = process.argv[2] ?? '/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io';
const {ScreensSettle, SCREENS_SETTLE, screensKey} =
    await import(pathToFileURL(path.join(dir, 'modules/settle.js')).href);

// A clock of its own: timeouts run when the test moves time on
function fakeTimers() {
    let now = 0, next = 1;
    const due = new Map();
    return {
        add(ms, fn) {
            const id = next++;
            due.set(id, {at: now + ms, fn});
            return id;
        },
        remove(id) {
            assert.ok(due.delete(id), `a timeout that is not waiting was removed (${id})`);
        },
        tick(ms) {
            now += ms;
            for (const [id, {at, fn}] of [...due].sort((a, b) => a[1].at - b[1].at)) {
                if (at <= now && due.delete(id))
                    fn();
            }
        },
        get waiting() {
            return due.size;
        },
    };
}

const screen = (x, y, width, height, scale = 1) => ({x, y, width, height, geometry_scale: scale});
const laptop = screen(0, 0, 1920, 1200);
const external = screen(1920, 0, 2560, 1440);

// What an owner (the dock, the glass) sees
function owner(start, {stale = () => false} = {}) {
    const timers = fakeTimers();
    const state = {monitors: start, primary: 0, rebuilds: 0};
    const settle = new ScreensSettle({
        timers,
        key: () => screensKey(state.monitors, state.primary),
        rebuild: () => {
            state.rebuilds++;
            settle.cancel();
            settle.built();
        },
        stale,
    });
    settle.built();
    return {timers, state, settle};
}

// The key: position, size, scale, and the main screen when given
assert.equal(screensKey([laptop, external]), '0,0,1920x1200@1 1920,0,2560x1440@1');
assert.equal(screensKey([laptop], 0), '0 0,0,1920x1200@1');
assert.notEqual(screensKey([laptop], 0), screensKey([laptop], 1));
assert.notEqual(screensKey([laptop]), screensKey([screen(0, 0, 1920, 1200, 2)]));
assert.equal(SCREENS_SETTLE, 400);

// Five monitors-changed within 50 ms with the screens as they were: nothing is made again, and nothing is left waiting
{
    const {timers, state, settle} = owner([laptop, external]);
    for (let i = 0; i < 5; i++) {
        assert.equal(settle.changed(), false, 'the screens are the same: nothing to let go of');
        timers.tick(10);
    }
    assert.ok(settle.pending);
    timers.tick(SCREENS_SETTLE);
    assert.equal(state.rebuilds, 0);
    assert.equal(settle.pending, false);
    assert.equal(timers.waiting, 0);
}

// A screen unplugged: said at once, made again once, after the screens have stayed as they are for the whole wait
{
    const {timers, state, settle} = owner([laptop, external]);
    state.monitors = [laptop];
    assert.equal(settle.changed(), true, 'a screen is gone: what belongs to it goes at once');
    timers.tick(SCREENS_SETTLE - 100);
    // Mutter says it again: the wait starts over
    assert.equal(settle.changed(), true);
    timers.tick(SCREENS_SETTLE - 100);
    assert.equal(state.rebuilds, 0, 'not before the screens have settled');
    timers.tick(100);
    assert.equal(state.rebuilds, 1);
    // And no more for further signals that change nothing
    settle.changed();
    timers.tick(SCREENS_SETTLE);
    assert.equal(state.rebuilds, 1);
}

// A change that goes back before the screens settle (a cable reseated): nothing is made again
{
    const {timers, state, settle} = owner([laptop, external]);
    state.monitors = [laptop];
    settle.changed();
    timers.tick(50);
    state.monitors = [laptop, external];
    settle.changed();
    timers.tick(SCREENS_SETTLE);
    assert.equal(state.rebuilds, 0);
}

// Another main screen is a change for the dock
{
    const {timers, state, settle} = owner([laptop, external]);
    state.primary = 1;
    assert.equal(settle.changed(), true);
    timers.tick(SCREENS_SETTLE);
    assert.equal(state.rebuilds, 1);
}

// A new scale (the glass): made again once they have settled, even with the same screens
{
    const {timers, state, settle} = owner([laptop]);
    settle.changed({force: true});
    settle.changed();
    timers.tick(SCREENS_SETTLE);
    assert.equal(state.rebuilds, 1);
    // The force is used up
    settle.changed();
    timers.tick(SCREENS_SETTLE);
    assert.equal(state.rebuilds, 1);
}

// A picture the GPU refused (the glass): made again on the next settled change, even with the same screens
{
    let refused = true;
    const {timers, state, settle} = owner([laptop], {stale: () => refused});
    settle.changed();
    timers.tick(SCREENS_SETTLE);
    assert.equal(state.rebuilds, 1);
    refused = false;
    settle.changed();
    timers.tick(SCREENS_SETTLE);
    assert.equal(state.rebuilds, 1);
}

// Turned off with a rebuild waiting: nothing runs after, and a pending force does not outlive it
{
    const {timers, state, settle} = owner([laptop, external]);
    state.monitors = [laptop];
    settle.changed({force: true});
    settle.cancel();
    assert.equal(settle.pending, false);
    assert.equal(timers.waiting, 0);
    timers.tick(SCREENS_SETTLE * 2);
    assert.equal(state.rebuilds, 0);
}

// Made again for another reason while a wait runs (a setting): the wait is dropped
{
    const {timers, state, settle} = owner([laptop, external]);
    state.monitors = [laptop];
    settle.changed();
    state.rebuilds++;
    settle.cancel();
    settle.built();
    timers.tick(SCREENS_SETTLE);
    assert.equal(state.rebuilds, 1);
}

// Built with no screen at all: the screens coming back as they were are still a change
{
    const {timers, state, settle} = owner([]);
    state.monitors = [laptop];
    assert.equal(settle.changed(), true);
    timers.tick(SCREENS_SETTLE);
    assert.equal(state.rebuilds, 1);
}

console.log('test-screens-settle: ok');
