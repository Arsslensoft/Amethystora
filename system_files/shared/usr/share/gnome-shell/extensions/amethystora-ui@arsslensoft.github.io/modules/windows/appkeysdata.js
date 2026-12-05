// The shortcuts of the app in front, for the Super card (hold.js), as data: which file lists an app's shortcuts, what
// such a file may hold, and kitty's own config read for the keys as they are set. Nothing here touches GNOME or reads a
// file, so that the build checks it under node (build_files/shared/test-app-shortcuts.mjs); appkeys.js reads the files.
//
// An app's file is /usr/share/amethystora/shortcuts/NAME.json, or ~/.config/amethystora/shortcuts/NAME.json, which takes
// its place; NAME is one of the window's names (candidateNames): its launcher's ID without .desktop, its Flatpak ID, its
// GTK application ID or its window class. A file holds either
//   {"same-as": "kitty"}                                   another app's file, for an app that is that one
// or a list, most used first, of which the card shows what fits:
//   {"name": "kitty",                                      the section's title in place of the app's name (optional)
//    "shortcuts": [{"keys": "<Control>l", "label": "Go to a folder or an address"}, ...]}
// where keys is an accelerator as GSettings writes one, and label the English that the catalogs translate
// (check-translations.js reads the files). With "config": "kitty", keys are kitty's own defaults for the row, as kitty
// writes them (kitty_mod+t, a list or none), and "actions" the actions of kitty's map lines that the row stands for: what
// kitty.conf maps to one of them shows with its key, so that a key someone changed shows as they set it. An action is
// its words; the first must be the same, and each other one must be among the mapped action's (or the name of a file
// one points at, or start with what comes before a closing *). A row's "note" (optional) is said once under the list.
// With "gsettings": a schema ID, a row's "key" names the key of that schema that holds its accelerator as the app has it
// now (Ptyxis's org.gnome.Ptyxis.Shortcuts): an empty one shows nothing, and keys stays the default when the schema or
// the key is missing. Only a file of the image's may name settings, and only those of GSETTINGS: opening a schema the
// shell cannot open as it is (one that needs a path) ends GNOME Shell, so a file of the account's never chooses one.

export const MAX_ROWS = 16;
export const MAX_BYTES = 64 * 1024;
// kitty's own Edit config file writes its whole commented default, some 130 KB, and a person's grows from there
export const MAX_KITTY_BYTES = 1024 * 1024;
// kitty's own include depth, and as many files as a person's config could sensibly be split into
export const MAX_DEPTH = 8;
export const MAX_FILES = 24;
// No more lines about keys than any config has: past these the rest is not looked at
export const MAX_MAPS = 4096;

// A property of a table of names, never one every object inherits ('constructor', 'toString')
const own = (table, key) => (Object.hasOwn(table, key) ? table[key] : undefined);

const isObject = v => !!v && typeof v === 'object' && !Array.isArray(v);
const isText = v => typeof v === 'string' && v.trim() !== '' && v.length <= 200 && !/[\u0000-\u001f\u007f]/.test(v);
const list = v => (v === undefined ? [] : Array.isArray(v) ? v : [v]);

// What may name a file: a window's class is whatever its app says, so nothing that could leave the folder
export const isName = v => typeof v === 'string' && /^[A-Za-z0-9][A-Za-z0-9._+-]{0,199}$/.test(v);

// The names to look for, most precise first, from what the shell knows of a window: {app (a launcher's ID), sandboxed
// (a Flatpak's ID), gtk (its GTK application ID), wmClass, instance}. A window the shell found no launcher for has
// an app ID of its own ('window:7'), which names nothing
export function candidateNames({app, sandboxed, gtk, wmClass, instance} = {}) {
    const names = [];
    const add = name => {
        if (isName(name) && !names.includes(name))
            names.push(name);
    };
    add(typeof app === 'string' ? app.replace(/\.desktop$/, '') : null);
    for (const name of [sandboxed, gtk, wmClass, instance])
        add(name);
    for (const name of [wmClass, instance])
        add(typeof name === 'string' ? name.toLowerCase() : null);
    return names;
}

// --- The files ----------------------------------------------------------------------------------------------------

