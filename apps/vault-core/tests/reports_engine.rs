//! The report engine (contract sections 1 to 4 and 6): the shared vectors of kemlock-core (`vectors/reports/phase1/*.json`, copied
//! from it), and the checks that do not need a vector.

use amethystora_vault_core::reports::{Kind, ReportInput, ReportResult, report};
use serde_json::{Value, json};
use std::path::Path;

fn run(input: Value) -> ReportResult {
    let input: ReportInput = serde_json::from_value(input).unwrap();
    report(&input)
}

fn ids(result: &ReportResult) -> Vec<String> {
    result.findings.iter().map(|finding| finding.id.clone()).collect()
}

/// Numbers within what the contract allows (`guessesLog10` to 0.01), everything else exactly
fn same(got: &Value, want: &Value) -> bool {
    match (got, want) {
        (Value::Number(a), Value::Number(b)) => (a.as_f64().unwrap() - b.as_f64().unwrap()).abs() <= 0.0101,
        (Value::Array(a), Value::Array(b)) => a.len() == b.len() && a.iter().zip(b).all(|(a, b)| same(a, b)),
        (Value::Object(a), Value::Object(b)) => a.len() == b.len() && a.iter().all(|(key, value)| b.get(key).is_some_and(|other| same(value, other))),
        _ => got == want,
    }
}

#[test]
fn every_vector_of_core() {
    let folder = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/vectors/reports/phase1");
    let mut cases = 0;
    let mut wrong = Vec::new();
    let mut files: Vec<_> = std::fs::read_dir(&folder).map(|entries| entries.filter_map(Result::ok).map(|entry| entry.path()).collect()).unwrap_or_default();
    files.sort();
    for file in files.into_iter().filter(|path| path.extension().is_some_and(|ext| ext == "json")) {
        let text = std::fs::read_to_string(&file).unwrap();
        let document: Value = serde_json::from_str(&text).unwrap();
        let list = ["vectors", "cases"].iter().find_map(|key| document.get(*key).and_then(Value::as_array)).cloned().unwrap_or_else(|| vec![document.clone()]);
        for case in list {
            let (Some(input), Some(expected)) = (case.get("input"), case.get("expected").or_else(|| case.get("result"))) else { continue };
            cases += 1;
            let got = serde_json::to_value(run(input.clone())).unwrap();
            let comparable = |value: &Value| json!({"findings": value["findings"], "counts": value["counts"], "dismissed": value.get("dismissed").cloned().unwrap_or(json!([]))});
            if !same(&comparable(&got), &comparable(expected)) {
                wrong.push(format!("{} / {}", file.file_name().unwrap().to_string_lossy(), case.get("name").and_then(Value::as_str).unwrap_or("?")));
            }
        }
    }
    assert!(wrong.is_empty(), "{} of {cases} differ: {wrong:?}", wrong.len());
}

fn login(id: &str, password: &str) -> Value {
    json!({"id": id, "name": "Mail", "username": "a@b.c", "password": password, "uris": [], "domains": ["example.com"], "addedAt": 1_700_000_000_000i64})
}

#[test]
fn a_reused_password_is_one_finding_for_the_group() {
    let result = run(json!({"now": 1, "logins": [login("l2", "kQ9#vZp2!xLm7"), login("l1", "kQ9#vZp2!xLm7"), login("l3", "Tf6@Gp9#Ld3^Rv8")]}));
    let reused: Vec<_> = result.findings.iter().filter(|finding| finding.kind == Kind::Reused).collect();
    assert_eq!(reused.len(), 1);
    assert_eq!(reused[0].item_ids, ["l1", "l2"]);
    assert_eq!(reused[0].id, "reused:l1,l2");
    assert_eq!(reused[0].detail, json!({"size": 2}));
}

#[test]
fn a_hidden_password_is_skipped_by_the_password_checks_only() {
    let mut hidden = login("l1", "password");
    hidden["password"] = Value::Null;
    hidden["hiddenPassword"] = json!(true);
    hidden["uris"] = json!([{"uri": "http://example.com/login", "match": null}]);
    let result = run(json!({"now": 1, "logins": [hidden], "pwned": {"password": 5}}));
    assert_eq!(ids(&result), ["unsecured:l1"]);
}

