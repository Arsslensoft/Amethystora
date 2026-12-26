#!/usr/bin/env node
// Ask before connect, the shell's part that needs no screen (modules/outbound/model.js): what is taken from the service's
// lines and what is refused, the bound on questions, and the answer.
import assert from 'node:assert/strict';
import path from 'node:path';
import {pathToFileURL} from 'node:url';

const UI = process.env.UI_EXTENSION ?? path.join(import.meta.dirname,
    '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io');
const {parseLine, reduce, answerLine, shownAt, taken, LONGEST, MOST, SETTLE} =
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
// The same question asked again keeps its place and its age; one that says something else is a new one to read
questions = reduce(questions, parseLine(line({event: 'ask', card: card(1)})), 50);
assert.deepEqual([questions.length, questions[0].since], [1, 10]);
questions = reduce(questions, parseLine(line({event: 'ask', card: card(1, {host: 'b'})})), 99);
assert.deepEqual([questions.length, questions[0].host, questions[0].since], [1, 'b', 99]);
for (let id = 2; id < 40; id++)
    questions = reduce(questions, parseLine(line({event: 'ask', card: card(id)})), id);
assert.equal(questions.length, MOST);
questions = reduce(questions, {kind: 'gone', id: 1}, 0);
assert.ok(!questions.some(q => q.id === 1));

// Audit 2026-12-26, H-2: a question that waited behind another counts its moment from when it comes to the card, whether the
// first was answered or went, and again when the card is made anew. Block is always taken
const ms = 1000;
let two = reduce([], parseLine(line({event: 'ask', card: card(1)})), 0);
two = reduce(two, parseLine(line({event: 'ask', card: card(2)})), 1);
assert.equal(two[0].since, 0);
two = reduce(two, {kind: 'gone', id: 1}, 5000 * ms);
assert.deepEqual([two.length, two[0].id, two[0].since], [1, 2, 5000 * ms]);
assert.deepEqual(['once', 'always', 'block'].map(verdict => taken(two[0], verdict, 5000 * ms + 1)), [false, false, true]);
assert.equal(taken(two[0], 'always', (5000 + SETTLE) * ms), true);
assert.equal(shownAt(two, 9000 * ms)[0].since, 9000 * ms);
assert.deepEqual(shownAt([], 1), []);
// One behind it going, or coming, leaves the first as it was
two = reduce(reduce(two, parseLine(line({event: 'ask', card: card(3)})), 6000 * ms), {kind: 'gone', id: 3}, 7000 * ms);
assert.equal(two[0].since, 5000 * ms);

assert.equal(answerLine(4, 'once'), '{"op":"answer","id":4,"verdict":"once"}\n');
console.log('test-outbound-model: the lines, the bound and the answer');
