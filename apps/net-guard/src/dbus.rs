//! Just enough of D-Bus to ask NetworkManager, resolved and logind what the guard needs: the SASL EXTERNAL login,
//! method calls, and signals that only ever mark the state as stale. Every message is bounded in size and nesting, and
//! anything out of shape is an error, never a panic.

use std::collections::VecDeque;
use std::io::{self, Read, Write};
use std::os::fd::{AsRawFd, RawFd};
use std::os::unix::net::UnixStream;
use std::time::{Duration, Instant};

/// The largest message taken: NetworkManager's replies are kilobytes
const MAX_MESSAGE: usize = 1 << 20;
const MAX_DEPTH: u32 = 24;
/// Signals waiting while a call is answered; past that the oldest go, since all they say is "look again"
const MAX_QUEUE: usize = 256;

pub const BUS: &str = "org.freedesktop.DBus";

#[derive(Clone, Debug, PartialEq)]
pub enum Value {
    Bool(bool),
    Int(i64),
    Uint(u64),
    Str(String),
    /// `ay`
    Bytes(Vec<u8>),
    Array(Vec<Value>),
    /// `a{..}`
    Dict(Vec<(Value, Value)>),
    Struct(Vec<Value>),
    Variant(Box<Value>),
}

impl Value {
    /// The value inside any variants
    pub fn plain(&self) -> &Value {
        match self {
            Value::Variant(v) => v.plain(),
            v => v,
        }
    }

    pub fn str(&self) -> Option<&str> {
        match self.plain() {
            Value::Str(s) => Some(s),
            _ => None,
        }
    }

    pub fn uint(&self) -> Option<u64> {
        match self.plain() {
            Value::Uint(n) => Some(*n),
            Value::Int(n) => u64::try_from(*n).ok(),
            _ => None,
        }
    }

    pub fn bool(&self) -> Option<bool> {
        match self.plain() {
            Value::Bool(b) => Some(*b),
            _ => None,
        }
    }

    pub fn bytes(&self) -> Option<&[u8]> {
        match self.plain() {
            Value::Bytes(b) => Some(b),
            Value::Array(a) if a.is_empty() => Some(&[]),
            _ => None,
        }
    }

    pub fn array(&self) -> &[Value] {
        match self.plain() {
            Value::Array(a) => a,
            _ => &[],
        }
    }

    /// The entry `key` of a dictionary of strings
    pub fn get(&self, key: &str) -> Option<&Value> {
        match self.plain() {
            Value::Dict(d) => d
                .iter()
                .find(|(k, _)| k.str() == Some(key))
                .map(|(_, v)| v.plain()),
            _ => None,
        }
    }
}

/// What a method call is given
#[derive(Clone, Debug)]
pub enum Arg<'a> {
    Str(&'a str),
    Int32(i32),
    Uint64(u64),
}

fn pad(buf: &mut Vec<u8>, align: usize) {
    while !buf.len().is_multiple_of(align) {
        buf.push(0);
    }
}

fn put_str(buf: &mut Vec<u8>, s: &str) {
    pad(buf, 4);
    buf.extend_from_slice(&(s.len() as u32).to_le_bytes());
    buf.extend_from_slice(s.as_bytes());
    buf.push(0);
}

fn put_sig(buf: &mut Vec<u8>, s: &str) {
    buf.push(s.len() as u8);
    buf.extend_from_slice(s.as_bytes());
    buf.push(0);
}

/// A method call's bytes
pub fn marshal_call(
    serial: u32,
    dest: &str,
    path: &str,
    interface: &str,
    member: &str,
    args: &[Arg],
) -> Vec<u8> {
    let mut body = Vec::new();
    let mut signature = String::new();
    for arg in args {
        match arg {
            Arg::Str(s) => {
                signature.push('s');
                put_str(&mut body, s);
            }
            Arg::Int32(n) => {
                signature.push('i');
                pad(&mut body, 4);
                body.extend_from_slice(&n.to_le_bytes());
            }
            Arg::Uint64(n) => {
                signature.push('t');
                pad(&mut body, 8);
                body.extend_from_slice(&n.to_le_bytes());
            }
        }
    }
    let mut msg = vec![b'l', 1, 0, 1];
    msg.extend_from_slice(&(body.len() as u32).to_le_bytes());
    msg.extend_from_slice(&serial.to_le_bytes());
    let mut fields = Vec::new();
    // The fields' array starts at offset 16, which is 8-aligned, so padding within it matches the message
    let mut field = |code: u8, sig: &str, value: &str| {
        pad(&mut fields, 8);
        fields.push(code);
        put_sig(&mut fields, sig);
        if sig == "g" {
            put_sig(&mut fields, value);
        } else {
            put_str(&mut fields, value);
        }
    };
    field(1, "o", path);
    field(6, "s", dest);
    field(2, "s", interface);
    field(3, "s", member);
    if !signature.is_empty() {
        field(8, "g", &signature);
    }
    msg.extend_from_slice(&(fields.len() as u32).to_le_bytes());
    msg.extend_from_slice(&fields);
    pad(&mut msg, 8);
    msg.extend_from_slice(&body);
    msg
}

