//! The page this computer serves for a few minutes, on the network it just joined, to a phone that scanned its second code: the phone's
//! language and time zone, read by the phone's own browser, sent back with one press.
//!
//! It is as small as a server can be and still be safe to leave open on a home network for those minutes:
//! - one thread, one connection at a time, each read and write limited in time and size (eight kilobytes of request, a body of at most
//!   a kilobyte), so that nothing a stranger sends costs more than a moment;
//! - the address holds a random token (128 bits), checked in constant time; any other path is the same plain 404, the page is
//!   served once and the answer taken once, and twenty wrong requests end the server;
//! - what comes back is checked against what this computer has (its installed locales, its time zones) and nothing else is kept: it is
//!   never written to a file, and nothing is echoed into a page;
//! - the page has a content-security-policy that allows only its own script (by a nonce made for each answer) and sends the form to
//!   itself, and is never cached.

use std::collections::HashSet;
use std::io::{Read, Write};
use std::net::{SocketAddr, TcpListener, TcpStream};
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

const MAX_REQUEST: usize = 8192;
const MAX_BODY: usize = 1024;
const MOST_BAD: u32 = 20;
const IO_TIMEOUT: Duration = Duration::from_secs(2);

/// What the phone chose, each only when this computer has it
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Chosen {
    pub locale: Option<String>,
    pub zone: Option<String>,
}

/// What this computer has: its locales (`fr_FR.UTF-8`) and its time zones (`Europe/Paris`)
#[derive(Clone, Default)]
pub struct Lists {
    pub locales: HashSet<String>,
    pub zones: HashSet<String>,
}

/// 128 random bits as hexadecimal, or none if the system has no randomness (then there is no page)
pub fn token() -> Option<String> {
    let mut bytes = [0u8; 16];
    getrandom::fill(&mut bytes).ok()?;
    Some(bytes.iter().map(|b| format!("{b:02x}")).collect())
}

fn same(a: &str, b: &str) -> bool {
    a.len() == b.len() && a.bytes().zip(b.bytes()).fold(0u8, |acc, (x, y)| acc | (x ^ y)) == 0
}

/// A phone's language tag (`fr-FR`, `pt-BR`, `zh-Hans-CN`, `en`) as one of this computer's locales: the tag's own region when it has it,
/// else the first it has of that language
pub fn locale_for(tag: &str, locales: &HashSet<String>) -> Option<String> {
    if tag.len() > 35 || !tag.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_') {
        return None;
    }
    let mut parts = tag.split(['-', '_']);
    let language = parts.next()?.to_ascii_lowercase();
    if !(2..=3).contains(&language.len()) || !language.bytes().all(|b| b.is_ascii_lowercase()) {
        return None;
    }
    let region = parts.find(|p| (p.len() == 2 && p.bytes().all(|b| b.is_ascii_alphabetic())) || (p.len() == 3 && p.bytes().all(|b| b.is_ascii_digit())));
    if let Some(region) = region {
        let own = format!("{language}_{}.UTF-8", region.to_ascii_uppercase());
        if locales.contains(&own) {
            return Some(own);
        }
    }
    let prefix = format!("{language}_");
    locales.iter().filter(|l| l.starts_with(&prefix) && l.ends_with(".UTF-8")).min().cloned()
}

pub fn zone_ok(zone: &str, zones: &HashSet<String>) -> bool {
    zone.len() <= 64 && zone.bytes().all(|b| b.is_ascii_alphanumeric() || b"_+-/".contains(&b)) && zones.contains(zone)
}

fn hex(byte: u8) -> Option<u8> {
    (byte as char).to_digit(16).map(|d| d as u8)
}

/// One field of a url-encoded form, decoded; `None` for a missing one or one that is not text
fn field(body: &str, name: &str) -> Option<String> {
    for pair in body.split('&') {
        let (key, value) = pair.split_once('=')?;
        if key != name {
            continue;
        }
        let bytes = value.as_bytes();
        let mut out = Vec::with_capacity(bytes.len());
        let mut at = 0;
        while at < bytes.len() {
            match bytes[at] {
                b'+' => out.push(b' '),
                b'%' => {
                    out.push(hex(*bytes.get(at + 1)?)? * 16 + hex(*bytes.get(at + 2)?)?);
                    at += 2;
                }
                b => out.push(b),
            }
            at += 1;
        }
        return String::from_utf8(out).ok();
    }
    None
}

