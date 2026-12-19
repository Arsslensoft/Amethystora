// The right size on every screen (R8-07): the one place a change of scales is sent to Mutter, and every rule that decides whether it
// may be, apart from the shell so that build_files/shared/test-screen-sizes-dbus.mjs can run it under gjs against a stand-in
// DisplayConfig. Nothing here imports the shell.
//
// A change is sent only when: no confirmation is waiting (GNOME's "keep these display settings?" counts down 20 s and any apply
// cancels that countdown, and Revert with it); the connectors are still the monitors they were meant for; the layout can be made
// valid with no monitor for lease taken out of it (sizeslogic.js's planScales); and, when it is counted, fewer than three have
// been sent in the last minute. A configuration the state has moved on from is read again once.

import {apply, currentState, isStale} from './sizesdbus.js';
import {mayApply, planScales, readState, sameMonitor} from './sizeslogic.js';

// GNOME's countdown is 20 s (Mutter's DEFAULT_DISPLAY_CONFIGURATION_TIMEOUT, a timer in whole seconds that can fire a second late):
// nothing is applied for 25 s after it was asked, and a change of the configuration in that time and for PERSONAL_S more (the look
// that comes when the wait is over) is a person's: both of Settings' reverts happen within the countdown
//
// One window remains that nothing outside Mutter can close: a Settings apply that Mutter dispatches between the gate's last look
// (just before apply()) and the dispatch of ours is accepted against the same serial (a D-Bus apply does not bump it). It needs
// both within a bus round trip; ours would then cancel that confirmation. It is accepted.
export const CONFIRM_S = 25;
export const PERSONAL_S = 5;

// What is known across calls: when a confirmation may be waiting, when a change is a person's, and when scales were last sent
export class Gate {
    constructor() {
        this.confirmUntil = 0;
        this.personalUntil = 0;
        this.sent = [];
    }

    // Seconds, on any clock that only goes forward
    confirmAsked(now) {
        this.confirmUntil = now + CONFIRM_S;
        this.personalUntil = this.confirmUntil + PERSONAL_S;
    }

    held(now) {
        return now < this.confirmUntil;
    }

    personal(now) {
        return now < this.personalUntil;
    }
}

// wanted: connector -> {scale, ident} (ident: {vendor, product, serial} of the monitor it is meant for). Answers {ok: true} or
// {ok: false, why}: held, capped, moved, impossible, failed, cancelled.
export async function changeScales(wanted, {gate, now, count = false, cancellable, state = null, options, isCancelled = e => false, warn = () => {}}) {
    let known = state;
    for (let attempt = 0; attempt < 2; attempt++) {
        try {
            if (gate.held(now()))
                return {ok: false, why: 'held'};
            if (!known)
                known = readState(await currentState(cancellable, options));
            if (!known)
                return {ok: false, why: 'failed'};
            for (const [connector, {ident}] of wanted) {
                if (!sameMonitor(known, connector, ident))
                    return {ok: false, why: 'moved'};
            }
            const plan = planScales(known, new Map([...wanted].map(([connector, {scale}]) => [connector, scale])));
            if (!plan)
                return {ok: false, why: 'impossible'};
            // Counted when it is sent, so that one sent again after a stale answer counts twice
            if (count) {
                if (!mayApply(gate.sent, now()))
                    return {ok: false, why: 'capped'};
                gate.sent.push(now());
            }
            // The confirmation may have been asked while the state was read
            if (gate.held(now()))
                return {ok: false, why: 'held'};
            await apply(plan, cancellable, options);
            return {ok: true};
        } catch (e) {
            if (isCancelled(e))
                return {ok: false, why: 'cancelled'};
            if (attempt === 0 && isStale(e)) {
                known = null;
                continue;
            }
            warn(e);
            return {ok: false, why: 'failed'};
        }
    }
    return {ok: false, why: 'failed'};
}
