#!/usr/bin/env bash
# The security lab's decisions, with a stand-in podman: what a scope may name, the rules a room gets, that a room which
# cannot hold them is torn down, and what the lab refuses. The room itself is proved against rootless podman by
# tests/vm/suites/security-lab-room.sh, which the VM suite runs.
#
#   test-sec-lab.sh [HELPER [SHARE [BACKUP]]]
set -euo pipefail

LAB="$(realpath "${1:-/usr/libexec/amethystora-lab}")"
SHARE="$(realpath "${2:-/usr/share/amethystora/pkg/templates}")"
BACKUP="$(realpath "${3:-/usr/libexec/amethystora-backup}")"
WORK="$(mktemp -d)"
trap 'rm -rf -- "${WORK}"' EXIT
export HOME="${WORK}/home" XDG_STATE_HOME="${WORK}/home/state" PODMAN_LOG="${WORK}/podman.log" PODMAN_STATE="${WORK}/podman.json"
export AMETHYSTORA_LAB_PODMAN="${WORK}/podman" AMETHYSTORA_LAB_SHARE="${SHARE}" AMETHYSTORA_LAB_ROOT_OK=1
export AMETHYSTORA_LIBEXEC="${WORK}/libexec" AMETHYSTORA_SECURITY_TEXT="${WORK}/no-such"
mkdir -p "${HOME}" "${AMETHYSTORA_LIBEXEC}"

# A podman that keeps which containers are there, and writes every call down
cat >"${WORK}/podman" <<'EOF'
#!/usr/bin/env python3
import json, os, sys
argv = sys.argv[1:]
with open(os.environ["PODMAN_LOG"], "a") as log:
    log.write(json.dumps(argv) + "\n")
path = os.environ["PODMAN_STATE"]
state = json.load(open(path)) if os.path.exists(path) else {}
def save():
    json.dump(state, open(path, "w"))
if argv[:2] == ["container", "inspect"]:
    c = state.get(argv[2])
    if c is None:
        sys.exit(1)
    print(json.dumps([{"Id": "id-" + argv[2], "Config": {"Labels": c["labels"]}, "State": {"Running": True, "Pid": 4242},
                       "NetworkSettings": {"SandboxKey": "/run/netns/" + argv[2]}}]))
elif argv[0] == "run":
    name = argv[argv.index("--name") + 1]
    label = argv[argv.index("--label") + 1].split("=", 1)
    state[name] = {"labels": {label[0]: label[1]}}
    save()
elif argv[0] == "rm":
    state.pop(argv[-1], None)
    save()
elif argv[:2] == ["network", "inspect"]:
    print(json.dumps([{"internal": os.environ.get("STAND_IN_INTERNAL", "true") == "true"}]))
elif argv[0] == "unshare":
    command = argv[argv.index("--") + 1:] if "nsenter" in argv else argv[1:]
    if command[:3] == ["nft", "-f", "-"]:
        open(os.environ["PODMAN_LOG"] + ".rules", "w").write(sys.stdin.read())
        sys.exit(int(os.environ.get("STAND_IN_NFT", "0")))
    if command[:2] == ["nft", "-j"]:
        policy = os.environ.get("STAND_IN_POLICY", "drop")
        print(json.dumps({"nftables": [{"chain": {"name": n, "policy": policy}} for n in ("input", "output", "forward")]}))
    if command[:1] == ["ip"] and "route" in command and "show" in command:
        uplink = [] if os.path.exists(os.environ["PODMAN_LOG"] + ".no-uplink") else [{"dst": "default", "dev": "eth0"}]
        print(json.dumps([{"dst": "198.18.255.252/30", "dev": "ame-room"}, *uplink]))
elif argv[0] == "exec":
    pass
EOF
chmod +x "${WORK}/podman"

failures=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; failures=$((failures + 1)); }
refused() { # refused NAME command...
    local name="$1"
    shift
    if "$@" >"${WORK}/out" 2>&1; then bad "${name}: done, and it should not be"; else ok "${name}"; fi
}
export AMETHYSTORA_LAB_IMAGE=localhost/stand-in
today="$(date +%F)"
printf '192.0.2.10\n198.51.100.0/24  # the second\n2001:db8::/64\n' >"${WORK}/targets"

new_room() { "${LAB}" room new "$1" --client "Client" --from "${today}" --until "${today}" --targets "$2"; }

