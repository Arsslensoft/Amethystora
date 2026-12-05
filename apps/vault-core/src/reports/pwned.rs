//! Pwned Passwords by k-anonymity: only the first five hexadecimal digits of a password's SHA-1 leave this computer, and the answer
//! is every suffix under them (padded, so that its size says nothing). Nothing here speaks to a network: the service's thread asks
//! the network service for `range_url(prefix)` and gives the text to `parse_range`.

use std::collections::HashMap;

use sha1::{Digest, Sha1};

/// The one origin the check reaches
pub const ORIGIN: &str = "https://api.pwnedpasswords.com:443";

/// The upper-case hexadecimal SHA-1 of a password, split into the five digits that are sent and the thirty-five that stay
pub fn split_hash(password: &str) -> (String, String) {
    let digest = Sha1::digest(password.as_bytes());
    let hex: String = digest.iter().map(|byte| format!("{byte:02X}")).collect();
    (hex[..5].to_string(), hex[5..].to_string())
}

/// What is asked for a prefix: a GET of this, with `Add-Padding: true`
pub fn range_url(prefix: &str) -> String {
    format!("https://api.pwnedpasswords.com/range/{prefix}")
}

/// Whether text is five hexadecimal digits, as a prefix is
pub fn is_prefix(text: &str) -> bool {
    text.len() == 5 && text.bytes().all(|b| b.is_ascii_hexdigit())
}

/// A range answer's lines, `SUFFIX:COUNT`: the suffix (upper case) and its count. A padding line has a count of 0 and is left out, and
/// so is a line that is not one.
pub fn parse_range(body: &str) -> HashMap<String, u64> {
    let mut found = HashMap::new();
    for line in body.lines() {
        let Some((suffix, count)) = line.trim().split_once(':') else { continue };
        let Ok(count) = count.trim().parse::<u64>() else { continue };
        if count > 0 && suffix.len() == 35 && suffix.bytes().all(|b| b.is_ascii_hexdigit()) {
            found.insert(suffix.to_ascii_uppercase(), count);
        }
    }
    found
}

/// The count of each of `passwords` that the ranges (by prefix) have, for the ones that appear in any: the `pwned` of a report's input
pub fn counts<'a>(passwords: impl IntoIterator<Item = &'a str>, ranges: &HashMap<String, HashMap<String, u64>>) -> HashMap<String, u64> {
    let mut found = HashMap::new();
    for password in passwords {
        let (prefix, suffix) = split_hash(password);
        if let Some(count) = ranges.get(&prefix).and_then(|range| range.get(&suffix)) {
            found.insert(password.to_string(), *count);
        }
    }
    found
}
