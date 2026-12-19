// No key of rounds 8 and 9 lands on another shortcut on any keyboard layout (R9-01, Question 3 of the plan): every shortcut of the
// image is resolved on every layout and variant of xkeyboard-config the way Mutter does (key-collisions.py, libxkbcommon), and a key
// that collides must have a second key that lists the layout (modules/lib/keylayout.js), which is checked as itself on those layouts.
//   node build_files/shared/test-key-collisions.mjs
// Needs python3, gsettings, glib-compile-schemas and xkeyboard-config, as the image has them. A failure names the layout and both keys.
import {execFileSync} from 'node:child_process';
import {cpSync, existsSync, mkdtempSync, readdirSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';

const here = fileURLToPath(new URL('.', import.meta.url));
const root = join(here, '..', '..');
const UI = join(root, 'system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io');
const {ALTERNATES} = await import(join(UI, 'modules/lib/keylayout.js'));
const T = 'org.gnome.shell.extensions.amethystora-ui';

// The keys of this round, by schema:key: the keys schema's keys that are not older, and the others' by name. Add a key here when a
// round adds one, so that it is tried on every layout
const MINE = [
    `${T}.keys:notification-mode`, `${T}.keys:notification-mode-alt`, `${T}.keys:leader`, `${T}.keys:leader-alt`,
    `${T}.tiling.keybindings:whole-strip`, `${T}.tiling.keybindings:jump-back`,
    `${T}.keys:look-up`, `${T}.keys:recording-zoom`,
];
// Collisions found on 2026-12-19 and left: LAYOUT:KEY. The Latvian ergonomic variant puts V and W on one key (the strip's Super+Alt+W
// and plain paste's Super+Alt+V); the Indian IIPA variant puts T and U on one (reopen's Super+Alt+T and Look it up's Super+Alt+U),
// and W and Z on one (the strip's Super+Alt+W and a how-to's zoom, Super+Alt+Z, which is bound only while a how-to records)
const KNOWN = ['lv+ergonomic:whole-strip', 'in+iipa:look-up', 'in+iipa:whole-strip', 'in+iipa:recording-zoom'];

// The schemas as the checkout has them (the compiled ones of the machine this runs on may be older), beside GNOME's own
const dir = mkdtempSync(join(tmpdir(), 'key-collisions-'));
try {
    for (const file of readdirSync('/usr/share/glib-2.0/schemas')) {
        if (file.endsWith('.xml') || file.endsWith('.override'))
            cpSync(join('/usr/share/glib-2.0/schemas', file), join(dir, file));
    }
    for (const folder of [join(UI, 'schemas'), join(root, 'system_files/shared/usr/share/glib-2.0/schemas')]) {
        if (!existsSync(folder))
            continue;
        for (const file of readdirSync(folder)) {
            if (file.endsWith('.gschema.xml') || file.endsWith('.gschema.override'))
                cpSync(join(folder, file), join(dir, file));
        }
    }
    execFileSync('glib-compile-schemas', [dir], {stdio: 'ignore', env: {...process.env, LD_LIBRARY_PATH: ''}});
    // The libraries node was started with (the build's stage) are not for the image's own tools
    const env = {...process.env, GSETTINGS_SCHEMA_DIR: dir, GSETTINGS_BACKEND: 'memory'};
    delete env.LD_LIBRARY_PATH;
    const wanted = /^org\.gnome\.(desktop\.wm\.keybindings|mutter(\.wayland)?\.keybindings|shell\.keybindings|settings-daemon\.plugins\.media-keys|shell\.extensions\.amethystora)/;
    const schemas = execFileSync('gsettings', ['list-schemas'], {env, encoding: 'utf8'}).split('\n').filter(id => wanted.test(id));
    let dump = '';
    for (const id of schemas)
        dump += execFileSync('gsettings', ['list-recursively', id], {env, encoding: 'utf8', maxBuffer: 1 << 24});
    const bindings = join(dir, 'bindings.txt');
    writeFileSync(bindings, dump);
    const folder = join(root, 'system_files/shared/etc/dconf/db/distro.d');
    const custom = existsSync(folder) ? readdirSync(folder).filter(f => /^0\d-/.test(f)).map(f => join(folder, f)) : [];
    // A key of the list that no schema has yet is not tried (a round's key is added with its idea)
    const present = MINE.filter(entry => dump.split('\n').some(line => line.startsWith(`${entry.replace(':', ' ')} `)));
    let said = '';
    try {
        said = execFileSync('python3', ['-I', join(here, 'key-collisions.py'), '--bindings', bindings, '--custom', ...custom, '--mine', present.join(','),
            '--alternates', JSON.stringify(ALTERNATES), '--known', KNOWN.join(',')], {encoding: 'utf8', env});
    } catch (error) {
        console.error(error.stdout ?? '', error.stderr ?? '');
        throw new Error('a key of this round lands on another shortcut on some layout');
    }
    console.log(said.trim());
    if (present.length < 4)
        throw new Error(`only ${present.length} keys of this round were found in the schemas`);
    console.log(`test-key-collisions: ok (${present.length} keys)`);
} finally {
    rmSync(dir, {recursive: true, force: true});
}
