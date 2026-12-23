//! Who a socket belongs to: the process that holds it, and what that process is.
//!
//! What can be trusted, and what cannot. The kernel says the account (the queue) and which socket (sock_diag). The
//! process's program is the kernel's too, and a Flatpak app cannot change what its sandbox says it is. A program of
//! the account outside a sandbox can make one that says anything. The name of a systemd unit is not proof: any program of the account may start itself in a scope with any app's name (Chromium
//! does it for itself). So an unsandboxed app's name is shown with a sentence that says so, and a rule that allows an
//! app holds for one program file only.

use std::fs::File;
use std::io::{self, Read};
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd, RawFd};
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};

use crate::clean;
use crate::desktop::{self, Desktops};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Kind {
    /// An app in a Flatpak sandbox
    Flatpak,
    /// An app started from the desktop, outside any sandbox
    App,
    /// Everything else: a command in a terminal, a service of the session. Recorded, never asked about.
    Program,
}

/// What the card says about how far the name can be trusted
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Note {
    /// Told apart by its sandbox
    Sandbox,
    /// Named after how it was started, which another program of the account could imitate
    Started,
    /// Started under this other app's name, which its program does not match
    Mismatch(String),
    /// A program file the account can change
    Writable,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Who {
    pub kind: Kind,
    /// What a rule holds for: `flatpak:ID`, `app:ID:PROGRAM` or `program:PROGRAM`
    pub key: String,
    pub name: String,
    pub program: String,
    pub note: Note,
}

/// What the kernel says of a process
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Facts {
    pub program: String,
    /// The account can change the program's file (it is not root's)
    pub writable: bool,
    /// Its words, the first few
    pub words: Vec<String>,
    pub terminal: bool,
    pub unit: String,
    /// The sandbox's own word, from /.flatpak-info
    pub flatpak: Option<String>,
}

pub fn gone() -> Who {
    // No name: whoever shows it says that the program had already closed
    Who { kind: Kind::Program, key: "program:".into(), name: String::new(), program: String::new(), note: Note::Started }
}

/// What a unit says about the app it was started for: (the launcher, the app's id). GNOME, Flatpak and others name
/// them app-LAUNCHER-ID-NUMBER.scope, app-ID-NUMBER.scope, app-LAUNCHER-ID@autostart.service, and D-Bus activation
/// dbus-:1.2-ID@0.service; a hyphen of an id is written \x2d.
pub fn unit_app(unit: &str) -> Option<(String, String)> {
    let (launcher, id) = if let Some(rest) = unit.strip_prefix("dbus-:") {
        let rest = rest.strip_suffix(".service")?;
        let (_, id) = rest.split_once('-')?;
        ("dbus", id.split('@').next()?)
    } else {
        let rest = unit.strip_prefix("app-")?;
        if let Some(rest) = rest.strip_suffix(".scope") {
            let mut parts: Vec<&str> = rest.split('-').collect();
            let random = parts.pop()?;
            if random.is_empty() || !random.bytes().all(|b| b.is_ascii_digit()) {
                return None;
            }
            match parts[..] {
                [id] => ("", id),
                [launcher, id] => (launcher, id),
                _ => return None,
            }
        } else {
            let rest = rest.strip_suffix(".service")?.split('@').next()?;
            match rest.split('-').collect::<Vec<_>>()[..] {
                [id] => ("", id),
                [launcher, id] => (launcher, id),
                _ => return None,
            }
        }
    };
    let id = unescape(id)?;
    desktop::is_id(&id).then(|| (launcher.to_string(), id))
}

fn unescape(text: &str) -> Option<String> {
    let mut out = Vec::new();
    let mut rest = text.as_bytes();
    while let Some((&byte, after)) = rest.split_first() {
        if byte == b'\\' {
            let hex = after.strip_prefix(b"x")?.get(..2)?;
            out.push(u8::from_str_radix(std::str::from_utf8(hex).ok()?, 16).ok()?);
            rest = &after[3..];
        } else {
            out.push(byte);
            rest = after;
        }
    }
    String::from_utf8(out).ok()
}

/// A terminal's own scopes, whose every program is one run in it
fn terminal_unit(unit: &str) -> bool {
    ["kitty-", "vte-spawn-", "ptyxis-spawn-", "tmux-spawn-"].iter().any(|p| unit.starts_with(p))
}

fn base(path: &str) -> &str {
    path.rsplit('/').next().unwrap_or(path)
}

fn interpreter(program: &str) -> bool {
    let name = base(program);
    name.starts_with("python") || ["bash", "sh", "gjs", "gjs-console", "ruby", "perl", "node", "java", "electron", "mono"].contains(&name)
}

/// Whether the program a process runs is the one its launcher names
fn matches(entry: &desktop::Entry, id: &str, facts: &Facts) -> bool {
    let exec = entry.exec.as_str();
    if !exec.is_empty() && (base(&facts.program) == exec || facts.program.contains(&format!("/{exec}/"))) {
        return true;
    }
    // A script: its interpreter is the program, and the script among its words is the system's own
    interpreter(&facts.program)
        && facts.words.iter().skip(1).any(|w| w.starts_with("/usr/") && !w.contains("..") && (w.contains(id) || (!exec.is_empty() && base(w) == exec)))
}

pub fn identify(facts: &Facts, desktops: &Desktops) -> Who {
    let program = clean::text(&facts.program, 200);
    let file = clean::text(base(&facts.program), 60);
    let other = |note| Who { kind: Kind::Program, key: format!("program:{program}"), name: file.clone(), program: program.clone(), note };
    if facts.program.is_empty() {
        return gone();
    }
    // A command in a terminal is recorded and never asked about, whatever it is
    if facts.terminal || terminal_unit(&facts.unit) {
        return other(Note::Started);
    }
    if let Some(id) = facts.flatpak.as_deref().filter(|id| desktop::is_id(id) && id.contains('.')) {
        let name = desktops.lookup(id).map(|e| e.name).unwrap_or_else(|| id.to_string());
        return Who { kind: Kind::Flatpak, key: format!("flatpak:{id}"), name, program: id.to_string(), note: Note::Sandbox };
    }
    let Some((launcher, id)) = unit_app(&facts.unit) else { return other(Note::Started) };
    let entry = desktops.lookup(&id);
    // A terminal's scope holds what runs in it, with or without a controlling terminal
    if entry.as_ref().is_some_and(|e| e.terminal_app && !matches(e, &id, facts)) {
        return other(Note::Started);
    }
    // D-Bus starts services as well as apps: without a launcher of its own it is one of those
    if launcher == "dbus" && entry.is_none() {
        return other(Note::Started);
    }
    let app = |name: String, note| Who { kind: Kind::App, key: format!("app:{id}:{program}"), name, program: program.clone(), note };
    if facts.writable {
        return app(file.clone(), Note::Writable);
    }
    match entry {
        Some(entry) if matches(&entry, &id, facts) => app(entry.name, Note::Started),
        Some(entry) => app(file.clone(), Note::Mismatch(entry.name)),
        None => app(file.clone(), Note::Started),
    }
}

// --- What /proc says ----------------------------------------------------------------------------------------------

/// Most processes looked through for one socket
const MOST_PROCESSES: usize = 4000;

fn open_at(folder: RawFd, name: &str, flags: i32) -> io::Result<OwnedFd> {
    let name = std::ffi::CString::new(name)?;
    // SAFETY: the name is a C string; the descriptor is owned at once
    let fd = unsafe { libc::openat(folder, name.as_ptr(), flags | libc::O_CLOEXEC) };
    if fd < 0 {
        return Err(io::Error::last_os_error());
    }
    // SAFETY: just opened
    Ok(unsafe { OwnedFd::from_raw_fd(fd) })
}

fn link_at(folder: RawFd, name: &str) -> Option<String> {
    let name = std::ffi::CString::new(name).ok()?;
    let mut buffer = [0u8; 4096];
    // SAFETY: the name is a C string and the length is the buffer's
    let length = unsafe { libc::readlinkat(folder, name.as_ptr(), buffer.as_mut_ptr().cast(), buffer.len()) };
    let length = usize::try_from(length).ok().filter(|l| *l < buffer.len())?;
    Some(String::from_utf8_lossy(&buffer[..length]).into_owned())
}

fn read_at(folder: RawFd, name: &str, most: u64) -> Option<Vec<u8>> {
    // Never a link, never a pipe that blocks: a sandbox's root is a folder somebody else arranged
    let fd = open_at(folder, name, libc::O_RDONLY | libc::O_NOFOLLOW | libc::O_NONBLOCK).ok()?;
    let file = File::from(fd);
    let meta = file.metadata().ok()?;
    // Files of /proc say 0 bytes; anything else must be a plain file
    if !meta.is_file() {
        return None;
    }
    let mut words = Vec::new();
    file.take(most).read_to_end(&mut words).ok()?;
    Some(words)
}

/// Whether the process whose /proc folder this is holds the socket `inode`
fn holds(folder: RawFd, inode: u64) -> bool {
    let wanted = format!("socket:[{inode}]");
    let Ok(fds) = open_at(folder, "fd", libc::O_RDONLY | libc::O_DIRECTORY) else { return false };
    let Ok(list) = std::fs::read_dir(format!("/proc/self/fd/{}", fds.as_raw_fd())) else { return false };
    list.flatten().any(|e| e.file_name().to_str().is_some_and(|name| link_at(fds.as_raw_fd(), name).as_deref() == Some(wanted.as_str())))
}

/// Whether the account can change a program's file, from its owner and mode. One that cannot be looked at, as on the
/// account's own FUSE mount (an AppImage), which refuses even root, is the account's: never a program that has gone.
fn writable(file: io::Result<(u32, u32)>) -> bool {
    file.map_or(true, |(owner, mode)| owner != 0 || mode & 0o002 != 0)
}

/// The facts of the process whose /proc folder this is
fn facts(folder: RawFd) -> Option<Facts> {
    let program = link_at(folder, "exe")?;
    let program = program.strip_suffix(" (deleted)").unwrap_or(&program).to_string();
    // The file it runs, through the kernel's own link: not the path, which may name another file by now
    let writable = writable(std::fs::metadata(format!("/proc/self/fd/{folder}/exe")).map(|meta| (meta.uid(), meta.mode())));
    let stat = String::from_utf8_lossy(&read_at(folder, "stat", 4096)?).into_owned();
    // After the name in parentheses, which may hold anything: state, parent, group, session, terminal
    let terminal = stat.rsplit_once(')')?.1.split_whitespace().nth(4).is_some_and(|tty| tty != "0");
    let group = String::from_utf8_lossy(&read_at(folder, "cgroup", 4096)?).into_owned();
    let unit = group.lines().find_map(|l| l.strip_prefix("0::")).and_then(|p| p.rsplit('/').next()).unwrap_or_default().to_string();
    let words = read_at(folder, "cmdline", 8192).unwrap_or_default().split(|b| *b == 0).take(16).map(|w| String::from_utf8_lossy(w).into_owned()).collect();
    let flatpak = read_at(folder, "root/.flatpak-info", 64 << 10).and_then(|info| flatpak_name(&String::from_utf8_lossy(&info)));
    Some(Facts { program, writable, words, terminal, unit, flatpak })
}

fn flatpak_name(info: &str) -> Option<String> {
    let mut group = false;
    for line in info.lines() {
        if line.starts_with('[') {
            group = line == "[Application]";
        } else if group && let Some(name) = line.strip_prefix("name=") {
            return Some(name.to_string());
        }
    }
    None
}

/// Where the processes and the control groups are read
pub struct Machine {
    pub proc: PathBuf,
    pub cgroups: PathBuf,
}

impl Machine {
    pub fn real() -> Machine {
        Machine { proc: "/proc".into(), cgroups: "/sys/fs/cgroup".into() }
    }

    /// The one person's account that has a session (root counts as one), or None when there are none or several
    pub fn sole_person(&self) -> Option<u32> {
        let mut found = None;
        for entry in std::fs::read_dir(self.cgroups.join("user.slice")).ok()?.flatten() {
            let name = entry.file_name();
            let uid = name.to_str().and_then(|n| n.strip_prefix("user-")?.strip_suffix(".slice")?.parse::<u32>().ok());
            // Accounts of people, systemd-homed's among them; not the system's, a greeter's or a passing one
            if let Some(uid) = uid.filter(|uid| *uid == 0 || (1000..=60513).contains(uid))
                && found.replace(uid).is_some()
            {
                return None;
            }
        }
        found
    }

    /// The facts of the process that holds the socket. The control group the socket was made in is looked through
    /// first; a process that has moved since (a launcher moves an app into its scope) is found among the rest.
    pub fn holder(&self, inode: u64, uid: u32, cgroup: Option<u64>) -> Option<Facts> {
        let first = cgroup.and_then(|id| self.cgroup_of(uid, id)).map(|folder| {
            std::fs::read_to_string(folder.join("cgroup.procs")).unwrap_or_default().lines().filter_map(|l| l.parse::<u32>().ok()).collect::<Vec<_>>()
        });
        if let Some(found) = first.as_deref().and_then(|pids| self.among(pids.iter().copied(), inode)) {
            return Some(found);
        }
        let all = std::fs::read_dir(&self.proc).ok()?.flatten().filter_map(|e| e.file_name().to_str()?.parse::<u32>().ok());
        self.among(all, inode)
    }

    fn among(&self, pids: impl Iterator<Item = u32>, inode: u64) -> Option<Facts> {
        for pid in pids.take(MOST_PROCESSES) {
            // One descriptor of the process's folder, so that a number given to another process meanwhile reads nothing
            let Ok(folder) = File::open(self.proc.join(pid.to_string())) else { continue };
            if holds(folder.as_raw_fd(), inode) && let Some(facts) = facts(folder.as_raw_fd()) {
                return Some(facts);
            }
        }
        None
    }

    /// The folder of the control group `id` (its inode), among the account's own
    fn cgroup_of(&self, uid: u32, id: u64) -> Option<PathBuf> {
        fn search(folder: &Path, id: u64, left: &mut usize, depth: usize) -> Option<PathBuf> {
            if std::fs::metadata(folder).ok()?.ino() == id {
                return Some(folder.to_path_buf());
            }
            if depth == 0 {
                return None;
            }
            for entry in std::fs::read_dir(folder).ok()?.flatten() {
                if entry.file_type().is_ok_and(|t| t.is_dir()) {
                    *left = left.checked_sub(1)?;
                    if let Some(found) = search(&entry.path(), id, left, depth - 1) {
                        return Some(found);
                    }
                }
            }
            None
        }
        search(&self.cgroups.join(format!("user.slice/user-{uid}.slice")), id, &mut 4000, 8)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::net::UnixStream;

    fn desktops() -> (Desktops, PathBuf) {
        let folder = std::env::temp_dir().join(format!("outbound-desktops-{}-{:?}", std::process::id(), std::thread::current().id()));
        std::fs::create_dir_all(&folder).unwrap();
        for (id, words) in [
            ("org.mozilla.firefox", "Name=Firefox\nExec=firefox %u\n"),
            ("org.gnome.Ptyxis", "Name=Terminal\nExec=ptyxis\nCategories=System;TerminalEmulator;\n"),
            ("org.gnome.Weather", "Name=Weather\nExec=gapplication launch org.gnome.Weather\n"),
            ("org.example.Chat", "Name=Chat\nExec=chat\n"),
        ] {
            std::fs::write(folder.join(format!("{id}.desktop")), format!("[Desktop Entry]\n{words}")).unwrap();
        }
        (Desktops(vec![folder.clone()]), folder)
    }

    fn process(program: &str, unit: &str) -> Facts {
        Facts { program: program.into(), unit: unit.into(), words: vec![program.into()], ..Facts::default() }
    }

    #[test]
    fn units_name_their_apps() {
        for (unit, launcher, id) in [
            ("app-gnome-org.mozilla.firefox-1234.scope", "gnome", "org.mozilla.firefox"),
            ("app-flatpak-io.github.x.y-3212274033.scope", "flatpak", "io.github.x.y"),
            ("app-org.chromium.Chromium-18.scope", "", "org.chromium.Chromium"),
            ("app-gnome-amethystora\\x2dvault-404322.scope", "gnome", "amethystora-vault"),
            ("app-gnome-org.gnome.Software@autostart.service", "gnome", "org.gnome.Software"),
            ("dbus-:1.2-org.gnome.Nautilus@0.service", "dbus", "org.gnome.Nautilus"),
        ] {
            assert_eq!(unit_app(unit), Some((launcher.to_string(), id.to_string())), "{unit}");
        }
        for unit in ["kitty-10088-0.scope", "pipewire.service", "app-x.scope", "app-a-b-c-1.scope", "app-gnome-..\\x2f..-1.scope", "app-\\x", "session-2.scope", ""] {
            assert_eq!(unit_app(unit), None, "{unit}");
        }
    }

    #[test]
    fn an_app_is_named_by_its_launcher_only_when_its_program_fits() {
        let (desktops, folder) = desktops();
        let unit = "app-gnome-org.mozilla.firefox-9.scope";
        let real = identify(&process("/usr/lib64/firefox/firefox", unit), &desktops);
        assert_eq!((real.kind, real.name.as_str(), &real.note), (Kind::App, "Firefox", &Note::Started));
        assert_eq!(real.key, "app:org.mozilla.firefox:/usr/lib64/firefox/firefox");

        // Another program under Firefox's name is not called Firefox, and no rule of Firefox's holds for it
        let fake = identify(&process("/usr/bin/curl", unit), &desktops);
        assert_eq!((fake.name.as_str(), &fake.note), ("curl", &Note::Mismatch("Firefox".into())));
        assert_ne!(fake.key, real.key);
        let home = identify(&Facts { writable: true, ..process("/var/home/a/firefox", unit) }, &desktops);
        assert_eq!((home.name.as_str(), &home.note), ("firefox", &Note::Writable));

        let weather = Facts { words: vec!["gjs".into(), "/usr/share/org.gnome.Weather/org.gnome.Weather".into()], ..process("/usr/bin/gjs-console", "app-gnome-org.gnome.Weather-3.scope") };
        assert_eq!(identify(&weather, &desktops).name, "Weather");
        let script = Facts { words: vec!["python3".into(), "/var/home/a/x.py".into()], ..process("/usr/bin/python3.15", unit) };
        assert_eq!(identify(&script, &desktops).name, "python3.15");
        std::fs::remove_dir_all(folder).unwrap();
    }

    #[test]
    fn a_program_in_a_terminal_is_never_an_app() {
        let (desktops, folder) = desktops();
        let unit = "app-gnome-org.mozilla.firefox-9.scope";
        for facts in [
            Facts { terminal: true, ..process("/usr/lib64/firefox/firefox", unit) },
            Facts { terminal: true, flatpak: Some("org.example.Chat".into()), ..process("/app/bin/chat", unit) },
            process("/usr/bin/curl", "kitty-10088-0.scope"),
            process("/usr/bin/curl", "vte-spawn-abc.scope"),
            process("/usr/bin/curl", "app-gnome-org.gnome.Ptyxis-4.scope"),
            process("/usr/bin/ssh", "run-p1-i2.service"),
            process("/usr/libexec/gnome-software-helper", "dbus-:1.2-org.gnome.Nothing@0.service"),
            process("", ""),
        ] {
            assert_eq!(identify(&facts, &desktops).kind, Kind::Program, "{facts:?}");
        }
        std::fs::remove_dir_all(folder).unwrap();
    }

    #[test]
    fn a_flatpak_is_named_by_its_sandbox_not_by_its_scope() {
        let (desktops, folder) = desktops();
        let facts = Facts { flatpak: Some("org.example.Chat".into()), ..process("/app/bin/x", "app-gnome-org.mozilla.firefox-9.scope") };
        let who = identify(&facts, &desktops);
        assert_eq!((who.kind, who.key.as_str(), who.name.as_str(), who.note), (Kind::Flatpak, "flatpak:org.example.Chat", "Chat", Note::Sandbox));
        assert_eq!(flatpak_name("[Instance]\nname=no\n[Application]\nname=org.x.Y\n").as_deref(), Some("org.x.Y"));
        std::fs::remove_dir_all(folder).unwrap();
    }

    #[test]
    fn the_holder_of_a_real_socket_is_found() {
        let (one, _other) = UnixStream::pair().unwrap();
        let inode = std::fs::metadata(format!("/proc/self/fd/{}", one.as_raw_fd())).unwrap().ino();
        // SAFETY: no arguments
        let uid = unsafe { libc::getuid() };
        let facts = Machine::real().holder(inode, uid, None).expect("this process holds it");
        assert_eq!(facts.program, std::env::current_exe().unwrap().to_string_lossy());
        assert_eq!(Machine::real().holder(u64::MAX, uid, Some(1)), None);
    }

    #[test]
    fn a_link_or_a_pipe_where_a_sandbox_keeps_its_word_is_not_read() {
        let folder = std::env::temp_dir().join(format!("outbound-link-{}", std::process::id()));
        std::fs::create_dir_all(&folder).unwrap();
        std::os::unix::fs::symlink("/proc/self/status", folder.join("link")).unwrap();
        let pipe = std::ffi::CString::new(folder.join("pipe").to_str().unwrap()).unwrap();
        // SAFETY: a C string
        assert_eq!(unsafe { libc::mkfifo(pipe.as_ptr(), 0o600) }, 0);
        let dir = File::open(&folder).unwrap();
        assert_eq!(read_at(dir.as_raw_fd(), "link", 100), None);
        assert_eq!(read_at(dir.as_raw_fd(), "pipe", 100), None);
        std::fs::remove_dir_all(folder).unwrap();
    }

    #[test]
    fn a_program_that_cannot_be_looked_at_is_the_accounts_not_gone() {
        assert!(writable(Err(io::Error::from(io::ErrorKind::PermissionDenied))), "an AppImage's own mount");
        assert!(writable(Ok((1000, 0o100_755))) && writable(Ok((0, 0o100_757))));
        assert!(!writable(Ok((0, 0o100_755))));
    }

    #[test]
    fn one_persons_session_and_no_other() {
        let root = std::env::temp_dir().join(format!("outbound-sessions-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        let machine = Machine { proc: "/proc".into(), cgroups: root.clone() };
        let slice = |name: &str| std::fs::create_dir_all(root.join("user.slice").join(name)).unwrap();
        assert_eq!(machine.sole_person(), None);
        // The display manager's and a greeter's are nobody's
        for name in ["user-42.slice", "user-60578.slice", "user-1000.slice"] {
            slice(name);
        }
        assert_eq!(machine.sole_person(), Some(1000));
        slice("user-1001.slice");
        assert_eq!(machine.sole_person(), None);
        std::fs::remove_dir(root.join("user.slice/user-1001.slice")).unwrap();
        slice("user-0.slice");
        assert_eq!(machine.sole_person(), None, "root's lookups are not the person's either");
        let _ = std::fs::remove_dir_all(&root);
    }
}
