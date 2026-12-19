// The sums of rounds 8 and 9's notification ideas, which need no screen and no GNOME: what Just dismissed keeps (R8-23),
// the week a dismissal counts in (R8-14), whether a button is a reply (R9-12), and which recent-files bookmarks are a new
// save and how its folder is named (R8-15). No gi import, so that build_files/shared/test-notify-logic.mjs runs them
// under node.

// R8-23: the last few a person dismissed, each for ten minutes
export const KEEP = 5;
export const KEEP_MS = 10 * 60 * 1000;

// The list with ENTRY first ({at, ...}), the ones gone by NOW dropped, at most KEEP
export function kept(list, entry, now) {
    return [entry, ...pruned(list, now)].slice(0, KEEP);
}

export function pruned(list, now) {
    return list.filter(e => now - e.at < KEEP_MS && e.at <= now + 60 * 1000);
}

// Whole minutes left, at least 1 while it is kept
export function minutesLeft(entry, now) {
    return Math.max(1, Math.ceil((entry.at + KEEP_MS - now) / 60000));
}

// When the next one goes (ms since the epoch), or null with nothing kept
export function nextGone(list) {
    return list.length > 0 ? Math.min(...list.map(e => e.at + KEEP_MS)) : null;
}

// R8-14: twenty dismissals unopened in one week asks once
export const ASK_AT = 20;

// The week a local date falls in, counted from the week of 1 January 1970, weeks starting on Monday
export function weekOf(date) {
    const day = Math.floor(Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()) / 86400000);
    // 1 January 1970 was a Thursday: three days on from that week's Monday
    return Math.floor((day + 3) / 7);
}

// The tally's type for a week's count
export function weekType(week) {
    return `unopened-${week}`;
}

// The types of the weeks before WEEK that may still be in the tally (the eight before it), to forget
export function oldWeekTypes(week) {
    return Array.from({length: 8}, (_, i) => weekType(week - 1 - i));
}

// R9-12: a notification's own button that replies, by its label in the app's words or ours
const REPLY_WORDS = ['reply', 'answer', 'respond'];

export function isReply(label, ours = []) {
    if (typeof label !== 'string')
        return false;
    const word = label.trim().toLocaleLowerCase().replace(/[.…:!]+$/u, '');
    if (!word)
        return false;
    return [...REPLY_WORDS, ...ours.map(w => w.toLocaleLowerCase())].some(w => word === w || word.startsWith(`${w} `));
}

// R8-15: the bookmarks of a recent-files list (XBEL, as GLib's GBookmarkFile writes it): [{href, added}], added in ms
export function bookmarksOf(text) {
    const found = [];
    if (typeof text !== 'string')
        return found;
    const tag = /<bookmark\s([^>]*)>/g;
    let match;
    while ((match = tag.exec(text)) !== null) {
        const attrs = match[1];
        const href = /\bhref="([^"]*)"/.exec(attrs)?.[1];
        const added = Date.parse(/\badded="([^"]*)"/.exec(attrs)?.[1] ?? '');
        if (href && Number.isFinite(added))
            found.push({href, added});
    }
    return found;
}

// The newest `added` of a list (0 for none): what is kept between two reads, never a name
export function newestAdded(bookmarks) {
    return bookmarks.reduce((newest, b) => Math.max(newest, b.added), 0);
}

// The bookmarks added after SINCE and no longer than WITHIN ms before NOW, newest first
export function addedSince(bookmarks, since, now, within = 120 * 1000) {
    return bookmarks.filter(b => b.added > since && now - b.added <= within && b.added <= now + 60 * 1000)
        .sort((a, b) => b.added - a.added);
}

// The local path of a bookmark's address, when it is a file in HOME outside any hidden folder; null otherwise
export function savedPath(href, home) {
    if (typeof href !== 'string' || !href.startsWith('file:///') || typeof home !== 'string' || !home.startsWith('/'))
        return null;
    let path;
    try {
        path = decodeURIComponent(href.slice('file://'.length));
    } catch {
        return null;
    }
    const base = home.replace(/\/+$/, '');
    if (!path.startsWith(`${base}/`) || path.includes('\0'))
        return null;
    const parts = path.slice(base.length + 1).split('/');
    if (parts.length === 0 || parts.some(p => p === '' || p.startsWith('.')))
        return null;
    return path;
}

// What the folder of PATH is called in the pill: Home for the home itself, else its own name (an XDG folder's name is
// already the person's language)
export function folderOf(path, home, homeName) {
    const dir = path.slice(0, path.lastIndexOf('/'));
    if (dir === home.replace(/\/+$/, ''))
        return homeName;
    return dir.slice(dir.lastIndexOf('/') + 1);
}

export function nameOf(path) {
    return path.slice(path.lastIndexOf('/') + 1);
}

// R8-14: GNOME's own folder name for an app's notification settings (messageTray.js NotificationApplicationPolicy:
// lowercase letters, digits and dashes, no two dashes in succession), and the path of its settings
export function canonicalId(id) {
    return id.toLowerCase().replace(/[^a-z0-9-]/g, '-').replace(/--+/g, '-');
}

export function appSettingsPath(id) {
    return `/org/gnome/desktop/notifications/application/${canonicalId(id)}/`;
}
