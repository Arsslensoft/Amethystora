// A letter for every app (R9-07), the sums that need no screen (modules/keys/letterlogic.js): which letter an app gets, what a key
// press means, how a person's choices are read. Plain functions, checked under node:
//   node build_files/shared/test-keys-letters.mjs
const UI = '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules';
const {MAX_CHOSEN, assign, chosenEntry, fold, isLeader, keyLetter, parseChosen, pressed} = await import(`${UI}/keys/letterlogic.js`);

const failures = [];
let count = 0;
function same(what, got, want) {
    count++;
    if (JSON.stringify(got) !== JSON.stringify(want))
        failures.push(`${what}: expected ${JSON.stringify(want)}, got ${JSON.stringify(got)}`);
}

// --- A name's letters ---------------------------------------------------------------------------------------------------
same('a name, once each, in order', fold('Web Browser'), ['w', 'e', 'b', 'r', 'o', 's']);
same('accents are taken off', fold('Éditeur de texte'), ['e', 'd', 'i', 't', 'u', 'r', 'x']);
same('digits count, signs do not', fold('7-Zip (GUI)'), ['7', 'z', 'i', 'p', 'g', 'u']);
same('a name of no Latin letters has none', fold('文本编辑器'), []);
same('not a name', [fold(null), fold(5), fold(undefined)], [[], [], []]);

// --- The person's choices -----------------------------------------------------------------------------------------------
same('read, the later choice for a letter standing', parseChosen(['t=kitty.desktop', 'b=firefox.desktop', 'T=org.gnome.Ptyxis.desktop']),
    [['b', 'firefox.desktop'], ['t', 'org.gnome.Ptyxis.desktop']]);
same('what is not a choice is left out', parseChosen(['tt=a.desktop', '=a.desktop', 't=', 't=a', 't=../a.desktop', 't=a b.desktop', 't=a;b.desktop',
    '?=a.desktop', 'é=a.desktop', 't=-a.desktop', 5, null, 't=' + 'a'.repeat(300) + '.desktop']), []);
same('a Flatpak id', parseChosen(['n=org.gnome.TextEditor.desktop', 'x=io.github.kolunmi.Bazaar.desktop']).length, 2);
same('not a list', [parseChosen(null), parseChosen('t=a.desktop'), parseChosen({})], [[], [], []]);
same('no more than a letter each', parseChosen([...'abcdefghijklmnopqrstuvwxyz0123456789'].map(c => `${c}=a${c}.desktop`)).length, MAX_CHOSEN);
same('an entry', [chosenEntry('t', 'kitty.desktop'), chosenEntry('tt', 'kitty.desktop'), chosenEntry('t', 'a b.desktop'), chosenEntry('t', 'x')],
    ['t=kitty.desktop', null, null, null]);

// --- Which app gets which letter ----------------------------------------------------------------------------------------
const preferred = [['t', 'kitty.desktop'], ['b', 'firefox.desktop'], ['f', 'org.gnome.Nautilus.desktop']];
same('the image\'s three, then the others by their names', assign([], preferred, [
    ['org.mozilla.firefox.desktop', 'Firefox'], ['org.mozilla.thunderbird.desktop', 'Thunderbird'], ['codium.desktop', 'VSCodium'],
    ['kitty.desktop', 'kitty'], ['org.gnome.Nautilus.desktop', 'Files'], ['firefox.desktop', 'Firefox']]),
    [['b', 'firefox.desktop'], ['f', 'org.gnome.Nautilus.desktop'], ['h', 'org.mozilla.thunderbird.desktop'], ['i', 'org.mozilla.firefox.desktop'],
        ['t', 'kitty.desktop'], ['v', 'codium.desktop']]);
same('a person\'s choice comes first, and its app is not given a second letter', assign([['q', 'kitty.desktop']], preferred, [['kitty.desktop', 'kitty']]),
    [['b', 'firefox.desktop'], ['f', 'org.gnome.Nautilus.desktop'], ['q', 'kitty.desktop']]);