// An accelerator as GSettings writes one: modifiers in angle brackets, then a key name
const ACCELERATOR = /^(<[A-Za-z0-9]+>)*[A-Za-z0-9_]+$/;
// The settings a file may name, each a schema with a path of its own that holds accelerators as strings
export const GSETTINGS = ['org.gnome.Ptyxis.Shortcuts'];
const SETTING = /^[a-z][a-z0-9-]{0,63}$/;

// What is wrong with a file's data: an empty list when nothing is
export function problems(data) {
    const out = [];
    if (!isObject(data))
        return ['not an object'];
    if ('same-as' in data) {
        if (!isName(data['same-as']))
            out.push('same-as names no file');
        if (Object.keys(data).length !== 1)
            out.push('same-as goes alone');
        return out;
    }
    const kitty = data.config === 'kitty';
    if ('config' in data && !kitty)
        out.push(`config ${JSON.stringify(data.config)} is not kitty`);
    if ('name' in data && !isText(data.name))
        out.push('name is not a short line of text');
    if ('gsettings' in data && (kitty || !GSETTINGS.includes(data.gsettings)))
        out.push('gsettings is not one of the settings a file may name, or goes with kitty\'s config');
    for (const key of Object.keys(data)) {
        if (!['config', 'name', 'shortcuts', 'gsettings'].includes(key))
            out.push(`${key} is not a known key`);
    }
    if (!Array.isArray(data.shortcuts) || data.shortcuts.length === 0)
        return [...out, 'shortcuts is not a list of shortcuts'];
    data.shortcuts.forEach((row, i) => {
        const at = `shortcut ${i + 1}`;
        if (!isObject(row)) {
            out.push(`${at} is not an object`);
            return;
        }
        for (const key of Object.keys(row)) {
            if (!['keys', 'label', 'actions', 'note', 'key'].includes(key))
                out.push(`${at}: ${key} is not a known key`);
        }
        if ('key' in row && (!data.gsettings || typeof row.key !== 'string' || !SETTING.test(row.key)))
            out.push(`${at}: key names no key of the file's gsettings`);
        if (!isText(row.label))
            out.push(`${at}: no label`);
        if ('note' in row && !isText(row.note))
            out.push(`${at}: the note is not a short line of text`);
        const keys = list(row.keys);
        if (!kitty && keys.length === 0)
            out.push(`${at}: no keys`);
        for (const key of keys) {
            if (typeof key !== 'string' || (kitty ? !kittyAccelerator(kittyKey(key, 'ctrl+shift')) : !ACCELERATOR.test(key)))
                out.push(`${at}: ${JSON.stringify(key)} is not ${kitty ? 'a key as kitty writes it' : 'an accelerator'}`);
        }
        if (kitty) {
            const actions = list(row.actions);
            if (actions.length === 0 || actions.some(action => !isText(action)))
                out.push(`${at}: no actions`);
        } else if ('actions' in row) {
            out.push(`${at}: actions are kitty's only`);
        }
    });
    return out;
}

// The settings schema whose keys a file's rows read: only for a file of the image's (system), and only one of
// GSETTINGS; null otherwise
export function settingsOf(data, system) {
    return system === true && isObject(data) && GSETTINGS.includes(data.gsettings) ? data.gsettings : null;
}

// The rows of a file that is not kitty's: [{label, accelerator, note}]. settings holds the app's own accelerators by
// the key of its schema, for a file with gsettings: a key it does not have keeps the file's default
export function fileRows(data, settings = {}) {
    return cap(data.shortcuts.map(row => {
        let accelerator = list(row.keys)[0];
        if (typeof row.key === 'string' && Object.hasOwn(settings, row.key)) {
            const set = settings[row.key];
            accelerator = typeof set === 'string' && ACCELERATOR.test(set) ? set : null;
        }
        return {label: row.label, accelerator, note: row.note ?? null};
    }));
}

// One row a label (two of a file's rows may say the same, the first that has a key shows), and no more than fit
function cap(rows) {
    const out = [];
    for (const row of rows) {
        if (row.accelerator && !out.some(r => r.label === row.label))
            out.push(row);
    }
    return out.slice(0, MAX_ROWS);
}