for wide in 0.0.0.0/0 10.0.0.0/8 2001:db8::/32 127.0.0.1 169.254.1.2 224.0.0.1 ::1 fe80::1 ::ffff:10.0.0.1 198.18.255.253 \
    '-oProxy' 'a b' '10.0.0.1%eth0' 10.1.2.3/24 123 'x;id' '$(id)'; do
    printf '%s\n' "${wide}" >"${WORK}/one"
    refused "a scope of '${wide}' is refused" new_room wide "${WORK}/one"
done
head -c 70000 /dev/zero | tr '\0' a >"${WORK}/large"
refused "a targets file that is too large is refused" new_room large "${WORK}/large"
: >"${WORK}/empty"
refused "an empty scope is refused" new_room empty "${WORK}/empty"
printf '10.0.0.\xc3\xa9\n' >"${WORK}/latin"
refused "a targets file that is not plain text is refused" new_room latin "${WORK}/latin"
refused "an end before the start is refused" "${LAB}" room new late --client C --from "${today}" --until 2000-01-01 --targets "${WORK}/targets"
refused "a date of another shape is refused" "${LAB}" room new late --client C --from 1/2/2026 --until "${today}" --targets "${WORK}/targets"
refused "a room without a client is refused" "${LAB}" room new late --from "${today}" --until "${today}" --targets "${WORK}/targets"
for name in ../x -x 'a b' X "$(printf 'a%.0s' {1..40})"; do
    refused "the name '${name}' is refused" new_room "${name}" "${WORK}/targets"
done

new_room acme "${WORK}/targets" >/dev/null
record="${XDG_STATE_HOME}/amethystora/lab/rooms/acme.json"
[[ -f "${record}" && "$(stat -c %a "${record}")" == 600 ]] && ok "the scope is kept in the lab's record, private" || bad "the lab's record"
[[ -f "${HOME}/Engagements/acme/scope.md" && -f "${HOME}/Engagements/acme/.amethystora-no-backup" ]] &&
    ok "the engagement folder has the scope and is left out of backups" || bad "the engagement folder"
refused "a room of the same name is refused" new_room acme "${WORK}/targets"

refused "a room is not opened without a yes" "${LAB}" room open acme
"${LAB}" room open acme --yes >/dev/null && ok "a room opens" || bad "a room opens"
rules="${PODMAN_LOG}.rules"
python3 - "${rules}" <<'EOF' && ok "the rules drop by default, check the dates first and hold the scope" || bad "the rules"
import sys, re
text = open(sys.argv[1]).read()
forward = text.split("chain forward")[1].split("chain nat")[0]
assert text.count("policy drop") == 3
assert "policy accept" not in forward
lines = [l.strip() for l in forward.splitlines() if l.strip().endswith(("drop", "accept")) and "policy" not in l]
assert re.fullmatch(r"meta time < \d+ drop", lines[0]) and re.fullmatch(r"meta time >= \d+ drop", lines[1]), lines
assert lines[2] == "ct state invalid drop"
assert "elements = { 192.0.2.10/32, 198.51.100.0/24 }" in text and "elements = { 2001:db8::/64 }" in text
for l in lines[3:]:
    assert "@scope" in l or "ct state related" in l, l
EOF
python3 - "${PODMAN_LOG}" <<'EOF' && ok "the tools container has no network, no new privileges and only /room" || bad "the tools container"
import json, sys
runs = [json.loads(l) for l in open(sys.argv[1])]
runs = [r for r in runs if r[0] == "run" and "amethystora.lab=room" in r]
r = runs[-1]
assert "--network=none" in r and "--cap-drop=all" in r and "--security-opt=no-new-privileges" in r
assert not any(a.startswith("--cap-add=net_admin") or a.startswith("--cap-add=sys_admin") or a == "--privileged" for a in r)
assert [r[i + 1] for i, a in enumerate(r) if a == "--volume"] and all("/work:/room:Z" in r[i + 1] for i, a in enumerate(r) if a == "--volume")
EOF