struct Cursor<'a> {
    buf: &'a [u8],
    at: usize,
}

impl<'a> Cursor<'a> {
    fn align(&mut self, n: usize) -> Option<()> {
        let at = self.at.checked_next_multiple_of(n)?;
        (at <= self.buf.len()).then(|| self.at = at)
    }

    fn take(&mut self, n: usize) -> Option<&'a [u8]> {
        let end = self.at.checked_add(n)?;
        let out = self.buf.get(self.at..end)?;
        self.at = end;
        Some(out)
    }

    fn u8(&mut self) -> Option<u8> {
        Some(self.take(1)?[0])
    }

    fn u32(&mut self) -> Option<u32> {
        self.align(4)?;
        Some(u32::from_le_bytes(self.take(4)?.try_into().ok()?))
    }

    fn fixed<const N: usize>(&mut self) -> Option<[u8; N]> {
        self.align(N)?;
        self.take(N)?.try_into().ok()
    }

    fn string(&mut self) -> Option<String> {
        let len = self.u32()? as usize;
        let s = self.take(len)?;
        self.take(1)?;
        Some(String::from_utf8_lossy(s).into_owned())
    }

    fn signature(&mut self) -> Option<&'a [u8]> {
        let len = self.u8()? as usize;
        let s = self.take(len)?;
        self.take(1)?;
        Some(s)
    }
}

fn alignment(t: u8) -> usize {
    match t {
        b'y' | b'g' | b'v' => 1,
        b'n' | b'q' => 2,
        b'x' | b't' | b'd' | b'(' | b'{' => 8,
        _ => 4,
    }
}

/// The length of the complete type that starts `sig`
fn type_len(sig: &[u8], depth: u32) -> Option<usize> {
    if depth > MAX_DEPTH {
        return None;
    }
    match *sig.first()? {
        b'a' => Some(1 + type_len(sig.get(1..)?, depth + 1)?),
        b'(' | b'{' => {
            let close = if sig[0] == b'(' { b')' } else { b'}' };
            let mut at = 1;
            while *sig.get(at)? != close {
                at += type_len(&sig[at..], depth + 1)?;
            }
            Some(at + 1)
        }
        _ => Some(1),
    }
}

fn read_value(c: &mut Cursor, sig: &[u8], depth: u32) -> Option<Value> {
    if depth > MAX_DEPTH {
        return None;
    }
    let t = *sig.first()?;
    Some(match t {
        b'y' => Value::Uint(c.u8()?.into()),
        b'b' => Value::Bool(c.u32()? != 0),
        b'n' => Value::Int(i16::from_le_bytes(c.fixed()?).into()),
        b'q' => Value::Uint(u16::from_le_bytes(c.fixed()?).into()),
        b'i' => Value::Int(i32::from_le_bytes(c.fixed()?).into()),
        b'u' | b'h' => Value::Uint(c.u32()?.into()),
        b'x' => Value::Int(i64::from_le_bytes(c.fixed()?)),
        b't' => Value::Uint(u64::from_le_bytes(c.fixed()?)),
        b'd' => Value::Uint(u64::from_le_bytes(c.fixed()?)),
        b's' | b'o' => Value::Str(c.string()?),
        b'g' => Value::Str(String::from_utf8_lossy(c.signature()?).into_owned()),
        b'v' => {
            let inner = c.signature()?;
            if type_len(inner, depth + 1)? != inner.len() {
                return None;
            }
            Value::Variant(Box::new(read_value(c, inner, depth + 1)?))
        }
        b'(' => {
            c.align(8)?;
            let mut at = 1;
            let mut members = Vec::new();
            while *sig.get(at)? != b')' {
                let len = type_len(&sig[at..], depth + 1)?;
                members.push(read_value(c, &sig[at..at + len], depth + 1)?);
                at += len;
            }
            Value::Struct(members)
        }
        b'a' => {
            let elem = sig.get(1..)?;
            let elem = &elem[..type_len(elem, depth + 1)?];
            let len = c.u32()? as usize;
            if len > MAX_MESSAGE {
                return None;
            }
            c.align(alignment(elem[0]))?;
            if elem == b"y" {
                return Some(Value::Bytes(c.take(len)?.to_vec()));
            }
            let end = c.at.checked_add(len)?;
            if end > c.buf.len() {
                return None;
            }
            if elem[0] == b'{' {
                let key_len = type_len(&elem[1..], depth + 1)?;
                let key = &elem[1..1 + key_len];
                let value = &elem[1 + key_len..elem.len() - 1];
                let mut entries = Vec::new();
                while c.at < end {
                    c.align(8)?;
                    let k = read_value(c, key, depth + 1)?;
                    let v = read_value(c, value, depth + 1)?;
                    entries.push((k, v));
                }
                Value::Dict(entries)
            } else {
                let mut items = Vec::new();
                while c.at < end {
                    let before = c.at;
                    items.push(read_value(c, elem, depth + 1)?);
                    // An element of no size would loop for ever
                    if c.at == before {
                        return None;
                    }
                }
                Value::Array(items)
            }
        }
        _ => return None,
    })
}