#[derive(Debug, PartialEq, Eq)]
struct Request {
    method: String,
    path: String,
    form: bool,
    body: String,
}

/// The request line, whether the body is a url-encoded form, and the body. `None` for what is not a request this serves.
fn parse(head: &str, body: &[u8]) -> Option<Request> {
    let mut lines = head.split("\r\n");
    let mut line = lines.next()?.split(' ');
    let (method, path, version) = (line.next()?, line.next()?, line.next()?);
    if !version.starts_with("HTTP/1.") || line.next().is_some() || path.len() > 200 || !path.starts_with('/') {
        return None;
    }
    let form = lines.any(|l| l.to_ascii_lowercase().replace(' ', "").starts_with("content-type:application/x-www-form-urlencoded"));
    Some(Request { method: method.to_string(), path: path.to_string(), form, body: String::from_utf8_lossy(body).into_owned() })
}

fn page(nonce: &str, token: &str) -> String {
    format!(
        "<!doctype html><html lang=en><meta charset=utf-8><meta name=viewport content=\"width=device-width,initial-scale=1\"><title>Language and time</title>\
<style>body{{font:17px system-ui,sans-serif;margin:1.2em;max-width:30em}}button{{font:inherit;padding:.7em 1.2em;margin-top:1em}}dt{{color:#666;margin-top:.8em}}dd{{margin:0;font-weight:600}}</style>\
<h1>Language and time</h1><p>This sends your phone's language and time zone to the computer you are setting up. Nothing else leaves the phone.</p>\
<dl><dt>Language</dt><dd id=l>…</dd><dt>Time zone</dt><dd id=z>…</dd></dl>\
<form method=post action=\"/{token}/send\"><input type=hidden name=lang id=lang><input type=hidden name=tz id=tz><button>Send to the computer</button></form>\
<noscript><p>This page needs JavaScript to read the phone's settings.</p></noscript>\
<script nonce=\"{nonce}\">var l=navigator.language||'',z='';try{{z=Intl.DateTimeFormat().resolvedOptions().timeZone||''}}catch(e){{}}\
document.getElementById('l').textContent=l;document.getElementById('z').textContent=z;document.getElementById('lang').value=l;document.getElementById('tz').value=z;</script>"
    )
}

const DONE: &str = "<!doctype html><html lang=en><meta charset=utf-8><meta name=viewport content=\"width=device-width,initial-scale=1\"><title>Done</title>\
<body style=\"font:17px system-ui,sans-serif;margin:1.2em\"><h1>Sent</h1><p>The computer has your language and time zone. You can close this page.</p>";

fn reply(status: &str, body: &str, nonce: Option<&str>) -> Vec<u8> {
    let script = nonce.map(|n| format!("script-src 'nonce-{n}'")).unwrap_or_else(|| "script-src 'none'".into());
    format!(
        "HTTP/1.1 {status}\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {}\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nReferrer-Policy: no-referrer\r\n\
Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; {script}; form-action 'self'; base-uri 'none'\r\nConnection: close\r\n\r\n{body}",
        body.len()
    )
    .into_bytes()
}

/// What the server has to remember between requests
pub struct State {
    token: String,
    lists: Lists,
    served: bool,
    taken: bool,
    bad: u32,
}

impl State {
    pub fn new(token: String, lists: Lists) -> State {
        State { token, lists, served: false, taken: false, bad: 0 }
    }

    /// Whether the server has had enough: the answer is taken, or too many wrong requests came
    pub fn finished(&self) -> bool {
        self.taken || self.bad >= MOST_BAD
    }

    fn not_found(&mut self) -> (Vec<u8>, Option<Chosen>) {
        self.bad += 1;
        (reply("404 Not Found", "<!doctype html><title>Not found</title><p>Not found.", None), None)
    }

