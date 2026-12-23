//! A filter of the container engine's Docker-compatible API, for `ame dev ci`. The account's podman socket can start a
//! container with the whole home in it, so what runs a repository's workflow never gets that socket: it gets this one, which
//! lets through what running jobs needs and nothing that reaches this computer. Denied unless listed.
//!
//!  - One request a connection, read whole and strictly; what is sent on is written again from what was checked, never the
//!    client's own bytes, so that the engine cannot read it another way (its JSON ignores the case of names: only the names
//!    listed here are written again).
//!  - No host path into a container: volumes only, named `act-`, `gcl-` or `gitlab-ci-local-`. No privilege, device, added
//!    capability, host or other container's namespace, security option or cgroup of the person's choosing.
//!  - Only containers, commands and networks made through this socket can be worked on. Ports are published on the loopback
//!    address alone.

use std::collections::HashSet;
use std::io::{self, Read, Write};
use std::net::Shutdown;
use std::os::fd::AsRawFd;
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::PathBuf;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use amethystora_dev_names::relay;
use serde_json::{Map, Value, json};

const MOST_HEAD: usize = 32 * 1024;
const MOST_JSON: usize = 4 * 1024 * 1024;
const MOST_CONNECTIONS: usize = 64;
/// How long a client may take to send its request
const SENDING: Duration = Duration::from_secs(60);
/// A job may be quiet for hours while it builds
const ATTACHED: Duration = Duration::from_secs(6 * 60 * 60);
const PREFIXES: [&str; 3] = ["act-", "gcl-", "gitlab-ci-local-"];

/// One member of a JSON object: what is written again of it, or None for one that must be nothing
type Member<'a> = dyn FnMut(&str, &Value) -> Result<Option<Value>, String> + 'a;
type Check = fn(&str) -> bool;

/// What this run made, the only things it may work on afterwards
#[derive(Default)]
pub struct Made {
    containers: HashSet<String>,
    /// The containers this run created itself, by id: not those a list showed under a runner's name
    created: HashSet<String>,
    execs: HashSet<String>,
    networks: HashSet<String>,
}

#[derive(Debug, Default, PartialEq)]
pub struct Request {
    pub method: String,
    /// Without the /vN.N prefix
    pub path: String,
    pub version: String,
    pub query: Vec<(String, String)>,
    pub content_type: Option<String>,
    pub registry: Vec<(String, String)>,
    pub upgrade: bool,
    pub length: Option<u64>,
    pub chunked: bool,
    pub expects: bool,
}

#[derive(Debug, PartialEq)]
pub enum Plan {
    /// The request as it is (its body, if any, streamed), and the answer as it is
    Pass,
    /// The body is this; the answer as it is
    Body(Vec<u8>),
    /// The body is this, and the id in the answer is remembered
    Create(Vec<u8>, Kind),
    /// The answer is a list of which only this run's own things are kept
    List(Kind),
    /// A two-way stream once the engine has answered
    Stream(Vec<u8>),
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Kind {
    Container,
    Exec,
    Network,
    Volume,
}

fn refused(why: &str) -> String {
    format!("ame dev ci refuses this: {why}")
}

fn decode(text: &str) -> Option<String> {
    let mut out = Vec::with_capacity(text.len());
    let mut bytes = text.bytes();
    while let Some(byte) = bytes.next() {
        out.push(match byte {
            b'+' => b' ',
            b'%' => {
                let hex = [bytes.next()?, bytes.next()?];
                u8::from_str_radix(std::str::from_utf8(&hex).ok()?, 16)
                    .ok()
                    .filter(|_| hex.iter().all(u8::is_ascii_hexdigit))?
            }
            other => other,
        });
    }
    String::from_utf8(out).ok()
}

fn encode(text: &str) -> String {
    text.bytes()
        .map(|b| {
            if b.is_ascii_alphanumeric() || b"-._~".contains(&b) {
                (b as char).to_string()
            } else {
                format!("%{b:02X}")
            }
        })
        .collect()
}

/// The request's line and headers, ending in the empty line
pub fn head(bytes: &[u8]) -> Option<Request> {
    let text = std::str::from_utf8(bytes).ok()?.strip_suffix("\r\n\r\n")?;
    let mut lines = text.split("\r\n");
    let mut words = lines.next()?.split(' ');
    let (method, target, protocol) = (words.next()?, words.next()?, words.next()?);
    if words.next().is_some()
        || protocol != "HTTP/1.1"
        || !matches!(method, "GET" | "HEAD" | "POST" | "PUT" | "DELETE")
    {
        return None;
    }
    let (path, query) = target.split_once('?').unwrap_or((target, ""));
    if !path.starts_with('/')
        || !path
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"/._:@-".contains(&b))
        || path
            .split('/')
            .skip(1)
            .any(|part| matches!(part, "" | "." | ".."))
        || !query.bytes().all(|b| b.is_ascii_graphic())
    {
        return None;
    }
    let mut request = Request {
        method: method.to_string(),
        ..Request::default()
    };
    let first = path[1..].split('/').next()?;
    let versioned = first.strip_prefix('v').is_some_and(|v| {
        v.split_once('.')
            .is_some_and(|(a, b)| a.parse::<u8>().is_ok() && b.parse::<u16>().is_ok())
    });
    if versioned {
        request.version = format!("/{first}");
        request.path = path[first.len() + 1..].to_string();
    } else {
        request.path = path.to_string();
    }
    for pair in query.split('&').filter(|p| !p.is_empty()) {
        let (key, value) = pair.split_once('=').unwrap_or((pair, ""));
        request.query.push((decode(key)?, decode(value)?));
    }
    for line in lines {
        let (name, value) = line.split_once(':')?;
        if name.is_empty() || !name.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-') {
            return None;
        }
        let value = value.trim_matches([' ', '\t']);
        if value.bytes().any(|b| b < 0x20 && b != b'\t') {
            return None;
        }
        match name.to_ascii_lowercase().as_str() {
            "content-length" => {
                if request.length.is_some() || !value.bytes().all(|b| b.is_ascii_digit()) {
                    return None;
                }
                request.length = Some(value.parse().ok()?);
            }
            "transfer-encoding" => {
                if request.chunked || !value.eq_ignore_ascii_case("chunked") {
                    return None;
                }
                request.chunked = true;
            }
            "content-type" => request.content_type = Some(value.to_string()),
            "x-registry-auth" => request
                .registry
                .push(("X-Registry-Auth".into(), value.to_string())),
            "x-registry-config" => request
                .registry
                .push(("X-Registry-Config".into(), value.to_string())),
            "upgrade" => request.upgrade = value.eq_ignore_ascii_case("tcp"),
            "expect" => request.expects = value.eq_ignore_ascii_case("100-continue"),
            _ => {}
        }
    }
    (!(request.chunked && request.length.is_some())).then_some(request)
}