#[derive(Debug, Default, PartialEq)]
pub struct Message {
    /// 1 call, 2 return, 3 error, 4 signal
    pub kind: u8,
    pub reply_serial: u32,
    pub path: String,
    pub interface: String,
    pub member: String,
    pub error: String,
    pub sender: String,
    pub body: Vec<Value>,
}

/// The message at the start of `buf` and its length, `Ok(None)` while it is not all there
pub fn parse_message(buf: &[u8]) -> Result<Option<(Message, usize)>, &'static str> {
    if buf.len() < 16 {
        return Ok(None);
    }
    // Every program on this machine writes little-endian
    if buf[0] != b'l' {
        return Err("not little-endian");
    }
    let body_len = u32::from_le_bytes([buf[4], buf[5], buf[6], buf[7]]) as usize;
    let fields_len = u32::from_le_bytes([buf[12], buf[13], buf[14], buf[15]]) as usize;
    if body_len > MAX_MESSAGE || fields_len > MAX_MESSAGE {
        return Err("message too long");
    }
    let header = (16 + fields_len).next_multiple_of(8);
    let total = header + body_len;
    if total > MAX_MESSAGE {
        return Err("message too long");
    }
    if buf.len() < total {
        return Ok(None);
    }
    let mut msg = Message {
        kind: buf[1],
        ..Message::default()
    };
    let mut c = Cursor {
        buf: &buf[..16 + fields_len],
        at: 16,
    };
    let mut signature = Vec::new();
    while c.at < c.buf.len() {
        c.align(8).ok_or("bad header")?;
        let code = c.u8().ok_or("bad header")?;
        let sig = c.signature().ok_or("bad header")?;
        let value = read_value(&mut c, sig, 1).ok_or("bad header")?;
        match (code, value) {
            (1, Value::Str(s)) => msg.path = s,
            (2, Value::Str(s)) => msg.interface = s,
            (3, Value::Str(s)) => msg.member = s,
            (4, Value::Str(s)) => msg.error = s,
            (5, Value::Uint(n)) => msg.reply_serial = n as u32,
            (7, Value::Str(s)) => msg.sender = s,
            (8, Value::Str(s)) => signature = s.into_bytes(),
            _ => {}
        }
    }
    let mut c = Cursor {
        buf: &buf[header..total],
        at: 0,
    };
    let mut at = 0;
    while at < signature.len() {
        let len = type_len(&signature[at..], 0).ok_or("bad signature")?;
        msg.body
            .push(read_value(&mut c, &signature[at..at + len], 0).ok_or("bad body")?);
        at += len;
    }
    Ok(Some((msg, total)))
}

pub struct Connection {
    stream: UnixStream,
    buf: Vec<u8>,
    serial: u32,
    /// Signals and late replies read while a call waited for its own
    queue: VecDeque<Message>,
}

impl AsRawFd for Connection {
    fn as_raw_fd(&self) -> RawFd {
        self.stream.as_raw_fd()
    }
}

fn hex(s: &str) -> String {
    s.bytes().map(|b| format!("{b:02x}")).collect()
}