same('a letter chosen for another app keeps the image\'s offer away', assign([['t', 'notes.desktop']], preferred, [['kitty.desktop', 'kitty']]),
    [['b', 'firefox.desktop'], ['f', 'org.gnome.Nautilus.desktop'], ['k', 'kitty.desktop'], ['t', 'notes.desktop']]);
same('the next letter of the name when the first is taken', assign([], [], [['a.desktop', 'Notes'], ['b.desktop', 'Nautilus'], ['c.desktop', 'Nemo']]),
    [['a', 'b.desktop'], ['e', 'c.desktop'], ['n', 'a.desktop']]);
same('an app whose every letter is taken has none, the others are not disturbed', assign([['a', 'x.desktop'], ['b', 'y.desktop']], [], [['z.desktop', 'ab']]),
    [['a', 'x.desktop'], ['b', 'y.desktop']]);
same('the same app twice gets one letter', assign([], [], [['a.desktop', 'Alpha'], ['a.desktop', 'Alpha']]), [['a', 'a.desktop']]);
same('nothing in, nothing out', assign([], [], []), []);

// --- A key press --------------------------------------------------------------------------------------------------------
same('a letter, either case, a digit, the keypad\'s', ['t', 'T', '5', 'KP_7'].map(name => keyLetter(name, 0)), ['t', 't', '5', '7']);
same('Escape leaves', pressed('Escape', 9), 'leave');
same('other keys mean nothing', ['Return', 'Tab', 'semicolon', 'Shift_L', 'space'].map(name => pressed(name, 0)), [null, null, null, null, null]);
same('a layout with no Latin letters: the key at T\'s place', [pressed('Cyrillic_ie', 28, 'е'), pressed('Arabic_ain', 25, 'ع')], ['t', 'w']);
same('a digit\'s place on a French keyboard unshifted', pressed('eacute', 11, 'é'), '2');
same('a key that makes punctuation is no letter, though it sits at a US letter\'s place (AZERTY\'s comma is where US has M)', [pressed('comma', 58, ','), pressed('semicolon', 47, ';')], [null, null]);
same('a key that is another Latin letter here is not read by its place (Dvorak)', pressed('x', 28), 'x');
same('a Latin name that is no letter we take', pressed('Q', 0), 'q');
same('no place, no name', pressed('Cyrillic_ie', 200, 'е'), null);
same('AZERTY\'s digit row unshifted, 1 to 6: & é " \' ( -', [['ampersand', 10, '&'], ['eacute', 11, 'é'], ['quotedbl', 12, '"'], ['apostrophe', 13, "'"], ['parenleft', 14, '('], ['minus', 15, '-']]
    .map(([n, c, ch]) => pressed(n, c, ch)), ['1', '2', '3', '4', '5', '6']);
same('a key with no character is not read by its place', pressed('Shift_L', 28, ''), null);
// The key that opened the card, pressed again (isLeader)
same('a leader with Ctrl or Alt in it', [isLeader('<Alt>l', 'l', 46, 'l', false), isLeader('<Control><Alt>l', 'l', 46, 'l', false)], [true, true]);
same('Super+; again, on a layout where it is the semicolon', [isLeader('<Super>semicolon', 'semicolon', 47, ';', true), isLeader('<Super>semicolon', 'semicolon', 47, ';', false), isLeader('<Super>semicolon', 'comma', 51, ',', true)], [true, false, false]);
same('Super+J again, by its name or by its place on a layout with no Latin letters', [isLeader('<Super>j', 'j', 44, 'j', true), isLeader('<Super>j', 'Cyrillic_o', 44, 'о', true), isLeader('<Super>j', 't', 28, 't', true)], [true, true, false]);
same('not an accelerator', [isLeader(null, 'j', 1, 'j', true), isLeader('', 'j', 1, 'j', true), isLeader('<Super>', 'j', 1, 'j', true)], [false, false, false]);

if (failures.length) {
    for (const failure of failures)
        console.error(failure);
    throw new Error(`${failures.length} of ${count} checks failed`);
}
(globalThis.print ?? console.log)(`test-keys-letters: ${count} checks ok`);
