// Who dismissed a notification (R8-23 Just dismissed, R8-14 Quiet what you always ignore). GNOME ends a notification with
// Notification.destroy(reason) (messageTray.js), and a person's dismissal is the one that names DISMISSED itself: the
// message list's close button, Delete and Clear (messageList.js on_close). An activation, an action button and a source that
// goes away end it as well, but with the reason left to its default, or with the source's own (it sets _inDestruction first).
// So the hub wraps destroy on the prototype only while someone listens, and tells them, before GNOME's own destroy runs
// (the object is alive then), of each notification a person closed. A notification that ends by itself (transient, a
// feedback one) is never told. No gi import: build_files/shared/test-notify-logic.mjs runs it under node with stand-ins.
//
// Nothing is made per notification: with no listener the prototype has GNOME's own destroy back; with one, a dismissal costs
// a few property reads and one call per listener, and anything else costs one comparison.

// The most wrappers of ours that may be in the chain (more would only be toggles made while another extension sits on top)
const LAYERS = 4;

export function createHub(proto, dismissed) {
    const listeners = new Set();
    const ground = proto.destroy;
    let restore = null;
    let wrapper = null;
    // How many wrappers of ours are in the chain, so that toggling the key while another extension sits on top cannot grow it
    let layers = 0;

    // Whether a person closed this one: nothing else names the reason itself
    function personal(notification, reason) {
        return reason === dismissed && !notification._destroyed && !notification._amethystoraOwn &&
            !notification.isTransient && !notification.forFeedback && !notification.source?._inDestruction;
    }

    // Ours goes on top whenever it is not there: another wrapper that was under ours and put the original back takes ours
    // out of the chain, and a wrapper of ours left inside another's chain only passes the call on (it tells only while it
    // is the current one, so nobody is told twice)
    function wrap() {
        if (proto.destroy === wrapper || typeof proto.destroy !== 'function')
            return;
        // GNOME's own method is on the prototype: none of ours is in the chain
        if (proto.destroy === ground)
            layers = 0;
        if (layers >= LAYERS)
            return;
        layers++;
        const below = proto.destroy;
        const self = function (reason, ...rest) {
            if (wrapper === self && listeners.size > 0 && personal(this, reason)) {
                for (const fn of [...listeners]) {
                    try {
                        fn(this);
                    } catch (e) {
                        // The notification is never named: what it said is not for a log
                        console.error(`Amethystora UI: a dismissal's listener failed: ${e.message}`);
                    }
                }
            }
            return below.call(this, reason, ...rest);
        };
        wrapper = self;
        restore = below;
        proto.destroy = self;
    }

    function unwrap() {
        // Another wrapper on top of ours keeps calling ours, which then only passes the call on; ours goes when it is
        // the top one, now or at the next listen
        if (wrapper && proto.destroy === wrapper) {
            proto.destroy = restore;
            wrapper = null;
            restore = null;
            layers = Math.max(0, layers - 1);
        }
    }

    return {
        // fn(notification) for each dismissal by a person; the function that stops listening
        listen(fn) {
            listeners.add(fn);
            wrap();
            return () => {
                listeners.delete(fn);
                if (listeners.size === 0)
                    unwrap();
            };
        },
        // For the test: how it stands
        get state() {
            return {listeners: listeners.size, wrapped: wrapper !== null && proto.destroy === wrapper, passing: wrapper !== null, layers};
        },
    };
}
