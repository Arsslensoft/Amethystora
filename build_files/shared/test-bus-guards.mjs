// Every method of every bus object the image's extensions export asks who calls before it does anything (audit 2026-12-23,
// H-1): an app in a sandbox that may talk to any name the shell's connection holds, a tray icon's among them, reaches all
// of them. The methods are the ones the object's interface names. Each is `XAsync` bound to hostOnly (lib/caller.js), and
// the word `X` is nowhere in the file's code, since GJS would call a plain `X` instead, round the check; the objects that
// ask in a way of their own are named below, with the lines that refuse. Reads the files, runs nothing: a name that is
// built at run time (this['Sh' + 'ow']), and a method that comes to the object from another file (a class it extends, an
// object mixed into it), cannot be caught by reading.
//   node build_files/shared/test-bus-guards.mjs [EXTENSIONS_DIR]
// A failure throws, which makes node exit with an error.

import fs from 'node:fs';
import path from 'node:path';

const dir = process.argv[2] ?? '/usr/share/gnome-shell/extensions';
const UI = 'amethystora-ui@arsslensoft.github.io';

// The tray's watcher is the one object for apps in a sandbox too (a tray icon registers with it), with limits of its own
const OPEN = [`${UI}/modules/tray/watcher.js`];

// Lines that must stand in a file as they are, one after the other, whatever their indentation; of one that ends in a
// comma, the rest of its line is free
const block = (...lines) => new RegExp(lines.map(line =>
    `^[ \\t]*${line.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}${line.endsWith(',') ? '[^\\n]*' : '[ \\t]*'}$`).join('\\n'), 'm');

// The objects whose methods ask in their own way: FILE, then METHOD: what the file must hold for it, the answer of the
// check on the caller and the lines that refuse on it
const SHARE_REFUSES = [
    block('refused = await this._callers.refused(invocation.get_sender(), cancellable);',
        '} catch {', 'refused = true;', '}',
        'if (refused)', "return refuse('org.freedesktop.DBus.Error.AccessDenied',"),
];
const OWN = {
    // Ask answers only the tool server's own child: the caller's parent is held to the server the question names
    [`${UI}/modules/agent/ask.js`]: {
        Ask: [
            block('async AskAsync([id, digest], invocation) {'),
            block('if (question && (GLib.compute_checksum_for_data(GLib.ChecksumType.SHA256, bytes) !== digest ||',
                '!question.server || !await this._isToolServer(question.server) || ' +
                    'await this._callerParent(invocation.get_sender()) !== question.server))',
                'question = null;'),
            block('if (!question || question.tooLong) {', "invocation.return_dbus_error(ERROR, 'not shown here');", 'return;'),
        ],
    },
    // The share sheet asks Callers itself, before its gate on how often it is called
    [`${UI}/modules/tools/share.js`]: {
        Show: [block('ShowAsync: (params, invocation) => this._called(invocation,'), ...SHARE_REFUSES],
        ShowText: [block('ShowTextAsync: (params, invocation) => this._called(invocation,'), ...SHARE_REFUSES],
    },
    // Forget asks Callers itself, with the module's cancellable
    [`${UI}/modules/pill/plugged.js`]: {
        Forget: [
            block('ForgetAsync: (params, invocation) => this._called(invocation),'),
            block('refused = await this._callers?.refused(invocation.get_sender(), this._cancellable);',
                '} catch {', 'refused = true;', '}',
                'if (refused || this._stopped) {',
                "invocation.return_dbus_error('org.freedesktop.DBus.Error.AccessDenied',", 'return;'),
        ],
    },
};

const failures = [];
const seen = new Set();
let methods = 0;

const count = (code, pattern) => (code.match(new RegExp(pattern, 'gm')) ?? []).length;