impl Connection {
    pub fn connect(path: &str) -> io::Result<Connection> {
        let mut stream = UnixStream::connect(path)?;
        stream.set_read_timeout(Some(Duration::from_secs(10)))?;
        stream.set_write_timeout(Some(Duration::from_secs(10)))?;
        // SAFETY: getuid only returns a number
        let uid = unsafe { libc::getuid() };
        stream.write_all(format!("\0AUTH EXTERNAL {}\r\n", hex(&uid.to_string())).as_bytes())?;
        let mut line = Vec::new();
        let mut byte = [0];
        while !line.ends_with(b"\r\n") {
            stream.read_exact(&mut byte)?;
            line.push(byte[0]);
            if line.len() > 512 {
                return Err(io::Error::other("bus login too long"));
            }
        }
        if !line.starts_with(b"OK ") {
            return Err(io::Error::other("the bus refused the login"));
        }
        stream.write_all(b"BEGIN\r\n")?;
        let mut conn = Connection {
            stream,
            buf: Vec::new(),
            serial: 0,
            queue: VecDeque::new(),
        };
        conn.call(
            BUS,
            "/org/freedesktop/DBus",
            BUS,
            "Hello",
            &[],
            Duration::from_secs(10),
        )?;
        Ok(conn)
    }

    /// Sends a call and returns its serial, for a reply taken up later
    pub fn send(
        &mut self,
        dest: &str,
        path: &str,
        interface: &str,
        member: &str,
        args: &[Arg],
    ) -> io::Result<u32> {
        self.serial = self.serial.wrapping_add(1).max(1);
        let msg = marshal_call(self.serial, dest, path, interface, member, args);
        self.stream.write_all(&msg)?;
        Ok(self.serial)
    }

    fn fill(&mut self, timeout: Duration) -> io::Result<bool> {
        if !wait_readable(self.stream.as_raw_fd(), timeout)? {
            return Ok(false);
        }
        let mut chunk = [0u8; 16384];
        let n = self.stream.read(&mut chunk)?;
        if n == 0 {
            return Err(io::Error::new(
                io::ErrorKind::UnexpectedEof,
                "the bus closed",
            ));
        }
        self.buf.extend_from_slice(&chunk[..n]);
        Ok(true)
    }

    fn parse_one(&mut self) -> io::Result<Option<Message>> {
        match parse_message(&self.buf).map_err(io::Error::other)? {
            Some((msg, used)) => {
                self.buf.drain(..used);
                Ok(Some(msg))
            }
            None => Ok(None),
        }
    }

    /// Every message there is now, without waiting
    pub fn read_pending(&mut self) -> io::Result<Vec<Message>> {
        while self.fill(Duration::ZERO)? {}
        let mut out: Vec<Message> = self.queue.drain(..).collect();
        while let Some(msg) = self.parse_one()? {
            out.push(msg);
        }
        Ok(out)
    }

    /// Calls and waits for the answer; an error reply is an `Err` with the error's name
    pub fn call(
        &mut self,
        dest: &str,
        path: &str,
        interface: &str,
        member: &str,
        args: &[Arg],
        timeout: Duration,
    ) -> io::Result<Vec<Value>> {
        let serial = self.send(dest, path, interface, member, args)?;
        let end = Instant::now() + timeout;
        loop {
            while let Some(msg) = self.parse_one()? {
                if (msg.kind == 2 || msg.kind == 3) && msg.reply_serial == serial {
                    if msg.kind == 3 {
                        return Err(io::Error::other(msg.error));
                    }
                    return Ok(msg.body);
                }
                if self.queue.len() == MAX_QUEUE {
                    self.queue.pop_front();
                }
                self.queue.push_back(msg);
            }
            let left = end.saturating_duration_since(Instant::now());
            if left.is_zero() {
                return Err(io::Error::new(
                    io::ErrorKind::TimedOut,
                    "no answer on the bus",
                ));
            }
            self.fill(left)?;
        }
    }

    pub fn add_match(&mut self, rule: &str) -> io::Result<()> {
        self.call(
            BUS,
            "/org/freedesktop/DBus",
            BUS,
            "AddMatch",
            &[Arg::Str(rule)],
            Duration::from_secs(5),
        )
        .map(drop)
    }

    /// Whether messages wait that no poll on the socket would tell of
    pub fn has_pending(&self) -> bool {
        !self.queue.is_empty() || matches!(parse_message(&self.buf), Ok(Some(_)) | Err(_))
    }
}

