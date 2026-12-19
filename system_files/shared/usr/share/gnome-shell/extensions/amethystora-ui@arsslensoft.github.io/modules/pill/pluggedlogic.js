// Hello, anything you plug in (R8-18): the sums that need no GNOME, so that a suite can run them. What udev says about a device
// that was added is turned into the one thing the card is about (a drawing tablet, a game controller or a camera), and a
// device that comes as several nodes (a tablet and its pad, a camera and its metadata node) is one arrival. Nothing here reads a
// device, a file or a setting.

// What the card is about, and the type each kind's count is kept under (lib/tally.js)
export const KINDS = ['tablet', 'controller', 'camera'];
export const COUNT_TYPES = {tablet: 'plugged-tablet', controller: 'plugged-controller', camera: 'plugged-camera'};
// How long the nodes of one device are waited for, so that they become one arrival
export const SETTLE_MS = 800;
// A name is shown this long at most
export const NAME_LENGTH = 40;

const EVENT_NODE = /^\/dev\/input\/event[0-9]{1,5}$/;
const VIDEO_NODE = /^\/dev\/video[0-9]{1,5}$/;
const HEX = /^[0-9a-f]{4}$/;

// A name as udev has it (ID_MODEL: underscores for spaces) as words, no longer than a few words, nothing but printable characters
export function plainName(text) {
    if (typeof text !== 'string')
        return '';
    const clean = text.replace(/_/g, ' ').replace(/[\u0000-\u001f\u007f\u2028\u2029]/gu, ' ').replace(/\s+/g, ' ').trim();
    return clean.length > NAME_LENGTH ? `${clean.slice(0, NAME_LENGTH - 1)}…` : clean;
}

// The device a udev add event is about, from the properties udev holds (a plain object of strings), or null when it is not one the
// card is for. `id` is the vendor and product numbers ("056a-0357"): the hardware's own, never a serial or a name.
export function arrival(props) {
    const get = key => (typeof props?.[key] === 'string' ? props[key] : '');
    const vendor = get('ID_VENDOR_ID').toLowerCase();
    const product = get('ID_MODEL_ID').toLowerCase();
    // A virtual device (the loopback camera, a remote desktop's pad) has no maker's numbers
    if (!HEX.test(vendor) || !HEX.test(product))
        return null;
    const node = get('DEVNAME');
    const name = plainName(get('ID_MODEL_FROM_DATABASE') || get('ID_MODEL')) || null;
    const id = `${vendor}-${product}`;
    let kind = null;
    if (get('SUBSYSTEM') === 'input' && EVENT_NODE.test(node) && get('ID_INPUT_ACCELEROMETER') !== '1') {
        if (get('ID_INPUT_TABLET') === '1' || get('ID_INPUT_TABLET_PAD') === '1')
            kind = 'tablet';
        else if (get('ID_INPUT_JOYSTICK') === '1')
            kind = 'controller';
    } else if (get('SUBSYSTEM') === 'video4linux' && VIDEO_NODE.test(node) && get('ID_V4L_CAPABILITIES').includes(':capture:')) {
        kind = 'camera';
    }
    return kind ? {kind, id, name} : null;
}

// What a card says it is called: the device's name, or the kind
export function titleOf(kind, name) {
    return name || {tablet: 'Drawing tablet', controller: 'Game controller', camera: 'Camera'}[kind] || '';
}

// Whether a card is for this arrival: not one seen before (the count of its kind and id is 0), and not while a card for the same
// device is open. SEEN is the count (0 when not known yet or never).
export function wanted(arrived, seen, open) {
    return arrived !== null && seen === 0 && !open.has(`${arrived.kind}:${arrived.id}`);
}

// A monitor as GNOME's tablet setting names it: vendor, product and serial, which the setting `output` holds. A monitor that has no
// maker's numbers cannot be told from another by it, and is not offered.
export function outputOf(monitor) {
    const parts = [monitor?.vendor, monitor?.product, monitor?.serial];
    if (parts.some(part => typeof part !== 'string' || part.length > 64 || /[\u0000-\u001f]/u.test(part)))
        return null;
    return parts[0] === '' && parts[1] === '' ? null : parts;
}

// The path of one tablet's settings: GNOME keeps them under the tablet's vendor and product numbers, as four lowercase hex digits each
export function tabletPath(id) {
    const [vendor, product] = id.split('-');
    return HEX.test(vendor ?? '') && HEX.test(product ?? '') ? `/org/gnome/desktop/peripherals/tablets/${vendor}:${product}/` : null;
}
