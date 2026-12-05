// The shortcuts of the app in front on the Super card (modules/windows/appkeysdata.js of Amethystora UI), under node:
//   node build_files/shared/test-app-shortcuts.mjs [SHORTCUTS_DIR [KITTY_CONF]]
// Which file a window's names lead to, what such a file may hold, every file the image ships (SHORTCUTS_DIR, the
// checkout's by default) held to that, and kitty's keys as its config sets them: the image's kitty.conf (KITTY_CONF)
// as it is, and a person's own lines over it. A failure exits with an error.

import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

import {GSETTINGS, MAX_KITTY_BYTES, MAX_MAPS, MAX_ROWS, actionMatches, candidateNames, fileRows, includePath, isName, kittyAccelerator, kittyKey, kittyRows,
    parseKittyConf, problems, rowsOf, settingsOf} from
    '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules/windows/appkeysdata.js';

const here = path.dirname(fileURLToPath(import.meta.url));
const dir = process.argv[2] ?? path.join(here, '../../system_files/shared/usr/share/amethystora/shortcuts');
const conf = process.argv[3] ?? path.join(here, '../../system_files/shared/etc/xdg/kitty/kitty.conf');

const failures = [];
let count = 0;
const same = (what, got, want) => {
    count++;
    const a = JSON.stringify(got);
    const b = JSON.stringify(want);
    if (a !== b)
        failures.push(`${what}: expected ${b}, got ${a}`);
};

// --- A window's names ------------------------------------------------------------------------------------------------

same('a launcher, then the window class, then its lower case',
    candidateNames({app: 'org.mozilla.firefox.desktop', wmClass: 'Firefox', instance: 'Navigator'}),
    ['org.mozilla.firefox', 'Firefox', 'Navigator', 'firefox', 'navigator']);
same('a Flatpak and its GTK ID, once each', candidateNames({app: 'org.gnome.TextEditor.desktop',
    sandboxed: 'org.gnome.TextEditor', gtk: 'org.gnome.TextEditor', wmClass: 'org.gnome.TextEditor'}),
['org.gnome.TextEditor', 'org.gnome.texteditor']);
same('a window without a launcher names nothing by it', candidateNames({app: 'window:7', wmClass: 'kitty'}), ['kitty']);
same('nothing that could leave the folder',
    candidateNames({app: '../../etc/passwd', wmClass: '.hidden', instance: 'a/b'}), []);
same('nothing at all', candidateNames(), []);
same('a name', isName('org.amethystora.DropDown'), true);
same('a long name is not one', isName('a'.repeat(201)), false);

// --- kitty's keys ----------------------------------------------------------------------------------------------------

same('kitty_mod', kittyKey('kitty_mod+t', 'ctrl+shift'), 'ctrl+shift+t');
same('any order and case', kittyKey('Shift+CTRL+T', 'ctrl+shift'), 'ctrl+shift+t');
same('another kitty_mod', kittyKey('kitty_mod+c', 'ctrl+alt'), 'ctrl+alt+c');
same('the names of keys', [kittyKey('kitty_mod+return', 'ctrl+shift'), kittyKey('ctrl+pgup', 'ctrl+shift'),
    kittyKey('kitty_mod+equal', 'ctrl+shift'), kittyKey('ctrl++', 'ctrl+shift'), kittyKey('⌘+opt+f11', 'ctrl+shift')],
['ctrl+shift+enter', 'ctrl+page_up', 'ctrl+shift+=', 'ctrl++', 'super+alt+f11']);
same('a sequence is not one key', kittyKey('ctrl+x>ctrl+y', 'ctrl+shift'), null);
same('nor a modifier kitty has not', kittyKey('fn+t', 'ctrl+shift'), null);
same('as GSettings writes them', ['ctrl+shift+enter', 'ctrl+page_up', 'ctrl+shift+=', 'ctrl++', 'super+alt+f11',
    'ctrl+shift+kp_divide', 'ctrl+shift+/', 'alt+space'].map(kittyAccelerator),
['<Control><Shift>Return', '<Control>Page_Up', '<Control><Shift>equal', '<Control>plus', '<Super><Alt>F11',
    '<Control><Shift>KP_Divide', '<Control><Shift>slash', '<Alt>space']);