    fn answer(&mut self, request: &Request) -> (Vec<u8>, Option<Chosen>) {
        let ours = request.path.strip_prefix('/').and_then(|rest| rest.split_once('/'));
        let Some((given, rest)) = ours else { return self.not_found() };
        if !same(given, &self.token) || self.taken {
            return self.not_found();
        }
        match (request.method.as_str(), rest) {
            // The page is served again to a phone that asks again, until the answer is taken
            ("GET", "") => {
                self.served = true;
                let Some(nonce) = token() else { return self.not_found() };
                (reply("200 OK", &page(&nonce, &self.token), Some(&nonce)), None)
            }
            ("POST", "send") if self.served && request.form && request.body.len() <= MAX_BODY => {
                let locale = field(&request.body, "lang").and_then(|tag| locale_for(&tag, &self.lists.locales));
                let zone = field(&request.body, "tz").filter(|zone| zone_ok(zone, &self.lists.zones));
                if locale.is_none() && zone.is_none() {
                    return (reply("400 Bad Request", "<!doctype html><title>Not here</title><p>This computer has neither that language nor that time zone.", None), None);
                }
                self.taken = true;
                (reply("200 OK", DONE, None), Some(Chosen { locale, zone }))
            }
            _ => self.not_found(),
        }
    }
}

/// Reads one request: the head up to its blank line (at most 8 KiB), then the body it announces (at most 1 KiB)
fn read_request(stream: &mut TcpStream) -> Option<Request> {
    let mut buffer = Vec::with_capacity(1024);
    let mut chunk = [0u8; 1024];
    let end = loop {
        if let Some(at) = buffer.windows(4).position(|w| w == b"\r\n\r\n") {
            break at;
        }
        if buffer.len() >= MAX_REQUEST {
            return None;
        }
        let count = stream.read(&mut chunk).ok()?;
        if count == 0 {
            return None;
        }
        buffer.extend_from_slice(&chunk[..count]);
    };
    let head = std::str::from_utf8(&buffer[..end]).ok()?;
    let length = head
        .split("\r\n")
        .find_map(|l| l.to_ascii_lowercase().strip_prefix("content-length:").map(|v| v.trim().parse::<usize>().ok()))
        .unwrap_or(Some(0))?;
    if length > MAX_BODY {
        return None;
    }
    let mut body = buffer[end + 4..].to_vec();
    while body.len() < length {
        let count = stream.read(&mut chunk).ok()?;
        if count == 0 {
            return None;
        }
        body.extend_from_slice(&chunk[..count]);
        if body.len() > MAX_BODY {
            return None;
        }
    }
    body.truncate(length);
    parse(head, &body)
}

/// A running server, stopped when this is dropped
pub struct Server {
    stop: Arc<AtomicBool>,
    at: SocketAddr,
}

impl Drop for Server {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::SeqCst);
        // The thread waits in `accept`: one connection wakes it, and it sees the flag
        let _ = TcpStream::connect_timeout(&self.at, Duration::from_millis(500));
    }
}

