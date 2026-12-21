// The second keys of the layouts that lack a key (modules/lib/keylayout.js, R9-01): which key of the keys schema is bound for a
// name on a layout, whatever the person has set. Plain functions, checked under node:
//   node build_files/shared/test-keylayout.mjs
const UI = '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules';
const {ALTERNATES, baseOf, keyFor, listed} = await import(`${UI}/lib/keylayout.js`);

const failures = [];
let count = 0;
function same(what, got, want) {
    count++;
    if (JSON.stringify(got) !== JSON.stringify(want))
        failures.push(`${what}: expected ${JSON.stringify(want)}, got ${JSON.stringify(got)}`);
}

same('the layout of a source', [baseOf('fr'), baseOf('fr+oss'), baseOf('ara+azerty'), baseOf(''), baseOf(undefined), baseOf(5)], ['fr', 'fr', 'ara', '', '', '']);

const MODE = 'notification-mode';
const DEFAULT = ["<Super>apostrophe"];
const ALT = ["<Super>k"];
same('no layout known: the key itself', keyFor(MODE, DEFAULT, ALT, ''), MODE);
same('US and the layouts of the spike that are free', ['us', 'us+dvorak', 'de', 'es', 'it', 'ch+fr', 'gb'].map(id => keyFor(MODE, DEFAULT, ALT, id)), Array(7).fill(MODE));
same('French, Belgian and Arabic (Super+4, Super+M)', ['fr', 'fr+oss', 'be', 'ara', 'ara+azerty'].map(id => keyFor(MODE, DEFAULT, ALT, id)),
    Array(5).fill('notification-mode-alt'));
same('a variant alone: Italian on a Mac keyboard, not the plain one', [keyFor(MODE, DEFAULT, ALT, 'it+mac'), keyFor(MODE, DEFAULT, ALT, 'it')],
    ['notification-mode-alt', MODE]);
same('a key a person chose is theirs, on every layout', ['us', 'fr', 'ara'].map(id => keyFor(MODE, ['<Super>n'], ALT, id)), [MODE, MODE, MODE]);
same('two keys set are theirs too', keyFor(MODE, DEFAULT.concat(['<Super>n']), ALT, 'fr'), MODE);
same('the default in other letters is still the default', keyFor(MODE, ['<Super>APOSTROPHE'], ALT, 'fr'), 'notification-mode-alt');
same('turned off, off on every layout', ['us', 'fr'].map(id => keyFor(MODE, [], ALT, id)), [null, null]);
same('an empty string is an empty list', keyFor(MODE, [''], ALT, 'us'), null);
same('the second key emptied: no key on a layout that needs it, the first elsewhere', [keyFor(MODE, DEFAULT, [], 'fr'), keyFor(MODE, DEFAULT, [], 'us')], [null, MODE]);
// The leader (R9-07): Super+; is Super+. on French, Super+4 on Russian, Super++ on Japanese
const LEADER = ['<Super>semicolon'];
same('the leader on the layouts that lack Super+;', ['fr', 'be', 'ru', 'jp', 'ua', 'bg', 'lt+std', 'fr+oss'].map(id => keyFor('leader', LEADER, ['<Super>j'], id)),
    Array(8).fill('leader-alt'));
same('the leader where Super+; is free', ['us', 'us+dvorak', 'de', 'gb', 'ara', 'it', 'es', 'ch'].map(id => keyFor('leader', LEADER, ['<Super>j'], id)), Array(8).fill('leader'));
same('the two keys are told apart: Arabic needs the notification key\'s second only', [keyFor(MODE, DEFAULT, ALT, 'ara'), keyFor('leader', LEADER, ['<Super>j'], 'ara')],
    ['notification-mode-alt', 'leader']);
same('a key without a second one is itself', keyFor('plain-paste', ['<Super><Alt>v'], [], 'fr'), 'plain-paste');
same('listed', [listed(MODE, 'fr'), listed(MODE, 'fr+bepo'), listed(MODE, 'us'), listed(MODE, ''), listed(MODE, null), listed('nothing', 'fr')],
    [true, true, false, false, false, false]);
for (const [name, entry] of Object.entries(ALTERNATES)) {
    same(`${name}: its second key is not its first`, entry.alt !== name && entry.primary.startsWith('<Super>') && entry.layouts.length > 0, true);
    same(`${name}: no layout twice`, new Set(entry.layouts).size, entry.layouts.length);
}

if (failures.length) {
    for (const failure of failures)
        console.error(failure);
    throw new Error(`${failures.length} of ${count} checks failed`);
}
(globalThis.print ?? console.log)(`test-keylayout: ${count} checks ok`);
