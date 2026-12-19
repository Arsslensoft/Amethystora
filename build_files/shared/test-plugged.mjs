// Hello, anything you plug in (R8-18), what needs no screen: which udev device is a tablet, a controller or a camera, what is made of
// its name, when a card is wanted, how a screen is named for a tablet's setting. Checked under node and gjs alike:
//   node build_files/shared/test-plugged.mjs
const UI = '../../system_files/shared/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/modules';
const {arrival, plainName, wanted, outputOf, tabletPath, productIds, sameDevice, addressIn, COUNT_TYPES, KINDS, NAME_LENGTH} = await import(`${UI}/pill/pluggedlogic.js`);
// The shapes lib/tally.js takes (it imports GNOME, so they are written here as it has them: NAME and APP there)
const validName = name => /^[a-z][a-z0-9-]{0,39}$/.test(name);
const validApp = app => /^[A-Za-z0-9_][A-Za-z0-9_.+-]{0,127}$/.test(app) && !app.includes('..');

const say = globalThis.print ?? console.log;
const failures = [];
let count = 0;
function same(what, got, want) {
    count++;
    if (JSON.stringify(got) !== JSON.stringify(want))
        failures.push(`${what}: expected ${JSON.stringify(want)}, got ${JSON.stringify(got)}`);
}

const tablet = {SUBSYSTEM: 'input', DEVNAME: '/dev/input/event12', ID_VENDOR_ID: '056A', ID_MODEL_ID: '0357', ID_MODEL: 'Wacom_Intuos_S',
    ID_MODEL_FROM_DATABASE: 'Intuos S', ID_INPUT_TABLET: '1'};
same('a tablet', arrival(tablet), {kind: 'tablet', id: '056a-0357', name: 'Intuos S', label: '', uniq: ''});
same('its pad is the same device', arrival({...tablet, ID_INPUT_TABLET: '', ID_INPUT_TABLET_PAD: '1'})?.id, '056a-0357');
same('a name from the model when the database has none', arrival({...tablet, ID_MODEL_FROM_DATABASE: ''})?.name, 'Wacom Intuos S');
same('no name at all', arrival({...tablet, ID_MODEL_FROM_DATABASE: '', ID_MODEL: ''})?.name, null);
const pad = {SUBSYSTEM: 'input', DEVNAME: '/dev/input/event5', ID_VENDOR_ID: '045e', ID_MODEL_ID: '028e', ID_MODEL: 'Controller', ID_INPUT_JOYSTICK: '1'};
same('a controller', arrival(pad), {kind: 'controller', id: '045e-028e', name: 'Controller', label: '', uniq: ''});
same('its motion sensor is not one', arrival({...pad, ID_INPUT_ACCELEROMETER: '1'}), null);
same('the joystick node is not an event node', arrival({...pad, DEVNAME: '/dev/input/js0'}), null);
const camera = {SUBSYSTEM: 'video4linux', DEVNAME: '/dev/video2', ID_VENDOR_ID: '046d', ID_MODEL_ID: '085c', ID_MODEL: 'C922', ID_V4L_CAPABILITIES: ':capture:'};
same('a camera', arrival(camera), {kind: 'camera', id: '046d-085c', name: 'C922', label: '', uniq: ''});
same('its metadata node is not one', arrival({...camera, ID_V4L_CAPABILITIES: ':metadata:'}), null);
same('a camera that also decodes is one', arrival({...camera, ID_V4L_CAPABILITIES: ':capture:'})?.kind, 'camera');
same('a virtual camera has no maker', arrival({...camera, ID_VENDOR_ID: '', ID_MODEL_ID: ''}), null);
same('a camera is never named by an input parent', arrival({...camera, ID_VENDOR_ID: '', ID_MODEL_ID: '', PARENT_PRODUCT: '3/46d/85c/1'}), null);
// A Bluetooth pad: udev gives it no USB numbers; the input device's own are used
const bluetooth = {SUBSYSTEM: 'input', DEVNAME: '/dev/input/event21', ID_INPUT_JOYSTICK: '1', PARENT_PRODUCT: '5/54c/ce6/8111',
    PARENT_NAME: '"Wireless Controller"', PARENT_UNIQ: '"E8:47:3A:12:34:56"'};
