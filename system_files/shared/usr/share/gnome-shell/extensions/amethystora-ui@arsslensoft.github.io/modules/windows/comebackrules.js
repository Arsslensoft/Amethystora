// Come back to this (R8-03), what needs no screen: when "in an hour", "tonight" and "tomorrow morning" are, the evening's
// and the morning's times being Later's own (the pill's later-times, as pill/later.js reads them). Kept free of GNOME
// Shell's imports, so that build_files/shared/test-r8-apps.mjs runs the same code under node.

const HOUR = 3600 * 1000;
const TIME = /^([01][0-9]|2[0-3]):[0-5][0-9]$/;
// Later's own defaults, for a time that is missing or not a time
export const EVENING = '18:00';
export const MORNING = '09:00';
// The furthest a reminder can be (s): tomorrow morning from just after midnight, with room for a change of the clock
export const LATEST_S = 36 * 3600;
// The longest the one timeout waits (s), so that a change of the clock is seen
export const QUARTER_S = 900;

// "HH:MM" on the day of `now`, `days` on, as ms since the epoch
function at(now, time, days = 0) {
    const [h, m] = time.split(':').map(Number);
    const date = new Date(now);
    date.setDate(date.getDate() + days);
    date.setHours(h, m, 0, 0);
    return date.getTime();
}

// The evening's and the morning's times, each its default when it is not a time
export function cleanTimes(list) {
    return {
        evening: TIME.test(list?.evening ?? '') ? list.evening : EVENING,
        morning: TIME.test(list?.morning ?? '') ? list.morning : MORNING,
    };
}

// When a choice comes due (ms since the epoch), or null: 'hour', 'evening' (null once the evening's time has passed)
// or 'morning' (that same morning before its time, at one at night)
export function dueAt(kind, now, times) {
    const {evening, morning} = cleanTimes(times);
    switch (kind) {
    case 'hour':
        return now + HOUR;
    case 'evening':
        return now < at(now, evening) ? at(now, evening) : null;
    case 'morning':
        return at(now, morning, now < at(now, morning) ? 0 : 1);
    default:
        return null;
    }
}

// The choices the window menu offers now, in order
export function choices(now, times) {
    return ['hour', 'evening', 'morning'].filter(kind => dueAt(kind, now, times) !== null);
}

// What is kept across a restart (~/.local/state/amethystora/comeback.json): at most this many, each an app's id and a time
export const SAVED_MAX = 20;
const APP_ID = /^[A-Za-z0-9][A-Za-z0-9._-]{0,254}\.desktop$/;

// The file's reminders, as [{app, at}]: those of a desktop id and a time no further back than LATEST_S (an older one is
// dropped, not shown) nor further on than it, the soonest first, at most SAVED_MAX. Anything else in it is left out.
export function readSaved(text, now) {
    let data = null;
    try {
        data = JSON.parse(text);
    } catch {
        return [];
    }
    if (data?.version !== 1 || !Array.isArray(data.items))
        return [];
    const span = LATEST_S * 1000;
    return data.items
        .filter(item => typeof item?.app === 'string' && APP_ID.test(item.app) && Number.isFinite(item.at) &&
            item.at >= now - span && item.at <= now + span)
        .map(item => ({app: item.app, at: item.at}))
        .sort((a, b) => a.at - b.at)
        .slice(0, SAVED_MAX);
}

// The file's text for what waits: an app's id and a time each, nothing else
export function savedText(items) {
    const kept = items.filter(item => typeof item.app === 'string' && APP_ID.test(item.app))
        .map(item => ({app: item.app, at: item.at}))
        .sort((a, b) => a.at - b.at)
        .slice(0, SAVED_MAX);
    return JSON.stringify({version: 1, items: kept});
}
