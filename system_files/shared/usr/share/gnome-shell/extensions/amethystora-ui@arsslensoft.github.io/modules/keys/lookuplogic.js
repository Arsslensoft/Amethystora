// Look it up (R9-04), the sums that need no screen and no GNOME: what in a selection is worth asking the dictionary, and how its answer
// is read. Plain functions, so that a test can load this file alone.

// The most the card shows of a word's senses and of one sense's other words
export const SHOWN_SENSES = 3;
export const SHOWN_ALSO = 4;
// A word or a short phrase: more is not looked up, and the selection is never sent anywhere bigger
const MAX_CHARS = 40;
// A selection longer than this is no word, and is not scanned at all
const SCANNED = 4 * MAX_CHARS;
const MAX_WORDS = 3;
// What the helper may answer at most, in bytes: a longer line is not read
export const MAX_ANSWER = 32 * 1024;

// The text to ask about, or null when the selection is empty, a paragraph or has a control character
export function asked(selection) {
    if (typeof selection !== 'string')
        return null;
    // The length first: a selection of megabytes is not normalised to be refused
    if (selection.length > SCANNED)
        return null;
    const text = selection.replace(/\s+/gu, ' ').trim();
    // No control character, and none of the format characters that turn text around (a right-to-left override) or hide in it (a zero-width one)
    if (text === '' || text.length > MAX_CHARS || text.split(' ').length > MAX_WORDS || /[\p{Cc}\p{Cf}]/u.test(text))
        return null;
    return text;
}

// The helper's one line of JSON as the card shows it: {word, found, senses: [{kind, meaning, example, also}]}, or null when it is not one
export function read(line) {
    if (typeof line !== 'string' || line.length > MAX_ANSWER)
        return null;
    let answer;
    try {
        answer = JSON.parse(line);
    } catch {
        return null;
    }
    if (answer === null || typeof answer !== 'object' || typeof answer.word !== 'string' || !Array.isArray(answer.senses))
        return null;
    const text = (value, limit) => (typeof value === 'string' ? value.slice(0, limit) : '');
    return {
        word: text(answer.word, 80),
        found: typeof answer.found === 'string' ? text(answer.found, 80) : null,
        senses: answer.senses.slice(0, SHOWN_SENSES).filter(s => s !== null && typeof s === 'object').map(s => ({
            kind: text(s.kind, 20),
            meaning: text(s.meaning, 420),
            example: text(s.example, 170),
            also: Array.isArray(s.also) ? s.also.filter(a => typeof a === 'string').slice(0, SHOWN_ALSO).map(a => text(a, 60)) : [],
        })),
    };
}
