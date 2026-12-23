// What a developer types to have read (D15): a JWT, base64, a Unix time, a UUID, a number in another base, a URL's
// escapes, a hash, a cron line, an HTTP status, a colour. Everything is worked out here, from the text alone; nothing is
// run, fetched or kept. No GNOME import, so that the tests run it in node: what needs one (hashes, a new UUID) is passed in.
//
// devAnswers(text, {now, hash, uuid, locale, _}) returns [{name, description, copy, secret}]. `secret` marks what was
// decoded out of something that may be a token or a password: it must never enter the clipboard history.

// What is read at most: a pasted token is a few kilobytes
const MOST = 16384;
const SHOWN = 160;
const HASHES = ['md5', 'sha1', 'sha256', 'sha512'];

const format = (text, ...values) => text.replace(/%s/g, () => String(values.shift()));
const short = text => text.length > SHOWN ? `${text.slice(0, SHOWN - 1)}…` : text;

// Base64 and base64url to the bytes, or null
export function fromBase64(text) {
    const clean = text.replace(/-/g, '+').replace(/_/g, '/').replace(/=+$/, '');
    if (!/^[A-Za-z0-9+/]*$/.test(clean) || clean.length % 4 === 1)
        return null;
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
    const bytes = [];
    let bits = 0, count = 0;
    for (const char of clean) {
        bits = ((bits << 6) | alphabet.indexOf(char)) & 0xffffff;
        count += 6;
        if (count >= 8) {
            count -= 8;
            bytes.push((bits >> count) & 0xff);
        }
    }
    return new Uint8Array(bytes);
}

export function toBase64(text) {
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
    const bytes = new TextEncoder().encode(text);
    let out = '';
    for (let i = 0; i < bytes.length; i += 3) {
        const chunk = (bytes[i] << 16) | ((bytes[i + 1] ?? 0) << 8) | (bytes[i + 2] ?? 0);
        const left = bytes.length - i;
        out += alphabet[chunk >> 18] + alphabet[(chunk >> 12) & 63] +
            (left > 1 ? alphabet[(chunk >> 6) & 63] : '=') + (left > 2 ? alphabet[chunk & 63] : '=');
    }
    return out;
}

// The bytes as text, when they are text a person reads: UTF-8, no control character but the ends of lines and tabs
function readable(bytes) {
    if (!bytes?.length)
        return null;
    try {
        const text = new TextDecoder('utf-8', {fatal: true}).decode(bytes);
        return /^[^\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f-\u009f]*$/.test(text) ? text : null;
    } catch {
        return null;
    }
}

const oneLine = text => text.replace(/\s+/g, ' ').trim();

function date(ms, {locale}) {
    const at = new Date(ms);
    return Number.isNaN(at.getTime()) ? null
        : at.toLocaleString(locale, {dateStyle: 'medium', timeStyle: 'medium'});
}

// "in 3 days", "2 hours ago"
function relative(ms, {now, locale}) {
    const seconds = Math.round((ms - now) / 1000);
    const format_ = new Intl.RelativeTimeFormat(locale, {numeric: 'auto'});
    for (const [unit, size] of [['year', 31557600], ['month', 2629800], ['day', 86400], ['hour', 3600], ['minute', 60]]) {
        if (Math.abs(seconds) >= size)
            return format_.format(Math.trunc(seconds / size), unit);
    }
    return format_.format(seconds, 'second');
}