// --- kitty's config -----------------------------------------------------------------------------------------------

// kitty's modifiers by every name it takes, in the order a person reads them
const MODIFIERS = {
    super: 'super', cmd: 'super', command: 'super', '⌘': 'super',
    ctrl: 'ctrl', control: 'ctrl', '⌃': 'ctrl',
    shift: 'shift', '⇧': 'shift',
    alt: 'alt', opt: 'alt', option: 'alt', '⌥': 'alt',
    hyper: 'hyper', meta: 'meta',
};
const ORDER = ['super', 'ctrl', 'shift', 'alt', 'hyper', 'meta'];
// The other names kitty takes for a key
const KEY_ALIASES = {
    return: 'enter', esc: 'escape', pgup: 'page_up', pgdown: 'page_down', pgdn: 'page_down', del: 'delete', ins: 'insert',
    plus: '+', minus: '-', equal: '=', slash: '/', backslash: '\\', comma: ',', period: '.', semicolon: ';',
    apostrophe: '\'', grave: '`', bracketleft: '[', bracketright: ']', space: ' ',
};
// ...and the X key names GSettings writes for them
const KEYSYMS = {
    enter: 'Return', escape: 'Escape', tab: 'Tab', backspace: 'BackSpace', insert: 'Insert', delete: 'Delete',
    left: 'Left', right: 'Right', up: 'Up', down: 'Down', page_up: 'Page_Up', page_down: 'Page_Down', home: 'Home',
    end: 'End', kp_divide: 'KP_Divide', kp_multiply: 'KP_Multiply', kp_subtract: 'KP_Subtract', kp_add: 'KP_Add',
    kp_enter: 'KP_Enter', kp_decimal: 'KP_Decimal', kp_equal: 'KP_Equal',
    '+': 'plus', '-': 'minus', '=': 'equal', '/': 'slash', '\\': 'backslash', ',': 'comma', '.': 'period',
    ';': 'semicolon', '\'': 'apostrophe', '`': 'grave', '[': 'bracketleft', ']': 'bracketright', ' ': 'space',
};
const GTK_MODIFIERS = {super: '<Super>', ctrl: '<Control>', shift: '<Shift>', alt: '<Alt>'};

// A key as kitty writes it ('kitty_mod+t', 'shift+ctrl+T', 'ctrl++'), the same each way it can be written: its
// modifiers in one order, then the key ('ctrl+shift+t'); null for what is not one key. kittyMod is kitty_mod's own value
export function kittyKey(spec, kittyMod) {
    if (typeof spec !== 'string' || !spec || /\s|>/.test(spec))
        return null;
    // A trailing + is the plus key: 'ctrl++'
    const parts = spec.endsWith('++') ? [...spec.slice(0, -2).split('+'), '+'] : spec.split('+');
    if (parts.length === 0 || parts.some(part => part === ''))
        return null;
    const mods = new Set();
    for (const part of parts.slice(0, -1)) {
        const lower = part.toLowerCase();
        if (lower === 'kitty_mod') {
            const own = kittyKey(`${kittyMod}+x`, 'ctrl+shift');
            if (!own)
                return null;
            own.split('+').slice(0, -1).forEach(mod => mods.add(mod));
        } else if (own(MODIFIERS, lower)) {
            mods.add(own(MODIFIERS, lower));
        } else {
            return null;
        }
    }
    const last = parts[parts.length - 1];
    const lower = last.toLowerCase();
    const key = own(KEY_ALIASES, lower) ?? lower;
    if (!(key.length === 1 || own(KEYSYMS, key) || /^f([1-9]|[1-2][0-9]|3[0-5])$/.test(key) || /^kp_[0-9]$/.test(key) ||
        /^[a-z][a-z0-9_]*$/.test(key)))
        return null;
    return [...ORDER.filter(mod => mods.has(mod)), key === ' ' ? 'space' : key].join('+');
}