same('hyper is not on the caps', kittyAccelerator('hyper+t'), null);

same('the lines about keys (a sequence takes its first key from what it did)', parseKittyConf([
    '# a comment', 'font_size 11', 'kitty_mod ctrl+alt', 'map kitty_mod+t   new_tab_with_cwd', 'map ctrl+x>ctrl+y new_tab',
    'map --when-focus-on var:in_editor kitty_mod+c copy_to_clipboard', 'map kitty_mod+enter launch',
    '    \\ --cwd=current --location=split', 'clear_all_shortcuts no', 'clear_all_shortcuts yes',
    'include ~/.config/amethystora/kitty.conf', 'geninclude make-keys.py', 'globinclude keys/*.conf'].join('\n')), [
    {kind: 'kitty_mod', value: 'ctrl+alt'},
    {kind: 'map', key: 'kitty_mod+t', action: 'new_tab_with_cwd'},
    {kind: 'map', key: 'ctrl+x', action: ''},
    {kind: 'map', key: 'kitty_mod+enter', action: 'launch --cwd=current --location=split'},
    {kind: 'clear'},
    {kind: 'include', path: '~/.config/amethystora/kitty.conf'},
]);
same('an include, from home', includePath('~/.config/amethystora/kitty.conf', '/etc/xdg/kitty/kitty.conf', '/home/a'),
    '/home/a/.config/amethystora/kitty.conf');
same('an include, beside its file', includePath('keys.conf', '/home/a/.config/kitty/kitty.conf', '/home/a'),
    '/home/a/.config/kitty/keys.conf');
same('an include, with a variable and ..', includePath('${XDG_CONFIG_HOME}/../x.conf', '/etc/kitty.conf', '/home/a',
    name => (name === 'XDG_CONFIG_HOME' ? '/home/a/.config' : null)), '/home/a/x.conf');
same('a variable that is not set stays as written, as kitty leaves it', includePath('$NOTHING/x.conf', '/etc/kitty.conf',
    '/home/a'), '/etc/$NOTHING/x.conf');
same('KITTY_OS is kitty\'s own', includePath('${KITTY_OS}.conf', '/etc/kitty/kitty.conf', '/home/a', () => 'windows'),
    '/etc/kitty/linux.conf');
same('an include of nothing', includePath('${EMPTY}', '/etc/kitty.conf', '/home/a', () => ''), null);

// Lines end at \n, \r\n or \r, as kitty reads them (U+2028 is part of its line there: kitty +runpy load_config), and
// nothing on a line throws
same('lines that end in \\r, and U+2028 or U+2029 inside one', parseKittyConf('map ctrl+a new_tab\rmap ctrl+b close_tab\u2028' +
    'map ctrl+c next_tab\r\n\u2029\u2028 \r\u2029map\u2028\nmap ctrl+d new_tab'), [{kind: 'map', key: 'ctrl+a', action: 'new_tab'},
    {kind: 'map', key: 'ctrl+b', action: 'close_tab map ctrl+c next_tab'}, {kind: 'map', key: 'ctrl+d', action: 'new_tab'}]);