function jwt(text, tools) {
    const {_} = tools;
    const match = /^(?:bearer\s+)?(eyJ[A-Za-z0-9_-]+)\.([A-Za-z0-9_-]+)\.([A-Za-z0-9_-]*)$/i.exec(text);
    if (!match)
        return null;
    const parts = [match[1], match[2]].map(part => {
        try {
            const value = JSON.parse(readable(fromBase64(part)));
            return value && typeof value === 'object' && !Array.isArray(value) ? value : null;
        } catch {
            return null;
        }
    });
    if (parts.includes(null))
        return null;
    const [header, payload] = parts;
    const times = [];
    for (const [claim, word] of [['exp', _('expires')], ['iat', _('issued')], ['nbf', _('not before')]]) {
        if (!Number.isFinite(payload[claim]))
            continue;
        const at = payload[claim] * 1000;
        const when = date(at, tools);
        if (when)
            times.push(`${claim === 'exp' && at < tools.now ? _('expired') : word} ${when} (${relative(at, tools)})`);
    }
    return [
        {
            name: short(oneLine(JSON.stringify(payload))),
            description: [_('Token claims, not verified'), ...times].join(' · '),
            copy: JSON.stringify(payload, null, 2),
            secret: true,
        },
        {
            name: short(oneLine(JSON.stringify(header))),
            description: _('Token header'),
            copy: JSON.stringify(header, null, 2),
            secret: true,
        },
    ];
}

function base64(text, {_}) {
    let match = /^(?:base64|b64)\s+(.+)$/is.exec(text);
    if (match)
        return [{name: short(toBase64(match[1])), description: _('Base64 of what you typed'), copy: toBase64(match[1]), secret: false}];
    match = /^(?:base64d|b64d|unbase64)\s+([A-Za-z0-9+/_-]+={0,2})$/i.exec(text);
    // Alone, only what can hardly be a word: long, and with a digit or a sign of base64 among letters of both cases
    const alone = !match && /^[A-Za-z0-9+/_-]{16,}={0,2}$/.test(text) && /[a-z]/.test(text) && /[A-Z]/.test(text) &&
        /[0-9+=]/.test(text);
    if (!match && !alone)
        return null;
    const bytes = fromBase64(match ? match[1] : text);
    const decoded = readable(bytes);
    if (decoded !== null)
        return [{name: short(oneLine(decoded)), description: _('Decoded from base64'), copy: decoded, secret: true}];
    if (!match || !bytes)
        return null;
    const hex = [...bytes].map(byte => byte.toString(16).padStart(2, '0')).join('');
    return [{name: short(hex), description: format(_('Decoded from base64: %s bytes, not text'), bytes.length), copy: hex, secret: true}];
}

function epoch(text, tools) {
    const {_} = tools;
    if (/^(?:epoch|unixtime)$/i.test(text)) {
        const seconds = `${Math.floor(tools.now / 1000)}`;
        return [{name: seconds, description: _('Unix time now'), copy: seconds, secret: false}];
    }
    const match = /^(\d{10}|\d{13}|\d{16})$/.exec(text);
    if (!match)
        return null;
    const [ms, unit] = match[1].length === 10 ? [Number(match[1]) * 1000, _('seconds')]
        : match[1].length === 13 ? [Number(match[1]), _('milliseconds')] : [Number(match[1].slice(0, 13)), _('microseconds')];
    // 2000 to 2100: any other number of that many digits is a number
    if (ms < 946684800000 || ms >= 4102444800000)
        return null;
    return [{
        name: date(ms, tools), description: format(_('Unix time in %s, %s'), unit, relative(ms, tools)),
        copy: new Date(ms).toISOString(), secret: false,
    }];
}

function uuid(text, tools) {
    const {_} = tools;
    if (/^uuid(?:gen|v4)?$/i.test(text)) {
        const made = tools.uuid();
        return [{name: made, description: _('A new random UUID'), copy: made, secret: false}];
    }
    const match = /^([0-9a-f]{8})-([0-9a-f]{4})-([1-8])([0-9a-f]{3})-([89ab][0-9a-f]{3})-[0-9a-f]{12}$/i.exec(text);
    if (!match)
        return null;
    const [, first, second, version, third] = match;
    let ms = null;
    if (version === '7')
        ms = parseInt(first + second, 16);
    else if (version === '1' || version === '6') {
        const hex = version === '1' ? third + second + first : first + second + third;
        // 100 ns since 15 October 1582
        ms = Number(BigInt(`0x${hex}`) / 10000n - 12219292800000n);
    }
    const when = ms === null ? null : date(ms, tools);
    return [{
        name: format(_('UUID version %s'), version),
        description: when ? format(_('made %s (%s)'), when, relative(ms, tools)) : _('carries no time'),
        copy: when ? new Date(ms).toISOString() : text.toLowerCase(), secret: false,
    }];
}

