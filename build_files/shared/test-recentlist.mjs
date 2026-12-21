// The shared reading of GTK's list of recent files (modules/lib/recentscan.js, which tools/openwith.js and pill/saved.js both use):
// what needs no GNOME and runs under node: a scan that costs time in proportion to the text, the XML entities of an
// attribute, and a stream that is never taken in past its limit, however it behaves. The Gio side (lib/recentlist.js: a link to
// a device, a pipe and a huge file are refused before they are read) is test-recentlist-gio.mjs, which runs under gjs.
//   node build_files/shared/test-recentlist.mjs
// A failure throws, which makes node exit with an error.

const UI = '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules';
const {MAX_BYTES, MAX_TAG, attributeOf, nextBookmark, readLimited, unescapeXml} = await import(`${UI}/lib/recentscan.js`);

const say = globalThis.print ?? console.log;
const failures = [];
let count = 0;
function same(what, got, want) {
    count++;
    if (JSON.stringify(got) !== JSON.stringify(want))
        failures.push(`${what}: expected ${JSON.stringify(want)}, got ${JSON.stringify(got)}`);
}
// A scan that must not take time in proportion to the square of the text: how long it takes is counted, not guessed at.
// A builder busy with other work can hold one run up; such a scan over its time is run twice more and the quickest
// counts, which a scan as slow as the square of a megabyte never is
function quick(what, run, ms = 200) {
    let result;
    let took = Infinity;
    for (let round = 0; round < 3 && took > ms; round++) {
        const began = Date.now();
        result = run();
        took = Math.min(took, Date.now() - began);
    }
    count++;
    if (took > ms)
        failures.push(`${what}: ${took} ms (over ${ms})`);
    return result;
}

// --- the scan --------------------------------------------------------------------------------------------------------------
const sample = '<xbel>\n<bookmark href="a" added="b">x</bookmark>';
same('the tag, its end and its words', nextBookmark(sample, 0), {start: 7, end: sample.indexOf('>', 7), attributes: ' href="a" added="b"'});
same('the next one from an index', nextBookmark('<bookmark a="1"><bookmark b="2">', 5)?.attributes, ' b="2"');
same('<bookmark:application is not a bookmark', nextBookmark('<bookmark:application name="x"> <bookmark:applications>', 0), null);
same('a tag with no end is the last: nothing after it is looked for', nextBookmark('<bookmark a="1" <bookmark b="2">', 0), {start: 0, end: 31, attributes: ' a="1" <bookmark b="2"'});
same('no bookmark, no end', [nextBookmark('', 0), nextBookmark('<bookmark ', 0), nextBookmark('<bookmark', 0)], [null, null, null]);

// The time of a scan over text made to cost: a megabyte each, and the whole of it walked
function walk(text) {
    let at = 0;
    let n = 0;
    for (;;) {
        const tag = nextBookmark(text, at);
        if (!tag)
            return n;
        n++;
        at = tag.end + 1;
    }
}
same('tags never closed', quick('tags never closed', () => walk('<bookmark '.repeat(100000))), 0);
same('one open quote after another', quick('quotes', () => walk('<bookmark href="'.repeat(70000))), 0);
same('a tag a megabyte long', quick('long tag', () => walk(`<bookmark href="${'x'.repeat(1 << 20)}`)), 0);
same('one tag with its end a megabyte on', quick('far end', () => walk(`<bookmark ${'<bookmark '.repeat(100000)}>`)), 1);
same('a megabyte of bookmarks that close', quick('closed', () => walk('<bookmark a="1">x</bookmark>'.repeat(40000))), 40000);
same('a megabyte of nothing', quick('nothing', () => walk('x'.repeat(1 << 20))), 0);

// --- the attribute and its entities ------------------------------------------------------------------------------------------
const tag = ' href="file:///a%20b&amp;c&apos;d" added="2026-12-19T10:00:00Z" xhref="no"';
same('an attribute of a tag, entities decoded', [attributeOf(tag, 'href'), attributeOf(tag, 'added'), attributeOf(tag, 'none')], ["file:///a%20b&c'd", '2026-12-19T10:00:00Z', '']);
same('the name of another attribute does not match its tail', attributeOf(' xhref="no"', 'href'), '');
same('a tag longer than GTK writes has no attributes', attributeOf(` href="${'x'.repeat(MAX_TAG)}"`, 'href'), '');
same('the five entities and the numeric ones, once', unescapeXml('&amp;&lt;&gt;&quot;&apos; &#38;&#x26;&#X26; &amp;amp; &amp;#38;'), `&<>"' &&& &amp; &#38;`);
same('what is no entity is left', unescapeXml('&foo; &#0; &#xD800; &#1114112; & &amp'), '&foo; &#0; &#xD800; &#1114112; & &amp');
quick('many entities', () => unescapeXml('&amp;'.repeat(200000)), 300);

// --- a stream never taken in past its limit ------------------------------------------------------------------------------------
let pulls = 0;
const zero = async () => { pulls++; return new Uint8Array(65536); };
same('a stream with no end (a link to /dev/zero) is given up at the limit', await readLimited(zero, MAX_BYTES), null);
same('and not read on after it', pulls <= MAX_BYTES / 65536 + 2, true);
pulls = 0;
const grows = async () => (pulls++ < 6 ? new Uint8Array(1 << 20) : null);
same('a file that grew to more than the limit meanwhile', await readLimited(grows, MAX_BYTES), null);
same('and was read no further than its fifth megabyte', pulls, 5);
same('a stream that ends under it', (await readLimited((() => { let n = 0; return async () => (n++ < 2 ? Uint8Array.of(n) : null); })(), 100)).join(','), '1,2');
same('a stream that fails is not hidden', await readLimited(async () => { throw new Error('io'); }, 10).catch(e => e.message), 'io');

if (failures.length > 0)
    throw new Error(`test-recentlist: ${failures.length} of ${count} failed:\n${failures.join('\n')}`);
say(`test-recentlist: ${count} checks ok`);
