// Open with what you chose (R8-13), what needs no screen: reading GTK's list of recent files for what Files opened, and
// with what; the key a kind of file is counted under; which app a line names. Kept free of GNOME Shell's imports, so
// that build_files/shared/test-r8-apps.mjs runs the same code under node.
//
// Files (org.gnome.Nautilus) writes each file it opens into ~/.local/share/recently-used.xbel, under its own name, with
// the command line of the app it opened the file with and the time. Only those lines are read here, and only three
// things are taken from each: the file's kind (its MIME type), that command line and the time. The file's own name and
// place are never read out of the text.

// The names Files writes its lines under
export const FILES = ['org.gnome.Nautilus'];
// Opened with the same other app this many times, Files' choice is offered
export const ASK_AFTER = 2;
// What the counts are kept under in the shared tally (modules/lib/tally.js): one type a kind of file, and one for the
// kinds never to ask about again
export const NEVER = 'open-never';
const PREFIX = 'open-';

const MIME = /^[a-z0-9][a-z0-9.+-]{0,63}\/[a-z0-9][a-z0-9.+-]{0,127}$/i;
const TIME = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?Z$/;
const ENTITIES = {amp: '&', apos: "'", quot: '"', lt: '<', gt: '>'};

function unescape(text) {
    return text.replace(/&(amp|apos|quot|lt|gt);/g, (whole, name) => ENTITIES[name]);
}

// The command line as Files wrote it, its quotes taken off
function commandOf(exec) {
    const line = unescape(exec).trim();
    return line.length > 1 && line.startsWith("'") && line.endsWith("'") ? line.slice(1, -1) : line;
}

// What Files opened since a time (an ISO time; '' for everything), and the newest time of any line:
// {latest, opens: [{mime, command, at}]}, oldest first
export function readOpens(text, since = '') {
    const opens = [];
    let latest = since;
    for (const [block] of String(text ?? '').matchAll(/<bookmark\s[^>]*>[\s\S]*?<\/bookmark>/g)) {
        let mime = null;
        for (const [, attributes] of block.matchAll(/<bookmark:application\s([^>]*?)\/?>/g)) {
            // The three attributes wanted, in one pass over the tag (it can have more, in any order)
            let at = '', name = '', exec = '';
            for (const [, key, value] of attributes.matchAll(/\b(modified|name|exec)="([^"]*)"/g)) {
                if (key === 'modified')
                    at = value;
                else if (key === 'name')
                    name = value;
                else
                    exec = value;
            }
            if (!TIME.test(at))
                continue;
            if (at > latest)
                latest = at;
            // Most of the list is older than the last read: nothing more is looked at for it
            if (at <= since || !FILES.includes(name))
                continue;
            mime ??= /<mime:mime-type\s+type="([^"]*)"/.exec(block)?.[1] ?? '';
            if (!MIME.test(mime))
                continue;
            const command = commandOf(exec);
            if (command)
                opens.push({mime: mime.toLowerCase(), command, at});
        }
    }
    opens.sort((a, b) => (a.at < b.at ? -1 : a.at > b.at ? 1 : 0));
    return {latest, opens};
}

// A short, steady mark of a text (FNV-1a), so that two long kinds cut to the same words stay apart
function mark(text) {
    let hash = 0x811c9dc5;
    for (const c of text) {
        hash ^= c.codePointAt(0);
        hash = Math.imul(hash, 0x01000193) >>> 0;
    }
    return hash.toString(36).padStart(7, '0');
}

// The tally's type for a kind of file: "open-text-markdown", and for one too long for a type its first words and a
// mark of the whole; null for what is not a MIME type
export function kindKey(mime) {
    if (!MIME.test(mime ?? ''))
        return null;
    const lower = mime.toLowerCase();
    let key = `${PREFIX}${lower.replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '')}`;
    if (key.length > 40)
        key = `${key.slice(0, 32).replace(/-$/, '')}-${mark(lower)}`;
    return key === NEVER ? null : key;
}

// The tally's app id for an app: its desktop file's id less .desktop; null for one that could be a path
export function appKey(id) {
    const key = String(id ?? '').replace(/\.desktop$/, '');
    return /^[A-Za-z0-9_][A-Za-z0-9_.+-]{0,127}$/.test(key) && !key.includes('..') ? key : null;
}

// Which app a command line is: of candidates [{id, commandline, executable}], the one whose command line it is, else the
// one whose Flatpak id or program it names; null for none
export function appOfCommand(command, candidates) {
    const squash = line => String(line ?? '').trim().replace(/\s+/g, ' ');
    const exact = candidates.find(app => app.commandline && squash(app.commandline) === squash(command));
    if (exact)
        return exact;
    const words = squash(command).split(' ');
    const flatpak = words[0]?.endsWith('/flatpak') || words[0] === 'flatpak';
    if (flatpak) {
        return candidates.find(app => {
            const base = String(app.id ?? '').replace(/\.desktop$/, '');
            return base && words.includes(base);
        }) ?? null;
    }
    const program = words[0]?.split('/').pop();
    return candidates.find(app => program && String(app.executable ?? '').split('/').pop() === program) ?? null;
}