function bases(text) {
    const match = /^(?:(0x[0-9a-f]+|0b[01]+|0o[0-7]+)|(hex|bin|oct|dec)\s+(\d+|0x[0-9a-f]+|0b[01]+|0o[0-7]+))$/i.exec(text);
    if (!match || text.length > 80)
        return null;
    const value = BigInt((match[1] ?? match[3]).toLowerCase());
    const all = {dec: value.toString(10), hex: `0x${value.toString(16)}`, oct: `0o${value.toString(8)}`, bin: `0b${value.toString(2)}`};
    const wanted = match[2]?.toLowerCase() ?? (/^0x/i.test(match[1]) ? 'dec' : 'hex');
    return [{
        name: all[wanted], description: Object.entries(all).filter(([key]) => key !== wanted).map(([, shown]) => short(shown)).join(' · '),
        copy: all[wanted], secret: false,
    }];
}

function url(text, {_}) {
    let match = /^urlencode\s+(.+)$/is.exec(text);
    if (match) {
        const encoded = encodeURIComponent(match[1]);
        return [{name: short(encoded), description: _('URL encoded'), copy: encoded, secret: false}];
    }
    match = /^urldecode\s+(\S+)$/i.exec(text);
    if (!match && !/^\S*%[0-9a-f]{2}\S*$/i.test(text))
        return null;
    try {
        const decoded = decodeURIComponent(match ? match[1] : text);
        // A link's query often holds a token
        return [{name: short(oneLine(decoded)), description: _('URL decoded'), copy: decoded, secret: true}];
    } catch {
        return null;
    }
}

function hashes(text, {_, hash}) {
    const match = /^(md5|sha1|sha256|sha512)\s+(.+)$/is.exec(text);
    if (!match || !HASHES.includes(match[1].toLowerCase()))
        return null;
    const made = hash(match[1].toLowerCase(), match[2]);
    return [{name: made, description: format(_('%s of what you typed'), match[1].toUpperCase()), copy: made, secret: false}];
}

// One field of a cron line in words, or null when it is none
function cronField(field, least, most, names, _) {
    const value = part => {
        const at = names.findIndex(name => name.toLowerCase().startsWith(part.toLowerCase()));
        const number = /^\d{1,2}$/.test(part) ? Number(part) : part.length === 3 && at >= 0 ? at + least : NaN;
        // Sunday is 0 and 7
        return number >= least && number <= most ? number : null;
    };
    const named = number => names.length ? names[(number - least) % names.length] : `${number}`;
    if (field === '*')
        return '';
    const words = [];
    for (const part of field.split(',')) {
        const match = /^(\*|[A-Za-z0-9]+(?:-[A-Za-z0-9]+)?)(?:\/(\d{1,2}))?$/.exec(part);
        if (!match)
            return null;
        const [, range, step] = match;
        const ends = range === '*' ? [] : range.split('-').map(value);
        if (ends.includes(null) || (step !== undefined && Number(step) < 1))
            return null;
        const span = ends.length === 2 ? format(_('%s to %s'), named(ends[0]), named(ends[1]))
            : ends.length === 1 ? named(ends[0]) : '';
        words.push(step ? format(_('every %s%s'), step, span ? format(_(' from %s'), span) : '') : span);
    }
    return words.join(', ');
}

