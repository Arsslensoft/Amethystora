#!/usr/bin/env node
// Ask before connect, the shell's part that needs no screen (modules/outbound/model.js): what is taken from the service's
// lines and what is refused, the bound on questions, and the answer.
import assert from 'node:assert/strict';
import path from 'node:path';
import {pathToFileURL} from 'node:url';

const UI = process.env.UI_EXTENSION ?? path.join(import.meta.dirname,
    '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io');
const {parseLine, reduce, answerLine, LONGEST, MOST} =
    await import(pathToFileURL(path.join(UI, 'modules/outbound/model.js')));

const card = (id, extra = {}) => ({id, name: 'Firefox', program: '/usr/lib64/firefox/firefox', note: 'started', claimed: '',
    host: 'example.org', address: '93.184.216.34', port: 443, udp: false, ...extra});
const line = value => JSON.stringify(value);

assert.deepEqual(parseLine(line({event: 'gone', id: 3})), {kind: 'gone', id: 3});
assert.equal(parseLine(line({event: 'ask', card: card(1)})).card.host, 'example.org');
for (const bad of ['', 'not json', '[]', 'null', line({event: 'ask'}), line({event: 'ask', card: card(0)}),
    line({event: 'ask', card: card(1, {note: 'trusted'})}), line({event: 'ask', card: card(1, {host: 7})}),
    line({event: 'ask', card: card(1, {port: '443'})}), line({event: 'gone', id: 'x'}),
    line({event: 'ask', card: card(1, {name: 'x'.repeat(LONGEST)})})])
    assert.equal(parseLine(bad), null, bad.slice(0, 80));

let questions = reduce([], parseLine(line({event: 'ask', card: card(1)})), 10);
// The same question asked again (the screen unlocked) keeps its place and its age
questions = reduce(questions, parseLine(line({event: 'ask', card: card(1, {host: 'b'})})), 99);
assert.deepEqual([questions.length, questions[0].host, questions[0].since], [1, 'b', 10]);
for (let id = 2; id < 40; id++)
    questions = reduce(questions, parseLine(line({event: 'ask', card: card(id)})), id);
assert.equal(questions.length, MOST);
questions = reduce(questions, {kind: 'gone', id: 1}, 0);
assert.ok(!questions.some(q => q.id === 1));

assert.equal(answerLine(4, 'once'), '{"op":"answer","id":4,"verdict":"once"}\n');
console.log('test-outbound-model: the lines, the bound and the answer');
