// Second keys for the layouts that lack a key (R9-01's preset, Question 3 of the plan): a shortcut is a keysym with
// modifiers, which Mutter turns into a keycode with the layout in use, so `Super+;` is Super+. (the emoji picker) on
// French, and Super+' is Super+4 (workspace 4) there and Super+M (the message tray) on Arabic. Two shortcuts on one keycode
// and modifiers: the later silently takes the key from the first. A key that lands on another on some layouts therefore
// has a second one (a key of its own in the keys schema, `NAME-alt`), used in its place while such a layout is in use,
// and only while the first key is still the one the image ships: a key a person chose themselves is theirs, as set.
//
// The layouts below are not guessed: build_files/shared/key-collisions.py resolves every shortcut of the image on every
// layout and variant of xkeyboard-config as Mutter does, and test-key-collisions.sh fails when a layout where a key of this
// round collides is not listed here. A name stands for the layout and all its variants (`fr`), `name+variant` for one
// variant alone (`it+mac`).
//
// Plain functions, no GNOME imports: lib/layoutkeys.js does the binding, and the tests load this file alone.

export const ALTERNATES = Object.freeze({
    // R9-12 notifications from the keyboard
    'notification-mode': Object.freeze({
        alt: 'notification-mode-alt',
        primary: '<Super>apostrophe',
        layouts: Object.freeze(['ara', 'be', 'by', 'dz', 'eg', 'fr', 'hu', 'il', 'iq', 'ir', 'ma', 'ml', 'my', 'rs', 'sn', 'sy',
            'tg', 'th', 'tr', 'af+fa-olpc', 'af+ps-olpc', 'af+uz-olpc', 'ba+unicode', 'ba+unicodeus', 'cm+french', 'de+neo',
            'epo+legacy', 'ge+mess', 'hr+unicode', 'hr+unicodeus', 'in+ben_gitanjali', 'in+marathi', 'it+geo', 'it+mac',
            'lt+std', 'lv+apostrophe', 'lv+ergonomic', 'lv+modern', 'lv+modern-cyr', 'me+cyrillic',
            'me+cyrillicalternatequotes', 'me+cyrillicyz', 'me+latinunicode', 'me+latinunicodeyz',
            'pl+ru_phonetic_dvorak', 'ru+phonetic_azerty', 'ru+phonetic_dvorak', 'ru+ruchey_en', 'ru+ruchey_ru', 'ua+crh',
            'ua+homophonic', 'ua+macOS', 'vn+fr']),
    }),
    // R9-07 a letter for every app
    leader: Object.freeze({
        alt: 'leader-alt',
        primary: '<Super>semicolon',
        layouts: Object.freeze(['az', 'be', 'bg', 'by', 'cd', 'dz', 'fr', 'jp', 'kg', 'kz', 'la', 'ml', 'ru', 'sn', 'tg', 'tj',
            'ua', 'uz', 'br+rus', 'cm+azerty', 'cm+french', 'ge+ergonomic', 'ge+ru', 'it+mac', 'lt+ibm', 'lt+std',
            'lv+modern-cyr', 'ma+french', 'ma+tifinagh', 'ma+tifinagh-alt', 'ma+tifinagh-alt-phonetic',
            'ma+tifinagh-extended', 'ma+tifinagh-extended-phonetic', 'ma+tifinagh-phonetic', 'md+gag',
            'pl+ru_phonetic_dvorak', 'se+svdvorak', 'vn+fr']),
    }),
});

// The sets, made once when first asked
const SETS = new Map();

function setOf(name) {
    let set = SETS.get(name);
    if (!set) {
        set = new Set(ALTERNATES[name].layouts);
        SETS.set(name, set);
    }
    return set;
}

// A layout's id as the shell's input sources have it (`fr`, `us+dvorak`, `ara+azerty`) without the variant
export function baseOf(id) {
    if (typeof id !== 'string')
        return '';
    const plus = id.indexOf('+');
    return plus < 0 ? id : id.slice(0, plus);
}

// Whether the layout is one that key lists, by its name (every variant) or as name+variant
export function listed(name, id) {
    const entry = ALTERNATES[name];
    if (!entry || typeof id !== 'string' || id === '')
        return false;
    const set = setOf(name);
    return set.has(id) || set.has(baseOf(id));
}

// Which key of the keys schema to bind for the named one on the layout `id`: the key itself, its second key, or none (the
// person turned it off: an empty list). `accelerators` is the named key's list as set now, `alternates` its second key's
export function keyFor(name, accelerators, alternates, id) {
    const entry = ALTERNATES[name];
    const set = accelerators.filter(accelerator => accelerator !== '');
    if (set.length === 0)
        return null;
    if (!entry || !listed(name, id) || set.length !== 1 || set[0].toLowerCase() !== entry.primary.toLowerCase())
        return name;
    return alternates.some(accelerator => accelerator !== '') ? entry.alt : null;
}
