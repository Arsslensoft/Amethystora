// Share, one sheet (R9-05): what is being shared, and which of the ways to send it work now. Plain functions of what they are
// given, with no GNOME in them, so that a suite can run them: the sheet (sharesheet.js) draws what they answer, and
// share.js does what a way says. Nothing here reads a file, a setting or the screen.
//
// A thing to share is one of three kinds:
//   files  one or more regular files, as absolute paths
//   link   one web address (http or https)
//   text   a short note
//
// The ways are the ones the image already has, gathered, and none of them is new: the phone link (amethystora-phone send),
// GNOME Network Displays, the mail application, Warp (amethystora-send-anyone), a QR code, and the clipboard and a folder.

// The most that is taken at once, and the longest of each, so that a caller cannot make the sheet large
export const MAX_ITEMS = 100;
export const MAX_PATH = 4096;
export const MAX_LINK = 8192;
export const MAX_TEXT = 64 * 1024;
// A QR code holds this much (tools/qr.js QR_LONGEST), a mail's body this much
export const QR_BYTES = 1000;
export const MAIL_BODY = 2000;

const ENCODER = new TextEncoder();

// Whether a string has a character that makes a name lie or be unreadable: a control character, a NUL, a C1 control, a line or
// paragraph separator, or a format character (the right-to-left override that turns photo<U+202E>gpj.sh into "photohs.jpg")
function plainName(text) {
    return !/[\u0000-\u001f\u007f-\u009f\u2028\u2029\p{Cf}]/u.test(text);
}

// Where a file may not be shared from, by the path itself: the kernel's and the system's own places, which a name can reach and a
// person's files are never in (/proc/self/environ is the shell's environment), except the folders where the portals and GVFS put what
// a person opened (/run/user/UID/doc, /run/user/UID/gvfs) and the drives the person mounted (/run/media/USER). A path with a `.` or `..`
// part, or an empty one, is not looked at further. The caller gives the real path: a folder that is a link is resolved first, so that
// /var/run/... (a link to /run) and a link into /proc are seen for what they are.
export function pathAllowed(path, runtimeDir = '', user = '') {
    if (typeof path !== 'string' || !path.startsWith('/'))
        return false;
    const parts = path.split('/').slice(1);
    if (parts.some((part, at) => part === '.' || part === '..' || (part === '' && at < parts.length - 1)))
        return false;
    const first = parts[0];
    if (first === 'proc' || first === 'sys' || first === 'dev')
        return false;
    if (first === 'run') {
        const here = runtimeDir !== '' && path.startsWith(`${runtimeDir}/`) ? path.slice(runtimeDir.length + 1).split('/')[0] : '';
        // A drive of the person's own (udisks mounts removable drives under /run/media/USER/LABEL); another account's is no place
        return here === 'doc' || here === 'gvfs' || (user !== '' && /^[A-Za-z0-9_][A-Za-z0-9_.-]*$/.test(user) && parts[1] === 'media' && parts[2] === user && parts.length > 4);
    }
    return true;
}

// A folder's real path: each part of it that is a link is followed (at most so many links, so a loop ends), the parts one
// after another, as the kernel walks them: a `..` in a link's target goes up from where the walk has got to, not from the
// words before it, which may themselves name a link. LOOK answers, for a path, the target of the link there or null for
// anything else, and throws where it cannot be read. Null then, and when the links go on.
export async function walkLinks(dir, look, most = 24) {
    const done = [];
    const rest = dir.split('/').filter(part => part !== '');
    let hops = 0;
    while (rest.length > 0) {
        const part = rest.shift();
        if (part === '.')
            continue;
        if (part === '..') {
            done.pop();
            continue;
        }
        let target;
        try {
            target = await look(`/${[...done, part].join('/')}`);
        } catch {
            return null;
        }
        if (target === null) {
            done.push(part);
            continue;
        }
        if (++hops > most || !target)
            return null;
        // A relative target goes on from the folder the link is in, an absolute one from the root
        if (target.startsWith('/'))
            done.length = 0;
        rest.unshift(...target.split('/').filter(p => p !== ''));
    }
    return `/${done.join('/')}`;
}