# Entering looks at the way out as well as the rules: a gate whose pasta was stopped reaches nothing, so the room is opened again
: >"${PODMAN_LOG}"
"${LAB}" room enter acme --yes -- true >/dev/null
grep -q '^\["run"' "${PODMAN_LOG}" && bad "a room that is whole is entered as it is" || ok "a room that is whole is entered as it is"
touch "${PODMAN_LOG}.no-uplink"
"${LAB}" room enter acme --yes -- true >/dev/null
[[ "$(grep -c '^\["run"' "${PODMAN_LOG}")" == 2 ]] && ok "one whose way out is gone is opened again" || bad "one whose way out is gone is opened again"
rm "${PODMAN_LOG}.no-uplink"
# With the account's systemd there, each container starts in a scope of its own
mkdir -p "${WORK}/bin" "${WORK}/run/systemd"
touch "${WORK}/run/systemd/private"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>"%s"\nwhile [ "$1" != -- ]; do shift; done; shift; exec "$@"\n' "${WORK}/scopes" >"${WORK}/bin/systemd-run"
chmod +x "${WORK}/bin/systemd-run"
PATH="${WORK}/bin:${PATH}" XDG_RUNTIME_DIR="${WORK}/run" "${LAB}" room open acme --yes >/dev/null
[[ "$(grep -c '^--user --scope .* run --detach ' "${WORK}/scopes")" == 2 ]] && ok "the gate and the room outlive what opened them" ||
    bad "the gate and the room outlive what opened them"

: >"${PODMAN_LOG}"
STAND_IN_NFT=1 refused "a room whose rules do not load is not opened" "${LAB}" room open acme --yes
[[ "$(cat "${PODMAN_STATE}")" == "{}" ]] && ok "and both containers are removed" || bad "and both containers are removed"
grep -q '"link", "add"' "${PODMAN_LOG}" && bad "the cable is not laid before the rules" || ok "the cable is not laid before the rules"
STAND_IN_POLICY=accept refused "a room whose rules do not drop is not opened" "${LAB}" room open acme --yes
[[ "$(cat "${PODMAN_STATE}")" == "{}" ]] && ok "and it is torn down" || bad "and it is torn down"

python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); d["until_time"]=1; json.dump(d,open(sys.argv[1],"w"))' "${record}"
refused "a room past its end does not open" "${LAB}" room open acme --yes
printf '{"version": 1, "targ' >"${record}"
refused "a half-written record opens nothing" "${LAB}" room open acme --yes
"${LAB}" room remove acme >/dev/null && [[ -f "${HOME}/Engagements/acme/scope.md" ]] &&
    ok "removing a room keeps its folder" || bad "removing a room keeps its folder"

printf 'localhost\n' >"${WORK}/one"
new_room loop "${WORK}/one" >/dev/null
refused "a name that means this computer does not open a room" "${LAB}" room open loop --yes

# WireGuard: what runs a command is left behind, and the tunnel carries the scope only
python3 -I - "${LAB}" <<'EOF' && ok "a VPN file gives its keys and nothing that runs, and carries only the scope" || bad "the VPN file"
import importlib.machinery, importlib.util, ipaddress, sys, tempfile
loader = importlib.machinery.SourceFileLoader("lab", sys.argv[1])
lab = importlib.util.module_from_spec(importlib.util.spec_from_loader("lab", loader))
loader.exec_module(lab)
key = "A" * 43 + "="
with tempfile.NamedTemporaryFile("w", suffix=".conf") as f:
    f.write(f"[Interface]\nPrivateKey = {key}\nAddress = 10.7.0.2/32\nPostUp = touch /tmp/pwned\nTable = off\n"
            f"[Peer]\nPublicKey = {key}\nAllowedIPs = 0.0.0.0/0\nEndpoint = 203.0.113.5:51820\n")
    f.flush()
    vpn = lab.vpn_config(f.name)
# A literal endpoint is held to what a target's address is, and says why (audit 2026-12-26, F-3); a scope reaches no rule
def endpoint(host, address="10.7.0.2/32"):
    with tempfile.NamedTemporaryFile("w", suffix=".conf") as f:
        f.write(f"[Interface]\nPrivateKey = {key}\nAddress = {address}\n[Peer]\nPublicKey = {key}\nEndpoint = {host}:51820\n")
        f.flush()
        try:
            return lab.vpn_config(f.name)["host"]
        except lab.Refused as refused:
            assert str(refused)
            return None
for bad in ("[fe80::1%eth0]", "[2001:db8::1%x accept]", "127.0.0.1", "169.254.169.254", "[::1]", "[::ffff:127.0.0.1]", "198.18.255.253", "203.0.113.0/24"):
    assert endpoint(bad) is None, bad