/// Nothing: what a setting that was not asked for looks like on the wire
fn zero(value: &Value) -> bool {
    match value {
        Value::Null => true,
        Value::Bool(set) => !set,
        Value::Number(number) => number.as_i64() == Some(0),
        Value::String(text) => text.is_empty(),
        Value::Array(items) => items.iter().all(zero),
        Value::Object(map) => map.values().all(zero),
    }
}

fn prefixed(name: &str) -> bool {
    PREFIXES.iter().any(|prefix| name.starts_with(prefix))
}

/// A volume or network name this run may use
fn own_name(name: &str) -> bool {
    prefixed(name)
        && name.len() <= 128
        && name
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"_.-".contains(&b))
}

/// An image as a registry names it, never a transport of the engine's that reads this computer (dir:, oci-archive: and others)
fn image(name: &str) -> bool {
    (1..=256).contains(&name.len())
        && name.starts_with(|c: char| c.is_ascii_alphanumeric())
        && name
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"._/:@-".contains(&b))
        && !name.contains("..")
        && !name.contains(":/")
        && !name.contains(":.")
        && !name
            .split_once(':')
            .is_some_and(|(before, _)| TRANSPORTS.contains(&before))
}

const TRANSPORTS: [&str; 10] = [
    "containers-storage",
    "dir",
    "docker-archive",
    "docker-daemon",
    "oci",
    "oci-archive",
    "ostree",
    "sif",
    "tarball",
    "referenced",
];

fn container_path(path: &str) -> bool {
    path.starts_with('/') && path.len() <= 4096 && !path.contains('\0')
}

/// The members of `value` named in `keep`, checked by `check`; any other member must be nothing
fn only(value: &Value, what: &str, keep: &mut Member<'_>) -> Result<Map<String, Value>, String> {
    let map = value
        .as_object()
        .ok_or_else(|| refused(&format!("{what} is not an object")))?;
    let mut out = Map::new();
    for (key, member) in map {
        match keep(key, member)? {
            Some(checked) => {
                out.insert(key.clone(), checked);
            }
            None if zero(member) => {}
            None => {
                return Err(refused(&format!(
                    "{what} asks for {}",
                    amethystora_dev_names::text::clean(key)
                )));
            }
        }
    }
    Ok(out)
}

fn strings(value: &Value, check: fn(&str) -> bool) -> bool {
    value.is_null()
        || value
            .as_array()
            .is_some_and(|a| a.iter().all(|s| s.as_str().is_some_and(check)))
}

/// `NAME=value`: without the = the engine would take the value from its own environment
fn environment(value: &Value) -> bool {
    strings(value, |entry| {
        entry
            .split_once('=')
            .is_some_and(|(name, _)| !name.is_empty())
    })
}

/// `volume:/path[:options]` or an unnamed volume `/path`
fn bind(entry: &str) -> bool {
    let parts: Vec<&str> = entry.split(':').collect();
    match parts.as_slice() {
        [destination] => container_path(destination),
        [source, destination] => own_name(source) && container_path(destination),
        [source, destination, options] => {
            own_name(source)
                && container_path(destination)
                && options
                    .split(',')
                    .all(|o| matches!(o, "ro" | "rw" | "z" | "Z" | "nocopy"))
        }
        _ => false,
    }
}

fn mount(value: &Value) -> Result<Value, String> {
    let kind = value["Type"].as_str().unwrap_or("");
    if !matches!(kind, "volume" | "tmpfs") {
        return Err(refused("a mount of a folder of this computer"));
    }
    let checked = only(value, "a mount", &mut |key, member| {
        Ok(match key {
            "Type" => Some(member.clone()),
            "Source" => member
                .as_str()
                .filter(|s| kind == "volume" && (s.is_empty() || own_name(s)))
                .map(|_| member.clone()),
            "Target" => member
                .as_str()
                .filter(|p| container_path(p))
                .map(|_| member.clone()),
            "ReadOnly" => Some(member.clone()).filter(Value::is_boolean),
            "Consistency" => Some(member.clone()).filter(Value::is_string),
            "VolumeOptions" if member.is_object() => Some(Value::Object(only(
                member,
                "a volume's options",
                &mut |key, member| {
                    // A volume's driver options can bind any folder of this computer into it
                    Ok(matches!(key, "NoCopy" | "Labels" | "Subpath").then(|| member.clone()))
                },
            )?)),
            "TmpfsOptions" if member.is_object() => Some(member.clone()),
            _ => None,
        })
    })?;
    Ok(Value::Object(checked))
}

