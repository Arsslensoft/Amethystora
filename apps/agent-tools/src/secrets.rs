//! Stop a secret before it is committed (`ame dev secrets on`): git runs this before every commit, in every repository, as a
//! hook of the account's own settings. It reads the lines the commit adds (`git diff --cached`) for a small set of patterns that
//! seldom match anything else: provider keys that carry their maker's prefix, and private-key blocks. It names the file and the
//! line, never the secret. A line with `amethystora-allow-secret` in it passes, and so does a value whose hash is in the
//! account's own list (~/.config/amethystora/dev/secrets-allowed). gitleaks is run as well where it is installed.
//!
//! A scan that cannot run says so and lets the commit through: it is a second look, never the only lock.

use std::collections::HashSet;
use std::io::{BufRead, BufReader, Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Command, ExitCode, Stdio};

use regex::bytes::{Regex, RegexSet};
use sha2::{Digest, Sha256};

/// What a line may carry to pass
pub const MARKER: &str = "amethystora-allow-secret";
/// How much of one line is read; the rest of a longer one is skipped
const LINE: usize = 4 << 20;
/// How many findings are said; the rest are counted
const SAID: usize = 20;
/// How many added lines after a private key's first are looked at for the key itself
const AFTER: u8 = 5;
/// The list of hashes is read up to this
const ALLOWED_BYTES: u64 = 1 << 20;

/// Each kind: what it is called, and the pattern. The patterns are the image's own.
const PATTERNS: &[(&str, &str)] = &[
    (
        "private key",
        r"-----BEGIN (?:RSA |EC |DSA |OPENSSH |PGP |ENCRYPTED )?PRIVATE KEY(?: BLOCK)?-----",
    ),
    ("AWS access key", r"(?-u:\b)(?:AKIA|ASIA)[0-9A-Z]{16}(?-u:\b)"),
    (
        "GitHub token",
        r"(?-u:\b)(?:gh[pousr]_[A-Za-z0-9]{36,255}|github_pat_[A-Za-z0-9_]{82})(?-u:\b)",
    ),
    ("GitLab token", r"(?-u:\b)gl(?:pat|rt|dt)-[A-Za-z0-9_-]{20,}"),
    ("Slack token", r"(?-u:\b)xox[abprs]-[0-9]{10,}-[0-9A-Za-z-]{10,}"),
    (
        "Slack webhook",
        r"hooks\.slack\.com/services/T[A-Z0-9]{8,}/B[A-Z0-9]{8,}/[A-Za-z0-9]{24}",
    ),
    ("Stripe key", r"(?-u:\b)(?:sk|rk)_live_[0-9A-Za-z]{24,}"),
    ("Google API key", r"(?-u:\b)AIza[0-9A-Za-z_-]{35}(?-u:\b)"),
    ("Google client secret", r"(?-u:\b)GOCSPX-[A-Za-z0-9_-]{28}"),
    ("OpenAI key", r"(?-u:\b)sk-(?:proj|svcacct)-[A-Za-z0-9_-]{40,}"),
    ("Anthropic key", r"(?-u:\b)sk-ant-[a-z0-9]{5,}-[A-Za-z0-9_-]{80,}"),
    ("npm token", r"(?-u:\b)npm_[A-Za-z0-9]{36}(?-u:\b)"),
    ("PyPI token", r"(?-u:\b)pypi-AgEIcHlwaS5vcmc[A-Za-z0-9_-]{50,}"),
    (
        "SendGrid key",
        r"(?-u:\b)SG\.[A-Za-z0-9_-]{22}\.[A-Za-z0-9_-]{43}(?-u:\b)",
    ),
    ("Hugging Face token", r"(?-u:\b)hf_[A-Za-z0-9]{34}(?-u:\b)"),
    ("DigitalOcean token", r"(?-u:\b)do[opr]_v1_[a-f0-9]{64}(?-u:\b)"),
    ("Telegram bot token", r"(?-u:\b)[0-9]{8,10}:AA[A-Za-z0-9_-]{33}(?-u:\b)"),
    ("age secret key", r"(?-u:\b)AGE-SECRET-KEY-1[0-9A-Z]{58}(?-u:\b)"),
];

