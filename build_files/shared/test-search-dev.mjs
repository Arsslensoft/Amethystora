// Developer answers in search (modules/search/devanswers.js): each kind reads what it should, a word is left alone, and
// everything decoded out of a token is marked secret, so that it never enters the clipboard history.

import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {fileURLToPath} from 'node:url';
import path from 'node:path';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const {devAnswers, fromBase64, toBase64} = await import(path.join(root,
    'system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules/search/devanswers.js'));

const tools = {
    now: Date.UTC(2026, 11, 23, 12), locale: 'en-US',
    hash: (kind, text) => createHash(kind).update(text).digest('hex'),
    uuid: () => '00000000-0000-4000-8000-000000000000',
};
const read = text => devAnswers(text, tools);
const first = text => read(text)[0];

// Made here, so that the repository holds nothing that looks like a token
const part = value => toBase64(JSON.stringify(value)).replace(/=+$/, '').replace(/\+/g, '-').replace(/\//g, '_');
const token = `${part({alg: 'HS256', typ: 'JWT'})}.${part({sub: 'someone', exp: 1700000000, iat: 1690000000})}.signature`;
for (const text of [token, `Bearer ${token}`]) {
    const [claims, header] = read(text);
    assert.ok(claims.name.includes('"sub":"someone"'), claims.name);
    assert.ok(claims.description.startsWith('Token claims, not verified'), claims.description);
    assert.ok(claims.description.includes('expired'), claims.description);
    assert.ok(header.name.includes('HS256'));
    assert.ok(claims.secret && header.secret, 'a decoded token is secret');
}

assert.equal(first('base64 hello').name, 'aGVsbG8=');
assert.equal(first('b64d aGVsbG8=').name, 'hello');
assert.equal(first('b64d aGVsbG8=').secret, true);
assert.equal(first('dXNlcjpwYXNzd29yZDE=').name, 'user:password1');
assert.equal(first('dXNlcjpwYXNzd29yZDE=').secret, true);
for (const word of ['internationalization', 'ThisIsALongCamelCaseName', 'system_files', 'hello world', '/usr/share/amethystora', 'firefox'])
    assert.deepEqual(read(word), [], word);
assert.equal(new TextDecoder().decode(fromBase64(toBase64('héllo ✓'))), 'héllo ✓');

assert.ok(first('1700000000').description.includes('seconds'));
assert.equal(first('1700000000000').copy, '2023-11-14T22:13:20.000Z');
assert.ok(first('1700000000000000').description.includes('microseconds'));
assert.equal(first('epoch').name, '1798027200');
assert.deepEqual(read('1234'), []);
assert.deepEqual(read('9999999999'), []);

assert.equal(first('uuid').name, '00000000-0000-4000-8000-000000000000');
assert.ok(first('017f22e2-79b0-7cc3-98c4-dc0c0c07398f').copy.startsWith('2022-02-22'), 'the time of a version 7');
assert.ok(first('c232ab00-9414-11ec-b3c8-9f6bdeced846').copy.startsWith('2022-02-22'), 'the time of a version 1');
assert.ok(first('1ec9414c-232a-6b00-b3c8-9f6bdeced846').copy.startsWith('2022-02-22'), 'the time of a version 6');
assert.equal(first('919108f7-52d1-4320-9bac-f847db4148a8').description, 'carries no time');

assert.equal(first('0xff').name, '255');
assert.equal(first('hex 255').name, '0xff');
assert.equal(first('0b1010').description.includes('0o12'), true);
assert.equal(first('dec 0x10').name, '16');

assert.equal(first('a%20b%3D1').name, 'a b=1');
assert.equal(first('urlencode a b&c').name, 'a%20b%26c');
assert.deepEqual(read('100%'), []);
assert.deepEqual(read('%zz%e0'), []);

assert.equal(first('sha256 abc').name, 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
assert.equal(first('md5 abc').name, '900150983cd24fb0d6963f7d28e17f72');

assert.equal(first('*/5 * * * *').name, 'Every 5 minutes');
assert.equal(first('30 4 * * 1-5').name, 'At 04:30, on Monday to Friday');
assert.equal(first('cron 0 0 1 jan *').name, 'At 00:00, on day 1 of the month, in January');
assert.deepEqual(read('1 2 3 4 5'), []);
assert.deepEqual(read('cron 61 * * * *'), []);
assert.deepEqual(read('2 * 3 + 4 *'), []);

assert.equal(first('http 404').name, '404 Not Found');
assert.equal(first('503 http').name, '503 Service Unavailable');
assert.deepEqual(read('404'), []);

assert.equal(first('#ff8800').name, 'rgb(255, 136, 0)');
assert.equal(first('rgb(255, 136, 0)').name, '#ff8800');
assert.equal(first('hsl(32, 100%, 50%)').name, '#ff8800');
assert.deepEqual(read('#include'), []);

assert.deepEqual(read('x'.repeat(20000)), []);
assert.deepEqual(read(''), []);
assert.deepEqual(read(undefined), []);

console.log('test-search-dev: passed');