fn ports(value: &Value) -> Result<Value, String> {
    let Some(map) = value.as_object() else {
        return Ok(Value::Null);
    };
    let mut out = Map::new();
    for (port, bindings) in map {
        let bindings = bindings.as_array().cloned().unwrap_or_default();
        out.insert(
            port.clone(),
            bindings.iter().map(|b| json!({"HostIp": "127.0.0.1", "HostPort": b["HostPort"].as_str().unwrap_or("")})).collect(),
        );
    }
    Ok(Value::Object(out))
}

fn network_mode(name: &str, made: &Made) -> bool {
    matches!(name, "" | "default" | "bridge" | "none")
        || own_name(name)
        || made.networks.contains(name)
}

fn host_config(value: &Value, made: &Made) -> Result<Value, String> {
    if value.is_null() {
        return Ok(Value::Null);
    }
    let checked = only(value, "a container", &mut |key, member| {
        let keep = || Ok(Some(member.clone()));
        match key {
            "Binds" if strings(member, bind) => keep(),
            "Binds" => Err(refused("a folder of this computer in a container")),
            "Mounts" if member.is_null() => keep(),
            "Mounts" => Ok(Some(
                member
                    .as_array()
                    .ok_or_else(|| refused("mounts"))?
                    .iter()
                    .map(mount)
                    .collect::<Result<Vec<_>, _>>()?
                    .into(),
            )),
            "NetworkMode" if member.as_str().is_some_and(|n| network_mode(n, made)) => keep(),
            "NetworkMode" => Err(refused(
                "the network of this computer or of another container (ame dev ci uses its own)",
            )),
            "PidMode" | "UTSMode" | "UsernsMode" | "CgroupnsMode"
                if member.as_str() == Some("private") =>
            {
                keep()
            }
            "IpcMode" if matches!(member.as_str(), Some("private" | "shareable" | "none")) => {
                keep()
            }
            "PortBindings" => Ok(Some(ports(member)?)),
            "ExtraHosts" if strings(member, |h| !h.contains("host-gateway")) => keep(),
            "SecurityOpt" if strings(member, |o| o == "no-new-privileges") => keep(),
            "AutoRemove" | "Init" | "ReadonlyRootfs" | "OomKillDisable"
                if member.is_boolean() || member.is_null() =>
            {
                keep()
            }
            "Memory" | "KernelMemory" | "MemorySwap" | "MemorySwappiness" | "MemoryReservation"
            | "NanoCpus" | "CpuShares" | "CpuPeriod" | "CpuQuota" | "PidsLimit" | "OomScoreAdj"
            | "ShmSize"
                if member.is_null() || member.as_i64().is_some_and(|n| n >= -1) =>
            {
                keep()
            }
            "CapDrop" | "Dns" | "DnsOptions" | "DnsSearch" if strings(member, |_| true) => keep(),
            "Tmpfs" | "Ulimits" | "ConsoleSize" => keep(),
            "RestartPolicy" if matches!(member["Name"].as_str(), None | Some("" | "no")) => keep(),
            "LogConfig"
                if member["Type"].as_str().unwrap_or("").is_empty() && zero(&member["Config"]) =>
            {
                keep()
            }
            _ => Ok(None),
        }
    })?;
    Ok(Value::Object(checked))
}

fn networking(value: &Value, made: &Made) -> Result<Value, String> {
    if zero(value)
        && value["EndpointsConfig"]
            .as_object()
            .is_none_or(Map::is_empty)
    {
        return Ok(Value::Null);
    }
    let endpoints = only(value, "a container's networks", &mut |key, member| {
        if key != "EndpointsConfig" {
            return Ok(None);
        }
        let mut out = Map::new();
        for (name, settings) in member.as_object().ok_or_else(|| refused("networks"))? {
            if !network_mode(name, made) && !own_name(name) {
                return Err(refused("a network this run did not make"));
            }
            out.insert(name.clone(), endpoint(settings)?);
        }
        Ok(Some(Value::Object(out)))
    })?;
    Ok(Value::Object(endpoints))
}

fn endpoint(value: &Value) -> Result<Value, String> {
    if value.is_null() {
        return Ok(json!({}));
    }
    Ok(Value::Object(only(
        value,
        "a network's settings",
        &mut |key, member| {
            Ok((key == "Aliases" && strings(member, |_| true)).then(|| member.clone()))
        },
    )?))
}

fn container_create(body: &Value, made: &Made) -> Result<Value, String> {
    let checked = only(body, "a container", &mut |key, member| {
        Ok(match key {
            "Image" => Some(member.clone()).filter(|m| m.as_str().is_some_and(image)),
            "Env" if environment(member) => Some(member.clone()),
            "Env" => {
                return Err(refused(
                    "a variable without a value, which the engine would take from this computer",
                ));
            }
            "HostConfig" => Some(host_config(member, made)?),
            "NetworkingConfig" => Some(networking(member, made)?),
            "Hostname" | "Domainname" | "User" | "AttachStdin" | "AttachStdout"
            | "AttachStderr" | "ExposedPorts" | "Tty" | "OpenStdin" | "StdinOnce" | "Cmd"
            | "Healthcheck" | "Volumes" | "WorkingDir" | "Entrypoint" | "NetworkDisabled"
            | "Labels" | "StopSignal" | "StopTimeout" | "Shell" | "ArgsEscaped" => {
                Some(member.clone())
            }
            _ => None,
        })
    })?;
    if !checked.contains_key("Image") {
        return Err(refused("a container without an image"));
    }
    Ok(Value::Object(checked))
}