/// One of these is in every line a pattern can match: looked for first, so that the lines of a large commit, nearly all of
/// which hold none, are passed at the speed of a search for a few words
const FIRST: &str = r"-----BEGIN |AKIA|ASIA|gh[pousr]_|github_pat_|gl(?:pat|rt|dt)-|xox[abprs]-|hooks\.slack\.com|[sr]k_live_|AIza|GOCSPX-|sk-(?:proj|svcacct|ant)-|npm_|pypi-|SG\.|hf_|do[opr]_v1_|:AA|AGE-SECRET-KEY-";

/// A run of base64 long enough to be a key's body, not a word
const BODY: &str = r"(?:^|[^A-Za-z0-9+/])([A-Za-z0-9+/]{32,}={0,2})|\\n([A-Za-z0-9+/]{20,})";

#[derive(Debug, PartialEq, Eq)]
pub struct Finding {
    pub file: String,
    pub line: u64,
    pub kind: &'static str,
    /// SHA-256 of what matched (a private key's: of its first line and the first line of its body), for the allow list
    pub hash: String,
}

struct Patterns {
    first: Regex,
    set: RegexSet,
    each: Vec<Regex>,
    body: Regex,
}

fn patterns() -> Patterns {
    let sources = PATTERNS.iter().map(|(_, pattern)| *pattern);
    Patterns {
        first: Regex::new(FIRST).expect("the pattern compiles"),
        set: RegexSet::new(sources.clone()).expect("the patterns compile"),
        each: sources
            .map(|pattern| Regex::new(pattern).expect("the patterns compile"))
            .collect(),
        body: Regex::new(BODY).expect("the pattern compiles"),
    }
}

fn hash(parts: &[&[u8]]) -> String {
    let mut hasher = Sha256::new();
    for part in parts {
        hasher.update(part);
    }
    hasher.finalize().iter().map(|byte| format!("{byte:02x}")).collect()
}

/// A file's name as git wrote it on a diff's header, fit to print: never a control character
fn named(path: &[u8]) -> String {
    let path = path
        .strip_prefix(b"\"")
        .and_then(|p| p.strip_suffix(b"\""))
        .unwrap_or(path);
    let path = path.strip_prefix(b"b/").unwrap_or(path);
    String::from_utf8_lossy(path)
        .chars()
        .map(|c| if c.is_control() { '?' } else { c })
        .take(400)
        .collect()
}

/// The next line of the diff into `line`, at most LINE bytes of it, the rest of a longer one thrown away. False at the end
fn next_line(input: &mut impl BufRead, line: &mut Vec<u8>) -> std::io::Result<bool> {
    line.clear();
    if input.by_ref().take(LINE as u64).read_until(b'\n', line)? == 0 {
        return Ok(false);
    }
    if line.last() == Some(&b'\n') {
        line.pop();
    } else if line.len() >= LINE {
        let mut rest = Vec::new();
        while input.by_ref().take(1 << 16).read_until(b'\n', &mut rest)? > 0 && rest.last() != Some(&b'\n') {
            rest.clear();
        }
    }
    Ok(true)
}

/// The counts of a hunk's header, `@@ -a[,b] +c[,d] @@`: old lines, new lines, the new file's first line
fn hunk(line: &[u8]) -> Option<(u64, u64, u64)> {
    let text = std::str::from_utf8(line).ok().or_else(|| {
        line.split(|&b| b > 127)
            .next()
            .and_then(|a| std::str::from_utf8(a).ok())
    })?;
    let mut words = text.split(' ').skip(1);
    let range = |word: &str, sign: char| -> Option<(u64, u64)> {
        let word = word.strip_prefix(sign)?;
        match word.split_once(',') {
            Some((start, count)) => Some((start.parse().ok()?, count.parse().ok()?)),
            None => Some((word.parse().ok()?, 1)),
        }
    };
    let (_, old) = range(words.next()?, '-')?;
    let (start, new) = range(words.next()?, '+')?;
    Some((old, new, start))
}

