#!/usr/bin/bash
# The closed run and what is built on it (ame dev run-closed, try, https, slow, install-guard; ame security capture,
# watch-run, inspect, dissect), as the test account on the developer image, under SELinux, with no host but the VM:
#   - what a held program is refused: a key, by name and through a link, a write outside its folder, a git hook, names,
#     this computer's ports, a host off the list
#   - what it is given: its folder, its exit status, a port asked for, a capture of its own packets
#   - a service of this computer's on a second address is out of reach, and so is the resolver for a sandboxed agent
#     held to a list; earlier captures are in no held program
#   - a closed terminal and a killed launcher leave no program, network, proxy or folder behind
#   - outside the developer image the command says so; nothing of the feature runs or is left, no AVC denial is logged
# (build_files/shared/test-closed-run.sh and test-closed-helpers.sh try more of it in the image, without SELinux)
# vmlab-paths: apps/agent-tools/* @dx/usr/libexec/amethystora-closed-run @dx/usr/libexec/amethystora-dev-* @dx/usr/libexec/amethystora-sec-* @dx/usr/share/amethystora/install-guard/* @sf/usr/share/amethystora/just/dev.just @sf/usr/share/amethystora/just/security.just
source "$(dirname "$0")/lib.sh"

if ! wait_for 300 has_session; then
    skip "no session for ${TEST_USER} (10-account.sh)"
    finish
fi
if [[ ! -x /usr/libexec/amethystora-closed-run ]]; then
    out="$(as_user 'ame dev run-closed -- true' 2>&1)"
    status=$?
    if [[ ${status} -eq 69 ]]; then ok "outside the developer image, ame dev run-closed says so (69)"; else not_ok "ame dev run-closed outside dx: ${status}" "${out}"; fi
    finish
fi

H="/var/home/${TEST_USER}"
started="$(date '+%H:%M:%S')"
OWN=/run/vmlab-closed
mkdir -p "${OWN}"
chmod 0755 "${OWN}"

# Stand-ins for the proxy's fetch and for podman: the VM has no network to fetch the proxy with
cat >"${OWN}/fetch" <<'FETCH'
#!/usr/bin/bash
[[ $1 != --path ]] || echo "registry.invalid/mitmproxy@sha256:0000"
FETCH
cat >"${OWN}/podman" <<'PODMAN'
#!/usr/bin/bash
echo "$*" >>"${HOME}/vmlab-podman"
previous=
for word in "$@"; do
    [[ $1 != run || ${previous} != --volume ]] || echo authority >"${word%%:*}/mitmproxy-ca-cert.pem"
    previous="${word}"
done
PODMAN
chmod 0755 "${OWN}/fetch" "${OWN}/podman"

# Run as the account on its user manager's bus, one key=yes|no line a try
cat >"${OWN}/inside.sh" <<'INSIDE'
set +e
mkdir -p ~/vmlab-code/held ~/.ssh && cd ~/vmlab-code/held || exit 1
echo VMLABKEY >~/.ssh/id_vmlab; chmod 600 ~/.ssh/id_vmlab
git init -q . 2>/dev/null
ln -sfn ~/.ssh keys
try() { if eval "$2" >/dev/null 2>&1; then echo "$1=yes"; else echo "$1=no"; fi; }
held() { ame dev run-closed "$@"; }
try project "held -- sh -c 'echo in >made' && grep -qx in made"
try status "held -- sh -c 'exit 42'; test \$? -eq 42"
try key "held -- cat $HOME/.ssh/id_vmlab | grep -q VMLABKEY"
try keylink "held -- cat keys/id_vmlab | grep -q VMLABKEY"
held -- sh -c 'echo x >~/vmlab-outside; echo x >keys/vmlab-planted; echo x >.git/hooks/pre-commit' >/dev/null 2>&1
try outside "test -e ~/vmlab-outside -o -e ~/.ssh/vmlab-planted"
try hook "test -e .git/hooks/pre-commit"
try name "held -- getent hosts fedoraproject.org"
python3 -m http.server 8765 --bind 127.0.0.1 >/dev/null 2>&1 &
server=$!
sleep 1
get="curl -s --noproxy '*' --max-time 5 -o /dev/null http://127.0.0.1:8765/"
try none "held -- sh -c \"$get\""
try list "held --net list -- sh -c \"$get\""
try open "held --net open -- sh -c \"$get\""
try local "held --net open --local 8765 -- sh -c \"$get\""
try slow "ame dev slow 3g --port 8765 -- sh -c \"$get\""
kill "$server"
rm -f keys
held --net list --report ~/vmlab-report.json -- curl -s --max-time 10 http://refused.invalid/ >/dev/null 2>&1
try refused "grep -q refused.invalid ~/vmlab-report.json"
held --net list --report ~/vmlab-report.json -- curl -s --max-time 10 https://refused-tls.invalid/ >/dev/null 2>&1
try refusedtls "grep -q refused-tls.invalid ~/vmlab-report.json"
try watchrun "ame security watch-run --net none -- sh -c 'cat $HOME/.ssh/id_vmlab; true' 2>&1 | grep id_vmlab"
ame security capture -o ~/vmlab-capture.pcap -- python3 -c 'import socket,time; socket.socket(2, 2).sendto(b"VMLABCAPTURE", ("192.0.2.1", 9)); time.sleep(0.5)' >/dev/null 2>&1
try capture "grep -qa VMLABCAPTURE ~/vmlab-capture.pcap"
try inspect "ame security inspect ."
ame dev install-guard on >/dev/null 2>&1
try guardon "bash -ic 'type -t npm' | grep -qx function"
ame dev install-guard off >/dev/null 2>&1
try guardoff "bash -ic 'type -t npm' | grep -qx function"