// The pieces of a source without its comments: its code, and what its strings, templates and regular expressions say
function pieces(source, file) {
    const found = [];
    const open = [];    // for each `${` not yet closed, how many braces are open inside it
    let code = '';
    let at = 0;
    const literal = value => {
        found.push({code}, {literal: value});
        code = '';
    };
    // From `at` to the first `end` that no backslash escapes; a template also stops at `${`
    const quoted = end => {
        const from = at;
        for (let inClass = false; at < source.length; at++) {
            const char = source[at];
            if (char === '\\')
                at++;
            else if (end === '/' && (char === '[' || char === ']'))
                inClass = char === '[';
            else if (char === end && !inClass)
                return source.slice(from, at++);
            else if (end === '`' && source.startsWith('${', at))
                return source.slice(from, (at += 2) - 2);
            else if (end !== '`' && char === '\n')
                break;
        }
        throw new Error(`test-bus-guards: ${file}: cannot be read: a ${end} is not closed`);
    };
    // What a template says up to its end or its next `${`
    const template = () => {
        const said = quoted('`');
        const goesOn = source.startsWith('${', at - 2);
        literal(said);
        code += goesOn ? '${' : '`';
        if (goesOn)
            open.push(0);
    };
    while (at < source.length) {
        const char = source[at];
        if (source.startsWith('//', at)) {
            at = source.indexOf('\n', at) + 1 || source.length;
            code += '\n';
        } else if (source.startsWith('/*', at)) {
            at = source.indexOf('*/', at + 2) + 2;
            if (at < 2)
                throw new Error(`test-bus-guards: ${file}: cannot be read: a comment is not closed`);
            code += ' ';
        } else if (char === "'" || char === '"' || (char === '/' &&
                /(?:^|[(,=:[!&|?{};+\-*%<>~^]|\b(?:return|typeof|case|throw|of|in|else|do|void|delete))\s*$/.test(code))) {
            at++;
            code += char;
            literal(quoted(char));
            code += char;
        } else if (char === '`') {
            at++;
            code += char;
            template();
        } else {
            at++;
            if (char === '}' && open.at(-1) === 0) {
                open.pop();
                code += char;
                template();
                continue;
            }
            if (open.length > 0 && (char === '{' || char === '}'))
                open[open.length - 1] += char === '{' ? 1 : -1;
            code += char;
        }
    }
    found.push({code});
    return found;
}

// Whether XAsync is hostOnly's answer: bound to it where the object is made, or a class's method that hands on to one made
// with it
function guarded(text, bare, name) {
    if (!/^import \{[^}]*\bhostOnly\b[^}]*\} from '[^']*lib\/caller\.js';$/m.test(text))
        return false;
    if (count(bare, `\\b${name}Async\\s*[:=]\\s*hostOnly\\(`) === 1)
        return true;
    const handsOn = `^\\s*${name}Async\\(params, invocation\\) \\{\\s*return this\\._answer(?:\\?\\.)?\\(params, invocation\\);\\s*\\}`;
    const made = count(bare, 'this\\._answer\\s*=\\s*hostOnly\\(');
    return count(bare, handsOn) === 1 && made > 0 && count(bare, 'this\\._answer\\s*=(?!=)') === made;
}

for (const extension of fs.readdirSync(dir).filter(name => /^amethystora-.*@arsslensoft\.github\.io$/.test(name))) {
    for (const entry of fs.readdirSync(path.join(dir, extension), {recursive: true})) {
        if (!entry.endsWith('.js'))
            continue;
        const file = `${extension}/${entry}`;
        const parts = pieces(fs.readFileSync(path.join(dir, file), 'utf8'), file);
        const text = parts.map(part => part.code ?? part.literal).join('');
        if (/\bregister_object\w*/.test(text))
            failures.push(`${file}: exports with register_object, which this check does not read`);
        // An alias, or the function taken by its name in quotes, would export what is not looked at below
        if (/\bwrapJSObject\b(?!\()/.test(text))
            failures.push(`${file}: wrapJSObject is used in another way than by calling it`);
        if (!text.includes('wrapJSObject('))
            continue;
        seen.add(file);
        if (OPEN.includes(file))
            continue;
        if (count(text, '\\bwrapJSObject\\(') !== count(text, '\\bwrapJSObject\\(\\s*\\w+,\\s*(?:this\\s*\\)|\\{)'))
            failures.push(`${file}: exports an object that is not written in this file, so its methods cannot be held`);
        // A property is read and written without a method being called, so without any check on the caller
        if (/<property\b/.test(text))
            failures.push(`${file}: an exported interface has a property, which nothing asks the caller of`);
        const names = [...text.matchAll(/<method\s+name\s*=\s*(["'])(\w+)\1/g)].map(match => match[2]);
        if (names.length === 0 || names.length !== count(text, '<method\\b')) {
            failures.push(`${file}: exports an object whose interface is not in this file, so its methods cannot be held`);
            continue;
        }
        // Without what the strings say, the interface's XML among it: but a string that is only a method's name stays, as a
        // key or an argument that gives the method, unless it is a word `_` translates
        const words = new Set(names.flatMap(name => [name, `${name}Async`]));
        let bare = '';
        for (const part of parts)
            bare += part.code ?? (words.has(part.literal) && !/\b_\(['"`]$/.test(bare) ? part.literal : '');
        for (const name of names) {
            methods++;
            const own = OWN[file]?.[name];
            if (count(bare, `\\b${name}\\b`) > 0)
                failures.push(`${file}: ${name} is there without the Async, which GJS would call instead of the guarded one`);
            if (count(bare, `\\b${name}Async\\b`) !== 1)
                failures.push(`${file}: ${name}Async is not there exactly once`);
            if (own ? !own.every(pattern => pattern.test(text)) : !guarded(text, bare, name)) {
                failures.push(own ? `${file}: ${name} no longer asks who calls and refuses as this check knows it`
                    : `${file}: ${name} does not ask who calls: ${name}Async is not hostOnly's (lib/caller.js)`);
            }
        }
    }
}

// An exception for what is no longer there would be one for whatever takes its place
for (const file of [...OPEN, ...Object.keys(OWN)]) {
    if (!seen.has(file))
        failures.push(`${file}: named as an exception and exports nothing`);
}

if (failures.length > 0)
    throw new Error(`test-bus-guards:\n${failures.join('\n')}`);
console.log(`test-bus-guards: ${seen.size} files export a bus object, ${methods} methods ask who calls`);