#[test]
fn exposed_is_critical_and_sorts_first() {
    let result = run(json!({"now": 1, "logins": [login("l1", "password")], "pwned": {"password": 12}}));
    assert_eq!(ids(&result), ["exposed:l1", "weak:l1"]);
    assert_eq!(result.findings[0].detail, json!({"count": 12}));
    assert_eq!(result.counts[&Kind::Exposed], 1);
    assert_eq!(result.score, None);
}

#[test]
fn unsecured_leaves_this_computer_and_its_network_alone() {
    let uris = ["http://example.com", "HTTP://Example.com/x", "http://localhost:8080", "http://nas.local/", "http://192.168.1.5/", "http://10.0.0.1", "http://172.20.0.1", "http://172.32.0.1", "http://[::1]:3000/", "http://[fe80::1%eth0]/", "http://[2001:db8::1]/", "http://user@intranet.localhost/", "example.com", "https://example.com"];
    let rules: Vec<Value> = uris.iter().map(|uri| json!({"uri": uri, "match": null})).collect();
    let mut with = login("l1", "kQ9#vZp2!xLm7");
    with["uris"] = json!(rules);
    let result = run(json!({"now": 1, "logins": [with]}));
    let finding = result.findings.iter().find(|finding| finding.kind == Kind::Unsecured).unwrap();
    assert_eq!(finding.detail["uris"], json!(["http://example.com", "HTTP://Example.com/x", "http://172.32.0.1", "http://[2001:db8::1]/"]));
    // A regular expression and a never rule are no site
    let mut regex = login("l2", "kQ9#vZp2!xLm7");
    regex["uris"] = json!([{"uri": "http://example.com", "match": 4}, {"uri": "http://example.com", "match": 5}]);
    assert!(run(json!({"now": 1, "logins": [regex]})).findings.is_empty());
}

fn two_factor_data() -> Value {
    json!({"twoFactor": {"example.com": {"documentation": "https://example.com/2fa"}, "other.org": {"documentation": "http://other.org/2fa"}}})
}

#[test]
fn no_two_step_names_the_first_domain_and_a_documentation_link_that_is_https() {
    let mut a = login("l1", "kQ9#vZp2!xLm7");
    a["domains"] = json!(["other.org", "example.com"]);
    let result = run(json!({"now": 1, "logins": [a], "data": two_factor_data()}));
    assert_eq!(result.findings.len(), 1);
    assert_eq!(result.findings[0].detail, json!({"domain": "example.com", "documentation": "https://example.com/2fa"}));
    let mut b = login("l2", "kQ9#vZp2!xLm7");
    b["domains"] = json!(["other.org"]);
    let result = run(json!({"now": 1, "logins": [b], "data": two_factor_data()}));
    assert_eq!(result.findings[0].detail, json!({"domain": "other.org", "documentation": null}));
}

#[test]
fn a_linked_code_or_passkey_answers_it() {
    let mut coded = login("l1", "kQ9#vZp2!xLm7");
    coded["hasCode"] = json!(true);
    let mut keyed = login("l2", "Wn4$Hj7!Bc2&Ys5");
    keyed["linkedPasskeyIds"] = json!(["p1", "nobody"]);
    let result = run(json!({"now": 1, "logins": [coded, keyed], "passkeys": [{"id": "p1", "rpId": "example.com", "domains": ["example.com"]}], "data": two_factor_data()}));
    assert!(result.findings.is_empty(), "{:?}", ids(&result));
}

fn breaches() -> Value {
    json!({"breaches": [
        ["Alpha", "Alpha", "example.com", "2020-01-01", "2020-02-01", 10, 1],
        ["Beta", "Beta", "example.com", "2023-06-15", "2023-07-01", 10, 1],
        ["Gamma", "Gamma", "example.com", "2024-01-01", "2024-02-01", 10, 0],
    ]})
}

