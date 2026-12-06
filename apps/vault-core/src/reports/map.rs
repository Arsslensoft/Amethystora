//! The Vault's items as a report's input, and a dismissal as a change to an item. The input is made from the logins the service holds
//! (never from what a program sent), so the passwords stay in the service and only the findings, which name items and say nothing of
//! a password beyond its strength, leave it.

use std::collections::{BTreeMap, HashMap};

use serde_json::{Value, json};

use super::domain::{Psl, registrable_of_address};
use super::settings::ReportSettings;
use super::{cmp_units, Dismissal, Finding, InputSettings, Kind, ReportData, ReportInput, ReportLogin, Uri};
use crate::items::{Account, Password, Secret};

/// The entries a login's `healthIgnore` holds that read: an entry that does not is left out
pub fn dismissals_of(password: &Password) -> BTreeMap<String, Dismissal> {
    let mut entries = BTreeMap::new();
    for (kind, value) in password.health_ignore.iter().flatten() {
        let Some(at) = value.get("at").and_then(whole) else { continue };
        let context = value.get("context").and_then(Value::as_str).unwrap_or("").to_string();
        entries.insert(kind.clone(), Dismissal { at, context });
    }
    entries
}

fn whole(value: &Value) -> Option<i64> {
    value.as_i64().or_else(|| value.as_f64().filter(|f| f.is_finite()).map(|f| f.round() as i64))
}

/// What a dismissal of `finding` at `now` writes: the finding's context, and for a reuse group the ids it was made for
pub fn dismissal_for(finding: &Finding, now: i64) -> Dismissal {
    Dismissal { at: now, context: if finding.kind == Kind::Reused { finding.item_ids.join(",") } else { finding.context.clone() } }
}

/// Dismisses `finding` on a login it names: its `healthIgnore` entry, and for `noTwoStep` the older `codeWarning: false` as well, so
/// that a client that does not read `healthIgnore` honours it
pub fn dismiss(password: &mut Password, finding: &Finding, now: i64) {
    let entry = dismissal_for(finding, now);
    let entries = password.health_ignore.get_or_insert_with(Default::default);
    entries.insert(finding.kind.name().to_string(), json!({"at": entry.at, "context": entry.context}));
    if finding.kind == Kind::NoTwoStep {
        password.code_warning = Some(false);
    }
    password.updated_at = Some(now);
}

/// Takes the dismissal of `finding`'s kind back. The older `codeWarning: false` goes to `true`, which is what the Kemlock apps read as
/// no dismissal.
pub fn restore(password: &mut Password, finding: &Finding, now: i64) {
    let mut changed = false;
    if let Some(entries) = password.health_ignore.as_mut() {
        // An empty map, not none, when the last goes: sync then takes the key off the server's copy too
        changed = entries.remove(finding.kind.name()).is_some();
    }
    if finding.kind == Kind::NoTwoStep && password.code_warning == Some(false) {
        password.code_warning = Some(true);
        changed = true;
    }
    if changed {
        password.updated_at = Some(now);
    }
}

/// Whether an authenticator account is this login's: the Vault has no two-way link, so a login has a code when it names one
/// (`accountId`, the Kemlock app's link) or an account's issuer is exactly the login's registrable domain or its first label
/// (`github.com` or `github` for a login at `github.com`), without regard to case. **A heuristic**: a login whose code has another
/// name is reported as having none, and can be dismissed; one that only looks alike ("Mail" and "Gmail", a label that starts with the
/// login's title) is not taken for a link. An account in the trash is none.
fn has_code(password: &Password, domains: &[String], accounts: &[Account]) -> bool {
    if password.account_id.as_deref().is_some_and(|id| !id.is_empty()) {
        return true;
    }
    let mut names: Vec<String> = Vec::new();
    for domain in domains {
        names.push(domain.clone());
        names.push(domain.split('.').next().unwrap_or("").to_string());
    }
    names.retain(|name| name.chars().count() >= 3);
    accounts.iter().filter(|account| account.deleted_at.is_none()).any(|account| {
        let issuer = account.issuer.trim().to_lowercase();
        !issuer.is_empty() && names.iter().any(|name| issuer == *name)
    })
}

/// A login of the vault as the engine reads it
pub fn report_login(password: &Password, accounts: &[Account], psl: &Psl) -> ReportLogin {
    let uris = if password.address.trim().is_empty() { Vec::new() } else { vec![Uri { uri: password.address.clone(), match_kind: None }] };
    let mut domains: Vec<String> = registrable_of_address(psl, &password.address).into_iter().collect();
    // Ascending by UTF-16 code unit, which is the contract's order (and not UTF-8 bytes', which differ above the basic plane)
    domains.sort_by(|a, b| cmp_units(a, b));
    domains.dedup();
    let mut health_ignore = dismissals_of(password);
    // The older dismissal of "no one-time code linked" counts, from when nobody wrote a time down
    if password.code_warning == Some(false) && !health_ignore.contains_key("noTwoStep") {
        health_ignore.insert("noTwoStep".to_string(), Dismissal { at: 0, context: String::new() });
    }
    // What the password dates from: its own key, else when the newest of its old passwords stopped being the one in use
    let changed = password.password_changed_at.or_else(|| password.history.first().map(|old| old.changed_at)).filter(|at| *at > 0);
    ReportLogin {
        id: password.id.clone(),
        name: password.title.clone(),
        username: password.username.clone(),
        password: Some(password.password.clone()).filter(|secret: &Secret| !secret.is_empty()),
        hidden_password: false,
        uris,
        has_code: has_code(password, &domains, accounts),
        domains,
        password_changed_at: changed,
        added_at: Some(password.added_at).filter(|at| *at > 0),
        imported: password.source.as_deref().is_some_and(|source| source != "autofill"),
        linked_passkey_ids: Vec::new(),
        // Phase 1 does not read them (historyReused is phase 2), so they are not copied out of the item
        previous_passwords: Vec::new(),
        pinned: false,
        health_ignore,
        // The Vault has no item it may not change, so no dismissal of this computer's own
        local_ignore: BTreeMap::new(),
    }
}

/// What a report needs, from the logins and codes of the first vault. Trashed logins are not reported. (The Vault has no spaces, so
/// there is no read-only item that would keep a dismissal on this computer alone.)
pub fn report_input(logins: &[Password], accounts: &[Account], settings: &ReportSettings, pwned: HashMap<String, u64>, data: ReportData, now: i64, psl: &Psl) -> ReportInput {
    let mut input = ReportInput::default();
    input.now = now;
    input.settings = InputSettings { old_password_days: settings.old_password_days.value };
    input.logins = logins.iter().filter(|password| password.deleted_at.is_none()).map(|password| report_login(password, accounts, psl)).collect();
    input.pwned = pwned;
    input.data = data;
    input
}
