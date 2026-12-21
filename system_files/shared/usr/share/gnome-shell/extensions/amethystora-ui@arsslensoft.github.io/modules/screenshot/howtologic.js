// Record a how-to (R9-06): the sums of the shell's side that need no GNOME, so that a suite can run them: the lines sent to the
// recorder (amethystora-record) and what it says back. Nothing here touches a file, a process or the screen.

// The corners the camera's circle may take, in the order the button goes through them; 'off' is no camera
export const CORNERS = ['off', 'bottom-right', 'bottom-left', 'top-left', 'top-right'];
// A zoom that nobody turns off ends by itself after this long
export const ZOOM_MAX_MS = 20000;
// While a how-to records, the pointer is looked at this often (one timer, for the clicks and for the zoom's follow): a button
// pressed is a click, and while zoomed the pointer's place goes on. Mutter takes the pointer's events over an app's own window
// before a stage handler sees them, so the clicks cannot be heard: they are looked at.
export const POLL_MS = 33;
// What the recorder says is read as lines at most this long
export const MAX_SAID = 4200;

// The corner after another: the button's cycle. A word that is not a corner starts again at off.
export function nextCorner(corner) {
    const at = CORNERS.indexOf(corner);
    return CORNERS[(at + 1) % CORNERS.length];
}

// Whether a word is a corner the settings may hold
export function isCorner(word) {
    return CORNERS.includes(word);
}

// A number as the recorder's lines take it: whole or with up to three decimals, at most six digits before the point, so that
// nothing but a place can be said
function number(n) {
    if (!Number.isFinite(n) || Math.abs(n) >= 1e6)
        return null;
    const text = (Math.round(n * 1000) / 1000).toString();
    return /^-?[0-9]{1,6}(\.[0-9]{1,3})?$/.test(text) ? text : null;
}

// The lines for the recorder, each ending in a line break, or null for a place that is not a number
export function clickLine(x, y) {
    const [a, b] = [number(x), number(y)];
    return a === null || b === null ? null : `click ${a} ${b}\n`;
}

export function zoomLine(kind, x = 0, y = 0) {
    if (kind === 'off')
        return 'zoom off\n';
    if (kind !== 'on' && kind !== 'move')
        return null;
    const [a, b] = [number(x), number(y)];
    return a === null || b === null ? null : `zoom ${kind} ${a} ${b}\n`;
}

export const STOP_LINE = 'stop\n';

// What the recorder says, as {kind, path?}: ready, started PATH, stopped [PATH], camera unavailable, error WORDS. A path is
// absolute, ends in .webm (or .webm.part when the name could not be taken), has no control character and is not long.
// Anything else is null.
export function parseSaid(line) {
    if (typeof line !== 'string' || line.length > MAX_SAID)
        return null;
    if (line === 'ready' || line === 'camera unavailable' || line === 'stopped')
        return {kind: line === 'camera unavailable' ? 'camera' : line};
    const found = /^(started|stopped) (\/.+)$/.exec(line);
    if (found) {
        const path = found[2];
        if (/[\u0000-\u001f\u007f]/u.test(path) || !/\.webm(\.part)?$/.test(path) || path.split('/').includes('..'))
            return null;
        return {kind: found[1], path};
    }
    if (/^error [a-z ]{1,80}$/.test(line))
        return {kind: 'error', words: line.slice(6)};
    return null;
}

// The rectangle the recorder is told: whole numbers, positive sides
export function rectArgument(x, y, w, h) {
    const parts = [x, y, w, h].map(n => Math.round(n));
    if (parts.some(n => !Number.isFinite(n)) || parts[2] < 16 || parts[3] < 16)
        return null;
    return parts.join(',');
}

// A button went down since the last look: it was up and is down. The look is only of whether a button is down, never of which
// key is: the caller masks the keyboard's bits out.
export function pressed(wasDown, isDown) {
    return isDown && !wasDown;
}

// Whether the pointer is somewhere else than where it was last sent (a whole pixel), or nowhere was sent yet
export function moved(last, x, y) {
    return !last || Math.abs(last[0] - x) >= 1 || Math.abs(last[1] - y) >= 1;
}

// Whether a place is inside the recorded area [x, y, width, height]: a click elsewhere (the other screen, GNOME's stop button in the top
// bar) is not in the recording and makes no ring on its edge
export function inside(rect, x, y) {
    return Array.isArray(rect) && x >= rect[0] && y >= rect[1] && x < rect[0] + rect[2] && y < rect[1] + rect[3];
}