fn exec_create(body: &Value) -> Result<Value, String> {
    Ok(Value::Object(only(
        body,
        "a command in a container",
        &mut |key, member| {
            Ok(match key {
                "Env" if environment(member) => Some(member.clone()),
                "Env" => {
                    return Err(refused(
                        "a variable without a value, which the engine would take from this computer",
                    ));
                }
                "AttachStdin" | "AttachStdout" | "AttachStderr" | "DetachKeys" | "Tty" | "Cmd"
                | "User" | "WorkingDir" | "ConsoleSize" => Some(member.clone()),
                _ => None,
            })
        },
    )?))
}

fn volume_create(body: &Value) -> Result<Value, String> {
    let checked = only(body, "a volume", &mut |key, member| {
        Ok(match key {
            "Name" => Some(member.clone()).filter(|m| m.as_str().is_some_and(own_name)),
            "Driver" => Some(member.clone()).filter(|m| matches!(m.as_str(), Some("" | "local"))),
            "Labels" => Some(member.clone()),
            _ => None,
        })
    })?;
    if !checked.contains_key("Name") {
        return Err(refused("a volume without a name of this run's"));
    }
    Ok(Value::Object(checked))
}

fn network_create(body: &Value) -> Result<Value, String> {
    let checked = only(body, "a network", &mut |key, member| {
        Ok(match key {
            "Name" => Some(member.clone()).filter(|m| m.as_str().is_some_and(own_name)),
            "Driver" => Some(member.clone()).filter(|m| matches!(m.as_str(), Some("" | "bridge"))),
            "IPAM"
                if member["Driver"]
                    .as_str()
                    .is_none_or(|d| matches!(d, "" | "default"))
                    && zero(&member["Config"])
                    && zero(&member["Options"]) =>
            {
                Some(json!({"Driver": "default"}))
            }
            "Internal" | "Attachable" | "Labels" | "EnableIPv6" | "CheckDuplicate" => {
                Some(member.clone())
            }
            _ => None,
        })
    })?;
    if !checked.contains_key("Name") {
        return Err(refused("a network without a name of this run's"));
    }
    Ok(Value::Object(checked))
}

fn network_change(body: &Value, made: &Made) -> Result<Value, String> {
    let checked = only(body, "a network change", &mut |key, member| {
        Ok(match key {
            "Container" => Some(member.clone())
                .filter(|m| m.as_str().is_some_and(|c| made.containers.contains(c))),
            "EndpointConfig" => Some(endpoint(member)?),
            "Force" => Some(member.clone()).filter(Value::is_boolean),
            _ => None,
        })
    })?;
    if !checked.contains_key("Container") {
        return Err(refused("a container this run did not make"));
    }
    Ok(Value::Object(checked))
}

/// Only the query keys listed, each checked; another key must be nothing and is dropped
fn query(request: &mut Request, keep: &[(&str, Check)]) -> Result<(), String> {
    let mut out = Vec::new();
    for (key, value) in std::mem::take(&mut request.query) {
        match keep.iter().find(|(name, _)| *name == key) {
            Some((_, check)) if check(&value) => out.push((key, value)),
            None if matches!(value.as_str(), "" | "0" | "false" | "null" | "{}" | "[]") => {}
            _ => {
                return Err(refused(&format!(
                    "the setting {}",
                    amethystora_dev_names::text::clean(&key)
                )));
            }
        }
    }
    request.query = out;
    Ok(())
}

fn any(_: &str) -> bool {
    true
}

/// One file of the build's own context: never a list, which the engine would read as several paths of any kind
fn relative(path: &str) -> bool {
    path.bytes()
        .all(|b| b.is_ascii_alphanumeric() || b"._-/".contains(&b))
        && !path.starts_with('/')
        && !path.split('/').any(|part| part == "..")
}

/// Whether a request needs its whole body before it can be judged
pub fn reads_body(request: &Request) -> bool {
    let path = request.path.as_str();
    request.method == "POST"
        && (matches!(
            path,
            "/containers/create" | "/volumes/create" | "/networks/create"
        ) || path.ends_with("/exec")
            || path.ends_with("/connect")
            || path.ends_with("/disconnect")
            || (path.starts_with("/exec/") && path.ends_with("/start")))
}