same('a line of anything', parseKittyConf('\u0000\n\u0085map\x0b\x0c\x1c\nmap\u00a0ctrl+d next_tab').length, 1);
// What kitty itself makes of the options of a map line (kitty +runpy load_config): another mode or a condition leave
// the key as it was; a new mode or a sequence take the key from what it did
same('the options of a map line', parseKittyConf([
    'map --mode mw kitty_mod+c close_tab', 'map --when-focus-on var:foo kitty_mod+v close_tab',
    'map --when-focus-on "title:a b" kitty_mod+v close_tab', 'map --new-mode mw --on-unknown end kitty_mod+n',
    'map --new-mode=mw kitty_mod+m', 'map kitty_mod+t>x close_tab'].join('\n')), [
    {kind: 'map', key: 'kitty_mod+n', action: ''}, {kind: 'map', key: 'kitty_mod+m', action: ''},
    {kind: 'map', key: 'kitty_mod+t', action: ''}]);

same('an action and its options', actionMatches('launch --location=split', 'launch --cwd=current --location=split'), true);
same('a kitten by its file', actionMatches('kitten profile_window.py tab',
    'kitten /usr/lib/amethystora/kitty/profile_window.py tab'), true);
same('the same kitten for another place', actionMatches('kitten profile_window.py tab',
    'kitten /usr/lib/amethystora/kitty/profile_window.py os-window'), false);
same('a word that starts so', actionMatches('change_font_size +*', 'change_font_size all +2.0'), true);
same('a word that does not', actionMatches('change_font_size +*', 'change_font_size all -2.0'), false);
same('another action', actionMatches('new_tab', 'new_tab_with_cwd'), false);

// --- The files -------------------------------------------------------------------------------------------------------

same('a good file', problems({shortcuts: [{keys: '<Control>l', label: 'Type a location'}]}), []);
same('another app\'s', problems({'same-as': 'kitty'}), []);
same('what is wrong with a file', problems({shortcuts: [{keys: 'Ctrl+L', label: ''}, {label: 'No keys'},
    {keys: '<Control>t', label: 'New tab', actions: ['new_tab']}], colour: 'red'}), [
    'colour is not a known key', 'shortcut 1: no label', 'shortcut 1: "Ctrl+L" is not an accelerator',
    'shortcut 2: no keys', 'shortcut 3: actions are kitty\'s only']);
same('what is wrong with kitty\'s', problems({config: 'kitty', shortcuts: [{keys: 'kitty_mod+nothing_at_all',
    label: 'Nothing'}]}), ['shortcut 1: "kitty_mod+nothing_at_all" is not a key as kitty writes it', 'shortcut 1: no actions']);
same('same-as goes alone', problems({'same-as': '../kitty', shortcuts: []}), ['same-as names no file', 'same-as goes alone']);
same('not an object', problems([]), ['not an object']);
same('a gsettings file', problems({gsettings: 'org.gnome.Ptyxis.Shortcuts', shortcuts: [{key: 'new-tab', keys: '<Control><Shift>t',
    label: 'New tab'}]}), []);
// A schema that needs a path (a custom keybinding's) opened without one ends GNOME Shell: only the image's files may name
// settings, and only those listed
same('settings a file may name', GSETTINGS, ['org.gnome.Ptyxis.Shortcuts']);
same('a schema that is not listed', problems({gsettings: 'org.gnome.settings-daemon.plugins.media-keys.custom-keybinding',
    shortcuts: [{key: 'binding', keys: '<Control>t', label: 'New tab'}]}),
['gsettings is not one of the settings a file may name, or goes with kitty\'s config']);
same('the image\'s file reads its settings', settingsOf({gsettings: 'org.gnome.Ptyxis.Shortcuts', shortcuts: []}, true),
    'org.gnome.Ptyxis.Shortcuts');
same('the account\'s file never does', settingsOf({gsettings: 'org.gnome.Ptyxis.Shortcuts', shortcuts: []}, false), null);
same('nor one that is not listed', settingsOf({gsettings: 'org.gnome.desktop.interface', shortcuts: []}, true), null);
same('nor anything but true says the image\'s', settingsOf({gsettings: 'org.gnome.Ptyxis.Shortcuts'}, 'yes'), null);
same('a key without gsettings', problems({shortcuts: [{key: 'new-tab', keys: '<Control>t', label: 'New tab'}]}),
    ['shortcut 1: key names no key of the file\'s gsettings']);