// The months' and days' names, English and the reader's: made once for a locale, since each is a date formatter of its own and
// the search asks on every key
const calendars = new Map();
function calendar(locale) {
    let made = calendars.get(locale);
    if (!made) {
        const month = (i, spoken) => new Date(Date.UTC(2026, i, 15)).toLocaleString(spoken, {month: 'long', timeZone: 'UTC'});
        const months = Array.from({length: 12}, (_x, i) => month(i, 'en'));
        const days = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
        made = {
            months, days,
            monthNames: months.map((name, i) => ({name, shown: month(i, locale)})),
            // 4 January 2026 was a Sunday
            dayNames: days.map((name, i) => ({name, shown: new Date(Date.UTC(2026, 0, 4 + i)).toLocaleString(locale, {weekday: 'long', timeZone: 'UTC'})})),
        };
        calendars.set(locale, made);
    }
    return made;
}

export function cron(text, {_, locale}) {
    const prefixed = /^cron\s+(.+)$/i.exec(text);
    const fields = (prefixed ? prefixed[1] : text).trim().split(/\s+/);
    if (fields.length !== 5 || (!prefixed && !(fields.some(field => field.includes('*')) && fields.every(field => /^[\d*/,A-Za-z-]+$/.test(field)))))
        return null;
    const {months, days, monthNames, dayNames} = calendar(locale);
    const [minute, hour, day, month, weekday] = [
        cronField(fields[0], 0, 59, [], _), cronField(fields[1], 0, 23, [], _), cronField(fields[2], 1, 31, [], _),
        cronField(fields[3], 1, 12, monthNames.map(entry => entry.name), _), cronField(fields[4], 0, 7, days, _),
    ];
    if ([minute, hour, day, month, weekday].includes(null))
        return null;
    const translated = (words, names) => names.reduce((said, entry) => said.split(entry.name).join(entry.shown), words);
    let when;
    if (/^\d{1,2}$/.test(fields[0]) && /^\d{1,2}$/.test(fields[1]))
        when = format(_('At %s'), `${fields[1].padStart(2, '0')}:${fields[0].padStart(2, '0')}`);
    else {
        const minutes = minute === '' ? _('every minute') : fields[0].startsWith('*/') ? format(_('every %s minutes'), fields[0].slice(2))
            : format(_('at minute %s'), minute);
        const hours = hour === '' ? '' : fields[1].startsWith('*/') ? format(_('every %s hours'), fields[1].slice(2))
            : format(_('during hour %s'), hour);
        when = [minutes, hours].filter(Boolean).join(', ');
        when = when.charAt(0).toUpperCase() + when.slice(1);
    }
    const on = [];
    if (day)
        on.push(format(_('on day %s of the month'), day));
    if (weekday)
        on.push(format(_('on %s'), translated(weekday, dayNames)));
    const parts = [when, on.join(` ${_('and')} `), month ? format(_('in %s'), translated(month, monthNames)) : ''].filter(Boolean);
    return [{name: parts.join(', '), description: _('Cron line'), copy: parts.join(', '), secret: false}];
}

const STATUS = {
    100: 'Continue', 101: 'Switching Protocols', 103: 'Early Hints', 200: 'OK', 201: 'Created', 202: 'Accepted',
    204: 'No Content', 206: 'Partial Content', 301: 'Moved Permanently', 302: 'Found', 303: 'See Other', 304: 'Not Modified',
    307: 'Temporary Redirect', 308: 'Permanent Redirect', 400: 'Bad Request', 401: 'Unauthorized', 402: 'Payment Required',
    403: 'Forbidden', 404: 'Not Found', 405: 'Method Not Allowed', 406: 'Not Acceptable', 408: 'Request Timeout',
    409: 'Conflict', 410: 'Gone', 411: 'Length Required', 412: 'Precondition Failed', 413: 'Content Too Large',
    414: 'URI Too Long', 415: 'Unsupported Media Type', 416: 'Range Not Satisfiable', 418: "I'm a teapot",
    421: 'Misdirected Request', 422: 'Unprocessable Content', 425: 'Too Early', 426: 'Upgrade Required',
    428: 'Precondition Required', 429: 'Too Many Requests', 431: 'Request Header Fields Too Large',
    451: 'Unavailable For Legal Reasons', 500: 'Internal Server Error', 501: 'Not Implemented', 502: 'Bad Gateway',
    503: 'Service Unavailable', 504: 'Gateway Timeout', 505: 'HTTP Version Not Supported', 507: 'Insufficient Storage',
    511: 'Network Authentication Required',
};

