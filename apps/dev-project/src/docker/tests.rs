use std::io::{Read, Write};
use std::thread;

use super::*;

fn request(method: &str, target: &str, body: &str) -> Request {
    let head_text = format!(
        "{method} {target} HTTP/1.1\r\nHost: d\r\nContent-Length: {}\r\n\r\n",
        body.len()
    );
    head(head_text.as_bytes()).unwrap()
}

fn judged(method: &str, target: &str, body: &str, made: &Made) -> Result<Plan, String> {
    judge(&mut request(method, target, body), body.as_bytes(), made)
}

fn create(host_config: &str) -> Result<Plan, String> {
    judged(
        "POST",
        "/v1.43/containers/create?name=act-x",
        &format!(r#"{{"Image":"node:22","HostConfig":{host_config}}}"#),
        &Made::default(),
    )
}

#[test]
fn what_reaches_this_computer_is_refused() {
    for host in [
        r#"{"Privileged":true}"#,
        r#"{"privileged":true}"#,
        r#"{"Binds":["/home:/h"]}"#,
        r#"{"Binds":["/var/run/docker.sock:/var/run/docker.sock"]}"#,
        r#"{"Binds":["mine:/h"]}"#,
        r#"{"Binds":["act-x/../..:/h"]}"#,
        r#"{"Mounts":[{"Type":"bind","Source":"/etc","Target":"/e"}]}"#,
        r#"{"Mounts":[{"Type":"volume","Source":"act-v","Target":"/e","VolumeOptions":{"DriverConfig":{"Options":{"device":"/","o":"bind"}}}}]}"#,
        r#"{"NetworkMode":"host"}"#,
        r#"{"NetworkMode":"container:abc"}"#,
        r#"{"PidMode":"host"}"#,
        r#"{"IpcMode":"host"}"#,
        r#"{"UsernsMode":"host"}"#,
        r#"{"CapAdd":["SYS_ADMIN"]}"#,
        r#"{"SecurityOpt":["label=disable"]}"#,
        r#"{"SecurityOpt":["seccomp=unconfined"]}"#,
        r#"{"Devices":[{"PathOnHost":"/dev/sda"}]}"#,
        r#"{"DeviceRequests":[{"Count":-1}]}"#,
        r#"{"VolumesFrom":["abc"]}"#,
        r#"{"CgroupParent":"x"}"#,
        r#"{"ExtraHosts":["h:host-gateway"]}"#,
        r#"{"GroupAdd":["wheel"]}"#,
    ] {
        assert!(create(host).is_err(), "{host}");
    }
    for body in [
        r#"{"Image":"node","Env":["HOME"]}"#,
        r#"{"Image":"dir:/etc"}"#,
        r#"{"Image":"dir:Documents"}"#,
        r#"{"Image":"docker-archive:/tmp/x"}"#,
        r#"{"Image":"oci:../x"}"#,
        r#"{"Image":"node","Unknown":{"a":1}}"#,
        "not json",
        "{}",
    ] {
        assert!(
            judged("POST", "/containers/create", body, &Made::default()).is_err(),
            "{body}"
        );
    }
}

#[test]
fn what_a_job_needs_goes_through_written_again() {
    let body = r#"{"Image":"ghcr.io/catthehacker/ubuntu:act-latest","Env":["A=b="],"hostconfig":null,"HostConfig":{"Binds":["act-toolcache:/opt/hostedtoolcache"],"NetworkMode":"bridge","PortBindings":{"80/tcp":[{"HostIp":"0.0.0.0","HostPort":"8080"}]},"MemorySwappiness":-1,"ConsoleSize":[0,0],"RestartPolicy":{"Name":"no","MaximumRetryCount":0},"LogConfig":{"Type":"","Config":{}},"Privileged":false,"Devices":[],"Mounts":[{"Type":"volume","Source":"act-env","Target":"/var/run/act"}]},"NetworkingConfig":{"EndpointsConfig":{}}}"#;
    let Plan::Create(sent, Kind::Container) = judged(
        "POST",
        "/v1.43/containers/create?name=act-CI-test-1",
        body,
        &Made::default(),
    )
    .unwrap() else {
        panic!()
    };
    let sent = String::from_utf8(sent).unwrap();
    assert!(sent.contains(r#""HostIp":"127.0.0.1""#), "{sent}");
    assert!(
        !sent.contains("hostconfig") && !sent.contains("Privileged") && !sent.contains("Devices"),
        "{sent}"
    );
}

#[test]
fn only_this_runs_things() {
    let mut made = Made::default();
    for (method, target) in [
        ("GET", "/containers/abc/json"),
        ("DELETE", "/containers/abc"),
        ("GET", "/containers/abc/archive?path=/"),
        ("POST", "/containers/abc/start"),
        ("GET", "/exec/abc/json"),
        ("DELETE", "/volumes/mine"),
        ("DELETE", "/networks/mine"),
        ("DELETE", "/images/node:22"),
        ("POST", "/images/load"),
        ("POST", "/images/create?fromSrc=-"),
        ("POST", "/containers/prune"),
        ("GET", "/secrets"),
        ("GET", "/libpod/containers/json"),
        ("POST", "/commit?container=abc"),
        ("POST", "/build?t=act-a&networkmode=host"),
        ("POST", "/build?t=act-a&volume=/home:/h"),
        ("POST", "/build?t=act-a&dockerfile=/etc/passwd"),
        ("POST", "/build?t=myimage"),
        (
            "POST",
            "/build?t=act-a&dockerfile=%5B%22%2Fetc%2Fpasswd%22%5D",
        ),
    ] {
        assert!(
            judged(method, target, "", &made).is_err(),
            "{method} {target}"
        );
    }
    made.containers.insert("abc".into());
    assert_eq!(
        judged("GET", "/v1.41/containers/abc/json", "", &made),
        Ok(Plan::Pass)
    );
    assert!(
        judged(
            "POST",
            "/containers/abc/exec",
            r#"{"Privileged":true,"Cmd":["sh"]}"#,
            &made
        )
        .is_err()
    );
    assert!(
        judged(
            "POST",
            "/containers/abc/exec",
            r#"{"Cmd":["sh"],"Env":["SECRET"]}"#,
            &made
        )
        .is_err()
    );
    assert!(matches!(
        judged(
            "POST",
            "/containers/abc/exec",
            r#"{"Cmd":["sh"],"AttachStdout":true}"#,
            &made
        ),
        Ok(Plan::Create(_, Kind::Exec))
    ));
    assert_eq!(
        judged(
            "POST",
            "/build?t=act-a:latest&rm=1&networkmode=&shmsize=0&labels=null&version=1",
            "",
            &made
        ),
        Ok(Plan::Pass)
    );
    let listed = br#"[{"Id":"1","Names":["/my-database"]},{"Id":"2","Names":["/act-CI-1"]}]"#;
    let shown = String::from_utf8(kept(Kind::Container, listed, &mut made).unwrap()).unwrap();
    assert!(!shown.contains("my-database") && shown.contains("act-CI-1"));
    assert_eq!(
        judged("DELETE", "/containers/2?force=1", "", &made),
        Ok(Plan::Pass)
    );
}

#[test]
fn a_request_two_readers_could_read_two_ways_is_refused() {
    for bad in [
        "GET /containers/%2e%2e HTTP/1.1\r\n\r\n",
        "GET /a/../b HTTP/1.1\r\n\r\n",
        "GET //a HTTP/1.1\r\n\r\n",
        "GET http://x/_ping HTTP/1.1\r\n\r\n",
        "POST /build HTTP/1.1\r\nContent-Length: 1\r\nTransfer-Encoding: chunked\r\n\r\n",
        "POST /build HTTP/1.1\r\nContent-Length: 1\r\nContent-Length: 1\r\n\r\n",
        "POST /build HTTP/1.1\r\nTransfer-Encoding: gzip, chunked\r\n\r\n",
        "PATCH /_ping HTTP/1.1\r\n\r\n",
        "GET /_ping HTTP/1.0\r\n\r\n",
    ] {
        assert_eq!(head(bad.as_bytes()), None, "{bad:?}");
    }
    let mut out = Vec::new();
    chunks(
        &mut &b"3;x=1\r\nabc\r\n0\r\nT: 1\r\n\r\nrest"[..],
        &mut |p| {
            out.extend_from_slice(p);
            Ok(())
        },
    )
    .unwrap();
    assert_eq!(out, b"abc");
    assert!(chunks(&mut &b"zz\r\n"[..], &mut |_| Ok(())).is_err());
}

/// Through the socket: a stand-in engine sees the request written again, and the client gets the answer with the id remembered
#[test]
fn end_to_end_against_a_stand_in_engine() {
    let folder = std::env::temp_dir().join(format!("dev-ci-filter-{}", std::process::id()));
    std::fs::create_dir_all(&folder).unwrap();
    let engine = UnixListener::bind(folder.join("engine.sock")).unwrap();
    let front = UnixListener::bind(folder.join("api.sock")).unwrap();
    let filter = Filter::new(folder.join("engine.sock"));
    let serving = filter.clone();
    thread::spawn(move || serving.listen(front));
    let stand_in = thread::spawn(move || {
        let mut seen = Vec::new();
        for reply in [
            "HTTP/1.1 201 Created\r\nContent-Type: application/json\r\nTransfer-Encoding: chunked\r\n\r\nd\r\n{\"Id\":\"c123\"}\r\n0\r\n\r\n",
            "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: keep-alive\r\n\r\nOK",
        ] {
            let (mut stream, _) = engine.accept().unwrap();
            let mut got = [0u8; 4096];
            let mut text = String::new();
            while !text.contains("\r\n\r\n") || (text.starts_with("POST") && !text.ends_with('}')) {
                let n = stream.read(&mut got).unwrap();
                if n == 0 {
                    break;
                }
                text.push_str(&String::from_utf8_lossy(&got[..n]));
            }
            seen.push(text);
            stream.write_all(reply.as_bytes()).unwrap();
        }
        seen
    });
    let ask = |raw: &str| {
        let mut client = UnixStream::connect(folder.join("api.sock")).unwrap();
        client.write_all(raw.as_bytes()).unwrap();
        let mut back = String::new();
        client.read_to_string(&mut back).unwrap();
        back
    };
    let body = r#"{"Image":"node","Extra":null}"#;
    let back = ask(&format!(
        "POST /v1.43/containers/create HTTP/1.1\r\nHost: x\r\nX-Evil: 1\r\nContent-Length: {}\r\n\r\n{body}",
        body.len()
    ));
    assert!(
        back.starts_with("HTTP/1.1 201")
            && back.contains("Content-Length: 13")
            && back.ends_with("{\"Id\":\"c123\"}"),
        "{back}"
    );
    let back = ask("GET /containers/c123/json HTTP/1.1\r\nHost: x\r\n\r\n");
    assert!(
        back.contains("Connection: close") && !back.contains("keep-alive") && back.ends_with("OK"),
        "{back}"
    );
    let seen = stand_in.join().unwrap();
    assert!(
        !seen[0].contains("X-Evil")
            && !seen[0].contains("Extra")
            && seen[0].contains("Connection: close"),
        "{}",
        seen[0]
    );
    assert!(
        seen[1].starts_with("GET /containers/c123/json HTTP/1.1"),
        "{}",
        seen[1]
    );
    // Refused without the engine being asked
    assert!(
        ask("GET /containers/other/json HTTP/1.1\r\nHost: x\r\n\r\n").starts_with("HTTP/1.1 403")
    );
    std::fs::remove_dir_all(folder).unwrap();
}

/// At the end of a run with a secret, what the run made is removed, so that nothing a job was given stays in the engine's files;
/// a container the run only saw in a list is another's and stays
#[test]
fn what_the_run_made_is_removed_and_nothing_else() {
    let folder = std::env::temp_dir().join(format!("dev-ci-sweep-{}", std::process::id()));
    std::fs::create_dir_all(&folder).unwrap();
    let engine = UnixListener::bind(folder.join("engine.sock")).unwrap();
    let front = UnixListener::bind(folder.join("api.sock")).unwrap();
    let filter = Filter::new(folder.join("engine.sock"));
    let serving = filter.clone();
    thread::spawn(move || serving.listen(front));
    let listed = r#"[{"Id":"other","Names":["/act-from-an-earlier-run"]}]"#;
    let replies = [
        "HTTP/1.1 201 Created\r\nContent-Length: 13\r\n\r\n{\"Id\":\"c123\"}".to_string(),
        format!(
            "HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{listed}",
            listed.len()
        ),
        "HTTP/1.1 204 No Content\r\n\r\n".to_string(),
        "HTTP/1.1 500 Internal Server Error\r\n\r\n".to_string(),
    ];
    let stand_in = thread::spawn(move || {
        replies
            .iter()
            .map(|reply| {
                let (mut stream, _) = engine.accept().unwrap();
                let mut got = [0u8; 4096];
                let mut text = String::new();
                while !text.contains("\r\n\r\n")
                    || (text.starts_with("POST") && !text.ends_with('}'))
                {
                    let n = stream.read(&mut got).unwrap();
                    if n == 0 {
                        break;
                    }
                    text.push_str(&String::from_utf8_lossy(&got[..n]));
                }
                stream.write_all(reply.as_bytes()).unwrap();
                text
            })
            .collect::<Vec<_>>()
    });
    let ask = |raw: String| {
        let mut client = UnixStream::connect(folder.join("api.sock")).unwrap();
        client.write_all(raw.as_bytes()).unwrap();
        let mut back = String::new();
        client.read_to_string(&mut back).unwrap();
        back
    };
    let body = r#"{"Image":"node","Env":["TOKEN=x"]}"#;
    ask(format!(
        "POST /containers/create HTTP/1.1\r\nHost: x\r\nContent-Length: {}\r\n\r\n{body}",
        body.len()
    ));
    assert!(
        ask("GET /containers/json?all=1 HTTP/1.1\r\nHost: x\r\n\r\n".into())
            .contains("earlier-run")
    );
    assert!(filter.sweep());
    // An engine that does not remove it is said, not passed over
    assert!(!filter.sweep());
    let seen = stand_in.join().unwrap();
    for removal in &seen[2..] {
        assert!(
            removal.starts_with("DELETE /containers/c123?force=1&v=1 HTTP/1.1"),
            "{removal}"
        );
    }
    std::fs::remove_dir_all(folder).unwrap();
}
