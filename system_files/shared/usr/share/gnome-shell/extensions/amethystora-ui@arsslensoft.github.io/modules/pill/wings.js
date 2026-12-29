// The date and the time while the pill shows something else: with the pointer on it, the plate's left end slides out
// with the date and its right end with the time (the other way round in a right-to-left language). What the pill shows
// stays where it is, so that nothing moves from under the pointer: the ends go past the pill's own room, by translation
// alone, and the bar is laid out once as they open and not again. Where the desktop style draws the bar's button as a
// piece of its own (islands, segments, capsule), that piece opens with them (clock.js), and both wings are as wide as the
// wider, so that it opens the same both ways.
//
// The ends travel on the pill's own spring (spring.js), or its plain curve on a slow computer; under reduce motion they
// are there at once and the words fade. This travel is added to the pill's own changes of width (clock.js draws the
// sum), so that either can start while the other runs. The words are cut at the ends as they pass over them.

import Clutter from 'gi://Clutter';
import Graphene from 'gi://Graphene';
import St from 'gi://St';

import {SETTLE_MS, springAt} from './spring.js';
import {wordsAt} from './wingslogic.js';

// Logical pixels: outside the words, between them and the line, the line, and how far the words come out from under the middle
const PAD = 12;
const GAP = 11;
const LINE = 1;
const TUCK = 12;
// Milliseconds of the plain curve, and of the words' fade under reduce motion
const PLAIN = 360;
const FADE = 150;
const CURVE = [new Graphene.Point({x: 0.2, y: 0.8}), new Graphene.Point({x: 0.2, y: 1.08})];

export class Wings {
    // moved(): the ends are somewhere else now, and the pill draws them there
    constructor(plate, scale, moved) {
        this._scale = scale;
        this._moved = moved;
        this._open = false;
        this._motion = null;
        // How far each end is out now, and how far it goes: left, right
        this.out = [0, 0];
        this.room = [0, 0];
        this._needs = [0, 0];
        this._extra = [0, 0];

        this._sheet = new St.Widget({visible: false});
        this._sides = ['date', 'time'].map(name => {
            const wing = new St.Widget({style_class: 'amethystora-pill-wing', visible: true});
            wing.words = new St.Label({style_class: `amethystora-pill-content amethystora-pill-wing-${name}`});
            wing.words.clutter_text.use_markup = false;
            wing.line = new St.Widget({style_class: 'amethystora-pill-wing-line'});
            wing.add_child(wing.words);
            wing.add_child(wing.line);
            this._sheet.add_child(wing);
            return wing;
        });
        plate.add_child(this._sheet);
        this._gone = false;
        this._sheet.connect('destroy', () => this.stop());
    }

    get isOpen() {
        return this._open;
    }

    get moving() {
        return !!this._motion;
    }

    // The two wings as they stand, left and right, and their words: for clicks and for the suites
    get actors() {
        return this._sides;
    }

    get words() {
        return this._sides.map(wing => wing.words.text);
    }

    // What they say, left and right; the colour of the words, the plate's own; and how much closer than usual the pill's
    // own content sits to each end (its button's padding), made up for before the line
    say(texts, [red, green, blue], extra) {
        this._extra = extra;
        this._sides.forEach((wing, i) => {
            if (wing.words.text !== texts[i])
                wing.words.text = texts[i];
            const ink = `color: rgb(${red}, ${green}, ${blue});`;
            if (wing.ink !== ink) {
                wing.ink = ink;
                wing.words.set_style(ink);
                wing.line.set_style(`background-color: rgba(${red}, ${green}, ${blue}, 0.3);`);
            }
        });
    }

    // The room each wing takes for what it says, or for the wider's words with `even`
    wanted(even) {
        const s = this._scale();
        this._needs = this._sides.map((wing, i) => {
            // The first time they have not been on screen, and would be measured in a font that is not theirs
            wing.words.ensure_style();
            return Math.ceil(wing.words.get_preferred_width(-1)[1] + (PAD + GAP + LINE + this._extra[i]) * s);
        });
        return even ? this._needs.map(() => Math.max(...this._needs)) : [...this._needs];
    }

