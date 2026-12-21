// Whether an icon's drawing breaks the row (R8-20): a full square picture, a wide or tall logo, a drawing much smaller
// than its square, or a disc that fills it. Plain arithmetic on the icon's pixels, with nothing of GNOME in it, so that
// it is tested under node (build_files/shared/test-r89-look.mjs).

// A pixel counts as drawn from this alpha up
const DRAWN = 40;
// The drawing's box against the icon's square
const SMALL = 0.62;
const NARROW = 0.72;
const FULL = 0.9;
// A corner of the drawing's box, as a share of its side, and how full it must be for the drawing to be a square
const CORNER = 0.12;
const SQUARE_CORNERS = 0.85;
// A disc fills about pi/4 of its box and leaves its corners empty
const DISC = [0.72, 0.84];
const DISC_CORNERS = 0.12;

// pixels: {width, height, rowstride, channels, alpha, data} as GdkPixbuf gives them (data a Uint8Array).
// Returns null for an icon that keeps its look, or why it gets a plate: 'square', 'narrow', 'small' or 'disc'.
export function oddShape({width, height, rowstride, channels, alpha, data}) {
    if (!(width > 0 && height > 0) || !data || data.length < (height - 1) * rowstride + width * channels)
        return null;
    // No alpha at all: the picture is its own square
    if (!alpha || channels < 4)
        return 'square';
    const drawnAt = (x, y) => data[y * rowstride + x * channels + 3] >= DRAWN;
    let left = width, right = -1, top = height, bottom = -1, drawn = 0;
    for (let y = 0; y < height; y++) {
        for (let x = 0; x < width; x++) {
            if (!drawnAt(x, y))
                continue;
            drawn++;
            if (x < left)
                left = x;
            if (x > right)
                right = x;
            if (y < top)
                top = y;
            if (y > bottom)
                bottom = y;
        }
    }
    if (drawn === 0)
        return null;
    const boxW = right - left + 1, boxH = bottom - top + 1;
    const side = Math.max(width, height);
    if (Math.max(boxW, boxH) < SMALL * side)
        return 'small';
    if (Math.min(boxW, boxH) < NARROW * Math.max(boxW, boxH))
        return 'narrow';
    // How full the four corners of the drawing's box are
    const cw = Math.max(1, Math.round(boxW * CORNER)), ch = Math.max(1, Math.round(boxH * CORNER));
    let corner = 0;
    for (const [x0, y0] of [[left, top], [right - cw + 1, top], [left, bottom - ch + 1], [right - cw + 1, bottom - ch + 1]]) {
        for (let y = y0; y < y0 + ch; y++) {
            for (let x = x0; x < x0 + cw; x++)
                corner += drawnAt(x, y) ? 1 : 0;
        }
    }
    const corners = corner / (4 * cw * ch);
    const fills = boxW >= FULL * width && boxH >= FULL * height;
    if (fills && corners >= SQUARE_CORNERS)
        return 'square';
    const fill = drawn / (boxW * boxH);
    if (fills && corners <= DISC_CORNERS && fill >= DISC[0] && fill <= DISC[1])
        return 'disc';
    return null;
}

// Whether a file is the theme's own drawing: under a folder named after the theme, in one of the icon folders
export function drawnByTheme(file, theme, folders) {
    if (typeof file !== 'string' || !theme)
        return false;
    return folders.some(folder => file.startsWith(`${folder.replace(/\/+$/, '')}/${theme}/`));
}