/// What is done with a request, or why it is refused. `body` is the whole body where `reads_body` says so.
pub fn judge(request: &mut Request, body: &[u8], made: &Made) -> Result<Plan, String> {
    let method = request.method.clone();
    let path = request.path.clone();
    let parts: Vec<&str> = path[1..].split('/').collect();
    let json = || -> Result<Value, String> {
        serde_json::from_slice(body).map_err(|_| refused("a body that is not JSON"))
    };
    let bytes = |value: Value| value.to_string().into_bytes();
    let has_body = request.chunked || request.length.is_some_and(|n| n > 0);
    // Only a build and a copy into a container carry a body that is streamed through
    let streamed = (method == "POST" && path == "/build")
        || (method == "PUT"
            && parts.len() == 3
            && parts[0] == "containers"
            && parts[2] == "archive");
    if has_body
        && !streamed
        && !reads_body(request)
        && !(method == "POST" && path == "/images/create")
    {
        let empty = body.is_empty() || matches!(body, b"{}" | b"{}\n" | b"null" | b"null\n");
        if !(method == "POST" && parts.first() == Some(&"containers") && empty) {
            return Err(refused("a body where none belongs"));
        }
    }
    let own = |id: &str| {
        if made.containers.contains(id) {
            Ok(())
        } else {
            Err(refused("a container this run did not make"))
        }
    };
    let network = |id: &str| {
        if made.networks.contains(id) || own_name(id) || id == "bridge" {
            Ok(())
        } else {
            Err(refused("a network this run did not make"))
        }
    };
    Ok(match (method.as_str(), parts.as_slice()) {
        ("GET" | "HEAD", ["_ping"]) | ("GET", ["version" | "info"]) => Plan::Pass,
        ("GET", ["images", "json"]) => {
            query(request, &[("all", any), ("filters", any), ("digests", any)])?;
            Plan::Pass
        }
        ("GET", ["images", name @ .., "json"]) if !name.is_empty() && image(&name.join("/")) => {
            Plan::Pass
        }
        ("POST", ["images", "create"]) => {
            query(
                request,
                &[
                    ("fromImage", image),
                    ("tag", |t| t.is_empty() || image(t)),
                    ("platform", any),
                ],
            )?;
            if !request.query.iter().any(|(k, _)| k == "fromImage") {
                return Err(refused("an image that does not come from a registry"));
            }
            Plan::Body(Vec::new())
        }
        ("DELETE", ["images", name @ ..]) if !name.is_empty() && prefixed(&name.join("/")) => {
            query(request, &[("force", any), ("noprune", any)])?;
            Plan::Pass
        }
        ("POST", ["build"]) => {
            query(
                request,
                &[
                    ("t", |t| prefixed(t) && image(t)),
                    ("dockerfile", relative),
                    ("buildargs", any),
                    ("labels", any),
                    ("rm", any),
                    ("forcerm", any),
                    ("nocache", any),
                    ("pull", any),
                    ("q", any),
                    ("platform", any),
                    ("target", any),
                    ("version", |v| v == "1"),
                ],
            )?;
            Plan::Pass
        }
        ("GET", ["containers", "json"]) => {
            query(request, &[("all", any), ("filters", any), ("limit", any)])?;
            Plan::List(Kind::Container)
        }
        ("POST", ["containers", "create"]) => {
            query(request, &[("name", own_name), ("platform", any)])?;
            Plan::Create(bytes(container_create(&json()?, made)?), Kind::Container)
        }
        ("GET", ["containers", id, "json" | "logs" | "archive" | "top"])
        | ("HEAD", ["containers", id, "archive"]) => {
            own(id)?;
            Plan::Pass
        }
        ("PUT", ["containers", id, "archive"]) => {
            own(id)?;
            query(
                request,
                &[
                    ("path", container_path),
                    ("noOverwriteDirNonDir", any),
                    ("copyUIDGID", any),
                ],
            )?;
            Plan::Pass
        }
        (
            "POST",
            [
                "containers",
                id,
                "start" | "stop" | "kill" | "wait" | "restart" | "resize",
            ],
        ) => {
            own(id)?;
            query(
                request,
                &[
                    ("t", any),
                    ("signal", any),
                    ("condition", any),
                    ("h", any),
                    ("w", any),
                ],
            )?;
            Plan::Body(Vec::new())
        }
        ("POST", ["containers", id, "attach"]) => {
            own(id)?;
            query(
                request,
                &[
                    ("stream", any),
                    ("stdin", any),
                    ("stdout", any),
                    ("stderr", any),
                    ("logs", any),
                ],
            )?;
            Plan::Stream(Vec::new())
        }
        ("POST", ["containers", id, "exec"]) => {
            own(id)?;
            Plan::Create(bytes(exec_create(&json()?)?), Kind::Exec)
        }
        ("DELETE", ["containers", id]) => {
            own(id)?;
            query(request, &[("v", any), ("force", any)])?;
            Plan::Pass
        }
        ("GET", ["exec", id, "json"]) | ("POST", ["exec", id, "resize"])
            if made.execs.contains(*id) =>
        {
            query(request, &[("h", any), ("w", any)])?;
            Plan::Pass
        }
        ("POST", ["exec", id, "start"]) if made.execs.contains(*id) => {
            let asked = json()?;
            let kept = only(&asked, "a command in a container", &mut |key, member| {
                Ok(matches!(key, "Detach" | "Tty" | "ConsoleSize").then(|| member.clone()))
            })?;
            let detached = kept.get("Detach") == Some(&Value::Bool(true));
            let kept = bytes(Value::Object(kept));
            if detached {
                Plan::Body(kept)
            } else {
                Plan::Stream(kept)
            }
        }
        ("GET", ["volumes"]) => {
            query(request, &[("filters", any)])?;
            Plan::List(Kind::Volume)
        }
        ("POST", ["volumes", "create"]) => Plan::Body(bytes(volume_create(&json()?)?)),
        ("GET" | "DELETE", ["volumes", name]) if own_name(name) => {
            query(request, &[("force", any)])?;
            Plan::Pass
        }
        ("GET", ["networks"]) => {
            query(request, &[("filters", any)])?;
            Plan::List(Kind::Network)
        }
        ("POST", ["networks", "create"]) => {
            Plan::Create(bytes(network_create(&json()?)?), Kind::Network)
        }
        ("GET", ["networks", id]) => {
            network(id)?;
            Plan::Pass
        }
        ("DELETE", ["networks", id]) if *id != "bridge" => {
            network(id)?;
            Plan::Pass
        }
        ("POST", ["networks", id, "connect" | "disconnect"]) => {
            network(id)?;
            Plan::Body(bytes(network_change(&json()?, made)?))
        }
        _ => return Err(refused(&format!("{method} {path}"))),
    })
}

