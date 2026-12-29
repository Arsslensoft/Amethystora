// The date and the time at the pill's two ends (wings.js): the sums, free of GNOME Shell's imports, so that they run
// under node (test-pill-logic.mjs).

// The pointer rests this long on the pill before its ends slide out, and is this long off it before they go back, in
// milliseconds: passing over it opens nothing, and a slip off its edge closes nothing
export const OPEN_AFTER = 120;
export const CLOSE_AFTER = 260;

// GNOME's clock text with the date in it, and the same moment's time alone: {date, time}, each as the clock writes it. GNOME
// writes the colon and the space before a short hour one way in the first and another in the second. A date that cannot be
// told apart (a language that writes the two into each other) is null
export function splitClock(full, alone) {
    const plain = text => text.replaceAll('\u2236', ':').replaceAll('\u2007', ' ');
    const time = plain(alone).trim();
    const at = time ? plain(full).indexOf(time) : -1;
    if (at < 0)
        return {date: null, time: alone.trim()};
    const rest = `${full.slice(0, at)} ${full.slice(at + time.length)}`;
    return {
        date: rest.replace(/[\s\u200e\u200f]+/g, ' ').replace(/^[ ,·]+|[ ,·]+$/g, '') || null,
        time: full.slice(at, at + time.length),
    };
}

// How a wing's words look with its end `out` of `room` pixels out: how far they are still tucked under the middle (0 to 1),
// and how much they show (0 to 1). They show once there is a plate behind them, and stay put while the end overshoots
export function wordsAt(out, room) {
    const part = room > 0 ? out / room : 0;
    const hold = value => Math.min(Math.max(value, 0), 1);
    return {tucked: 1 - hold(part), shown: hold((part - 0.3) / 0.6)};
}

// Whether ends that go `left` and `right` pixels past a pill from x1 to x2 stay on the screen (from edge[0] to edge[1]) and
// `clear` pixels off everything else on the bar ([[x1, x2], ...])
export function fits([x1, x2], [left, right], others, edge, clear) {
    const [from, to] = [x1 - left - clear, x2 + right + clear];
    return from >= edge[0] && to <= edge[1] && others.every(([a, b]) => b <= from || a >= to);
}
