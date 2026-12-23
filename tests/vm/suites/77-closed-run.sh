#!/usr/bin/bash
# The closed run and what is built on it (ame dev run-closed, slow, install-guard; ame security capture, watch-run,
# inspect), as the test account on the developer image, under SELinux, with no host but the VM:
#   - what a held program is refused: a key, by name and through a link, a write outside its folder, a git hook, names,
#     this computer's ports, a host off the list
#   - what it is given: its folder, its exit status, a port asked for, a capture of its own packets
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
rm -f ~/.ssh/id_vmlab ~/vmlab-report.json ~/vmlab-capture.pcap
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

sleep 2
check "nothing of a run stays running" bash -c "! pgrep -u ${TEST_USER} -x 'pasta|pasta.avx2|strace' >/dev/null"
check "no run's folder stays in /var/tmp" bash -c "! compgen -G '/var/tmp/amethystora-closed-*' >/dev/null"
avcs="$(ausearch -m avc -ts "${started}" 2>/dev/null | grep -E 'pasta|bwrap|strace|closed' || true)"
if [[ -z "${avcs}" ]]; then ok "no SELinux denial"; else not_ok "SELinux denials" "${avcs}"; fi

rm -rf "${H}/vmlab-code/held" "${OWN}"
finish
