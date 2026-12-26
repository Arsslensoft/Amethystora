// The sums of rounds 8 and 9's notification ideas, which need no screen and no GNOME: what Just dismissed keeps (R8-23),
// the week a dismissal counts in (R8-14), whether a button is a reply (R9-12), and which recent-files bookmarks are a new
// save and how its folder is named (R8-15). No gi import, so that build_files/shared/test-notify-logic.mjs runs them
// under node.

import {attributeOf, nextBookmark, unescapeXml} from '../lib/recentscan.js';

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

// The types of the weeks before WEEK that may still be in the tally (the sixty before it, more than a year), to forget: a long
// holiday or the key turned off for a while leaves none behind
export function oldWeekTypes(week, count = 60) {
    return Array.from({length: count}, (_, i) => weekType(week - 1 - i));
}

// R9-12: a notification's own button that replies, by its label in the app's words or ours
// (not Answer: on a call it takes the call, which is not a reply)
const REPLY_WORDS = ['reply', 'respond'];
// A longer label, as the app sent it, is no reply button's
const LABEL_MOST = 200;

export function isReply(label, ours = []) {
    if (typeof label !== 'string' || label.length > LABEL_MOST)
        return false;
    const word = label.trim().toLocaleLowerCase().replace(/[.…:!]+$/u, '');
    if (!word)
        return false;
    return [...REPLY_WORDS, ...ours.map(w => w.toLocaleLowerCase())].some(w => word === w || word.startsWith(`${w} `));
}

// R8-15: the bookmarks of a recent-files list (XBEL, as GLib's GBookmarkFile writes it): [{href, added}], added in ms. The scan is
// lib/recentscan.js's, linear in the text however the list is made; an address comes with its XML entities decoded (a name with
// & or ' is written &amp; and &apos;)
export function bookmarksOf(text) {
    const found = [];
    if (typeof text !== 'string')
        return found;
    let at = 0;
    for (;;) {
        const tag = nextBookmark(text, at);
        if (!tag)
            break;
        at = tag.end + 1;
        const href = attributeOf(tag.attributes, 'href');
        const added = Date.parse(attributeOf(tag.attributes, 'added'));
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

// R9-12: the notification mode. The list the card walks: the urgent first, then the newest (GNOME's own order), each
// {critical, at} with at in ms (0 when it names no time); the indexes of the input in that order. Two with the same
// time (GNOME lists sources as they came) go the later one first.
export function ordered(items) {
    return items.map((item, index) => ({index, critical: item.critical ? 1 : 0, at: item.at || 0}))
        .sort((a, b) => (b.critical - a.critical) || (b.at - a.at) || (b.index - a.index))
        .map(entry => entry.index);
}

// The place after a step of DELTA (up is -1) among COUNT, kept inside the list
export function stepIndex(index, count, delta) {
    return Math.max(0, Math.min(count - 1, index + delta));
}

// The place that follows when the one at INDEX goes from COUNT: the next one takes it, the last one steps back
export function afterRemove(index, count) {
    return Math.max(0, Math.min(index, count - 2));
}

// What a key does in the notification mode: by its name (Clutter.keyval_name), whether Shift is held, and its hardware
// code (the key that is R on a US keyboard is 27 on every layout, so R still replies on a layout where it makes another letter)
export const R_KEY = 27;

export function modeAction(name, shift, code = 0) {
    switch (name) {
    case 'Return':
    case 'KP_Enter':
    case 'ISO_Enter':
        return 'open';
    case 'Delete':
    case 'KP_Delete':
        return shift ? 'dismiss-all' : 'dismiss';
    case 'Up':
    case 'KP_Up':
        return 'previous';
    case 'Down':
    case 'KP_Down':
        return 'next';
    case 'Escape':
        return 'leave';
    case 'r':
    case 'R':
        return 'reply';
    default:
        // By its place only where the key makes no Latin letter of its own: on Dvorak or Colemak that key is another letter
        return code === R_KEY && !/^[A-Za-z]$/.test(name) ? 'reply' : null;
    }
}

// The index of a notification's own reply button among its buttons' labels, or -1
export function replyIndex(labels, ours = []) {
    return labels.findIndex(label => isReply(label, ours));
}

// A body sent with markup, as words when the markup cannot be parsed (GNOME allows <a href=...>, which Pango's markup does not):
// the tags taken off in one pass over the text with indexOf, and the entities decoded
export function stripTags(text) {
    let out = '';
    let at = 0;
    for (;;) {
        const open = text.indexOf('<', at);
        if (open < 0)
            break;
        out += text.slice(at, open);
        const close = text.indexOf('>', open);
        // A `<` with no `>` after it is a letter of the text
        if (close < 0) {
            at = open;
            break;
        }
        at = close + 1;
    }
    return unescapeXml(out + text.slice(at));
}