/// The secrets on the lines a diff adds, `git diff -U0 --src-prefix=a/ --dst-prefix=b/`, and how many there were in all
pub fn scan(mut input: impl BufRead, allowed: &HashSet<String>) -> std::io::Result<(Vec<Finding>, usize)> {
    let patterns = patterns();
    let mut found: Vec<Finding> = Vec::new();
    let mut count = 0;
    let mut line = Vec::new();
    let mut file = String::new();
    // What the hunk still holds: old lines, new lines, and the number of the next new one
    let (mut old, mut new, mut at) = (0u64, 0u64, 0u64);
    // A private key's first line, waiting for its body: (line, its bytes, added lines still looked at)
    let mut key: Option<(u64, Vec<u8>, u8)> = None;
    let mut add = |finding: Finding, found: &mut Vec<Finding>| {
        if allowed.contains(&finding.hash) {
            return;
        }
        count += 1;
        if found.len() < SAID {
            found.push(finding);
        }
    };
    while next_line(&mut input, &mut line)? {
        if old == 0 && new == 0 {
            if line.starts_with(b"+++ ") {
                file = named(&line[4..]);
            } else if line.starts_with(b"@@ ")
                && let Some((o, n, start)) = hunk(&line)
            {
                (old, new, at) = (o, n, start);
                key = None;
            }
            continue;
        }
        match line.first() {
            Some(b'-') => old = old.saturating_sub(1),
            Some(b' ') => {
                old = old.saturating_sub(1);
                new = new.saturating_sub(1);
                at += 1;
            }
            Some(b'+') => {
                let added = &line[1..];
                let number = at;
                new = new.saturating_sub(1);
                at += 1;
                let candidate = patterns.first.is_match(added);
                if !candidate && key.is_none() {
                    continue;
                }
                let marked = added.windows(MARKER.len()).any(|w| w == MARKER.as_bytes());
                if let Some((start, header, left)) = key.take() {
                    if let Some(body) = patterns
                        .body
                        .captures(added)
                        .and_then(|c| c.get(1).or_else(|| c.get(2)))
                    {
                        if !marked {
                            add(
                                Finding {
                                    file: file.clone(),
                                    line: start,
                                    kind: PATTERNS[0].0,
                                    hash: hash(&[&header, body.as_bytes()]),
                                },
                                &mut found,
                            );
                        }
                    } else if left > 1 {
                        key = Some((start, header, left - 1));
                    }
                }
                if marked || !candidate {
                    continue;
                }
                for index in patterns.set.matches(added) {
                    for matched in patterns.each[index].find_iter(added).take(SAID) {
                        let value = matched.as_bytes();
                        // Amazon's and others' published examples
                        if value.ends_with(b"EXAMPLE") {
                            continue;
                        }
                        if index == 0 {
                            // The header alone is a constant in every program that reads keys: the body must follow, here or below
                            match patterns
                                .body
                                .captures(&added[matched.end()..])
                                .and_then(|c| c.get(1).or_else(|| c.get(2)))
                            {
                                Some(body) => add(
                                    Finding {
                                        file: file.clone(),
                                        line: number,
                                        kind: PATTERNS[0].0,
                                        hash: hash(&[value, body.as_bytes()]),
                                    },
                                    &mut found,
                                ),
                                None => key = Some((number, value.to_vec(), AFTER)),
                            }
                        } else {
                            add(
                                Finding {
                                    file: file.clone(),
                                    line: number,
                                    kind: PATTERNS[index].0,
                                    hash: hash(&[value]),
                                },
                                &mut found,
                            );
                        }
                    }
                }
            }
            // "\ No newline at end of file"
            Some(b'\\') => {}
            _ => (old, new) = (0, 0),
        }
    }
    Ok((found, count))
}

fn allow_file() -> Option<PathBuf> {
    let base = std::env::var_os("XDG_CONFIG_HOME")
        .filter(|v| !v.is_empty())
        .map(PathBuf::from)
        .or_else(|| std::env::var_os("HOME").map(|home| Path::new(&home).join(".config")))?;
    Some(base.join("amethystora/dev/secrets-allowed"))
}