#[test]
fn a_site_breached_after_the_password_was_set_is_compromised() {
    let day = |text: &str| amethystora_vault_core::reports::day_start_ms(text).unwrap();
    let mut old = login("l1", "kQ9#vZp2!xLm7");
    old["passwordChangedAt"] = json!(day("2021-01-01"));
    let result = run(json!({"now": 1, "logins": [old], "data": breaches()}));
    assert_eq!(ids(&result), ["compromisedSite:l1@2023-06-15"]);
    assert_eq!(result.findings[0].detail, json!({"breaches": ["Beta"], "breachDate": "2023-06-15"}));
    // Set on the very day of a breach: not newer than it
    let mut same_day = login("l2", "kQ9#vZp2!xLm7");
    same_day["passwordChangedAt"] = json!(day("2023-06-15"));
    assert!(run(json!({"now": 1, "logins": [same_day], "data": breaches()})).findings.is_empty());
    // Imported with no date: every breach that took passwords counts, in name order
    let mut imported = login("l3", "kQ9#vZp2!xLm7");
    imported["imported"] = json!(true);
    imported["addedAt"] = json!(day("2025-01-01"));
    let result = run(json!({"now": 1, "logins": [imported], "data": breaches()}));
    assert_eq!(result.findings[0].detail["breaches"], json!(["Alpha", "Beta"]));
}

#[test]
fn a_dismissal_holds_until_the_password_or_the_breach_is_newer() {
    let day = |text: &str| amethystora_vault_core::reports::day_start_ms(text).unwrap();
    let mut dismissed = login("l1", "kQ9#vZp2!xLm7");
    dismissed["passwordChangedAt"] = json!(day("2021-01-01"));
    dismissed["healthIgnore"] = json!({"compromisedSite": {"at": day("2024-01-01"), "context": "2023-06-15"}});
    let result = run(json!({"now": 1, "logins": [dismissed.clone()], "data": breaches()}));
    assert!(result.findings.is_empty());
    assert_eq!(result.dismissed, ["compromisedSite:l1@2023-06-15"]);
    // A newer breach alerts again
    dismissed["healthIgnore"]["compromisedSite"]["context"] = json!("2022-01-01");
    assert_eq!(run(json!({"now": 1, "logins": [dismissed.clone()], "data": breaches()})).findings.len(), 1);
    // And so does a password changed after the dismissal
    dismissed["healthIgnore"]["compromisedSite"] = json!({"at": day("2021-06-01"), "context": "2023-06-15"});
    dismissed["passwordChangedAt"] = json!(day("2022-01-01"));
    assert_eq!(run(json!({"now": 1, "logins": [dismissed], "data": breaches()})).findings.len(), 1);
}

#[test]
fn a_reuse_group_is_dismissed_only_when_every_login_says_so_for_this_group() {
    let entry = |context: &str| json!({"reused": {"at": 5, "context": context}});
    let mut a = login("l1", "kQ9#vZp2!xLm7");
    let mut b = login("l2", "kQ9#vZp2!xLm7");
    a["healthIgnore"] = entry("l1,l2");
    let result = run(json!({"now": 1, "logins": [a.clone(), b.clone()]}));
    assert_eq!(ids(&result), ["reused:l1,l2"]);
    b["healthIgnore"] = entry("l1,l2");
    let result = run(json!({"now": 1, "logins": [a.clone(), b.clone()]}));
    assert!(result.findings.is_empty());
    assert_eq!(result.dismissed, ["reused:l1,l2"]);
    // A third login with the password makes another group: the entries no longer say it
    let c = login("l3", "kQ9#vZp2!xLm7");
    assert_eq!(ids(&run(json!({"now": 1, "logins": [a, b, c]}))), ["reused:l1,l2,l3"]);
}

#[test]
fn the_name_and_site_are_words_a_guess_starts_from() {
    // zxcvbn's own figure for this password with these words (the vector of `strength.json`)
    let mut one = login("l1", "larkspur2024");
    one["name"] = json!("Larkspur Mail");
    one["username"] = json!("alex@larkspur.example");
    one["domains"] = json!(["larkspur.example"]);
    let result = run(json!({"now": 1, "logins": [one]}));
    assert_eq!(ids(&result), ["weak:l1"]);
    assert_eq!(result.findings[0].detail, json!({"score": 1, "guessesLog10": 5.91}));
}

#[test]
fn findings_are_sorted_by_severity_then_kind_then_id() {
    let mut first = login("a", "password");
    first["uris"] = json!([{"uri": "http://example.com", "match": null}]);
    let result = run(json!({"now": 1, "logins": [first, login("b", "password")], "pwned": {"password": 3}}));
    assert_eq!(ids(&result), ["exposed:a", "exposed:b", "reused:a,b", "weak:a", "weak:b", "unsecured:a"]);
    let severities: Vec<_> = result.findings.iter().map(|finding| finding.severity).collect();
    assert!(severities.windows(2).all(|pair| pair[0] <= pair[1]));
}