/// The head sent to the engine, written from what was checked
fn sent_head(request: &Request, body: Option<usize>) -> Vec<u8> {
    let mut target = format!("{}{}", request.version, request.path);
    if !request.query.is_empty() {
        let pairs: Vec<String> = request
            .query
            .iter()
            .map(|(k, v)| format!("{}={}", encode(k), encode(v)))
            .collect();
        target = format!("{target}?{}", pairs.join("&"));
    }
    let mut head = format!(
        "{} {target} HTTP/1.1\r\nHost: localhost\r\n",
        request.method
    );
    for (name, value) in &request.registry {
        head.push_str(&format!("{name}: {value}\r\n"));
    }
    if let Some(content_type) = &request.content_type {
        head.push_str(&format!("Content-Type: {content_type}\r\n"));
    }
    match body {
        Some(length) => head.push_str(&format!("Content-Length: {length}\r\n")),
        None if request.chunked => head.push_str("Transfer-Encoding: chunked\r\n"),
        None => head.push_str(&format!(
            "Content-Length: {}\r\n",
            request.length.unwrap_or(0)
        )),
    }
    head.push_str(if request.upgrade {
        "Connection: Upgrade\r\nUpgrade: tcp\r\n\r\n"
    } else {
        "Connection: close\r\n\r\n"
    });
    head.into_bytes()
}

/// Reads up to the empty line: the head, and what already came after it
fn read_head(stream: &mut UnixStream) -> Option<(Vec<u8>, usize)> {
    let mut got = Vec::with_capacity(2048);
    let mut chunk = [0u8; 4096];
    loop {
        let count = stream.read(&mut chunk).ok().filter(|&n| n > 0)?;
        let from = got.len().saturating_sub(3);
        got.extend_from_slice(&chunk[..count]);
        if let Some(at) = got[from..].windows(4).position(|w| w == b"\r\n\r\n") {
            let length = from + at + 4;
            return (length <= MOST_HEAD).then_some((got, length));
        }
        if got.len() >= MOST_HEAD {
            return None;
        }
    }
}

fn line(from: &mut impl Read) -> io::Result<String> {
    let mut out = Vec::new();
    let mut byte = [0u8; 1];
    while !out.ends_with(b"\r\n") {
        from.read_exact(&mut byte)?;
        out.push(byte[0]);
        if out.len() > 128 {
            return Err(io::Error::other("chunk line too long"));
        }
    }
    out.truncate(out.len() - 2);
    String::from_utf8(out).map_err(io::Error::other)
}

/// The body of a chunked message, passed to `to` in pieces
pub fn chunks(from: &mut impl Read, to: &mut dyn FnMut(&[u8]) -> io::Result<()>) -> io::Result<()> {
    let mut buffer = vec![0u8; 64 * 1024];
    loop {
        let size = line(from)?;
        let size = size.split(';').next().unwrap_or("").trim();
        if size.is_empty() || !size.bytes().all(|b| b.is_ascii_hexdigit()) {
            return Err(io::Error::other("bad chunk"));
        }
        let mut left = u64::from_str_radix(size, 16).map_err(io::Error::other)?;
        if left == 0 {
            // Trailers are not passed on
            while !line(from)?.is_empty() {}
            return Ok(());
        }
        while left > 0 {
            let take = buffer
                .len()
                .min(usize::try_from(left).unwrap_or(usize::MAX));
            from.read_exact(&mut buffer[..take])?;
            to(&buffer[..take])?;
            left -= take as u64;
        }
        if !line(from)?.is_empty() {
            return Err(io::Error::other("bad chunk end"));
        }
    }
}

/// The whole body of a request, at most MOST_JSON
fn whole(request: &Request, from: &mut impl Read) -> io::Result<Vec<u8>> {
    let mut body = Vec::new();
    if request.chunked {
        chunks(from, &mut |piece| {
            if body.len() + piece.len() > MOST_JSON {
                return Err(io::Error::other("too large"));
            }
            body.extend_from_slice(piece);
            Ok(())
        })?;
    } else if let Some(length) = request.length {
        if length > MOST_JSON as u64 {
            return Err(io::Error::other("too large"));
        }
        body.resize(length as usize, 0);
        from.read_exact(&mut body)?;
    }
    Ok(body)
}

fn answer(client: &mut UnixStream, status: &str, message: &str) {
    let body = json!({ "message": message }).to_string();
    let _ = client.write_all(
        format!("HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}", body.len())
            .as_bytes(),
    );
    let _ = client.shutdown(Shutdown::Write);
}

/// The engine's answer head with the connection said closed (unless it becomes a stream), its status, and what came after it
fn answer_head(up: &mut UnixStream) -> io::Result<(Vec<u8>, u16, Vec<u8>, bool)> {
    let (bytes, length) = read_head(up).ok_or_else(|| io::Error::other("no answer"))?;
    let text = std::str::from_utf8(&bytes[..length - 4]).map_err(io::Error::other)?;
    let status: u16 = text
        .split(' ')
        .nth(1)
        .and_then(|s| s.parse().ok())
        .ok_or_else(|| io::Error::other("no status"))?;
    let chunked = text.lines().any(|l| {
        l.to_ascii_lowercase().starts_with("transfer-encoding:")
            && l.to_ascii_lowercase().contains("chunked")
    });
    let mut head = String::new();
    for line in text.split("\r\n") {
        let lower = line.to_ascii_lowercase();
        if status != 101 && (lower.starts_with("connection:") || lower.starts_with("keep-alive:")) {
            continue;
        }
        head.push_str(line);
        head.push_str("\r\n");
    }
    if status != 101 {
        head.push_str("Connection: close\r\n");
    }
    head.push_str("\r\n");
    Ok((head.into_bytes(), status, bytes[length..].to_vec(), chunked))
}

