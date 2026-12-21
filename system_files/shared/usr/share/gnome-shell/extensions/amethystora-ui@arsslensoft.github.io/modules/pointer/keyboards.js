// Which keyboards are for typing (R8-22, pointer/typing.js). Many devices call themselves a keyboard and send a key now
// and then without anyone typing: a mouse's or a receiver's extra interface, the media and power keys, a laptop's lid
// and brightness switches, a security key that types its code, a tablet's pad. The pointer hides only for a keyboard
// that is for typing. Plain JavaScript with nothing of GNOME in it, so that it is tested under node
// (build_files/shared/test-r89-look.mjs). It sees a device, never a key.

// The names of keyboards that are not for typing, as the kernel and their makers give them
const NOT_TYPING = new RegExp([
    'consumer control', 'system control', 'video bus', 'power button', 'sleep button', 'lid switch', 'tablet mode switch',
    'wmi hotkeys', 'hotkeys', 'intel hid events', 'intel hid 5 button', 'extra buttons', 'thinkpad extra',
    'asus wmi', 'dell wmi', 'hp wmi', 'ideapad extra', 'surface button', 'gpio keys', 'pc speaker',
    'yubikey', 'yubico', 'nitrokey', 'solokey', 'onlykey', 'security key', 'fido', 'u2f',
    'mouse', 'trackball', 'touchpad', 'trackpoint', 'pad', 'pen', 'stylus', 'wacom', 'tablet',
    'headset', 'headphone', 'earbuds', 'speaker', 'webcam', 'camera', 'avrcp', 'remote', 'gamepad', 'controller',
    'joystick', 'barcode',
].map(name => `\\b${name.replace(/ /g, '\\s*')}\\b`).join('|'), 'i');

// device: {keyboard, pointer, touch, tablet, pad, virtual, name}. keyboard: Clutter calls it a keyboard device; pointer,
// touch, tablet, pad: it also has those capabilities; virtual: made by software (an on-screen keyboard, a remote desktop)
export function typingKeyboard(device) {
    if (!device?.keyboard)
        return false;
    // A keyboard that is also a pointer, a pen or a pad is the other device's extra interface
    if (device.pointer || device.touch || device.tablet || device.pad)
        return false;
    // Software typing (the on-screen keyboard, a remote desktop) is typing
    if (device.virtual)
        return true;
    // By name only when type and capabilities say nothing more
    return !NOT_TYPING.test(device.name ?? '');
}