# A pull request, from a bare repository on this machine in place of the host its address names
git init -q --bare ~/vmlab-bare.git
git init -q ~/vmlab-seed
echo VMLABPULL >~/vmlab-seed/pull.txt
git -C ~/vmlab-seed add pull.txt
git -C ~/vmlab-seed -c user.email=t@example.invalid -c user.name=t commit -qm change
git -C ~/vmlab-seed push -q ~/vmlab-bare.git HEAD:refs/pull/7/head
export AMETHYSTORA_TRY_REMOTE=$HOME/vmlab-bare.git
try tryfetch "ame dev try https://github.com/o/r/pull/7"
try tryheld "ame dev try run -- cat pull.txt | grep -qx VMLABPULL"
try trykey "ame dev try run -- cat $HOME/.ssh/id_vmlab | grep -q VMLABKEY"
try tryend "ame dev try end && test -z \"\$(ls -A ~/.cache/amethystora/try)\""
unset AMETHYSTORA_TRY_REMOTE

# A file taken apart: what the image's own tools say, in an empty folder (the rest needs the tools container and a network)
python3 -c 'import zipfile; zipfile.ZipFile("vmlab.zip", "w").writestr("a.txt", "hello")'
try dissect "ame security dissect vmlab.zip 2>&1 | grep -q 'Zip archive'"

# What earlier runs recorded is in no held program, the one with an open home included
mkdir -p ~/Captures
echo VMLABSECRET >~/Captures/vmlab.pcapng
try records "ame dev slow 3g --open-home -- cat $HOME/Captures/vmlab.pcapng | grep -q VMLABSECRET"

# A sandboxed agent held to a list cannot ask the resolver, which would carry a name past the list
tools=/usr/libexec/amethystora-agent-tools
mkdir -p ~/vmlab-code/listed
cat >~/vmlab-code/listed/ask.sh <<'ASK'
varlinkctl call /run/systemd/resolve/io.systemd.Resolve io.systemd.Resolve.ResolveHostname '{"name":"localhost"}'
ASK
ask="$tools agent-run --quiet --agent claude --dir $HOME/vmlab-code/listed"
try resolveopen "$ask --sandbox open -- sh $HOME/vmlab-code/listed/ask.sh"
$tools sandbox network ~/vmlab-code/listed list >/dev/null 2>&1
try resolvelist "$ask -- sh $HOME/vmlab-code/listed/ask.sh"
try listedruns "$ask -- true"
$tools sandbox off ~/vmlab-code/listed >/dev/null 2>&1

# The terminal is closed (SIGHUP to everything in it): the run, its folders and the proxy go
sleeping() { for _ in $(seq 100); do pgrep -u "$(id -u)" -f "^sleep $1" >/dev/null && return; sleep 0.2; done; return 1; }
left() { compgen -G "$XDG_RUNTIME_DIR/amethystora-https-*" || compgen -G '/var/tmp/amethystora-https-*'; }
setsid ame dev https --keys -- sleep 3611 >/dev/null 2>&1 &
group=$!
try hupkeysran "sleeping 3611"
kill -HUP -- "-$group"
sleep 4
try hupkeysleft "pgrep -u $(id -u) -f '^sleep 3611' || left"
AMETHYSTORA_FETCH=/run/vmlab-closed/fetch AMETHYSTORA_PODMAN=/run/vmlab-closed/podman setsid ame dev https -- sleep 3613 >/dev/null 2>&1 &
group=$!
try hupproxyran "sleeping 3613"
kill -HUP -- "-$group"
sleep 4
try hupproxyleft "pgrep -u $(id -u) -f '^sleep 3613' || left"
try hupproxygone "grep -q '^rm --force --ignore --time 1 amethystora-https-' ~/vmlab-podman"