const ptyxis = {gsettings: 'org.gnome.Ptyxis.Shortcuts', shortcuts: [{key: 'new-tab', keys: '<Control><Shift>t', label: 'New tab'},
    {key: 'search', keys: '<Control><Shift>f', label: 'Search'}, {key: 'copy-clipboard', keys: '<Control><Shift>c', label: 'Copy'},
    {key: 'paste-clipboard', keys: '<Control><Shift>v', label: 'Paste'}]};
same('the app\'s own settings: changed, taken away, missing, not an accelerator', rowsOf(ptyxis, [], {'new-tab': '<ctrl>t',
    search: '', 'paste-clipboard': '<ctrl><shift>v!'}).map(row => `${row.label}=${row.accelerator}`),
['New tab=<ctrl>t', 'Copy=<Control><Shift>c']);
same('a name every object has is no key name', [kittyKey('ctrl+constructor', 'ctrl+shift'), kittyAccelerator('ctrl+constructor'),
    kittyKey('constructor+t', 'ctrl+shift'), kittyKey('ctrl+__proto__', 'ctrl+shift'), kittyAccelerator('toString+t')],
['ctrl+constructor', null, null, null, null]);
same('...nor a setting', rowsOf(ptyxis, [], Object.create({'new-tab': '<ctrl>q'}))[0].accelerator, '<Control><Shift>t');
same('a row a label, the first with a key', fileRows({shortcuts: [{keys: '<Control>f', label: 'Search'},
    {keys: 'slash', label: 'Search'}, {keys: 'Escape', label: 'Clear the search'}]}), [
    {label: 'Search', accelerator: '<Control>f', note: null}, {label: 'Clear the search', accelerator: 'Escape', note: null}]);

const files = fs.readdirSync(dir).filter(name => name.endsWith('.json')).sort();
same('the image ships kitty\'s, Files\' and the Amethystora apps\'', ['kitty.json', 'org.gnome.Nautilus.json',
    'org.amethystora.Control.json', 'org.amethystora.DropDown.json'].every(name => files.includes(name)), true);
const shipped = {};
for (const name of files) {
    let data = null;
    try {
        data = JSON.parse(fs.readFileSync(path.join(dir, name), 'utf8'));
    } catch (e) {
        failures.push(`${name}: ${e.message}`);
        continue;
    }
    shipped[name.slice(0, -5)] = data;
    same(`${name} is a list of shortcuts`, problems(data), []);
    same(`${name} is named as a window may be`, isName(name.slice(0, -5)), true);
    for (const row of data.shortcuts ?? []) {
        // Two columns of a 600 px card, where a label takes two lines at most: what a row says is short
        if (row.label.length > 30)
            failures.push(`${name}: "${row.label}" is longer than 30 characters`);
    }
}
for (const [name, data] of Object.entries(shipped)) {
    if (data['same-as']) {
        same(`${name} is the same as a file that is shipped and is not itself the same as another`,
            !!shipped[data['same-as']] && !shipped[data['same-as']]['same-as'], true);
    } else {
        same(`${name} shows something with kitty's defaults alone`, rowsOf(data, []).length > 0, true);
    }
}

// --- kitty as the image sets it, and a person's own lines over it ---------------------------------------------------------

const kitty = shipped.kitty;
const image = parseKittyConf(fs.readFileSync(conf, 'utf8')).filter(line => line.kind !== 'include');
const keysOf = rows => Object.fromEntries(rows.map(row => [row.label, row.accelerator]));
const imageRows = kittyRows(kitty, image);
const imageKeys = keysOf(imageRows);
same('the image\'s kitty: its own keys, and kitty\'s where it keeps them', [
    'Split', 'New tab', 'New window', 'Close the tab', 'Previous tab', 'Next tab', 'One split at a time, and back',
    'A character by its name', 'Copy', 'Paste', 'Bigger text', 'Smaller text'].map(label => imageKeys[label]), [
    '<Control><Shift>Return', '<Control><Shift>t', '<Control><Shift>n', '<Control><Shift>w', '<Control>Page_Up',
    '<Control>Page_Down', '<Control><Shift>l', '<Control><Shift>i', '<Control><Shift>c', '<Control><Shift>v',
    '<Control><Shift>equal', '<Control><Shift>minus']);
