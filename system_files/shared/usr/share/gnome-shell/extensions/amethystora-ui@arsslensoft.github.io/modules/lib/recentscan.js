// What GTK's list of recent files (recently-used.xbel) needs to be read safely on the shell's main thread, free of every GNOME
// import so that build_files/shared/test-recentlist.mjs runs the same code under node: the limits, the bytes of a stream
// never more than a limit, a scan for bookmark tags that costs time in proportion to the text and never its square, and the
// decoding of the XML entities in an attribute. The list is a file any process of the account (and a Flatpak app, for its
// own copy) can write, so nothing here trusts its size, its shape or its text. lib/recentlist.js reads the file with Gio;
// tools/openwith.js (R8-13) and pill/saved.js (R8-15) both use the two.

// The list is read on the shell's main thread: a file over this many bytes is not read at all (GTK keeps its list far smaller)
export const MAX_BYTES = 4 * 1024 * 1024;
// A tag longer than this is not one of GTK's
export const MAX_TAG = 8192;

// The bytes a stream gives, never more than a limit: next() answers with the next chunk (a Uint8Array) or null at the end;
// the answer is the bytes joined, or null as soon as they pass the limit (what is read stops there: a file that grows, or
// one with no end, is never loaded whole)
export async function readLimited(next, limit = MAX_BYTES) {
    const chunks = [];
    let total = 0;
    for (;;) {
        const chunk = await next();
        if (chunk === null)
            break;
        total += chunk.length;
        if (total > limit)
            return null;
        chunks.push(chunk);
    }
    const bytes = new Uint8Array(total);
    let at = 0;
    for (const chunk of chunks) {
        bytes.set(chunk, at);
        at += chunk.length;
    }
    return bytes;
}

// The next `<bookmark ` tag of a text from an index: {start, end, attributes} (end: where its `>` is, attributes: the text
// between), or null when there is none. One indexOf for the tag and one for its end, no pattern that backtracks: with no `>`
// left no later tag can close either, so the scan stops there and never starts over from the next character.
// `<bookmark:application` and `<bookmark:applications` begin the same way: only `<bookmark` and a space opens a bookmark.
export function nextBookmark(text, from = 0) {
    let at = from;
    for (;;) {
        const start = text.indexOf('<bookmark', at);
        if (start < 0)
            return null;
        if (!/\s/.test(text[start + 9] ?? '')) {
            at = start + 9;
            continue;
        }
        const end = text.indexOf('>', start);
        if (end < 0)
            return null;
        return {start, end, attributes: text.slice(start + 9, end)};
    }
}

// The value of an attribute in a tag's text, its XML entities decoded; '' when it has none, or the tag is not one of GTK's
// (longer than MAX_TAG)
export function attributeOf(attributes, name) {
    if (attributes.length > MAX_TAG)
        return '';
    let pattern = PATTERNS.get(name);
    if (!pattern) {
        pattern = new RegExp(`(?:^|\\s)${name}="([^"]*)"`);
        PATTERNS.set(name, pattern);
    }
    const match = pattern.exec(attributes);
    return match ? unescapeXml(match[1]) : '';
}

// One pattern a name, made once (a list has thousands of tags)
const PATTERNS = new Map();

const NAMED = {amp: '&', apos: "'", quot: '"', lt: '<', gt: '>'};

// The five named entities and the numeric ones (&#38; &#x26;), in one pass, so that `&amp;amp;` becomes `&amp;` and no more
export function unescapeXml(text) {
    return text.replace(/&(amp|apos|quot|lt|gt|#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6});/g, (whole, name) => {
        if (name[0] !== '#')
            return NAMED[name];
        const code = name[1] === 'x' || name[1] === 'X' ? parseInt(name.slice(2), 16) : parseInt(name.slice(1), 10);
        return code > 0 && code <= 0x10ffff && !(code >= 0xd800 && code <= 0xdfff) ? String.fromCodePoint(code) : whole;
    });
}