same('a Bluetooth controller', arrival(bluetooth), {kind: 'controller', id: '054c-0ce6', name: 'Wireless Controller', label: 'Wireless Controller', uniq: 'e8473a123456'});
same('a Bluetooth tablet', arrival({...bluetooth, ID_INPUT_JOYSTICK: '', ID_INPUT_TABLET: '1'})?.kind, 'tablet');
same('a virtual pad has no maker', arrival({...bluetooth, PARENT_PRODUCT: '6/1/1/1'}), null);
same('a parent with no numbers', arrival({...bluetooth, PARENT_PRODUCT: ''}), null);
same('the ids pad to four digits', productIds('3/45e/28e/110'), {vendor: '045e', product: '028e'});
same('ids that are not ids', productIds('three/x/y'), null);
same('the id is one the counter takes', validApp(arrival(bluetooth).id), true);
same('a battery matched by name', sameDevice({label: 'Wireless Controller', name: 'Wireless Controller', uniq: ''}, {model: 'DualSense Wireless Controller'}), true);
same('a battery matched by address', sameDevice({label: '', name: 'Pad', uniq: 'e8473a123456'}, {serial: 'e8:47:3a:12:34:56', model: 'x'}), true);
same('two pads of one model: the address decides', [
    sameDevice({label: 'Wireless Controller', name: '', uniq: 'e8473a123450'}, {model: 'DualSense Wireless Controller', serial: 'aa:bb:cc:dd:ee:ff'}),
    sameDevice({label: 'Wireless Controller', name: '', uniq: 'e8473a123450'}, {model: 'DualSense Wireless Controller', serial: 'E8:47:3A:12:34:50'})], [false, true]);
same('the address is found in a native path', addressIn('/org/bluez/hci0/dev_E8_47_3A_12_34_50'), 'e8473a123450');
same('no address in a name', addressIn('DualSense'), '');
same('a pad with no address on either side matches by name', sameDevice({label: 'Wireless Controller', name: '', uniq: ''}, {model: 'DualSense Wireless Controller'}), true);
same('a pad with an address and a battery with none matches by name', sameDevice({label: 'Wireless Controller', name: '', uniq: 'e8473a123450'}, {model: 'DualSense Wireless Controller', serial: 'x'}), true);
same('a stranger\'s battery is not matched', sameDevice({label: 'Wireless Controller', name: '', uniq: 'e8473a123456'}, {model: 'Xbox Controller', serial: 'aa:bb:cc:dd:ee:ff'}), false);
same('a short name matches nothing', sameDevice({label: 'Pad', name: 'Pad', uniq: ''}, {model: 'Gamepad'}), false);
same('a keyboard is not one', arrival({SUBSYSTEM: 'input', DEVNAME: '/dev/input/event3', ID_VENDOR_ID: '046d', ID_MODEL_ID: 'c31c', ID_INPUT_KEYBOARD: '1'}), null);
same('a node of another place', arrival({...tablet, DEVNAME: '/tmp/event1'}), null);
same('a subsystem of another kind', arrival({...tablet, SUBSYSTEM: 'usb'}), null);
same('maker numbers that are not hex', arrival({...tablet, ID_VENDOR_ID: 'zzzz'}), null);
same('nothing', arrival(null), null);
same('properties that are not text', arrival({SUBSYSTEM: 5, DEVNAME: {}}), null);

same('a name has no underscores', plainName('Wacom_Intuos_S'), 'Wacom Intuos S');
same('a name has no control characters', plainName('A\u0000B\nC'), 'A B C');
same('a long name is cut', plainName('x'.repeat(100)).length, NAME_LENGTH);
same('not a name', plainName(5), '');

// What the counts of the shared counter take: a type and an app id of the shapes it allows
for (const kind of KINDS) {
    same(`the type of ${kind} is one the counter takes`, validName(COUNT_TYPES[kind]), true);
    same(`the id of a ${kind} is one the counter takes`, validApp(arrival(kind === 'tablet' ? tablet : kind === 'camera' ? camera : pad).id), true);
}

const found = {kind: 'tablet', id: '056a-0357', name: 'Intuos S'};
same('a card for a device not seen', wanted(found, 0, new Set()), true);
same('not for one seen before', wanted(found, 1, new Set()), false);
same('not while its card is open', wanted(found, 0, new Set(['tablet:056a-0357'])), false);
same('another device while one card is open', wanted({...found, id: '1111-2222'}, 0, new Set(['tablet:056a-0357'])), true);
same('nothing arrived', wanted(null, 0, new Set()), false);

same('a screen as the tablet setting names it', outputOf({vendor: 'DEL', product: '0xa0b1', serial: '123'}), ['DEL', '0xa0b1', '123']);
same('a screen with no maker', outputOf({vendor: '', product: '', serial: ''}), null);
same('a screen with a control character', outputOf({vendor: 'D\nEL', product: 'x', serial: ''}), null);
same('a screen with no strings', outputOf({vendor: 1}), null);
same('the tablet\'s settings path', tabletPath('056a-0357'), '/org/gnome/desktop/peripherals/tablets/056a:0357/');
same('a path from a bad id', tabletPath('../..'), null);

if (failures.length > 0)
    throw new Error(`${failures.length} of ${count} checks failed:\n${failures.join('\n')}`);
say(`test-plugged: ${count} checks passed`);
