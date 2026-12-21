// Look it up (R9-04), the sums that need no screen (modules/keys/lookuplogic.js): what of a selection is asked of the dictionary, and how
// the helper's one line is read. Checked under node:
//   node build_files/shared/test-keys-lookup.mjs
const UI = '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules';
const {MAX_ANSWER, SHOWN_ALSO, SHOWN_SENSES, asked, read} = await import(`${UI}/keys/lookuplogic.js`);

const failures = [];
let count = 0;
function same(what, got, want) {
    count++;
    if (JSON.stringify(got) !== JSON.stringify(want))
        failures.push(`${what}: expected ${JSON.stringify(want)}, got ${JSON.stringify(got)}`);
}

same('a word, with its spaces and edges', [asked('ephemeral'), asked('  ephemeral\n'), asked('ice   cream'), asked('a b c')], ['ephemeral', 'ephemeral', 'ice cream', 'a b c']);
same('nothing, a paragraph, a long word, a control character, not text', [asked(''), asked('   '), asked(null), asked(7), asked('a b c d'), asked('x'.repeat(41)),
    asked('a\u0001b'), asked('one two\nthree four')], [null, null, null, null, null, null, null, null]);
same('format characters that turn text round or hide in it', [asked('word\u202eevil'), asked('zero\u200bwidth'), asked('\u2066x')], [null, null, null]);
same('a selection of megabytes is refused unscanned (and fast)', (() => {
    // Made before the clock starts; a run a busy builder held up is tried twice more, and the quickest counts
    const selection = 'word '.repeat(2_000_000);
    let out, took = Infinity;
    for (let round = 0; round < 3 && took >= 50; round++) {
        const start = Date.now();
        out = asked(selection);
        took = Math.min(took, Date.now() - start);
    }
    return [out, took < 50];
})(), [null, true]);
same('a word of another script is passed on (the dictionary says it has none)', asked('привет'), 'привет');

const line = JSON.stringify({word: 'mice', found: 'mouse', senses: [
    {kind: 'noun', meaning: 'a rodent', example: 'a field mouse', also: ['a', 'b', 'c', 'd', 'e', 'f']},
    {kind: 'noun', meaning: 'a device', example: '', also: []}, {kind: 'verb', meaning: 'three', example: '', also: []}, {kind: 'verb', meaning: 'four', example: '', also: []}]});
const answer = read(line);
same('read', [answer.word, answer.found, answer.senses.length, answer.senses[0].also.length], ['mice', 'mouse', SHOWN_SENSES, SHOWN_ALSO]);
same('not found', read('{"word": "xyzzy", "found": null, "senses": []}'), {word: 'xyzzy', found: null, senses: []});
same('not a line of ours', [read(''), read('nonsense'), read('null'), read('[]'), read('{"word": 3, "senses": []}'), read('{"word": "a"}'), read(undefined)], Array(7).fill(null));
same('too long is not read', read(`{"word": "a", "found": null, "senses": [], "x": "${'y'.repeat(MAX_ANSWER)}"}`), null);
same('texts are cut, and what is not text is empty', read(JSON.stringify({word: 'w'.repeat(500), found: null, senses: [{kind: 5, meaning: 'm'.repeat(2000), example: null, also: [1, 'ok']}, 7, null]})),
    {word: 'w'.repeat(80), found: null, senses: [{kind: '', meaning: 'm'.repeat(420), example: '', also: ['ok']}]});

if (failures.length) {
    for (const failure of failures)
        console.error(failure);
    throw new Error(`${failures.length} of ${count} checks failed`);
}
(globalThis.print ?? console.log)(`test-keys-lookup: ${count} checks ok`);
