// A letter for every app (R9-07), the sums that need no screen: which letter an app gets, what a key press means, and how the
// letters a person chose are kept. Plain functions, no GNOME imports: the tests load this file alone.
//
// A letter is one of a-z and 0-9. A person's own choices (the keys schema's `letters`, strings such as `t=kitty.desktop`) come
// first; then the letters the image offers for the terminal, the browser and the files (T, B and F, when those apps are there);
// then each pinned app and each running app takes the first letter of its name that is still free, the next letter of the name
// if that one is taken, and none if every letter of the name is taken. A choice names an app by its desktop file's id, which is
// only ever looked up among the apps GNOME knows; no command is ever read from a choice.

const LETTER = /^[a-z0-9]$/;
// A desktop file's id: letters, digits and a few signs, ending .desktop (a Flatpak's reverse-domain ids included)
const APP_ID = /^[A-Za-z0-9][A-Za-z0-9._+-]{0,200}\.desktop$/;
// The most choices kept: one for every letter
export const MAX_CHOSEN = 36;

// An evdev keycode + 8 (what Clutter reports) on a US keyboard, for a key whose own name is no Latin letter or digit (Cyrillic, Arabic,
// Greek layouts): the letters stay where the person's fingers know them from the US layout, as R on the notification mode does
const BY_CODE = new Map();
'1234567890'.split('').forEach((c, i) => BY_CODE.set(10 + i, c));
[['qwertyuiop', 24], ['asdfghjkl', 38], ['zxcvbnm', 52]].forEach(([row, start]) => row.split('').forEach((c, i) => BY_CODE.set(start + i, c)));

// The letters of a name, in order, once each: accents taken off, only a-z and 0-9 kept (`Éditeur` is e, d, i, t, u, r)
export function fold(name) {
    if (typeof name !== 'string')
        return [];
    const seen = new Set();
    const out = [];
    for (const ch of name.normalize('NFD').toLowerCase()) {
        if (LETTER.test(ch) && !seen.has(ch)) {
            seen.add(ch);
            out.push(ch);
        }
    }
    return out;
}

// The choices as [letter, id] pairs, from the list the schema holds: a bad entry, a second choice for a letter (the later one
// stands) and any beyond MAX_CHOSEN are left out
export function parseChosen(list) {
    const by = new Map();
    for (const entry of Array.isArray(list) ? list : []) {
        if (typeof entry !== 'string' || entry.length > 260)
            continue;
        const at = entry.indexOf('=');
        if (at !== 1)
            continue;
        const letter = entry[0].toLowerCase();
        const id = entry.slice(2);
        if (LETTER.test(letter) && APP_ID.test(id)) {
            by.delete(letter);
            by.set(letter, id);
        }
    }
    return [...by].slice(0, MAX_CHOSEN);
}

export function chosenEntry(letter, id) {
    return LETTER.test(letter) && APP_ID.test(id) ? `${letter}=${id}` : null;
}

// {letter: id} for every app that has one: `chosen` [letter, id], `preferred` [letter, id] (offered where the letter and the
// app are both still free), `others` [id, name] in the order they should be served. Returns [[letter, id]] by letter
export function assign(chosen, preferred, others) {
    const byLetter = new Map();
    const placed = new Set();
    for (const [letter, id] of chosen) {
        byLetter.set(letter, id);
        placed.add(id);
    }
    for (const [letter, id] of preferred) {
        if (!byLetter.has(letter) && !placed.has(id) && LETTER.test(letter)) {
            byLetter.set(letter, id);
            placed.add(id);
        }
    }
    for (const [id, name] of others) {
        if (placed.has(id))
            continue;
        const letter = fold(name).find(l => !byLetter.has(l));
        if (letter) {
            byLetter.set(letter, id);
            placed.add(id);
        }
    }
    return [...byLetter].sort((a, b) => (a[0] < b[0] ? -1 : a[0] > b[0] ? 1 : 0));
}

// The letter a key press means: its name when that is a Latin letter or digit (or the keypad's digit); else, only where the key makes a
// letter of another alphabet or an accented one (Cyrillic, Arabic, Greek), or any character on the digit row (AZERTY's & é " ' ( - è _ ç à), its
// place on a US keyboard; else null. `name` is Clutter.keyval_name, `code` the hardware code, `char` the character the key makes (Clutter.keysym_to_unicode,
// '' for none). A key that makes punctuation (AZERTY's comma, which sits where US has M) is no letter: it is not read by its place
export function keyLetter(name, code = 0, char = '') {
    if (typeof name === 'string') {
        if (name.length === 1 && LETTER.test(name.toLowerCase()))
            return name.toLowerCase();
        const pad = /^KP_([0-9])$/.exec(name);
        if (pad)
            return pad[1];
        // A key that is a Latin letter of its own on this layout is not read by its place: on Dvorak the key at Q's place is another letter
        if (/^[A-Za-z]$/.test(name))
            return null;
    }
    if (typeof char !== 'string' || char === '')
        return null;
    // A letter of another alphabet or an accented one, or, on the digit row (codes 10 to 19), whatever the key makes there unshifted: AZERTY's
    // & é " ' ( - è _ ç à are 1 to 0, and typing them needs no Shift
    return /\p{L}/u.test(char) || (code >= 10 && code <= 19 && !/\s/u.test(char)) ? BY_CODE.get(code) ?? null : null;
}

// What a key does in the card: a letter or digit, 'leave' for Escape, null for anything else (the card ignores it)
export function pressed(name, code = 0, char = '') {
    if (name === 'Escape')
        return 'leave';
    return keyLetter(name, code, char);
}

// Whether a press is the key that opened the card, as the layout in use has it (`accelerator`: '<Super>semicolon', '<Super>j'): the same
// modifiers and the same key, a letter read as the card reads one. A second press of it closes the card
export function isLeader(accelerator, name, code, char, superHeld) {
    if (typeof accelerator !== 'string')
        return false;
    const match = /^((?:<[A-Za-z0-9]+>)*)([A-Za-z0-9_]+)$/.exec(accelerator);
    if (!match)
        return false;
    if (/<(Super|Mod4)>/i.test(match[1]) && !superHeld)
        return false;
    const key = match[2];
    return key.length === 1 ? keyLetter(name, code, char) === key.toLowerCase() : name === key;
}
