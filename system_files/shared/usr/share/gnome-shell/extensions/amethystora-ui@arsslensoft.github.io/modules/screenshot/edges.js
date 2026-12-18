// Where the nearest edges are around a point of a still of the screen (R9-13, Measure): from the point, outwards in
// each of the four directions, the first pixel whose colour differs from the point's by more than a little. Plain
// arithmetic on the still's pixels, with nothing of GNOME in it, so that it is tested under node
// (build_files/shared/test-r89-look.mjs).

// How far apart two colours are before it counts as an edge: the sum of the red, green and blue differences
export const TOLERANCE = 24;

// still: {width, height, rowstride, channels, data}. (x, y) a pixel of it. Returns the run of the point's colour around
// it: {left, right, top, bottom}, each the last pixel of that colour (or the still's own edge), so that the space is
// right - left + 1 pixels wide and bottom - top + 1 high. null for a point outside the still.
export function edgesAt(still, x, y, tolerance = TOLERANCE) {
    const {width, height, rowstride, channels, data} = still ?? {};
    x = Math.floor(x);
    y = Math.floor(y);
    if (!data || !(x >= 0 && y >= 0 && x < width && y < height))
        return null;
    const at = (px, py) => py * rowstride + px * channels;
    const origin = at(x, y);
    const r = data[origin], g = data[origin + 1], b = data[origin + 2];
    const differs = i => Math.abs(data[i] - r) + Math.abs(data[i + 1] - g) + Math.abs(data[i + 2] - b) > tolerance;
    let left = x, right = x, top = y, bottom = y;
    while (left > 0 && !differs(at(left - 1, y)))
        left--;
    while (right < width - 1 && !differs(at(right + 1, y)))
        right++;
    while (top > 0 && !differs(at(x, top - 1)))
        top--;
    while (bottom < height - 1 && !differs(at(x, bottom + 1)))
        bottom++;
    return {left, right, top, bottom};
}

// The size of a box dragged from (x0, y0) to (x1, y1), in the still's pixels, both ends counted
export function boxSize(x0, y0, x1, y1) {
    return {width: Math.abs(Math.round(x1) - Math.round(x0)) + 1, height: Math.abs(Math.round(y1) - Math.round(y0)) + 1};
}