fn allowed() -> HashSet<String> {
    let mut text = String::new();
    if let Some(file) = allow_file()
        .filter(|path| path.is_file())
        .and_then(|path| std::fs::File::open(path).ok())
    {
        let _ = file.take(ALLOWED_BYTES).read_to_string(&mut text);
    }
    text.lines()
        .filter_map(|line| line.split_whitespace().next())
        .filter(|word| word.len() == 64 && word.bytes().all(|b| b.is_ascii_hexdigit()))
        .map(str::to_ascii_lowercase)
        .collect()
}

/// gitleaks on the PATH, from a folder named whole and outside the repository, so that a repository cannot bring its own
fn gitleaks(top: Option<&Path>) -> Option<PathBuf> {
    let path = std::env::var_os("PATH")?;
    std::env::split_paths(&path)
        .filter(|folder| folder.is_absolute() && top.is_none_or(|top| !folder.starts_with(top)))
        .map(|folder| folder.join("gitleaks"))
        .find(|candidate| candidate.is_file())
}

/// Whether gitleaks found something too, its report (redacted) printed
fn second_look(out: &mut impl Write) -> bool {
    let top = Command::new("git")
        .args(["rev-parse", "--show-toplevel"])
        .stderr(Stdio::null())
        .output()
        .ok()
        .map(|done| PathBuf::from(String::from_utf8_lossy(&done.stdout).trim_end_matches('\n')));
    let Some(program) = gitleaks(top.as_deref()) else {
        return false;
    };
    let done = Command::new("timeout")
        .arg("60")
        .arg(program)
        .args([
            "git",
            "--pre-commit",
            "--staged",
            "--redact",
            "--no-banner",
            "--no-color",
            "--verbose",
            "--exit-code",
            "42",
        ])
        .stdin(Stdio::null())
        .output();
    match done {
        Ok(done) if done.status.code() == Some(42) => {
            let report: String = String::from_utf8_lossy(&done.stdout)
                .chars()
                .filter(|c| !c.is_control() || *c == '\n')
                .take(8000)
                .collect();
            let _ = writeln!(out, "amethystora: gitleaks found something too:\n{report}");
            true
        }
        Ok(done) if done.status.success() => false,
        _ => {
            let _ = writeln!(
                out,
                "amethystora: gitleaks could not run; only the image's own patterns looked"
            );
            false
        }
    }
}

fn say(out: &mut impl Write, found: &[Finding], count: usize) {
    let _ = writeln!(
        out,
        "amethystora: this commit adds what looks like a secret, so it was stopped:"
    );
    for finding in found {
        let _ = writeln!(out, "  {}:{}  {}", finding.file, finding.line, finding.kind);
        let _ = writeln!(out, "      not a secret? ame dev secrets allow {}", finding.hash);
    }
    if count > found.len() {
        let _ = writeln!(out, "  and {} more", count - found.len());
    }
    let _ = writeln!(
        out,
        "Take it out of the file and keep it in the Vault: ame vault password add NAME asks for the value, and"
    );
    let _ = writeln!(
        out,
        "ame vault run NAME -- COMMAND hands it to your program as a variable, never to a file."
    );
    let _ = writeln!(
        out,
        "To commit anyway: git commit --no-verify (or put {MARKER} on the line)"
    );
}

