// What came of applying the setup file as it was saved (modules/setuplive.js), as the one notification it shows, or null when
// there is nothing to say: `ame setup apply --live` prints one line of JSON, {set, waiting, failed}, and exits 0 when all of
// it went, or says on stderr why the file was not applied (amethystora-setup's load), having changed nothing. No GNOME import
// here, so that build_files/shared/test-setuplive.mjs runs it on Node; the words come in as `_` and `ngettext`.

// A notification's body is a few lines: the first mistakes are enough to find the rest
const MOST_LINES = 8;
const MOST_CHARS = 600;

function said(stdout) {
    const line = String(stdout ?? '').trim().split('\n').pop();
    try {
        const value = JSON.parse(line);
        return value && typeof value === 'object' && Number.isInteger(value.set) && Number.isInteger(value.waiting) &&
            Array.isArray(value.failed) ? value : null;
    } catch {
        return null;
    }
}

// just's own line after a recipe that failed ("error: Recipe `apply` failed on line 24 with exit code 1"), which says nothing
// the person can act on
const JUST_FAILED = /^error: Recipe `[^`]*` failed/;

function shortened(text) {
    const lines = String(text ?? '').trim().split('\n').filter(line => !JUST_FAILED.test(line)).slice(0, MOST_LINES).join('\n').trim();
    return lines.length > MOST_CHARS ? `${lines.slice(0, MOST_CHARS - 1)}…` : lines;
}

// {title, body, terminal}: terminal is whether it offers `ame setup apply` in a terminal, for what waits there
export function outcome({ok, stdout, stderr}, _, ngettext) {
    const result = said(stdout);
    if (!ok && result?.failed?.length) {
        return {
            title: _('setup.json applied, except a part'),
            body: _('These could not be set: %s. Saving the file again tries once more.').format(shortened(result.failed.join(', '))),
            terminal: false,
        };
    }
    if (!ok) {
        const why = shortened(stderr) || _('It could not be read.');
        return {title: _('setup.json not applied'), body: `${why}\n${_('Nothing was changed. Fix it and save again.')}`, terminal: false};
    }
    if (result?.waiting > 0) {
        return {
            title: _('setup.json applied'),
            body: ngettext('%d app or package waits for you: ame setup apply shows it and asks first.',
                '%d apps or packages wait for you: ame setup apply shows them and asks first.', result.waiting).format(result.waiting),
            terminal: true,
        };
    }
    return null;
}
