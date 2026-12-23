//! What is kept for each account: the rules it answered, and the first connection of each app to each host. One file
//! per account in a folder only root can read, written whole and moved into place; an address or a name is never
//! written anywhere else, and a record is dropped after 30 days.

use std::collections::{HashMap, HashSet};
use std::io::{self, Read, Write};
use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
use std::path::PathBuf;

use serde::{Deserialize, Serialize};

pub const MOST_RECORDS: usize = 1000;
pub const MOST_RULES: usize = 500;
pub const KEPT_SECONDS: u64 = 30 * 24 * 3600;
const LARGEST: u64 = 4 << 20;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Rule {
    pub key: String,
    pub name: String,
    pub allow: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Record {
    pub key: String,
    pub name: String,
    pub host: String,
    pub port: u16,
    pub udp: bool,
    /// Seconds since 1970
    pub first: u64,
    pub last: u64,
    /// seen, allowed, blocked or passed
    pub outcome: String,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct Account {
    pub rules: Vec<Rule>,
    pub records: Vec<Record>,
}

impl Account {
    /// The rule for this key: its own, or a block of the same app under another program
    pub fn rule(&self, key: &str) -> Option<bool> {
        let blocked = |rule: &Rule| !rule.allow && (rule.key == key || app_of(&rule.key).is_some_and(|app| app_of(key) == Some(app)));
        if self.rules.iter().any(blocked) {
            return Some(false);
        }
        self.rules.iter().find(|r| r.key == key).map(|r| r.allow)
    }

    pub fn set_rule(&mut self, key: &str, name: &str, allow: bool) {
        self.rules.retain(|r| r.key != key);
        if self.rules.len() >= MOST_RULES {
            self.rules.remove(0);
        }
        self.rules.push(Rule { key: key.into(), name: name.into(), allow });
    }

    /// Records a connection; true when it is one not seen before (or its outcome changed)
    #[allow(clippy::too_many_arguments)]
    pub fn note(&mut self, now: u64, key: &str, name: &str, host: &str, port: u16, udp: bool, outcome: &str) -> bool {
        if let Some(record) = self.records.iter_mut().find(|r| r.key == key && r.host == host && r.port == port && r.udp == udp) {
            record.last = now;
            let changed = record.outcome != outcome;
            record.outcome = outcome.into();
            return changed;
        }
        self.expire(now);
        if self.records.len() >= MOST_RECORDS {
            let oldest = self.records.iter().enumerate().min_by_key(|(_, r)| r.last).map(|(i, _)| i);
            if let Some(oldest) = oldest {
                self.records.swap_remove(oldest);
            }
        }
        self.records.push(Record { key: key.into(), name: name.into(), host: host.into(), port, udp, first: now, last: now, outcome: outcome.into() });
        true
    }

    pub fn expire(&mut self, now: u64) {
        self.records.retain(|r| now.saturating_sub(r.last) < KEPT_SECONDS);
    }

    /// Takes away the rules and records of one key, or everything
    pub fn forget(&mut self, key: Option<&str>) {
        match key {
            Some(key) => {
                self.rules.retain(|r| r.key != key);
                self.records.retain(|r| r.key != key);
            }
            None => *self = Account::default(),
        }
    }
}

/// The app of an `app:ID:PROGRAM` key
fn app_of(key: &str) -> Option<&str> {
    key.strip_prefix("app:")?.split(':').next()
}

pub struct Store {
    folder: PathBuf,
    accounts: HashMap<u32, Account>,
    dirty: HashSet<u32>,
}

impl Store {
    pub fn new(folder: PathBuf) -> Store {
        Store { folder, accounts: HashMap::new(), dirty: HashSet::new() }
    }

    fn path(&self, uid: u32) -> PathBuf {
        self.folder.join(format!("{uid}.json"))
    }

    /// The account's data, read from its file the first time. A file that cannot be read whole is set aside rather
    /// than written over, so that what was blocked can be looked at.
    pub fn account(&mut self, uid: u32, now: u64) -> &mut Account {
        let path = self.path(uid);
        self.accounts.entry(uid).or_insert_with(|| {
            let mut words = Vec::new();
            let read = std::fs::OpenOptions::new().read(true).custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK).open(&path).and_then(|f| f.take(LARGEST).read_to_end(&mut words));
            let mut account = match read {
                Ok(_) => serde_json::from_slice::<Account>(&words).unwrap_or_else(|_| {
                    eprintln!("The rules of account {uid} could not be read; they are set aside and it is asked again");
                    let _ = std::fs::rename(&path, path.with_extension("json.bad"));
                    Account::default()
                }),
                Err(_) => Account::default(),
            };
            account.expire(now);
            account.records.truncate(MOST_RECORDS);
            account.rules.truncate(MOST_RULES);
            account
        })
    }

    pub fn changed(&mut self, uid: u32) {
        self.dirty.insert(uid);
    }

    pub fn is_dirty(&self) -> bool {
        !self.dirty.is_empty()
    }

    pub fn save(&mut self) {
        for uid in std::mem::take(&mut self.dirty) {
            if let Err(error) = self.write(uid) {
                eprintln!("The rules of account {uid} could not be written: {error}");
            }
        }
    }

    fn write(&self, uid: u32) -> io::Result<()> {
        let Some(account) = self.accounts.get(&uid) else { return Ok(()) };
        std::fs::create_dir_all(&self.folder)?;
        std::fs::set_permissions(&self.folder, std::fs::Permissions::from_mode(0o700))?;
        let temporary = self.folder.join(format!(".{uid}.tmp"));
        let _ = std::fs::remove_file(&temporary);
        let mut file = std::fs::OpenOptions::new().write(true).create_new(true).mode(0o600).open(&temporary)?;
        file.write_all(&serde_json::to_vec(account).map_err(io::Error::other)?)?;
        file.sync_all()?;
        std::fs::rename(&temporary, self.path(uid))?;
        std::fs::File::open(&self.folder)?.sync_all()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn folder(name: &str) -> PathBuf {
        let folder = std::env::temp_dir().join(format!("outbound-state-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&folder);
        folder
    }

    #[test]
    fn a_block_holds_for_the_app_and_an_allow_for_one_program() {
        let mut account = Account::default();
        account.set_rule("app:org.x:/usr/bin/x", "X", true);
        assert_eq!(account.rule("app:org.x:/usr/bin/x"), Some(true));
        assert_eq!(account.rule("app:org.x:/home/x"), None);
        account.set_rule("app:org.y:/usr/bin/y", "Y", false);
        assert_eq!(account.rule("app:org.y:/usr/bin/other"), Some(false));
        assert_eq!(account.rule("app:org.yy:/usr/bin/y"), None);
        account.set_rule("flatpak:org.z", "Z", false);
        assert_eq!(account.rule("flatpak:org.z"), Some(false));
    }

    #[test]
    fn records_are_bounded_and_grow_old() {
        let mut account = Account::default();
        for i in 0..(MOST_RECORDS + 50) {
            assert!(account.note(1000 + i as u64, "k", "K", &format!("h{i}"), 443, false, "seen"));
        }
        assert_eq!(account.records.len(), MOST_RECORDS);
        assert!(!account.note(3000, "k", "K", &format!("h{}", MOST_RECORDS), 443, false, "seen"));
        account.expire(3000 + KEPT_SECONDS);
        assert!(account.records.is_empty());
    }

    #[test]
    fn saved_privately_and_a_broken_file_is_set_aside() {
        let folder = folder("save");
        let mut store = Store::new(folder.clone());
        store.account(1000, 0).set_rule("flatpak:org.x", "X", false);
        store.changed(1000);
        store.save();
        let mode = |p: &std::path::Path| std::fs::metadata(p).unwrap().permissions().mode() & 0o777;
        assert_eq!((mode(&folder), mode(&folder.join("1000.json"))), (0o700, 0o600));
        assert_eq!(Store::new(folder.clone()).account(1000, 0).rule("flatpak:org.x"), Some(false));

        std::fs::write(folder.join("1000.json"), "{\"rules\":[{\"ke").unwrap();
        assert_eq!(Store::new(folder.clone()).account(1000, 0).rule("flatpak:org.x"), None);
        assert!(folder.join("1000.json.bad").exists());
        std::fs::remove_dir_all(folder).unwrap();
    }
}
