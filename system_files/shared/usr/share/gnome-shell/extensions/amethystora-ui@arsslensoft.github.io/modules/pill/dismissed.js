// The one hub of "a person dismissed this notification" for the parts that ask (pill/dismisshub.js says how it is told).

import * as MessageTray from 'resource:///org/gnome/shell/ui/messageTray.js';

import {createHub} from './dismisshub.js';

let hub = null;

// fn(notification) for each dismissal by a person, called while the notification is alive; returns the function that
// stops listening. With no one listening, GNOME's own destroy is on the prototype again.
export function listen(fn) {
    hub ??= createHub(MessageTray.Notification.prototype, MessageTray.NotificationDestroyedReason.DISMISSED);
    return hub.listen(fn);
}