same('its search is Ctrl+Shift+/, the keypad\'s / after the other', imageKeys['Search what scrolled past'],
    '<Control><Shift>slash');
same('no more rows than the card takes', imageRows.length <= MAX_ROWS, true);
const usesKitten = image.some(line => line.kind === 'map' && /profile_window\.py/.test(line.action));
same('the note under kitty\'s says what its new splits do', imageRows.find(row => row.note)?.note ===
    kitty.shortcuts.find(row => row.actions.some(action => action.startsWith(usesKitten ? 'kitten' : 'launch'))).note, true);

const mine = parseKittyConf(['map kitty_mod+t no_op', 'map ctrl+alt+t new_tab_with_cwd', 'map kitty_mod+c no_op',
    'map alt+left previous_tab'].join('\n'));
const mineKeys = keysOf(kittyRows(kitty, [...image, ...mine]));
same('a person\'s own key shows as they set it, the image\'s taken away', mineKeys['New tab'], '<Control><Alt>t');
same('...the last line of theirs first', mineKeys['Previous tab'], '<Alt>Left');
same('a key taken away takes its row', 'Copy' in mineKeys, false);
same('another kitty_mod moves kitty\'s own keys', keysOf(kittyRows(kitty, parseKittyConf('kitty_mod ctrl+alt'))).Copy,
    '<Control><Alt>c');
same('cleared, only the lines after count', keysOf(kittyRows(kitty, [...image,
    ...parseKittyConf('clear_all_shortcuts yes\nmap ctrl+shift+t new_tab')])), {'New tab': '<Control><Shift>t'});
same('with no config, kitty\'s defaults', keysOf(kittyRows(kitty, [])).Split, '<Control><Shift>Return');
same('a key the card cannot show takes the key from its row', 'Copy' in keysOf(kittyRows(kitty,
    parseKittyConf('map kitty_mod+c>x copy_to_clipboard\nmap hyper+c copy_to_clipboard'))), false);
same('a key that starts a mode takes it too', 'New window' in keysOf(kittyRows(kitty, parseKittyConf('map --new-mode w kitty_mod+n'))),
    false);
same('a map for another mode does not', keysOf(kittyRows(kitty, parseKittyConf('map --mode w kitty_mod+n close_tab')))['New window'],
    '<Control><Shift>n');
same('no more lines than MAX_MAPS are looked at', keysOf(kittyRows(kitty, [...Array(MAX_MAPS).fill({kind: 'map', key: 'f1',
    action: 'no_op'}), {kind: 'map', key: 'kitty_mod+c', action: 'no_op'}])).Copy, '<Control><Shift>c');
// kitty's own Edit config file writes its whole default, commented, some 127 KB: a person's lines after it count
const commented = `${'# '.padEnd(100, 'x')}\n`.repeat(1280);
const big = `${commented}map ctrl+alt+c copy_to_clipboard\n`;
same('a config as large as kitty\'s commented default is read', Buffer.byteLength(big) > 127497 &&
    Buffer.byteLength(big) < MAX_KITTY_BYTES, true);
same('...and its lines count', keysOf(kittyRows(kitty, parseKittyConf(big))).Copy, '<Control><Alt>c');

if (failures.length) {
    console.log(failures.join('\n'));
    console.log(`${failures.length} of ${count} checks failed`);
    process.exit(1);
}
console.log(`the app shortcuts: ${count} checks passed`);