/// The pre-commit hook: exit 1 stops the commit
pub fn hook() -> ExitCode {
    let mut err = std::io::stderr().lock();
    let child = Command::new("git")
        .args([
            "-c",
            "core.quotePath=false",
            "diff",
            "--cached",
            "--no-color",
            "--no-ext-diff",
            "--no-textconv",
            "--unified=0",
            "--src-prefix=a/",
            "--dst-prefix=b/",
            "--diff-filter=ACMRT",
        ])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .spawn();
    let scanned = child.and_then(|mut child| {
        let out = child.stdout.take().ok_or_else(|| std::io::Error::other("no output"))?;
        let scanned = scan(BufReader::with_capacity(1 << 16, out), &allowed());
        let status = child.wait()?;
        if !status.success() {
            return Err(std::io::Error::other("git diff failed"));
        }
        scanned
    });
    let (found, count) = match scanned {
        Ok(scanned) => scanned,
        Err(error) => {
            let _ = writeln!(
                err,
                "amethystora: the commit could not be looked at for secrets ({error}); it goes through unchecked"
            );
            return ExitCode::SUCCESS;
        }
    };
    if count > 0 {
        say(&mut err, &found, count);
    }
    let leaked = second_look(&mut err);
    if count > 0 || leaked {
        ExitCode::FAILURE
    } else {
        ExitCode::SUCCESS
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Made here, so that no file of the repository holds anything that looks like a real one
    fn fake(prefix: &str, length: usize) -> String {
        let alphabet = "aB3dE6gH9jKmN0pQrStUvWxYz";
        format!("{prefix}{}", alphabet.chars().cycle().take(length).collect::<String>())
    }

    fn diff(file: &str, lines: &[&str]) -> String {
        let added: String = lines.iter().map(|line| format!("+{line}\n")).collect();
        format!(
            "diff --git a/{file} b/{file}\n--- a/{file}\n+++ b/{file}\n@@ -0,0 +1,{} @@\n{added}",
            lines.len()
        )
    }

    fn found(text: &str) -> Vec<Finding> {
        scan(text.as_bytes(), &HashSet::new()).unwrap().0
    }

    #[test]
    fn each_provider_key_is_named_with_its_line() {
        let cases: &[(&str, String)] = &[
            ("GitHub token", fake(&["gh", "p_"].concat(), 36)),
            ("GitHub token", fake(&["github", "_pat_"].concat(), 82)),
            ("GitLab token", fake(&["glp", "at-"].concat(), 20)),
            (
                "AWS access key",
                format!("{}{}", ["AK", "IA"].concat(), "Q7ZJ2N4M8P1R6T3V"),
            ),
            ("Stripe key", fake(&["sk_", "live_"].concat(), 24)),
            ("Google API key", fake(&["AI", "za"].concat(), 35)),
            ("OpenAI key", fake(&["sk-", "proj-"].concat(), 48)),
            ("npm token", fake(&["np", "m_"].concat(), 36)),
            ("Hugging Face token", fake(&["h", "f_"].concat(), 34)),
            (
                "AWS access key",
                format!("{}{}", ["AS", "IA"].concat(), "Q7ZJ2N4M8P1R6T3V"),
            ),
            ("GitLab token", fake(&["gl", "rt-"].concat(), 20)),
            ("GitLab token", fake(&["gl", "dt-"].concat(), 20)),
            (
                "Slack token",
                format!("{}{}", ["xo", "xb-"].concat(), "123456789012-abcdefghijKL"),
            ),
            (
                "Slack webhook",
                format!(
                    "https://{}/services/T01234567/B01234567/{}",
                    ["hooks.", "slack.com"].concat(),
                    fake("", 24)
                ),
            ),
            ("Stripe key", fake(&["rk_", "live_"].concat(), 24)),
            ("Google client secret", fake(&["GOC", "SPX-"].concat(), 28)),
            ("OpenAI key", fake(&["sk-", "svcacct-"].concat(), 48)),
            ("Anthropic key", fake(&["sk-", "ant-api03-"].concat(), 90)),
            ("PyPI token", fake(&["pypi-", "AgEIcHlwaS5vcmc"].concat(), 60)),
            (
                "SendGrid key",
                format!("{}{}.{}", ["S", "G."].concat(), fake("", 22), fake("", 43)),
            ),
            (
                "DigitalOcean token",
                format!("{}{}", ["do", "p_v1_"].concat(), "0123456789abcdef".repeat(4)),
            ),
            (
                "Telegram bot token",
                format!("123456789:{}{}", ["A", "A"].concat(), fake("", 33)),
            ),
            (
                "age secret key",
                format!("{}{}", ["AGE-SECRET-", "KEY-1"].concat(), "Q".repeat(58)),
            ),
        ];
        for (kind, value) in cases {
            let text = diff("a/b.py", &["x = 1", &format!("TOKEN = \"{value}\"")]);
            let found = found(&text);
            assert_eq!(found.len(), 1, "{kind}: {found:?}");
            assert_eq!(
                (found[0].kind, found[0].file.as_str(), found[0].line),
                (*kind, "a/b.py", 2)
            );
        }
    }

    #[test]
    fn a_private_key_needs_its_body() {
        let header = ["-----BEGIN ", "OPENSSH PRIVATE KEY-----"].concat();
        assert!(
            found(&diff(
                "parser.py",
                &[&format!("HEADER = \"{header}\""), "if line == HEADER:"]
            ))
            .is_empty()
        );
        let body = fake("", 70);
        let text = diff("id", &[&header, &body, "-----END"]);
        let got = found(&text);
        assert_eq!((got.len(), got[0].line, got[0].kind), (1, 1, "private key"));
        // All on one line, as in a .env or JSON
        let inline = format!("KEY=\"{header}\\n{body}\\n\"");
        assert_eq!(found(&diff(".env", &[&inline])).len(), 1);
    }

    #[test]
    fn words_and_published_examples_pass() {
        let text = diff(
            "README.md",
            &[
                "AKIAIOSFODNN7EXAMPLE",
                "ghp_short",
                "sk-abc",
                "the npm_config_cache variable",
                "secret = os.environ['TOKEN']",
                "password: ${{ secrets.PASSWORD }}",
            ],
        );
        assert!(found(&text).is_empty(), "{:?}", found(&text));
    }

    #[test]
    fn a_marker_or_an_allowed_hash_passes() {
        let value = fake(&["gh", "p_"].concat(), 36);
        assert!(found(&diff("t", &[&format!("k = '{value}'  # {MARKER}")])).is_empty());
        let text = diff("t", &[&value]);
        let hash = found(&text)[0].hash.clone();
        assert!(scan(text.as_bytes(), &HashSet::from([hash])).unwrap().0.is_empty());
    }

    #[test]
    fn only_added_lines_count_and_headers_are_not_lines() {
        let value = fake(&["gh", "p_"].concat(), 36);
        let text = format!(
            "diff --git a/t b/t\n--- a/t\n+++ b/t\n@@ -1 +1,0 @@\n-{value}\n@@ -5,0 +5 @@ def x():\n+fine\n\
                            diff --git a/u b/u\n--- /dev/null\n+++ \"b/u\\t.txt\"\n@@ -0,0 +1,2 @@\n+++ {value}\n+{value}\n\\ No newline at end of file\n"
        );
        let got = found(&text);
        assert_eq!(got.len(), 2, "{got:?}");
        assert_eq!((got[0].line, got[1].line), (1, 2));
        assert!(got[0].file.starts_with('u'), "{}", got[0].file);
        assert!(!got[0].file.chars().any(char::is_control));
    }

    #[test]
    fn a_line_longer_than_the_bound_is_cut_and_the_next_still_read() {
        let value = fake(&["gh", "p_"].concat(), 36);
        let long = "a".repeat(LINE + 100);
        let got = found(&diff("min.js", &[&long, &value]));
        assert_eq!((got.len(), got[0].line), (1, 2));
    }

    #[test]
    fn garbage_is_read_without_trouble() {
        for text in [
            "",
            "@@",
            "@@ -x +y @@\n+a",
            "+++\n@@ -0,0 +1,999999999999999999999 @@\n+a",
            "\u{0}\u{1}\n@@ -1 +1 @@\nrubbish\n",
        ] {
            assert!(found(text).is_empty());
        }
    }

    #[test]
    fn many_findings_are_counted_past_the_ones_said() {
        let value = fake(&["gh", "p_"].concat(), 36);
        let lines: Vec<&str> = std::iter::repeat_n(value.as_str(), SAID + 5).collect();
        let (said, count) = scan(diff("t", &lines).as_bytes(), &HashSet::new()).unwrap();
        assert_eq!((said.len(), count), (SAID, SAID + 5));
    }
}