/// Copies the answer until the engine closes, and gives up when the client has gone
fn copy_down(up: &mut UnixStream, client: &mut UnixStream) -> io::Result<()> {
    let mut buffer = vec![0u8; 64 * 1024];
    loop {
        let mut polled = [
            libc::pollfd {
                fd: up.as_raw_fd(),
                events: libc::POLLIN,
                revents: 0,
            },
            libc::pollfd {
                fd: client.as_raw_fd(),
                events: libc::POLLRDHUP,
                revents: 0,
            },
        ];
        // SAFETY: the array is two long, as said
        if unsafe { libc::poll(polled.as_mut_ptr(), 2, -1) } < 0 {
            continue;
        }
        if polled[0].revents != 0 {
            let got = up.read(&mut buffer)?;
            if got == 0 {
                return Ok(());
            }
            client.write_all(&buffer[..got])?;
        } else if polled[1].revents != 0 {
            return Ok(());
        }
    }
}

/// The whole answer's body, at most MOST_JSON
fn rest(up: &mut UnixStream, first: Vec<u8>, chunked: bool) -> io::Result<Vec<u8>> {
    let mut all = first;
    up.take((MOST_JSON + 1).saturating_sub(all.len()) as u64)
        .read_to_end(&mut all)?;
    if all.len() > MOST_JSON {
        return Err(io::Error::other("too large"));
    }
    if !chunked {
        return Ok(all);
    }
    let mut body = Vec::new();
    chunks(&mut all.as_slice(), &mut |piece| {
        body.extend_from_slice(piece);
        Ok(())
    })?;
    Ok(body)
}

/// Of a list, only what this run made or may have left behind from an earlier one; those are remembered so that they can be removed
pub fn kept(kind: Kind, body: &[u8], made: &mut Made) -> Result<Vec<u8>, String> {
    let mut listed: Value = serde_json::from_slice(body).map_err(|_| "not JSON".to_string())?;
    let items = if kind == Kind::Volume {
        &mut listed["Volumes"]
    } else {
        &mut listed
    };
    if let Some(items) = items.as_array_mut() {
        items.retain(|item| match kind {
            Kind::Container => {
                let ours = item["Id"]
                    .as_str()
                    .is_some_and(|id| made.containers.contains(id))
                    || item["Names"].as_array().is_some_and(|n| {
                        n.iter().any(|n| {
                            n.as_str()
                                .is_some_and(|n| own_name(n.trim_start_matches('/')))
                        })
                    });
                if ours {
                    made.containers
                        .extend(item["Id"].as_str().map(str::to_string));
                    made.containers.extend(
                        item["Names"]
                            .as_array()
                            .into_iter()
                            .flatten()
                            .filter_map(|n| n.as_str())
                            .map(|n| n.trim_start_matches('/').to_string()),
                    );
                }
                ours
            }
            _ => {
                let ours = item["Name"].as_str().is_some_and(own_name);
                if ours && kind == Kind::Network {
                    made.networks
                        .extend(item["Id"].as_str().map(str::to_string));
                }
                ours
            }
        });
    }
    Ok(listed.to_string().into_bytes())
}

pub struct Filter {
    engine: PathBuf,
    pub made: Mutex<Made>,
    open: AtomicUsize,
}

impl Filter {
    pub fn new(engine: PathBuf) -> Arc<Filter> {
        Arc::new(Filter {
            engine,
            made: Mutex::default(),
            open: AtomicUsize::new(0),
        })
    }

