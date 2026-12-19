// One wrapper of GNOME's screenshot UI for everything that hooks the start and stop of a recording (Record a how-to, Trim a
// recording). Two modules that each wrapped the same methods and gave back what they found undid each other when their keys were
// turned off in the other order than they were turned on: a how-to went on with no stop button, and a wrapper outlived the extension.
// Here each client registers hooks for the methods it wants; the methods are wrapped once, while at least one hook is registered, and
// GNOME's own are put back exactly (its own property, or none) when the last hook goes. A client that leaves is gone from the chain at
// once, whatever the order. No GNOME in this file: the suite runs it under Node.
//
// A hook is called as hook(ui, next) with `this` of the method as `ui`; next() calls the hooks after it and then GNOME's method with
// the same arguments and returns what it returned. Hooks of a method run in the order of their rank (lower first, outermost).

export const METHODS = ['_startScreencast', 'stopScreencast', '_showNotification', '_screencastFailed'];

const wrappers = new WeakMap();

// The one wrapper of this UI
export function recordingHooks(ui) {
    let hooks = wrappers.get(ui);
    if (!hooks) {
        hooks = new RecordingHooks(ui);
        wrappers.set(ui, hooks);
    }
    return hooks;
}

class RecordingHooks {
    constructor(ui) {
        this._ui = ui;
        this._clients = new Map();
        // method -> {descriptor: what was on the UI itself (or undefined), wrapper}
        this._wrapped = new Map();
    }

    // A client's hooks ({method: hook}), under its name and rank; registering again replaces the hooks
    register(name, rank, hooks) {
        this._clients.set(name, {rank, hooks});
        this._sync();
        this.verify();
    }

    unregister(name) {
        this._clients.delete(name);
        this._sync();
    }

    // Whether anything of the UI is wrapped now (for the suite)
    get wrapped() {
        return [...this._wrapped.keys()];
    }

    // A wrapper that something else took off the UI (it put back what it had saved before this was made) is put on again; one that has
    // something wrapped over it is left, and keeps working. Looked at when a client registers and when the bar arms a how-to, not on a
    // timer.
    verify() {
        const ui = this._ui;
        for (const [method, have] of this._wrapped) {
            if (this._wanted(method) && ui[method] === have.original)
                ui[method] = have.wrapper;
        }
    }

    _wanted(method) {
        for (const client of this._clients.values()) {
            if (typeof client.hooks[method] === 'function')
                return true;
        }
        return false;
    }

    _sync() {
        const ui = this._ui;
        for (const method of METHODS) {
            const have = this._wrapped.get(method);
            if (this._wanted(method)) {
                if (!have && typeof ui[method] === 'function')
                    this._wrap(method);
            } else if (have) {
                // Put back only if nothing else was wrapped over this: what is over it keeps working, since a wrapper with no hooks
                // only calls through
                if (ui[method] === have.wrapper) {
                    if (have.descriptor)
                        Object.defineProperty(ui, method, have.descriptor);
                    else
                        delete ui[method];
                    this._wrapped.delete(method);
                }
            }
        }
    }

    _wrap(method) {
        const ui = this._ui;
        const descriptor = Object.getOwnPropertyDescriptor(ui, method);
        const original = ui[method];
        const hooks = this;
        const wrapper = function (...args) {
            return hooks._call(this, method, original, args);
        };
        ui[method] = wrapper;
        this._wrapped.set(method, {descriptor, wrapper, original});
    }

    _call(self, method, original, args) {
        const chain = [...this._clients.values()].filter(client => typeof client.hooks[method] === 'function')
            .sort((a, b) => a.rank - b.rank).map(client => client.hooks[method]);
        const run = at => (at >= chain.length ? original.apply(self, args) : chain[at](self, () => run(at + 1)));
        return run(0);
    }
}
