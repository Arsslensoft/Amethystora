// Record a how-to and Trim a recording share one wrapper of GNOME's screenshot UI (screenshot/recwrap.js): whichever order their keys
// go on and off in, GNOME's own methods come back exactly, and a client that left is never called. Checked under node and gjs alike:
//   node build_files/shared/test-recwrap.mjs
const UI = '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules';
const {recordingHooks, METHODS} = await import(`${UI}/screenshot/recwrap.js`);

const say = globalThis.print ?? console.log;
const failures = [];
let count = 0;
function same(what, got, want) {
    count++;
    if (JSON.stringify(got) !== JSON.stringify(want))
        failures.push(`${what}: expected ${JSON.stringify(want)}, got ${JSON.stringify(got)}`);
}

// GNOME's UI: its methods are on the prototype, as GNOME's class has them
function makeUi() {
    const log = [];
    class Gnome {
        _startScreencast(n = 0) { log.push(`gnome-start ${n}`); return 'started'; }
        stopScreencast() { log.push('gnome-stop'); return 'stopped'; }
        _showNotification(title) { log.push(`gnome-notice ${title}`); }
        _screencastFailed() { log.push('gnome-failed'); }
    }
    const ui = new Gnome();
    return {ui, log, proto: Gnome.prototype};
}
const hook = (log, name, method) => (ui, next) => {
    log.push(`${name}>${method}`);
    return next();
};
const trim = log => ({stopScreencast: hook(log, 'trim', 'stop'), _showNotification: hook(log, 'trim', 'notice')});
const howto = (log, active) => ({
    _startScreencast: (ui, next) => (active.on ? (log.push('howto-start'), 'howto') : next()),
    stopScreencast: (ui, next) => (active.on ? (log.push('howto-stop'), 'howto-stopped') : next()),
    _screencastFailed: (ui, next) => (active.on ? undefined : next()),
});
const ownKeys = ui => METHODS.filter(m => Object.hasOwn(ui, m));

// Nothing registered: nothing wrapped
{
    const {ui} = makeUi();
    recordingHooks(ui);
    same('nothing wrapped before a client', ownKeys(ui), []);
}
// Trim on, How-to on, Trim off (the order that left a how-to without its stop button)
{
    const {ui, log} = makeUi();
    const hooks = recordingHooks(ui);
    const active = {on: false};
    hooks.register('trim', 10, trim(log));
    hooks.register('howto', 20, howto(log, active));
    hooks.unregister('trim');
    active.on = true;
    same('a how-to starts through How-to', ui._startScreencast(), 'howto');
    same('and stops through How-to, though Trim went first', ui.stopScreencast(), 'howto-stopped');
    same('GNOME was not asked', log.includes('gnome-stop') || log.includes('gnome-start 0'), false);
    active.on = false;
    same('not a how-to: GNOME\'s own', [ui.stopScreencast(), ui._startScreencast(3)], ['stopped', 'started']);
    hooks.unregister('howto');
    same('GNOME\'s own methods come back', ownKeys(ui), []);
    same('...and are the prototype\'s', ui.stopScreencast === Object.getPrototypeOf(ui).stopScreencast, true);
}
// Both on, How-to off: Trim still works, and nothing of How-to is left
{
    const {ui, log} = makeUi();
    const hooks = recordingHooks(ui);
    const active = {on: true};
    hooks.register('howto', 20, howto(log, active));
    hooks.register('trim', 10, trim(log));
    hooks.unregister('howto');
    log.length = 0;
    ui.stopScreencast();
    ui._showNotification('t');
    same('Trim still hooks and GNOME is called through it', log, ['trim>stop', 'gnome-stop', 'trim>notice', 'gnome-notice t']);
    same('only what Trim wants is wrapped', ownKeys(ui).sort(), ['_showNotification', 'stopScreencast']);
    hooks.unregister('trim');
    same('then nothing is', ownKeys(ui), []);
}
// The order is the rank's, not the order of registering
{
    const {ui, log} = makeUi();
    const hooks = recordingHooks(ui);
    hooks.register('b', 20, {stopScreencast: hook(log, 'b', 'stop')});
    hooks.register('a', 10, {stopScreencast: hook(log, 'a', 'stop')});
    ui.stopScreencast();
    same('lower rank first', log, ['a>stop', 'b>stop', 'gnome-stop']);
}
// Arguments reach GNOME's method
{
    const {ui, log} = makeUi();
    recordingHooks(ui).register('x', 10, {_startScreencast: (u, next) => next()});
    ui._startScreencast(2);
    same('a retry count goes through', log, ['gnome-start 2']);
}
// The extension is disabled: every client left, in any order, and the UI is exactly as GNOME made it
for (const order of [['trim', 'howto'], ['howto', 'trim']]) {
    const {ui, log, proto} = makeUi();
    const before = METHODS.map(m => ui[m]);
    const hooks = recordingHooks(ui);
    hooks.register('trim', 10, trim(log));
    hooks.register('howto', 20, howto(log, {on: false}));
    for (const name of order)
        hooks.unregister(name);
    same(`disable in the order ${order}: the same methods`, METHODS.map((m, i) => ui[m] === before[i] && ui[m] === proto[m]), [true, true, true, true]);
    same(`...and none of the UI's own`, ownKeys(ui), []);
}
// A property GNOME's UI had of its own comes back as it was
{
    const {ui} = makeUi();
    const own = function () { return 'own'; };
    Object.defineProperty(ui, 'stopScreencast', {value: own, writable: true, configurable: true, enumerable: true});
    const hooks = recordingHooks(ui);
    hooks.register('trim', 10, trim([]));
    hooks.unregister('trim');
    same('its own property is back', Object.getOwnPropertyDescriptor(ui, 'stopScreencast').value === own, true);
}
// Something wrapped over ours is not undone: it keeps working through a wrapper that has no hooks
{
    const {ui, log} = makeUi();
    const hooks = recordingHooks(ui);
    hooks.register('trim', 10, trim(log));
    const ours = ui.stopScreencast;
    ui.stopScreencast = function (...a) { log.push('other'); return ours.apply(this, a); };
    hooks.unregister('trim');
    log.length = 0;
    ui.stopScreencast();
    same('another wrapper over ours goes on, with no hook of Trim', log, ['other', 'gnome-stop']);
}
// Something that wrapped before ours and then took its own back off removes ours: it is put on again when a client registers or verify()
{
    const {ui, log} = makeUi();
    const hooks = recordingHooks(ui);
    hooks.register('trim', 10, trim(log));
    delete ui.stopScreencast;
    same('taken off by another', Object.hasOwn(ui, 'stopScreencast'), false);
    hooks.verify();
    log.length = 0;
    ui.stopScreencast();
    same('put on again', log, ['trim>stop', 'gnome-stop']);
}
// A method the UI does not have is not wrapped
{
    const ui = Object.create({stopScreencast() { return 1; }});
    const hooks = recordingHooks(ui);
    hooks.register('x', 10, {_startScreencast: (u, next) => next()});
    same('no method, no wrapper', ownKeys(ui), []);
}
// One wrapper for a UI
{
    const {ui} = makeUi();
    same('the same wrapper each time', recordingHooks(ui) === recordingHooks(ui), true);
}

if (failures.length > 0)
    throw new Error(`${failures.length} of ${count} checks failed:\n${failures.join('\n')}`);
say(`test-recwrap: ${count} checks passed`);
