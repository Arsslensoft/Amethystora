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

// The ids of an input device from its parent's PRODUCT property ("bus/vendor/product/version", each in hex without padding): udev sets
// ID_VENDOR_ID and ID_MODEL_ID only for USB, so a Bluetooth pad or tablet is known by what the kernel says of it, which is also what
// libinput gives Mutter. A virtual device (bus 6: a remote desktop's pad, a uinput one) has no maker.
export function productIds(product) {
    const found = /^([0-9a-f]{1,2})\/([0-9a-f]{1,4})\/([0-9a-f]{1,4})(?:\/[0-9a-f]{1,4})?$/i.exec(typeof product === 'string' ? product : '');
    if (!found || parseInt(found[1], 16) === 6)
        return null;
    return {vendor: found[2].toLowerCase().padStart(4, '0'), product: found[3].toLowerCase().padStart(4, '0')};
}

// The device a udev add event is about, from the properties udev holds (a plain object of strings; PARENT_PRODUCT, PARENT_NAME and
// PARENT_UNIQ are the input device's own, the event node's parent), or null when it is not one the card is for. `id` is the vendor and
// product numbers ("056a-0357"): the hardware's own, never a serial or a name. `uniq` (a Bluetooth address, for matching a battery) and
// `label` (the device's own name) are for this arrival only and are never kept.
export function arrival(props) {
    const get = key => (typeof props?.[key] === 'string' ? props[key] : '');
    let vendor = get('ID_VENDOR_ID').toLowerCase();
    let product = get('ID_MODEL_ID').toLowerCase();
    if (!HEX.test(vendor) || !HEX.test(product)) {
        // Not USB (or not named by udev's usb_id): an input device's own numbers, never a camera's (cameras are USB or built in)
        const own = get('SUBSYSTEM') === 'input' ? productIds(get('PARENT_PRODUCT')) : null;
        if (!own)
            return null;
        ({vendor, product} = own);
    }
    const node = get('DEVNAME');
    const label = plainName(get('PARENT_NAME').replace(/^"|"$/g, ''));
    const name = plainName(get('ID_MODEL_FROM_DATABASE') || get('ID_MODEL')) || label || null;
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
    const uniq = get('PARENT_UNIQ').replace(/^"|"$/g, '').toLowerCase().replace(/[^0-9a-f]/g, '');
    return kind ? {kind, id, name, label, uniq: uniq.length >= 6 && uniq.length <= 16 ? uniq : ''} : null;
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

// A Bluetooth address in a UPower device's serial or native path (aa:bb:cc:dd:ee:ff, or with _ or - between the pairs), as twelve hex
// digits, or '' when there is none
export function addressIn(value) {
    const found = /(?:[0-9a-f]{2}[:_-]){5}[0-9a-f]{2}/i.exec(typeof value === 'string' ? value : '');
    return found ? found[0].toLowerCase().replace(/[^0-9a-f]/g, '') : '';
}

// Whether a UPower device is the one that was plugged in. When the device and UPower's both have an address it is decided by the
// address alone: two controllers of one model have the same name and different addresses, and each must show its own battery. With no
// address on either side, the model is the device's own name (either contains the other, case aside). Nothing else matches: with no
// match its battery is not known, and a stranger's is never shown.
export function sameDevice(arrived, upower) {
    const text = value => (typeof value === 'string' ? value.toLowerCase().replace(/\s+/g, ' ').trim() : '');
    const theirs = addressIn(upower?.serial) || addressIn(upower?.nativePath);
    if (arrived?.uniq && theirs)
        return theirs === arrived.uniq;
    const model = text(upower?.model);
    return [arrived?.label, arrived?.name].map(text).some(name => name.length >= 4 && model.length >= 4 && (model.includes(name) || name.includes(model)));
}
