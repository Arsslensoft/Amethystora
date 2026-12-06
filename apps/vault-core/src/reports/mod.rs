//! Security reports (plans/vault-kemlock, docs/security-reports.md of kemlock-core, the contract every Kemlock client holds): the
//! findings of a vault, computed on this computer from what the vault holds and never sent anywhere. `report` is a pure function of
//! a `ReportInput`: no I/O, no clock (`now` is the time) and no network. What needs the network (Pwned Passwords counts, a list
//! refresh, the email lookup) is done by the caller and put into the input.
//!
//! This is phase 1: `exposed`, `compromisedSite`, `reused`, `weak`, `unsecured` and `noTwoStep`, with the dismissals of section 6.
//! The types read and write the JSON of the shared vectors (`tests/vectors/reports`).
//!
//! A password never leaves the input as plain text more than it has to: it is a `Secret`, which wipes, and logins are grouped by a
//! per-run random-keyed HMAC-SHA-256 of it, never by the text.

pub mod data;
pub mod domain;
pub mod map;
pub mod pwned;
pub mod settings;
pub mod strength;

use std::cmp::Ordering;
use std::collections::{BTreeMap, HashMap};

use hmac::{Hmac, Mac};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sha2::Sha256;
use zeroize::Zeroize;

use crate::items::Secret;

/// What a login's `match` says of a website rule: a regular expression and never are no site
const MATCH_REGEX: i64 = 4;
const MATCH_NEVER: i64 = 5;

// --- The input ----------------------------------------------------------------------------------------------------------------

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct InputSettings {
    #[serde(default = "default_old_days")]
    pub old_password_days: i64,
}

fn default_old_days() -> i64 {
    365
}

impl Default for InputSettings {
    fn default() -> InputSettings {
        InputSettings { old_password_days: default_old_days() }
    }
}

#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq, Eq)]
pub struct Uri {
    #[serde(default)]
    pub uri: String,
    #[serde(rename = "match", default)]
    pub match_kind: Option<i64>,
}