function status(text, {_}) {
    const match = /^(?:(?:http|status)\s+(\d{3})|(\d{3})\s+http)$/i.exec(text);
    const code = Number(match?.[1] ?? match?.[2]);
    if (!match || !STATUS[code])
        return null;
    const kind = [_('information'), _('success'), _('redirection'), _('the request is at fault'), _('the server is at fault')][Math.floor(code / 100) - 1];
    return [{name: `${code} ${STATUS[code]}`, description: format(_('HTTP status: %s'), kind), copy: `${code} ${STATUS[code]}`, secret: false}];
}

function colour(text, {_}) {
    let red, green, blue;
    let match = /^#([0-9a-f]{6}|[0-9a-f]{3})$/i.exec(text);
    if (match) {
        const hex = match[1].length === 3 ? [...match[1]].map(digit => digit + digit).join('') : match[1];
        [red, green, blue] = [0, 2, 4].map(at => parseInt(hex.slice(at, at + 2), 16));
    } else if ((match = /^rgb\(\s*(\d{1,3})[\s,]+(\d{1,3})[\s,]+(\d{1,3})\s*\)$/i.exec(text))) {
        [red, green, blue] = match.slice(1).map(Number);
    } else if ((match = /^hsl\(\s*(\d{1,3})(?:deg)?[\s,]+(\d{1,3})%[\s,]+(\d{1,3})%\s*\)$/i.exec(text))) {
        const [h, s, l] = [Number(match[1]) % 360, Number(match[2]) / 100, Number(match[3]) / 100];
        if (s > 1 || l > 1)
            return null;
        const channel = n => {
            const k = (n + h / 30) % 12;
            return Math.round(255 * (l - s * Math.min(l, 1 - l) * Math.max(-1, Math.min(k - 3, 9 - k, 1))));
        };
        [red, green, blue] = [channel(0), channel(8), channel(4)];
    }
    if (red === undefined || [red, green, blue].some(value => value > 255))
        return null;
    const [r, g, b] = [red / 255, green / 255, blue / 255];
    const [high, low] = [Math.max(r, g, b), Math.min(r, g, b)];
    const light = (high + low) / 2;
    const spread = high - low;
    const saturation = spread === 0 ? 0 : spread / (1 - Math.abs(2 * light - 1));
    const hue = spread === 0 ? 0 : 60 * (high === r ? ((g - b) / spread + 6) % 6 : high === g ? (b - r) / spread + 2 : (r - g) / spread + 4);
    const forms = [
        `#${[red, green, blue].map(value => value.toString(16).padStart(2, '0')).join('')}`,
        `rgb(${red}, ${green}, ${blue})`,
        `hsl(${Math.round(hue)}, ${Math.round(saturation * 100)}%, ${Math.round(light * 100)}%)`,
    ];
    const asked = text.startsWith('#') ? 1 : 0;
    return [{name: forms[asked], description: forms.filter((_form, i) => i !== asked).join(' · '), copy: forms[asked], secret: false}];
}

const READERS = [jwt, epoch, uuid, bases, hashes, cron, status, colour, url, base64];

export function devAnswers(input, tools) {
    const text = typeof input === 'string' ? input.trim() : '';
    if (!text || text.length > MOST)
        return [];
    const all = {now: Date.now(), locale: 'en-US', _: word => word, ...tools};
    for (const read of READERS) {
        const found = read(text, all);
        if (found)
            return found;
    }
    return [];
}
