//! amethystora-outbound: the daemon behind "Ask before connect" (amethystora-outbound.service), and the two ways to it.
//!
//!   amethystora-outbound serve            what the service runs: CONNECT_ASK=watch or ask
//!   amethystora-outbound list             this account's apps, hosts and rules, as JSON
//!   amethystora-outbound forget KEY       take a rule and its records away (root, for PKEXEC_UID or SUDO_UID)
//!   amethystora-outbound forget --all     and everything of that account

mod clean;
mod desktop;
mod diag;
mod engine;
mod names;
mod netlink;
mod nfq;
mod packet;
mod server;
mod state;
mod who;

use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixStream;
use std::process::ExitCode;
use std::time::Duration;

use serde_json::{Value, json};

const CONFIG: &str = "/usr/libexec/amethystora-security-config";

fn mode() -> Option<engine::Mode> {
    let output = std::process::Command::new(CONFIG).arg("CONNECT_ASK").output().ok()?;
    match String::from_utf8_lossy(&output.stdout).trim() {
        "watch" => Some(engine::Mode::Watch),
        "ask" => Some(engine::Mode::Ask),
        _ => None,
    }
}

/// One request to the running service, and its line back
fn ask(request: &Value) -> std::io::Result<Value> {
    let mut stream = UnixStream::connect(server::SOCKET)?;
    stream.set_read_timeout(Some(Duration::from_secs(10)))?;
    writeln!(stream, "{request}")?;
    let mut line = String::new();
    BufReader::new(stream).read_line(&mut line)?;
    serde_json::from_str(&line).map_err(std::io::Error::other)
}

/// The account a root command acts for
fn account() -> Option<u32> {
    ["PKEXEC_UID", "SUDO_UID"].iter().find_map(|name| std::env::var(name).ok()?.parse().ok()).filter(|uid| *uid != 0)
}

fn forget(key: Option<String>) -> ExitCode {
    // SAFETY: no arguments
    if unsafe { libc::geteuid() } != 0 {
        eprintln!("amethystora-outbound: taking a rule away needs an administrator");
        return ExitCode::from(77);
    }
    let Some(uid) = account() else {
        eprintln!("amethystora-outbound: run it with sudo or pkexec, from the account whose rule it is");
        return ExitCode::from(64);
    };
    match ask(&json!({"op": "forget", "uid": uid, "key": key})) {
        Ok(reply) if reply["ok"] == true => ExitCode::SUCCESS,
        Ok(_) => ExitCode::FAILURE,
        // Not running: its file is changed directly
        Err(_) => {
            let mut store = state::Store::new(server::STATE.into());
            store.account(uid, server::wall()).forget(key.as_deref());
            store.changed(uid);
            store.save();
            ExitCode::SUCCESS
        }
    }
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match args.iter().map(String::as_str).collect::<Vec<_>>()[..] {
        ["serve"] => {
            let Some(mode) = mode() else {
                eprintln!("amethystora-outbound: CONNECT_ASK is off");
                return ExitCode::SUCCESS;
            };
            match server::Server::new(mode).and_then(server::Server::run) {
                Ok(()) => ExitCode::SUCCESS,
                Err(error) => {
                    eprintln!("amethystora-outbound: {error}");
                    ExitCode::FAILURE
                }
            }
        }
        ["list"] => match ask(&json!({"op": "list"})) {
            Ok(reply) => {
                println!("{reply}");
                ExitCode::SUCCESS
            }
            Err(_) => {
                println!("{}", json!({"mode": "off", "rules": [], "records": []}));
                ExitCode::from(3)
            }
        },
        ["forget", "--all"] => forget(None),
        ["forget", key] if !key.starts_with('-') && key.len() <= 1024 => forget(Some(key.to_string())),
        _ => {
            eprintln!("usage: amethystora-outbound serve | list | forget KEY|--all");
            ExitCode::from(64)
        }
    }
}