// A key kittyKey wrote, as GSettings would write it ('<Control><Shift>t'); null for one the card cannot show
export function kittyAccelerator(key) {
    if (!key)
        return null;
    const parts = key.endsWith('++') ? [...key.slice(0, -2).split('+'), '+'] : key.split('+');
    const name = parts.pop();
    if (parts.some(mod => !own(GTK_MODIFIERS, mod)))
        return null;
    let keysym = own(KEYSYMS, name === 'space' ? ' ' : name) ?? null;
    if (!keysym && /^f[0-9]+$/.test(name))
        keysym = name.toUpperCase();
    else if (!keysym && /^kp_[0-9]$/.test(name))
        keysym = `KP_${name.slice(3)}`;
    else if (!keysym && /^[a-z0-9]$/.test(name))
        keysym = name;
    if (!keysym)
        return null;
    return parts.map(mod => GTK_MODIFIERS[mod]).join('') + keysym;
}

// The words of a map line before its key: --name value or --name=value, a value in quotes taken whole. Returns
// [options, the words after them]
function mapOptions(words) {
    const options = {};
    let at = 0;
    while (at < words.length && words[at].startsWith('--')) {
        const word = words[at++];
        const equals = word.indexOf('=');
        let value = equals >= 0 ? word.slice(equals + 1) : words[at++] ?? '';
        const quote = /^['"]/.exec(value)?.[0];
        while (quote && (value.length < 2 || !value.endsWith(quote)) && at < words.length)
            value += ` ${words[at++]}`;
        options[equals >= 0 ? word.slice(2, equals) : word.slice(2)] = value;
    }
    return [options, words.slice(at)];
}

// The lines of a kitty.conf that say something about its keys, in order: {kind: 'map', key, action} (key as written),
// {kind: 'kitty_mod', value}, {kind: 'clear'} for clear_all_shortcuts yes, and {kind: 'include', path} (path as
// written). A map for another mode (--mode) or only when something has the focus (--when-focus-on) leaves the key as
// it was otherwise, and is not listed. A key that starts a sequence (KEY>x) or another mode (--new-mode) does that in
// place of what it did, which the card cannot say: it is listed with an action no row has. globinclude, envinclude and
// geninclude are left out: the last would run a program. Lines end at \n, \r\n or \r, as kitty reads them; any other
// character is part of its line.
export function parseKittyConf(text) {
    const out = [];
    const lines = [];
    for (const raw of String(text).split(/\r\n|\r|\n/)) {
        const line = raw.trim();
        // A line that starts with \ carries on the one before
        if (line.startsWith('\\') && lines.length)
            lines[lines.length - 1] += line.slice(1);
        else
            lines.push(line);
    }
    for (const line of lines) {
        if (!line || line.startsWith('#'))
            continue;
        const match = /^(\S+)\s*([\s\S]*)$/.exec(line);
        if (!match)
            continue;
        const [, directive, rest] = match;
        if (directive === 'map') {
            const [options, words] = mapOptions(rest.split(/\s+/).filter(Boolean));
            if (!words.length || 'mode' in options || 'when-focus-on' in options)
                continue;
            const [key, ...action] = words;
            if (options['new-mode'] !== undefined || key.includes('>'))
                out.push({kind: 'map', key: key.split('>')[0], action: ''});
            else
                out.push({kind: 'map', key, action: action.join(' ')});
        } else if (directive === 'kitty_mod' && rest) {
            out.push({kind: 'kitty_mod', value: rest.split(/\s+/)[0]});
        } else if (directive === 'clear_all_shortcuts') {
            if (/^(y|yes|true)$/i.test(rest.trim()))
                out.push({kind: 'clear'});
        } else if (directive === 'include' && rest) {
            out.push({kind: 'include', path: rest});
        }
    }
    return out;
}

// Where an include line points, from the file it is in: ~ and environment variables expanded (one that is not set stays
// as written, and KITTY_OS is linux, as kitty has them), a relative path taken from that file's folder; null for one
// that expands to nothing. env(name) gives a variable's value
export function includePath(path, fromFile, home, env = () => null) {
    let expanded = String(path).trim().replace(/\$\{([A-Za-z_][A-Za-z0-9_]*)\}|\$([A-Za-z_][A-Za-z0-9_]*)/g,
        (all, a, b) => ((a ?? b) === 'KITTY_OS' ? 'linux' : env(a ?? b) ?? all));
    if (expanded === '~' || expanded.startsWith('~/'))
        expanded = home + expanded.slice(1);
    if (!expanded)
        return null;
    if (!expanded.startsWith('/'))
        expanded = `${fromFile.slice(0, fromFile.lastIndexOf('/') + 1)}${expanded}`;
    // Normalised, so that the same file is the same however it was reached
    const parts = [];
    for (const part of expanded.split('/')) {
        if (part === '' || part === '.')
            continue;
        if (part === '..')
            parts.pop();
        else
            parts.push(part);
    }
    return `/${parts.join('/')}`;
}

// Whether an action of a map line is one a row stands for (see the top of this file)
export function actionMatches(pattern, action) {
    const want = String(pattern).trim().split(/\s+/);
    const have = String(action).trim().split(/\s+/);
    if (want[0] !== have[0])
        return false;
    const words = new Set([...have, ...have.map(word => word.slice(word.lastIndexOf('/') + 1))]);
    return want.slice(1).every(word => (word.endsWith('*') && word.length > 1
        ? have.some(w => w.startsWith(word.slice(0, -1))) : words.has(word)));
}

// The rows of kitty's file, with the keys as the config lines (in kitty's order, includes in their place) set them:
// a key the config maps wins over kitty's default for it, the last line over earlier ones, and a row shows the key its
// own action was mapped to last, or else its first default that still does it. [{label, accelerator, note}]
export function kittyRows(data, statements = []) {
    let kittyMod = 'ctrl+shift';
    let cleared = false;
    const maps = [];
    for (const statement of statements.slice(0, MAX_MAPS)) {
        if (statement.kind === 'kitty_mod' && kittyKey(`${statement.value}+x`, 'ctrl+shift')) {
            kittyMod = statement.value;
        } else if (statement.kind === 'clear') {
            cleared = true;
            maps.length = 0;
        } else if (statement.kind === 'map') {
            maps.push(statement);
        }
    }
    // kitty resolves kitty_mod once its config is read, so its last value counts for every line
    const keymap = new Map();
    if (!cleared) {
        data.shortcuts.forEach((row, index) => {
            for (const key of list(row.keys)) {
                const normal = kittyKey(key, kittyMod);
                if (normal && !keymap.has(normal))
                    keymap.set(normal, {row: index, order: -1});
            }
        });
    }
    // A key the card cannot show still takes the key from what it did before
    maps.forEach((statement, order) => {
        const normal = kittyKey(statement.key, kittyMod);
        if (!normal)
            return;
        keymap.delete(normal);
        if (kittyAccelerator(normal))
            keymap.set(normal, {action: statement.action, order});
    });
    // The keys by what they do, so that each action is matched once a row
    const byAction = new Map();
    const defaults = [];
    for (const [key, to] of keymap) {
        if (to.action === undefined) {
            defaults.push([key, to]);
        } else {
            if (!byAction.has(to.action))
                byAction.set(to.action, []);
            byAction.get(to.action).push([key, to]);
        }
    }
    const rows = data.shortcuts.map((row, index) => {
        const mine = defaults.filter(([, to]) => to.row === index);
        for (const [action, keys] of byAction) {
            if (list(row.actions).some(pattern => actionMatches(pattern, action)))
                mine.push(...keys);
        }
        // The config's own lines first, the last of them first; then kitty's defaults in the file's order. A key of the
        // keypad comes after the others, which are the ones a person reaches for
        const keypad = key => (/(^|\+)kp_/.test(key) ? 1 : 0);
        mine.sort((a, b) => keypad(a[0]) - keypad(b[0]) || b[1].order - a[1].order);
        const shown = mine.map(([key]) => kittyAccelerator(key)).find(Boolean) ?? null;
        return {label: row.label, accelerator: shown, note: row.note ?? null};
    });
    return cap(rows);
}

// The rows of any file: kitty's read with its config's lines, the others with their app's settings
export function rowsOf(data, statements = [], settings = {}) {
    return data.config === 'kitty' ? kittyRows(data, statements) : fileRows(data, settings);
}