// An address, if it is one web address and nothing else (connect.js address() is the same rule for the phone link)
export function webAddress(text) {
    const candidate = typeof text === 'string' ? text.trim() : '';
    if (candidate === '' || candidate.length > MAX_LINK || /[\s\p{Cc}\p{Cf}]/u.test(candidate))
        return null;
    return /^https?:\/\/[^/?#]+/i.test(candidate) ? candidate : null;
}

// What a caller handed over, as one thing to share. ITEMS are absolute paths, file: addresses (decoded by FILENAME, which
// answers a path or null) or one web address; a thing of another kind than the first is left out and counted. Returns
// {kind, items, left} or null when nothing usable was given.
export function classify(items, filenameOf, runtimeDir = '', user = '') {
    if (!Array.isArray(items) || items.length === 0)
        return null;
    let kind = null;
    const taken = [];
    let left = 0;
    for (const item of items.slice(0, MAX_ITEMS * 2)) {
        if (typeof item !== 'string' || item === '' || item.length > MAX_LINK) {
            left++;
            continue;
        }
        let path = null;
        let link = null;
        if (item.startsWith('/')) {
            path = item;
        } else if (/^file:/i.test(item)) {
            path = filenameOf(item);
        } else {
            link = webAddress(item);
        }
        if (path !== null && (typeof path !== 'string' || !path.startsWith('/') || path.length > MAX_PATH || !plainName(path) ||
            !pathAllowed(path, runtimeDir, user)))
            path = null;
        const mine = path !== null ? 'files' : link !== null ? 'link' : null;
        if (mine === null || (kind !== null && kind !== mine) || (mine === 'link' && taken.length > 0) || taken.length >= MAX_ITEMS) {
            left++;
            continue;
        }
        kind = mine;
        taken.push(path ?? link);
    }
    return taken.length > 0 ? {kind, items: taken, left: left + Math.max(0, items.length - MAX_ITEMS * 2)} : null;
}

// A note to share: not empty, not too long
export function classifyText(text) {
    if (typeof text !== 'string' || text.trim() === '' || ENCODER.encode(text).length > MAX_TEXT)
        return null;
    return {kind: 'text', items: [text], left: 0};
}

// The words of a path for the sheet's title: the last part only, never the folder it is in
export function baseName(path) {
    const at = path.lastIndexOf('/');
    return at >= 0 && at < path.length - 1 ? path.slice(at + 1) : path;
}

// A file's address, for the clipboard and for a mail: file:// with the path percent-encoded as GLib does for a name
export function fileUri(path) {
    return `file://${path.split('/').map(part => encodeURIComponent(part).replace(/[!'()*]/g, c => `%${c.charCodeAt(0).toString(16).toUpperCase()}`)).join('/')}`;
}

// What the clipboard is given for files, in the form Files pastes ("copy", then an address a line)
export function copiedFiles(paths) {
    return `copy\n${paths.map(fileUri).join('\n')}`;
}

// Whether Mail can carry a thing: files are attached, a link or a note goes in the body, which has a limit
export function fitsMail(kind, items) {
    return kind === 'files' || (items.length === 1 && items[0].length <= MAIL_BODY);
}

// The ways, in the order the sheet shows them: those that work now first (a row's `ready`), each group in this fixed order.
// KIND is files, link or text; HAVE says what this machine has now:
//   phones      the devices a file can be sent to now: [{type}] (type phone, tablet, laptop, desktop or tv)
//   tv          'ready' when GNOME Network Displays is there, 'setup' when its tile is on and it is not, else absent
//   mail        a mail application is the default for mailto:
//   anyone      'ready' when Send to anyone is set up, 'setup' when it is offered and not set up yet, else absent
//   qr          a QR code can be drawn (qrencode is there)
//   save        a folder can be chosen (the file chooser portal answers)
//   mailFits    the thing fits a mail (fitsMail); absent counts as fitting
// Returns [{id, ready, why?}] with id one of phone, computer, tv, mail, anyone, qr, copy, save; why says what a way that is not
// ready lacks when that is not just setting up: 'long' (a note or link too long for a mail).
export function ways(kind, have) {
    const list = [];
    const phones = have.phones ?? [];
    const near = type => phones.filter(device => device.type === type || (type === 'phone' && device.type === 'tablet')
        || (type === 'computer' && (device.type === 'laptop' || device.type === 'desktop')));
    const carries = kind === 'files' || kind === 'link';
    if (carries) {
        list.push({id: 'phone', ready: near('phone').length > 0});
        if (kind === 'files')
            list.push({id: 'computer', ready: near('computer').length > 0});
    }
    if (kind === 'files' && (have.tv === 'ready' || have.tv === 'setup'))
        list.push({id: 'tv', ready: have.tv === 'ready'});
    list.push(have.mailFits === false ? {id: 'mail', ready: false, why: 'long'} : {id: 'mail', ready: have.mail === true});
    if (kind === 'files' && (have.anyone === 'ready' || have.anyone === 'setup'))
        list.push({id: 'anyone', ready: have.anyone === 'ready'});
    if (kind !== 'files' && have.qr === true)
        list.push({id: 'qr', ready: true});
    list.push({id: 'copy', ready: true});
    if (kind === 'files')
        list.push({id: 'save', ready: have.save === true});
    // Stable: those that work now first, then those that need setting up, each in the order above
    return [...list.filter(way => way.ready), ...list.filter(way => !way.ready)];
}

// Whether a thing fits a QR code
export function fitsQr(kind, items) {
    return kind !== 'files' && ENCODER.encode(items[0] ?? '').length <= QR_BYTES;
}

// What xdg-email would read as more than the one path (see command)
export const mailSplits = path => /[,\\]/.test(path);

// The command for a way that starts a program: an argument vector, never a shell string. Returns null for a way that is done
// inside the shell (copy, qr, save, and tv, which starts the app itself) or that cannot be done with this thing.
// DEVICES are the phones the sheet knows ([{id, type}], ids already known to be safe on a command line).
export function command(id, kind, items, devices = []) {
    const safe = text => typeof text === 'string' && text !== '' && !text.startsWith('-') && plainName(text);
    switch (id) {
    case 'phone':
    case 'computer': {
        const of = devices.filter(device => (id === 'phone' ? ['phone', 'tablet'] : ['laptop', 'desktop']).includes(device.type));
        // One device of the kind: that one. Several, or none known: the window asks which.
        const target = of.length === 1 ? ['--device', of[0].id] : [];
        if (kind === 'text' || items.length === 0 || !items.every(safe))
            return null;
        return ['/usr/bin/amethystora-phone', 'send', ...target, '--', ...items];
    }
    case 'mail':
        if (kind === 'files')
            // xdg-email writes a Thunderbird's attachments as one field, the paths as they are, separated by commas: a
            // comma in a path adds an attachment or a field of whoever named the folder, a blind copy among them, and a
            // backslash is read as an escape that can spell that comma (audit 2026-12-23, H-3)
            return items.every(item => safe(item) && !mailSplits(item))
                ? ['/usr/bin/xdg-email', ...items.flatMap(item => ['--attach', item])] : null;
        if (items.length !== 1 || items[0].length > MAIL_BODY)
            return null;
        return ['/usr/bin/xdg-email', '--body', items[0]];
    case 'anyone':
        return kind === 'files' && items.every(safe)
            ? ['/usr/libexec/amethystora-in-terminal', '/usr/libexec/amethystora-send-anyone', 'send', '--', ...items] : null;
    default:
        return null;
    }
}
