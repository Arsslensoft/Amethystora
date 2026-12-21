// Nothing unsaved at shutdown (R8-21), the part that needs no GNOME, so that build_files/shared/test-unsaved.mjs runs the
// same code under node: which inhibitors of the session are the sheet's business, what is made of the words an app gave
// as its reason (they come from another process: nothing in them is trusted for its length or its characters), how
// many apps and windows are drawn, and which window "Show" goes to next. Nothing here is written or kept anywhere.

// gnome-session's inhibitor flags: the one that stops a logout, a shutdown and a restart
export const INHIBIT_LOGOUT = 1;
// At most this many inhibitors are read, apps drawn, windows drawn for an app, and characters of a reason
export const MOST_INHIBITORS = 32;
export const MOST_APPS = 4;
export const MOST_WINDOWS = 4;
export const MOST_REASON = 120;

// An inhibitor is the session manager's own object at a numbered path; nothing else is ever called
const PATH = /^\/org\/gnome\/SessionManager\/Inhibitor[0-9]{1,10}$/;
const HALF_PAIR = /[\ud800-\udbff](?![\udc00-\udfff])|(?<![\ud800-\udbff])[\udc00-\udfff]/g;
const HAS_CONTROL = /[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/gu;

export function validPath(path) {
    return typeof path === 'string' && path.length <= 64 && PATH.test(path);
}

// An app's own words as one plain line: no control or direction characters, runs of space made one, cut at MOST_REASON
export function cleanReason(text) {
    if (typeof text !== 'string')
        return '';
    // Cut first: a text of a megabyte is never walked. A half of a surrogate pair left by the cut, or sent as one, is a space
    const line = text.slice(0, MOST_REASON * 4).replace(HALF_PAIR, ' ').replace(HAS_CONTROL, ' ').replace(/\s+/g, ' ').trim();
    // At most MOST_REASON characters, by code point, so that no pair is cut in two
    const points = Array.from(line);
    return points.length > MOST_REASON ? `${points.slice(0, MOST_REASON - 1).join('')}…` : line;
}

// The desktop file id GNOME looks the app up by: the id the inhibitor gave, with `.desktop`; '' when it is not an id
export function desktopId(appId) {
    if (typeof appId !== 'string' || appId.length === 0 || appId.length > 255 || /[\s/\\\p{Cc}]/u.test(appId))
        return '';
    return appId.endsWith('.desktop') ? appId : `${appId}.desktop`;
}

// What the sheet draws, from what the session manager said: [{path, appId, flags, reason}]. Only inhibitors of a logout, one
// entry for each app (the first reason it gave, and how many it holds), the first MOST_APPS apps in the order the manager
// listed them; `more` is how many apps are left out. The caller keeps those it can find an app and a window for.
export function holders(inhibitors) {
    const byApp = new Map();
    for (const inhibitor of inhibitors.slice(0, MOST_INHIBITORS)) {
        if (!inhibitor || typeof inhibitor.flags !== 'number' || (inhibitor.flags & INHIBIT_LOGOUT) === 0)
            continue;
        const id = desktopId(inhibitor.appId);
        if (!id)
            continue;
        const held = byApp.get(id);
        if (held)
            held.count++;
        else
            byApp.set(id, {id, reason: cleanReason(inhibitor.reason), count: 1});
    }
    const apps = [...byApp.values()];
    return {apps: apps.slice(0, MOST_APPS), more: Math.max(0, apps.length - MOST_APPS)};
}

// Which window Show goes to for an app: `seqs` are its windows' stable sequence numbers, the most recently used first; `last`
// the one shown the time before (or undefined). The first time it is the most recent; then each press the next one, round.
export function nextWindow(seqs, last) {
    if (seqs.length === 0)
        return -1;
    const at = last === undefined ? -1 : seqs.indexOf(last);
    return (at + 1) % seqs.length;
}

// The size a window's picture is drawn at in a box, its proportions kept; never bigger than it is
export function fit(width, height, boxWidth, boxHeight) {
    if (!(width > 0) || !(height > 0))
        return {scale: 1, width: 0, height: 0};
    const scale = Math.min(boxWidth / width, boxHeight / height, 1);
    return {scale, width: width * scale, height: height * scale};
}