    // Out as far as `room` ([left, right], from wanted()), or back in with null; asked again while out, it goes to the room now
    set(wide, {spring, reduce}) {
        if (this._gone)
            return;
        const open = !!wide;
        const room = wide ?? this.room;
        const to = open ? room : [0, 0];
        if (open === this._open && room.every((r, i) => r === this.room[i]))
            return;
        const speed = this._speed();
        this._stop();
        const fresh = open && !this._open;
        this._open = open;
        this.room = room;
        for (const wing of this._sides)
            wing.reactive = open;
        if (open)
            this._sheet.show();
        this._sheet.queue_relayout();
        this._sheet.remove_transition('opacity');
        if (reduce || !this._sheet.mapped) {
            this._fade(open, to, fresh, reduce);
            return;
        }
        this._sheet.opacity = 255;
        const factor = St.Settings.get().slow_down_factor || 1;
        const motion = {to, from: this.out.map((out, i) => out - to[i]), speed: spring ? speed : [0, 0], spring, factor};
        motion.timeline = new Clutter.Timeline({
            actor: this._sheet,
            duration: Math.max(1, Math.round((spring ? SETTLE_MS : PLAIN) * factor)),
        });
        if (!spring)
            motion.timeline.set_cubic_bezier_progress(...CURVE);
        this._motion = motion;
        motion.timeline.connect('new-frame', (timeline, ms) => {
            if (this._motion !== motion)
                return;
            motion.elapsed = ms / 1000 / factor;
            motion.part = timeline.get_progress();
            this._step();
        });
        motion.timeline.connect('completed', () => {
            if (this._motion !== motion)
                return;
            this._motion = null;
            this._rest(to);
        });
        motion.elapsed = 0;
        motion.part = 0;
        this._step();
        motion.timeline.start();
    }

    // Reduce motion: the ends are where they go at once, and only the words come and go by fading
    _fade(open, to, fresh, reduce) {
        this._rest(open ? to : [0, 0]);
        if (open && fresh && reduce && this._sheet.mapped) {
            this._sheet.opacity = 0;
            this._sheet.ease({opacity: 255, duration: FADE, mode: Clutter.AnimationMode.EASE_OUT_QUAD});
        } else {
            this._sheet.opacity = 255;
        }
    }

    _step() {
        const {from, to, speed, spring, elapsed, part} = this._motion;
        this.out = to.map((rest, i) => Math.max(0, rest + (spring ? springAt(from[i], speed[i], elapsed)[0] : from[i] * (1 - part))));
        this._moved();
    }

    // How fast each end moves now, in pixels a second of the spring's own time: what a change of mind carries on with
    _speed() {
        const motion = this._motion;
        return motion?.spring ? motion.from.map((from, i) => springAt(from, motion.speed[i], motion.elapsed)[1]) : [0, 0];
    }

    _rest(out) {
        this.out = [...out];
        if (!this._open)
            this._sheet.hide();
        this._moved();
    }

    _stop() {
        const motion = this._motion;
        this._motion = null;
        motion?.timeline.stop();
    }

    // Laid out with the plate, `width` by `height` at `top` in it
    allocate(width, top, height) {
        const s = this._scale();
        this._sheet.allocate(new Clutter.ActorBox({x1: 0, y1: top, x2: width, y2: top + height}));
        this._height = height;
        this._width = width;
        this._sides.forEach((wing, i) => {
            const room = this.room[i];
            const x = i ? width : -room;
            wing.allocate(new Clutter.ActorBox({x1: x, y1: 0, x2: x + room, y2: height}));
            const [, w] = wing.words.get_preferred_width(-1);
            const [, h] = wing.words.get_preferred_height(w);
            // The line is beside the pill's own content, the words beyond it
            const line = i ? this._extra[1] * s : room - (this._extra[0] + LINE) * s;
            // In a wing wider than its words they sit in the middle of what is over
            const over = (room - this._needs[i]) / 2;
            const left = Math.round(i ? line + (LINE + GAP) * s + over : line - GAP * s - w - over);
            const y = Math.round((height - h) / 2);
            wing.words.allocate(new Clutter.ActorBox({x1: left, y1: y, x2: left + w, y2: y + h}));
            const tall = Math.round(height / 2);
            const from = Math.round((height - tall) / 2);
            wing.line.allocate(new Clutter.ActorBox({x1: line, y1: from, x2: line + LINE * s, y2: from + tall}));
        });
    }

    // The words where the plate's two ends are now: `left` and `right` are how far the pill's own change of width has its
    // ends from their places
    draw([left, right]) {
        if (this._gone || !this._sheet.visible || this._width === undefined)
            return;
        const s = this._scale();
        this._sides.forEach((wing, i) => {
            const {tucked, shown} = wordsAt(this.out[i], this.room[i]);
            wing.translation_x = i ? right : left;
            wing.words.translation_x = (i ? -1 : 1) * tucked * TUCK * s;
            wing.opacity = Math.round(255 * shown);
        });
        const x1 = left - this.out[0];
        const x2 = this._width + right + this.out[1];
        this._sheet.set_clip(x1, 0, Math.max(0, x2 - x1), this._height);
    }

    // Nothing moves or draws from here on: its actors are going
    stop() {
        this._gone = true;
        this._stop();
    }

    destroy() {
        this.stop();
        this._sheet.destroy();
    }
}