    fn made(&self) -> std::sync::MutexGuard<'_, Made> {
        self.made
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
    }

    /// Removes what is left of the containers this run made: what a job was given, a secret among it, is in the engine's files
    /// for as long as its container is there. False when one may still be there.
    pub fn sweep(&self) -> bool {
        let left: Vec<String> = self.made().created.iter().cloned().collect();
        let mut gone = true;
        for id in left {
            gone &= self.remove(&id).unwrap_or(false);
        }
        gone
    }

    fn remove(&self, id: &str) -> io::Result<bool> {
        let mut up = UnixStream::connect(&self.engine)?;
        up.set_read_timeout(Some(SENDING))?;
        write!(
            up,
            "DELETE /containers/{id}?force=1&v=1 HTTP/1.1\r\nHost: d\r\nConnection: close\r\n\r\n"
        )?;
        let (_, status, _, _) = answer_head(&mut up)?;
        // 404: the program removed it itself
        Ok(matches!(status, 200 | 204 | 404))
    }

    /// Serves one connection: one request, one answer
    pub fn serve(&self, mut client: UnixStream) {
        let _ = client.set_read_timeout(Some(SENDING));
        let Some((bytes, length)) = read_head(&mut client) else {
            return;
        };
        let Some(mut request) = head(&bytes[..length]) else {
            return answer(
                &mut client,
                "400 Bad Request",
                "ame dev ci refuses a request it cannot read strictly",
            );
        };
        if request.expects && client.write_all(b"HTTP/1.1 100 Continue\r\n\r\n").is_err() {
            return;
        }
        let mut input = io::Cursor::new(bytes[length..].to_vec()).chain(match client.try_clone() {
            Ok(stream) => stream,
            Err(_) => return,
        });
        let body = if reads_body(&request) {
            match whole(&request, &mut input) {
                Ok(body) => body,
                Err(_) => {
                    return answer(
                        &mut client,
                        "413 Payload Too Large",
                        "ame dev ci refuses a request this large",
                    );
                }
            }
        } else {
            Vec::new()
        };
        let plan = judge(&mut request, &body, &self.made());
        let plan = match plan {
            Ok(plan) => plan,
            Err(why) => {
                eprintln!("{why}");
                return answer(&mut client, "403 Forbidden", &why);
            }
        };
        if self.send(&request, plan, &mut input, &mut client).is_err() {
            let _ = client.shutdown(Shutdown::Both);
        }
    }

    fn send(
        &self,
        request: &Request,
        plan: Plan,
        input: &mut io::Chain<io::Cursor<Vec<u8>>, UnixStream>,
        client: &mut UnixStream,
    ) -> io::Result<()> {
        let mut up = UnixStream::connect(&self.engine)?;
        match &plan {
            Plan::Body(body) | Plan::Create(body, _) | Plan::Stream(body) => {
                up.write_all(&sent_head(request, Some(body.len())))?;
                up.write_all(body)?;
            }
            Plan::Pass | Plan::List(_) => {
                up.write_all(&sent_head(request, None))?;
                if request.chunked {
                    chunks(input, &mut |piece| {
                        up.write_all(format!("{:x}\r\n", piece.len()).as_bytes())?;
                        up.write_all(piece)?;
                        up.write_all(b"\r\n")
                    })?;
                    up.write_all(b"0\r\n\r\n")?;
                } else if let Some(length) = request.length {
                    io::copy(&mut input.take(length), &mut up)?;
                }
            }
        }
        let (head, status, after, chunked) = answer_head(&mut up)?;
        match plan {
            Plan::Create(_, kind) => {
                let body = rest(&mut up, after, chunked)?;
                if status == 201 {
                    let got: Value = serde_json::from_slice(&body).map_err(io::Error::other)?;
                    if let Some(id) = got["Id"].as_str() {
                        let mut made = self.made();
                        match kind {
                            Kind::Container => {
                                made.created.insert(id.to_string());
                                made.containers.insert(id.to_string());
                                made.containers.extend(
                                    request
                                        .query
                                        .iter()
                                        .filter(|(k, _)| k == "name")
                                        .map(|(_, v)| v.clone()),
                                );
                            }
                            Kind::Exec => {
                                made.execs.insert(id.to_string());
                            }
                            Kind::Network => {
                                made.networks.insert(id.to_string());
                            }
                            Kind::Volume => {}
                        }
                    }
                }
                reply(client, &head, &body)
            }
            Plan::List(kind) => {
                let body = rest(&mut up, after, chunked)?;
                let body = if status == 200 {
                    kept(kind, &body, &mut self.made()).map_err(io::Error::other)?
                } else {
                    body
                };
                reply(client, &head, &body)
            }
            Plan::Stream(_) if status == 101 || status == 200 => {
                client.write_all(&head)?;
                // What the engine already sent goes to the client, and what the client already sent to the engine
                client.write_all(&after)?;
                let cursor = input.get_ref().0;
                let early = cursor
                    .get_ref()
                    .get(cursor.position() as usize..)
                    .unwrap_or_default()
                    .to_vec();
                client.set_read_timeout(None)?;
                client.set_nonblocking(true)?;
                up.set_nonblocking(true)?;
                relay::relay_lingering(client, &mut up, &early, ATTACHED, ATTACHED)
            }
            _ => {
                client.write_all(&head)?;
                client.write_all(&after)?;
                copy_down(&mut up, client)?;
                client.shutdown(Shutdown::Write)
            }
        }
    }

    /// Accepts until the process ends
    pub fn listen(self: Arc<Filter>, listener: UnixListener) {
        for stream in listener.incoming() {
            let Ok(stream) = stream else {
                std::thread::sleep(Duration::from_millis(100));
                continue;
            };
            if self.open.load(Ordering::Relaxed) >= MOST_CONNECTIONS {
                continue;
            }
            self.open.fetch_add(1, Ordering::Relaxed);
            let filter = self.clone();
            let spawned = std::thread::Builder::new()
                .stack_size(512 * 1024)
                .spawn(move || {
                    filter.serve(stream);
                    filter.open.fetch_sub(1, Ordering::Relaxed);
                });
            if spawned.is_err() {
                self.open.fetch_sub(1, Ordering::Relaxed);
            }
        }
    }
}

/// An answer whose body was read whole, sent with its length (the engine's own framing headers taken out)
fn reply(client: &mut UnixStream, head: &[u8], body: &[u8]) -> io::Result<()> {
    let text = String::from_utf8_lossy(head);
    let mut out = String::new();
    for line in text.split("\r\n").filter(|l| !l.is_empty()) {
        let lower = line.to_ascii_lowercase();
        if !(lower.starts_with("content-length:") || lower.starts_with("transfer-encoding:")) {
            out.push_str(line);
            out.push_str("\r\n");
        }
    }
    out.push_str(&format!("Content-Length: {}\r\n\r\n", body.len()));
    client.write_all(out.as_bytes())?;
    client.write_all(body)?;
    client.shutdown(Shutdown::Write)
}

#[cfg(test)]
mod tests;