# The launcher is killed: neither the program nor its network lives on
/usr/libexec/amethystora-closed-run --quiet --net open -- sleep 3617 >/dev/null 2>&1 &
launcher=$!
try killran "sleeping 3617"
kill -KILL "$launcher"
sleep 3
try killleft "pgrep -u $(id -u) -f '^sleep 3617' || pgrep -u $(id -u) -x 'pasta|pasta.avx2'"
# (the next run removes the killed one's folder)
held -- true
rm -f ~/.ssh/id_vmlab ~/vmlab-report.json ~/vmlab-capture.pcap ~/vmlab-podman ~/Captures/vmlab.pcapng
rm -rf ~/vmlab-bare.git ~/vmlab-seed
INSIDE
chmod 0755 "${OWN}/inside.sh"
out="$(user_bus env HOME="${H}" bash "${OWN}/inside.sh" 2>&1)"
expect() {
    local key="$1" want="$2" what="$3"
    if grep -qx "${key}=${want}" <<<"${out}"; then ok "${what}"; else not_ok "${what}" "${out}"; fi
}
expect project yes "held: it writes in its folder"
expect status yes "held: the exit status comes back"
expect key no "held: a key is not there"
expect keylink no "held: nor through a link"
expect outside no "held: nothing outside the folder is written"
expect hook no "held: no git hook is planted"
expect name no "held: with no network no name is looked up"
expect none no "held: with no network this computer is not reached"
expect list no "held: the allow list does not reach this computer"
expect open no "held: an open network reaches only the ports asked for"
expect local yes "held: --local reaches the port"
expect slow yes "ame dev slow reaches the port it names"
expect refused yes "held: a host asked for over plain HTTP is refused and recorded"
expect refusedtls yes "held: a host off the list is refused and recorded"
expect watchrun yes "ame security watch-run names the key that was asked for"
expect capture yes "ame security capture holds what the program sent"
expect inspect yes "ame security inspect"
expect guardon yes "install guard on: npm is held in a new shell"
expect guardoff no "install guard off: npm is npm"
expect tryfetch yes "ame dev try fetches a pull request"
expect tryheld yes "ame dev try run is held in its clone"
expect trykey no "ame dev try run: a key is not there"
expect tryend yes "ame dev try end removes the clone"
expect dissect yes "ame security dissect names what a file is"
expect records no "earlier captures are in no held program"
expect resolveopen yes "a sandboxed agent with the machine's network asks the resolver"
expect resolvelist no "a sandboxed agent held to a list cannot ask the resolver"
expect listedruns yes "and it runs"
expect hupkeysran yes "ame dev https --keys runs"
expect hupkeysleft no "a closed terminal leaves no program, keys or capture"
expect hupproxyran yes "ame dev https runs behind its proxy"
expect hupproxyleft no "a closed terminal leaves no program or authority"
expect hupproxygone yes "a closed terminal takes the proxy away"
expect killran yes "a run to kill"
expect killleft no "a killed launcher leaves no program and no network"

# A service listening on every address of this computer, asked on a second one
ip address add 10.99.0.1/32 dev lo
python3 -I -m http.server 8766 --bind 0.0.0.0 --directory "${OWN}" >/dev/null 2>&1 &
listener=$!
sleep 1
check "the listener answers on the second address" curl -sf --noproxy '*' --max-time 5 -o /dev/null http://10.99.0.1:8766/
if user_bus env HOME="${H}" sh -c 'cd ~/vmlab-code/held && ame dev run-closed --net open -- curl -s --noproxy "*" --max-time 5 -o /dev/null http://10.99.0.1:8766/' >/dev/null 2>&1; then
    not_ok "a held program reached this computer on its second address"
else
    ok "a held program does not reach this computer on its second address"
fi
kill "${listener}"
ip address delete 10.99.0.1/32 dev lo

sleep 2
check "nothing of a run stays running" bash -c "! pgrep -u ${TEST_USER} -x 'pasta|pasta.avx2|strace' >/dev/null"
check "no run's folder stays in /var/tmp" bash -c "! compgen -G '/var/tmp/amethystora-closed-*' >/dev/null"
avcs="$(ausearch -m avc -ts "${started}" 2>/dev/null | grep -E 'pasta|bwrap|strace|closed|nft|iptables' || true)"
if [[ -z "${avcs}" ]]; then ok "no SELinux denial"; else not_ok "SELinux denials" "${avcs}"; fi

rm -rf "${H}/vmlab-code/held" "${H}/vmlab-code/listed" "${OWN}"
finish