/// Serves on `listener` until the answer is taken, too many wrong requests come, or the server is dropped. `on_chosen` runs on the
/// server's thread once; `on_end` runs there when it ends, whichever way.
pub fn serve(listener: TcpListener, mut state: State, on_chosen: impl FnOnce(Chosen) + Send + 'static, on_end: impl FnOnce() + Send + 'static) -> Option<Server> {
    let at = listener.local_addr().ok()?;
    let stop = Arc::new(AtomicBool::new(false));
    let flag = stop.clone();
    std::thread::spawn(move || {
        let mut on_chosen = Some(on_chosen);
        for stream in listener.incoming() {
            if flag.load(Ordering::SeqCst) {
                break;
            }
            let Ok(mut stream) = stream else { continue };
            let _ = stream.set_read_timeout(Some(IO_TIMEOUT));
            let _ = stream.set_write_timeout(Some(IO_TIMEOUT));
            let (out, chosen) = match read_request(&mut stream) {
                Some(request) => state.answer(&request),
                None => {
                    state.bad += 1;
                    (reply("400 Bad Request", "<!doctype html><title>Bad request</title>", None), None)
                }
            };
            let _ = stream.write_all(&out);
            let _ = stream.shutdown(std::net::Shutdown::Both);
            if let Some(chosen) = chosen {
                if let Some(callback) = on_chosen.take() {
                    callback(chosen);
                }
            }
            if state.finished() {
                break;
            }
        }
        on_end();
    });
    Some(Server { stop, at })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::mpsc;

    fn lists() -> Lists {
        Lists {
            locales: ["en_US.UTF-8", "fr_FR.UTF-8", "fr_CA.UTF-8", "pt_BR.UTF-8", "pt_PT.UTF-8", "ar_EG.UTF-8"].iter().map(|s| s.to_string()).collect(),
            zones: ["Europe/Paris", "America/Argentina/Buenos_Aires", "UTC", "Etc/GMT+5"].iter().map(|s| s.to_string()).collect(),
        }
    }

    #[test]
    fn a_phones_language_is_a_locale_here() {
        let l = lists().locales;
        assert_eq!(locale_for("fr-FR", &l).as_deref(), Some("fr_FR.UTF-8"));
        assert_eq!(locale_for("fr-CA", &l).as_deref(), Some("fr_CA.UTF-8"));
        assert_eq!(locale_for("pt-BR", &l).as_deref(), Some("pt_BR.UTF-8"));
        // No Swiss French here: the first French there is
        assert_eq!(locale_for("fr-CH", &l).as_deref(), Some("fr_CA.UTF-8"));
        assert_eq!(locale_for("ar", &l).as_deref(), Some("ar_EG.UTF-8"));
        assert_eq!(locale_for("en", &l).as_deref(), Some("en_US.UTF-8"));
        assert_eq!(locale_for("zh-Hans-CN", &l), None);
        for bad in ["", "f", "frfr", "fr-FR; rm -rf", "../etc", &"a".repeat(40), "fr_FR.UTF-8\n"] {
            assert_eq!(locale_for(bad, &l), None, "{bad:?}");
        }
    }

    #[test]
    fn zones_are_the_ones_here() {
        let z = lists().zones;
        assert!(zone_ok("Europe/Paris", &z) && zone_ok("Etc/GMT+5", &z) && zone_ok("UTC", &z));
        for bad in ["", "Europe/Atlantis", "../etc/passwd", "Europe/Paris\0", "Europe/Paris ", &"A/".repeat(40)] {
            assert!(!zone_ok(bad, &z), "{bad:?}");
        }
    }

    #[test]
    fn forms_decode_and_refuse() {
        assert_eq!(field("lang=fr-FR&tz=Europe%2FParis", "tz").as_deref(), Some("Europe/Paris"));
        assert_eq!(field("lang=a+b", "lang").as_deref(), Some("a b"));
        assert_eq!(field("lang=%zz", "lang"), None);
        assert_eq!(field("lang=%4", "lang"), None);
        assert_eq!(field("lang=%ff%fe", "lang"), None);
        assert_eq!(field("tz=x", "lang"), None);
    }

    #[test]
    fn tokens_are_long_and_different() {
        let (a, b) = (token().unwrap(), token().unwrap());
        assert_eq!(a.len(), 32);
        assert_ne!(a, b);
        assert!(a.bytes().all(|c| c.is_ascii_hexdigit()));
        assert!(same(&a, &a) && !same(&a, &b) && !same(&a, "short"));
    }

    fn ask(at: SocketAddr, raw: &str) -> String {
        let mut stream = TcpStream::connect(at).unwrap();
        stream.set_read_timeout(Some(Duration::from_secs(5))).unwrap();
        stream.write_all(raw.as_bytes()).unwrap();
        let mut out = String::new();
        let _ = stream.read_to_string(&mut out);
        out
    }

    fn post(token: &str, body: &str) -> String {
        format!("POST /{token}/send HTTP/1.1\r\nHost: x\r\nContent-Type: application/x-www-form-urlencoded\r\nContent-Length: {}\r\n\r\n{body}", body.len())
    }

    #[test]
    fn served_once_and_taken_once() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let at = listener.local_addr().unwrap();
        let token = token().unwrap();
        let (chosen_tx, chosen) = mpsc::channel();
        let (end_tx, ended) = mpsc::channel();
        let _server = serve(listener, State::new(token.clone(), lists()), move |c| chosen_tx.send(c).unwrap(), move || end_tx.send(()).unwrap()).unwrap();

        // A stranger who does not know the token learns nothing, and the page has its policy
        assert!(ask(at, "GET / HTTP/1.1\r\nHost: x\r\n\r\n").starts_with("HTTP/1.1 404"));
        assert!(ask(at, &format!("GET /{}/ HTTP/1.1\r\n\r\n", "0".repeat(32))).starts_with("HTTP/1.1 404"));
        let got = ask(at, &format!("GET /{token}/ HTTP/1.1\r\nHost: x\r\nAccept-Language: fr\r\n\r\n"));
        assert!(got.starts_with("HTTP/1.1 200"), "{got}");
        assert!(got.contains("Content-Security-Policy:") && got.contains("script-src 'nonce-") && got.contains("Cache-Control: no-store"));
        assert!(got.contains(&format!("action=\"/{token}/send\"")));
        // The nonce differs each time
        let again = ask(at, &format!("GET /{token}/ HTTP/1.1\r\n\r\n"));
        let nonce = |s: &str| s.split("nonce-").nth(1).unwrap().split('\'').next().unwrap().to_string();
        assert_ne!(nonce(&got), nonce(&again));
        // An answer this computer has nothing for is refused and not taken
        assert!(ask(at, &post(&token, "lang=tlh&tz=Mars%2FOlympus")).starts_with("HTTP/1.1 400"));
        assert!(chosen.try_recv().is_err());
        // A form that is not a form, or too large, is not taken
        assert!(!ask(at, &format!("POST /{token}/send HTTP/1.1\r\nContent-Length: 5\r\n\r\nlang=")).starts_with("HTTP/1.1 200"));
        assert!(!ask(at, &format!("POST /{token}/send HTTP/1.1\r\nContent-Type: application/x-www-form-urlencoded\r\nContent-Length: 99999\r\n\r\n")).starts_with("HTTP/1.1 200"));
        // The real answer
        assert!(ask(at, &post(&token, "lang=fr-FR&tz=Europe%2FParis")).starts_with("HTTP/1.1 200"));
        assert_eq!(chosen.recv_timeout(Duration::from_secs(5)).unwrap(), Chosen { locale: Some("fr_FR.UTF-8".into()), zone: Some("Europe/Paris".into()) });
        ended.recv_timeout(Duration::from_secs(5)).unwrap();
    }

    #[test]
    fn a_post_before_the_page_is_not_taken() {
        let mut state = State::new("t".repeat(32), lists());
        let request = Request { method: "POST".into(), path: format!("/{}/send", "t".repeat(32)), form: true, body: "lang=fr-FR&tz=UTC".into() };
        assert!(state.answer(&request).1.is_none());
        assert!(!state.finished());
    }

    #[test]
    fn many_wrong_requests_end_it() {
        let mut state = State::new("a".repeat(32), lists());
        for _ in 0..MOST_BAD {
            assert!(!state.finished());
            state.answer(&Request { method: "GET".into(), path: "/nope/".into(), form: false, body: String::new() });
        }
        assert!(state.finished());
    }

    #[test]
    fn requests_are_read_strictly() {
        assert!(parse("GET /x HTTP/1.1\r\nHost: a", b"").is_some());
        assert!(parse("GET /x", b"").is_none());
        assert!(parse("GET x HTTP/1.1", b"").is_none());
        assert!(parse("GET /x HTTP/2", b"").is_none());
        assert!(parse("GET /x HTTP/1.1 extra", b"").is_none());
        assert!(parse(&format!("GET /{} HTTP/1.1", "a".repeat(300)), b"").is_none());
    }

    #[test]
    fn dropping_the_server_ends_it() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let (end_tx, ended) = mpsc::channel();
        let server = serve(listener, State::new("t".repeat(32), lists()), |_| {}, move || end_tx.send(()).unwrap()).unwrap();
        drop(server);
        ended.recv_timeout(Duration::from_secs(5)).unwrap();
    }
}