assert endpoint("203.0.113.5", "fd00::2%x/64") is None
assert [endpoint(good) for good in ("203.0.113.5", "10.1.2.3", "[2001:db8::1]", "vpn.example.org")] == ["203.0.113.5", "10.1.2.3", "2001:db8::1", "vpn.example.org"]
nets = {4: [ipaddress.ip_network("192.0.2.0/24")], 6: []}
text = lab.wireguard_file(vpn, ipaddress.ip_address("203.0.113.5"), nets)
assert "PostUp" not in text and "0.0.0.0/0" not in text and "AllowedIPs = 192.0.2.0/24" in text
table = lab.rules(nets, 1, 2, (ipaddress.ip_address("203.0.113.5"), 51820))
forward = table.split("chain forward")[1].split("chain nat")[0]
assert 'oifname "ame-wg" ip daddr @scope4 accept' in forward and 'oifname != "ame-room" ip daddr' not in forward
assert "udp dport 51820 accept" in table
EOF

# A room through a VPN: the keys go to wg on its input, never on a command line, and only the room's traffic is routed to it
key="$(printf 'B%.0s' {1..43})="
printf '[Interface]\nPrivateKey = %s\nAddress = 10.7.0.2/32\n[Peer]\nPublicKey = %s\nEndpoint = 203.0.113.5:51820\n' "${key}" "${key}" >"${WORK}/vpn.conf"
"${LAB}" room new tunnel --client C --from "${today}" --until "${today}" --targets "${WORK}/targets" --vpn "${WORK}/vpn.conf" >/dev/null
: >"${PODMAN_LOG}"
"${LAB}" room open tunnel --yes >/dev/null && ok "a room through a VPN opens" || bad "a room through a VPN opens"
if grep -q "${key}" "${PODMAN_LOG}"; then bad "a key is on a command line"; else ok "no key is on a command line"; fi
grep -q '"rule", "add", "iif", "ame-room", "lookup", "100"' "${PODMAN_LOG}" && grep -q 'oifname "ame-wg" ip daddr @scope4 accept' "${PODMAN_LOG}.rules" &&
    ok "the scope goes by the tunnel only" || bad "the tunnel's routing and rules"
"${LAB}" room remove tunnel >/dev/null

# Boxes
STAND_IN_INTERNAL=false refused "a network of that name which is not internal is not used" "${LAB}" box new web --yes
"${LAB}" box new web >/dev/null && ok "a box is made" || bad "a box is made"
python3 - "${PODMAN_LOG}" <<'EOF' && ok "a box is on the internal network, with its folder and no more" || bad "the box"
import json, sys
r = [json.loads(l) for l in open(sys.argv[1])]
r = [x for x in r if x[0] == "run" and "amethystora.lab=box" in x][-1]
assert "--network=amethystora-lab" in r and "--cap-drop=all" in r and "--cap-add=net_raw" not in r
assert [r[i + 1] for i, a in enumerate(r) if a == "--volume"][0].endswith("/Lab/boxes/web:/box:Z")
EOF
refused "a path that is not a serial port is refused" "${LAB}" box enter web --device /dev/mem
refused "a device link to something else is refused" "${LAB}" box enter web --device /dev/null
refused "a package name that is an option is refused" "${LAB}" box add web --yes=1 -o
refused "a package name with a shell in it is refused" "${LAB}" box add web 'a;reboot'
echo '{"amethystora-lab-box-theirs": {"labels": {}}}' >"${PODMAN_STATE}"
refused "a container the lab did not make is left alone" "${LAB}" box new theirs
grep -q '"amethystora-lab-box-theirs"' "${PODMAN_STATE}" && ok "and it is still there" || bad "and it is still there"
refused "a virtual machine of a file that is not there is refused" "${LAB}" vm /nonexistent.qcow2

# The template pins one image by digest, the fetch manifest the same one, and the core list is package names
python3 -I - "${SHARE}" <<'EOF' && ok "the template and the fetch manifest pin the same image" || bad "the template"
import json, os, re, sys
share = sys.argv[1]
base = json.load(open(os.path.join(share, "kali-linux.json")))["base"]
assert re.fullmatch(r"docker\.io/kalilinux/kali-rolling:latest@sha256:[0-9a-f]{64}", base)
fetch = os.path.join(share, "..", "..", "fetch", "kali-linux.json")
m = json.load(open(fetch))
assert m["kind"] == "container" and m["source"] == "docker.io/kalilinux/kali-rolling" and base.endswith("@" + m["digest"])
assert "KALI LINUX ™ is a trademark of OffSec." in m["title"]
EOF

grep -q -- '--exclude-if-present=.amethystora-no-backup' "${BACKUP}" && ok "a backup leaves the engagement folders out" ||
    bad "a backup would take the engagement folders"

if ((failures)); then
    echo "${failures} failed"
    exit 1
fi
echo "security lab: ok"