fn wait_readable(fd: RawFd, timeout: Duration) -> io::Result<bool> {
    let mut pfd = libc::pollfd {
        fd,
        events: libc::POLLIN,
        revents: 0,
    };
    let ms = i32::try_from(timeout.as_millis()).unwrap_or(i32::MAX);
    loop {
        // SAFETY: one valid pollfd
        let n = unsafe { libc::poll(&mut pfd, 1, ms) };
        if n >= 0 {
            return Ok(n > 0);
        }
        let err = io::Error::last_os_error();
        if err.kind() != io::ErrorKind::Interrupted {
            return Err(err);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A signal as the bus sends one, written by hand: PropertiesChanged(s a{sv} as)
    fn signal() -> Vec<u8> {
        let mut body = Vec::new();
        put_str(&mut body, "org.freedesktop.NetworkManager");
        pad(&mut body, 4);
        let len_at = body.len();
        body.extend_from_slice(&[0; 4]);
        pad(&mut body, 8);
        let start = body.len();
        put_str(&mut body, "Connectivity");
        put_sig(&mut body, "u");
        pad(&mut body, 4);
        body.extend_from_slice(&4u32.to_le_bytes());
        let len = (body.len() - start) as u32;
        body[len_at..len_at + 4].copy_from_slice(&len.to_le_bytes());
        pad(&mut body, 4);
        body.extend_from_slice(&0u32.to_le_bytes());

        let mut fields = Vec::new();
        for (code, sig, value) in [
            (1u8, "o", "/org/freedesktop/NetworkManager"),
            (3, "s", "PropertiesChanged"),
            (8, "g", "sa{sv}as"),
        ] {
            pad(&mut fields, 8);
            fields.push(code);
            put_sig(&mut fields, sig);
            if sig == "g" {
                put_sig(&mut fields, value);
            } else {
                put_str(&mut fields, value);
            }
        }
        let mut msg = vec![b'l', 4, 1, 1];
        msg.extend_from_slice(&(body.len() as u32).to_le_bytes());
        msg.extend_from_slice(&7u32.to_le_bytes());
        msg.extend_from_slice(&(fields.len() as u32).to_le_bytes());
        msg.extend_from_slice(&fields);
        pad(&mut msg, 8);
        msg.extend_from_slice(&body);
        msg
    }

    #[test]
    fn a_signal_reads_back() {
        let bytes = signal();
        let (msg, used) = parse_message(&bytes).unwrap().unwrap();
        assert_eq!(used, bytes.len());
        assert_eq!(msg.kind, 4);
        assert_eq!(msg.member, "PropertiesChanged");
        assert_eq!(msg.body[0].str(), Some("org.freedesktop.NetworkManager"));
        assert_eq!(
            msg.body[1].get("Connectivity").and_then(Value::uint),
            Some(4)
        );
        assert!(msg.body[2].array().is_empty());
    }

    #[test]
    fn half_a_message_waits_and_a_broken_one_is_refused() {
        let bytes = signal();
        for n in 0..bytes.len() {
            assert!(matches!(parse_message(&bytes[..n]), Ok(None)), "at {n}");
        }
        let mut big = bytes.clone();
        big[4..8].copy_from_slice(&u32::MAX.to_le_bytes());
        assert!(parse_message(&big).is_err());
        let mut be = bytes.clone();
        be[0] = b'B';
        assert!(parse_message(&be).is_err());
    }

    #[test]
    fn garbage_never_panics() {
        let base = signal();
        let mut seed = 0x2545_f491_4f6c_dd1du64;
        for _ in 0..30_000 {
            seed ^= seed << 13;
            seed ^= seed >> 7;
            seed ^= seed << 17;
            let mut bytes = base.clone();
            for k in 0..(seed % 6 + 1) {
                let at = ((seed >> (k * 8)) as usize) % bytes.len();
                bytes[at] = (seed >> (k * 5 + 3)) as u8;
            }
            let _ = parse_message(&bytes);
        }
        let nest = "a".repeat(200) + "s";
        assert!(type_len(nest.as_bytes(), 0).is_none());
    }

    #[test]
    fn a_call_parses_as_a_message() {
        let bytes = marshal_call(
            9,
            "org.freedesktop.resolve1",
            "/org/freedesktop/resolve1",
            "org.freedesktop.resolve1.Manager",
            "ResolveHostname",
            &[
                Arg::Int32(3),
                Arg::Str("x.y"),
                Arg::Int32(0),
                Arg::Uint64(1 << 12),
            ],
        );
        let (msg, _) = parse_message(&bytes).unwrap().unwrap();
        assert_eq!(msg.member, "ResolveHostname");
        assert_eq!(
            msg.body,
            vec![
                Value::Int(3),
                Value::Str("x.y".into()),
                Value::Int(0),
                Value::Uint(4096)
            ]
        );
    }
}
