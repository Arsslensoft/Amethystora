// What a process's cgroup says of it, with no GNOME in the file so that a suite can run it: the Flatpak a process runs in. Flatpak
// starts every app in a systemd scope of its own (app-flatpak-ID-N.scope), which the app cannot make name another app, so the scope
// is how the shell knows a caller of its bus objects is a sandboxed app (dock/launcher.js and tools/share.js ask through lib/caller.js).

// The app id a Flatpak's scope names in the text of /proc/PID/cgroup, or null for any other process
export function flatpakOf(cgroup) {
    if (typeof cgroup !== 'string')
        return null;
    const line = cgroup.split('\n').find(l => l.startsWith('0::')) ?? '';
    for (const part of line.slice(3).split('/').reverse()) {
        const match = /^app-flatpak-(.+?)-\d+\.scope$/.exec(part);
        if (match)
            return match[1].replace(/\\x([0-9a-fA-F]{2})/g, (m, hex) => String.fromCharCode(parseInt(hex, 16)));
    }
    return null;
}

// Whether the scope names a Snap (snap.NAME.APP-ID.scope), the other sandbox a desktop may meet
export function snapOf(cgroup) {
    if (typeof cgroup !== 'string')
        return null;
    const line = cgroup.split('\n').find(l => l.startsWith('0::')) ?? '';
    for (const part of line.slice(3).split('/').reverse()) {
        const match = /^snap\.([^.]+)\..*\.scope$/.exec(part);
        if (match)
            return match[1];
    }
    return null;
}