/// One dismissal: when, and what it was made for
#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq, Eq)]
pub struct Dismissal {
    #[serde(default)]
    pub at: i64,
    #[serde(default)]
    pub context: String,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ReportLogin {
    pub id: String,
    #[serde(default)]
    pub name: String,
    #[serde(default, deserialize_with = "null_is_empty")]
    pub username: String,
    /// Null or empty: the login has no password
    #[serde(default)]
    pub password: Option<Secret>,
    #[serde(default)]
    pub hidden_password: bool,
    #[serde(default)]
    pub uris: Vec<Uri>,
    /// The registrable domains of its sites, lower case, once each (the client's matcher makes them)
    #[serde(default)]
    pub domains: Vec<String>,
    #[serde(default)]
    pub password_changed_at: Option<i64>,
    #[serde(default)]
    pub added_at: Option<i64>,
    #[serde(default)]
    pub imported: bool,
    #[serde(default)]
    pub has_code: bool,
    #[serde(default)]
    pub linked_passkey_ids: Vec<String>,
    #[serde(default)]
    pub previous_passwords: Vec<Secret>,
    #[serde(default)]
    pub pinned: bool,
    #[serde(default)]
    pub health_ignore: BTreeMap<String, Dismissal>,
    /// This device's own dismissals of an item it may not change (section 6), in the shape of `health_ignore` and never merged into it:
    /// absent means none. A finding is dismissed when either map's entry of its kind dismisses it.
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub local_ignore: BTreeMap<String, Dismissal>,
}

fn null_is_empty<'de, D: serde::Deserializer<'de>>(deserializer: D) -> Result<String, D::Error> {
    Ok(Option::<String>::deserialize(deserializer)?.unwrap_or_default())
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Passkey {
    pub id: String,
    #[serde(default)]
    pub rp_id: String,
    #[serde(default)]
    pub domains: Vec<String>,
}

/// An item with a date, for phase 2; phase 1 passes none
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Dated {
    pub id: String,
    #[serde(rename = "type", default)]
    pub kind: String,
    #[serde(default)]
    pub expires_at: i64,
    #[serde(default)]
    pub pinned: bool,
    #[serde(default)]
    pub health_ignore: BTreeMap<String, Dismissal>,
}

/// `[name, title, domain, breachDate, addedDate, pwnCount, passwords]`: core's trimmed row of a breach
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct BreachRow(pub String, pub String, pub String, pub String, pub String, pub u64, pub u8);

#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq, Eq)]
pub struct SiteInfo {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub documentation: Option<String>,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ReportData {
    #[serde(default)]
    pub breaches: Vec<BreachRow>,
    #[serde(default)]
    pub two_factor: HashMap<String, SiteInfo>,
    #[serde(default)]
    pub passkey_sites: HashMap<String, SiteInfo>,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ReportInput {
    #[serde(default)]
    pub now: i64,
    #[serde(default)]
    pub settings: InputSettings,
    #[serde(default)]
    pub logins: Vec<ReportLogin>,
    #[serde(default)]
    pub passkeys: Vec<Passkey>,
    #[serde(default)]
    pub expiring: Vec<Dated>,
    /// What Pwned Passwords counted, by password: empty unless the check is on and confirmed on this device
    #[serde(default)]
    pub pwned: HashMap<String, u64>,
    #[serde(default)]
    pub data: ReportData,
}

impl Drop for ReportInput {
    /// The passwords that were keys of `pwned` are wiped where they stand
    fn drop(&mut self) {
        for (mut password, _) in self.pwned.drain() {
            password.zeroize();
        }
    }
}

// --- The result ---------------------------------------------------------------------------------------------------------------

/// The kinds of finding, in the order of the contract's table (which is how findings of one severity are sorted)
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Kind {
    Exposed,
    CompromisedSite,
    Reused,
    Weak,
    Unsecured,
    NoTwoStep,
    Old,
    Expired,
    HistoryReused,
    PasskeyAvailable,
    Expiring,
    MissingFields,
}

impl Kind {
    pub const ALL: [Kind; 12] = [
        Kind::Exposed,
        Kind::CompromisedSite,
        Kind::Reused,
        Kind::Weak,
        Kind::Unsecured,
        Kind::NoTwoStep,
        Kind::Old,
        Kind::Expired,
        Kind::HistoryReused,
        Kind::PasskeyAvailable,
        Kind::Expiring,
        Kind::MissingFields,
    ];

    /// The word it goes by in `healthIgnore` and the JSON
    pub fn name(self) -> &'static str {
        match self {
            Kind::Exposed => "exposed",
            Kind::CompromisedSite => "compromisedSite",
            Kind::Reused => "reused",
            Kind::Weak => "weak",
            Kind::Unsecured => "unsecured",
            Kind::NoTwoStep => "noTwoStep",
            Kind::Old => "old",
            Kind::Expired => "expired",
            Kind::HistoryReused => "historyReused",
            Kind::PasskeyAvailable => "passkeyAvailable",
            Kind::Expiring => "expiring",
            Kind::MissingFields => "missingFields",
        }
    }

    pub fn from_name(name: &str) -> Option<Kind> {
        Kind::ALL.into_iter().find(|kind| kind.name() == name)
    }

    pub fn severity(self) -> Severity {
        match self {
            Kind::Exposed | Kind::CompromisedSite => Severity::Critical,
            Kind::Reused | Kind::Weak | Kind::Unsecured => Severity::High,
            Kind::NoTwoStep | Kind::Old | Kind::Expired => Severity::Medium,
            Kind::HistoryReused | Kind::PasskeyAvailable | Kind::Expiring | Kind::MissingFields => Severity::Info,
        }
    }

    /// A dismissal of these ends when the password changes (section 6)
    pub fn depends_on_password(self) -> bool {
        matches!(self, Kind::Exposed | Kind::Reused | Kind::Weak | Kind::Old | Kind::HistoryReused | Kind::CompromisedSite)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Severity {
    Critical,
    High,
    Medium,
    Info,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Finding {
    pub kind: Kind,
    pub severity: Severity,
    /// Ascending by code unit
    pub item_ids: Vec<String>,
    pub context: String,
    pub id: String,
    pub detail: Value,
}

/// Strings in the order JavaScript's `sort()` gives, by UTF-16 code unit, which is what every client sorts by
pub fn cmp_units(a: &str, b: &str) -> Ordering {
    a.encode_utf16().cmp(b.encode_utf16())
}

impl Finding {
    pub fn new(kind: Kind, mut item_ids: Vec<String>, context: String, detail: Value) -> Finding {
        item_ids.sort_by(|a, b| cmp_units(a, b));
        let mut id = format!("{}:{}", kind.name(), item_ids.join(","));
        if !context.is_empty() {
            id.push('@');
            id.push_str(&context);
        }
        Finding { kind, severity: kind.severity(), item_ids, context, id, detail }
    }
}

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct ReportResult {
    pub findings: Vec<Finding>,
    pub counts: BTreeMap<Kind, usize>,
    pub dismissed: Vec<String>,
    pub score: Option<i64>,
}

// --- The checks ---------------------------------------------------------------------------------------------------------------

type PasswordKey = [u8; 32];

/// Whether the person dismissed `finding` (section 6): every login it names carries an entry of its kind that still holds
fn is_dismissed(finding: &Finding, by_id: &HashMap<&str, &ReportLogin>) -> bool {
    // The union of both maps: the later `at` does not win, so a newer entry that no longer holds never hides an older one that does
    let holds = |login: &ReportLogin, entries: &BTreeMap<String, Dismissal>| -> bool {
        let Some(entry) = entries.get(finding.kind.name()) else { return false };
        if finding.kind.depends_on_password() && login.password_changed_at.is_some_and(|changed| entry.at < changed) {
            return false;
        }
        match finding.kind {
            Kind::CompromisedSite => cmp_units(&entry.context, &finding.context) != Ordering::Less,
            Kind::Reused => entry.context == finding.item_ids.join(","),
            _ => true,
        }
    };
    finding.item_ids.iter().all(|id| by_id.get(id.as_str()).is_some_and(|login| holds(login, &login.health_ignore) || holds(login, &login.local_ignore)))
}

/// The strings the strength estimator is given for a login, in this order, which ranks them: its name and user name lower-cased, the
/// part of the user name before an `@`, then each domain (sorted by UTF-16 code unit, whatever order they were given in, since the order
/// ranks them) and its first label. An empty string is left out, nothing is de-duplicated.
pub fn user_inputs(login: &ReportLogin) -> Vec<String> {
    let mut inputs = Vec::new();
    let mut add = |text: String| {
        if !text.is_empty() {
            inputs.push(text);
        }
    };
    add(js_lower(&login.name));
    let username = js_lower(&login.username);
    add(username.clone());
    if let Some(at) = username.find('@').filter(|at| *at > 0) {
        add(username[..at].to_string());
    }
    let mut domains: Vec<&String> = login.domains.iter().collect();
    domains.sort_by(|a, b| cmp_units(a, b));
    for domain in domains {
        add(domain.clone());
        add(match domain.find('.') {
            Some(dot) if dot > 0 => domain[..dot].to_string(),
            _ => domain.clone(),
        });
    }
    inputs
}

fn js_lower(text: &str) -> String {
    text.to_lowercase()
}

/// The stored `uri`s of a login that name an `http://` site that is not on this device or network (plan 10)
fn unsecured_uris(login: &ReportLogin) -> Vec<String> {
    login.uris.iter().filter(|rule| rule.match_kind != Some(MATCH_REGEX) && rule.match_kind != Some(MATCH_NEVER) && is_unsecured(&rule.uri)).map(|rule| rule.uri.clone()).collect()
}

fn is_unsecured(uri: &str) -> bool {
    let text = uri.trim().to_lowercase();
    let Some(mut host) = text.strip_prefix("http://") else { return false };
    if let Some(end) = host.find(['/', '?', '#', '\\']) {
        host = &host[..end];
    }
    if let Some(at) = host.rfind('@') {
        host = &host[at + 1..];
    }
    if host.starts_with('[') {
        // An empty address (`[]`, `[%zone]`) is no host: never flagged
        return host.find(']').is_some_and(|close| close > 0 && !host[1..close].split('%').next().unwrap_or("").is_empty() && !is_local_ipv6(&host[1..close]));
    }
    if let Some(colon) = host.find(':') {
        host = &host[..colon];
    }
    let host = host.strip_suffix('.').unwrap_or(host);
    if host.is_empty() {
        return false;
    }
    if host == "localhost" || host.ends_with(".localhost") || host.ends_with(".local") {
        return false;
    }
    !is_local_ipv4(host)
}

fn is_local_ipv4(host: &str) -> bool {
    let parts: Vec<&str> = host.split('.').collect();
    if parts.len() != 4 || !parts.iter().all(|part| (1..=3).contains(&part.len()) && part.bytes().all(|b| b.is_ascii_digit())) {
        return false;
    }
    let (a, b): (u32, u32) = (parts[0].parse().unwrap_or(999), parts[1].parse().unwrap_or(999));
    a == 127 || a == 10 || (a == 172 && (16..=31).contains(&b)) || (a == 192 && b == 168) || (a == 169 && b == 254)
}

/// The text between the brackets of an IPv6 host: the loopback, a link-local or a unique-local address
fn is_local_ipv6(address: &str) -> bool {
    let text = address.split('%').next().unwrap_or("");
    text == "::1" || text.starts_with("fe80:") || text.starts_with("fc") || text.starts_with("fd")
}

/// The detail of a login's `noTwoStep` finding, or none (plan 11)
fn no_two_step(login: &ReportLogin, data: &ReportData, passkeys: &HashMap<&str, &Passkey>) -> Option<Value> {
    if login.has_code {
        return None;
    }
    let mut offering: Vec<&String> = login.domains.iter().filter(|domain| data.two_factor.contains_key(*domain)).collect();
    offering.sort_by(|a, b| cmp_units(a, b));
    let first = *offering.first()?;
    for id in &login.linked_passkey_ids {
        if passkeys.get(id.as_str()).is_some_and(|passkey| passkey.domains.iter().any(|domain| login.domains.contains(domain))) {
            return None;
        }
    }
    let documentation = data.two_factor[first].documentation.as_deref().filter(|url| url.starts_with("https://"));
    Some(json!({"domain": first, "documentation": documentation}))
}

/// The start of a `YYYY-MM-DD` day, UTC, in epoch milliseconds
pub fn day_start_ms(day: &str) -> Option<i64> {
    let mut parts = day.split('-');
    let (year, month, date): (i64, i64, i64) = (parts.next()?.parse().ok()?, parts.next()?.parse().ok()?, parts.next()?.parse().ok()?);
    if parts.next().is_some() || day.len() != 10 || !(1..=12).contains(&month) || !(1..=31).contains(&date) {
        return None;
    }
    // Days from civil (Howard Hinnant's algorithm)
    let y = if month <= 2 { year - 1 } else { year };
    let era = y.div_euclid(400);
    let yoe = y.rem_euclid(400);
    let doy = (153 * (if month > 2 { month - 3 } else { month + 9 }) + 2) / 5 + date - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    Some((era * 146_097 + doe - 719_468) * 86_400_000)
}

/// The breaches that took passwords on a site of a login after its password was set: their names, and the newest one's day (plan 7)
fn compromised_site(login: &ReportLogin, breaches: &[BreachRow]) -> Option<(Vec<String>, String)> {
    if login.domains.is_empty() {
        return None;
    }
    // The password dates from when it changed; with no such date, from when the login was added, unless it was imported, which says
    // when it was imported and nothing about the password: every breach then counts
    let since = login.password_changed_at.or(if login.imported { None } else { login.added_at });
    let mut names: Vec<String> = Vec::new();
    let mut newest: Option<&str> = None;
    for BreachRow(name, _, domain, breach_date, _, _, passwords) in breaches {
        if *passwords != 1 || !login.domains.contains(domain) {
            continue;
        }
        let Some(happened) = day_start_ms(breach_date) else { continue };
        if since.is_some_and(|since| since >= happened) {
            continue;
        }
        if !names.contains(name) {
            names.push(name.clone());
        }
        if newest.is_none_or(|held| cmp_units(breach_date, held) == Ordering::Greater) {
            newest = Some(breach_date);
        }
    }
    let newest = newest?.to_string();
    names.sort_by(|a, b| cmp_units(a, b));
    Some((names, newest))
}

fn compare_findings(a: &Finding, b: &Finding) -> Ordering {
    a.severity.cmp(&b.severity).then(a.kind.cmp(&b.kind)).then_with(|| cmp_units(&a.id, &b.id))
}

/// The findings of `input`, with the dismissals of section 6 applied (contract sections 3, 4 and 6)
pub fn report(input: &ReportInput) -> ReportResult {
    let mut findings: Vec<Finding> = Vec::new();
    // Logins share a password when they share this key's HMAC of it: the key lives for this run only, so the digests mean nothing
    // outside it and the plaintext is never a map key
    let mut key = crate::seal::random_array::<32>();
    let mut groups: Vec<(PasswordKey, Vec<String>)> = Vec::new();
    let mut group_of: HashMap<PasswordKey, usize> = HashMap::new();
    let passkeys: HashMap<&str, &Passkey> = input.passkeys.iter().map(|passkey| (passkey.id.as_str(), passkey)).collect();

    for login in &input.logins {
        if let Some(password) = login.password.as_ref().filter(|password| !login.hidden_password && !password.is_empty()) {
            let text = password.as_str();
            let count = input.pwned.get(text).copied().unwrap_or(0);
            if count > 0 {
                findings.push(Finding::new(Kind::Exposed, vec![login.id.clone()], String::new(), json!({"count": count})));
            }
            let mut mac = <Hmac<Sha256> as hmac::KeyInit>::new_from_slice(&key).expect("HMAC takes a key of any length");
            mac.update(text.as_bytes());
            let mut digest: PasswordKey = [0u8; 32];
            digest.copy_from_slice(&mac.finalize().into_bytes());
            match group_of.get(&digest) {
                Some(at) => groups[*at].1.push(login.id.clone()),
                None => {
                    group_of.insert(digest, groups.len());
                    groups.push((digest, vec![login.id.clone()]));
                }
            }
            let strength = strength::strength(text, &user_inputs(login));
            if strength.score < 3 {
                findings.push(Finding::new(Kind::Weak, vec![login.id.clone()], String::new(), json!({"score": strength.score, "guessesLog10": strength.guesses_log10})));
            }
        }
        let unsecured = unsecured_uris(login);
        if !unsecured.is_empty() {
            findings.push(Finding::new(Kind::Unsecured, vec![login.id.clone()], String::new(), json!({"uris": unsecured})));
        }
        if let Some(detail) = no_two_step(login, &input.data, &passkeys) {
            findings.push(Finding::new(Kind::NoTwoStep, vec![login.id.clone()], String::new(), detail));
        }
        if let Some((names, newest)) = compromised_site(login, &input.data.breaches) {
            findings.push(Finding::new(Kind::CompromisedSite, vec![login.id.clone()], newest.clone(), json!({"breaches": names, "breachDate": newest})));
        }
    }
    key.zeroize();
    for (_, ids) in groups {
        if ids.len() > 1 {
            let size = ids.len();
            findings.push(Finding::new(Kind::Reused, ids, String::new(), json!({"size": size})));
        }
    }

    let by_id: HashMap<&str, &ReportLogin> = input.logins.iter().map(|login| (login.id.as_str(), login)).collect();
    let mut kept = Vec::new();
    let mut dismissed = Vec::new();
    for finding in findings {
        if is_dismissed(&finding, &by_id) {
            dismissed.push(finding.id);
        } else {
            kept.push(finding);
        }
    }
    kept.sort_by(compare_findings);
    dismissed.sort_by(|a, b| cmp_units(a, b));
    let mut counts = BTreeMap::new();
    for finding in &kept {
        *counts.entry(finding.kind).or_insert(0) += 1;
    }
    ReportResult { findings: kept, counts, dismissed, score: None }
}
