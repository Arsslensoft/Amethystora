#!/usr/bin/bash
# The closed run (/usr/libexec/amethystora-closed-run), tried from inside: a program held there must not read a key,
# write outside its folder, reach a host that was refused, or leave through a link, a git hook or a borrowed git folder.
# It needs namespaces; where a build gives none it says so and stops (tests/vm/suites/77-closed-run.sh runs the commands).
#
#   test-closed-run.sh                 against the image's own helper, from 20-tests.sh and 01-tests-dx.sh
#   CLOSED_TEST_BASE=DIR ...           the stand-in home is made in DIR (not under /tmp, /var/tmp or a hidden folder)
#   AMETHYSTORA_CLOSED_RUN=FILE ...    the helper to try
#
# Nothing here reaches another machine: what listens is this test's own, on this computer's loopback.
set -euo pipefail

RUN="${AMETHYSTORA_CLOSED_RUN:-/usr/libexec/amethystora-closed-run}"
fail() { echo "test-closed-run: $*" >&2; exit 1; }
skip() { echo "::warning::test-closed-run.sh: $*"; exit 0; }

[[ -x "${RUN}" ]] || skip "there is no ${RUN} (the developer image has it)"
"${RUN}" --help >/dev/null 2>&1 || skip "waits for an image whose amethystora-agent-tools has the closed run"
# A /proc of its own too: a container that keeps parts of /proc covered, as an image build does, refuses that one
/usr/bin/bwrap --unshare-user --unshare-pid --unshare-net --ro-bind / / --proc /proc true 2>/dev/null || skip "no namespaces here"

BASE="${CLOSED_TEST_BASE:-/var/lib/amethystora-closed-test}"
[[ -d /var/lib ]] && MADE_VAR_LIB=false || MADE_VAR_LIB=true
mkdir -p "${BASE}"
H="$(mktemp -d -p "${BASE}" home.XXXXXX)"
listeners=()
cleanup() {
    for pid in "${listeners[@]}"; do kill "${pid}" 2>/dev/null || true; done
    chmod -R u+w "${H}" 2>/dev/null || true
    rm -rf "${H}" "${XDG_RUNTIME_DIR:?}/closed-test.$$"
    rmdir "${BASE}" 2>/dev/null || true
    [[ ${MADE_VAR_LIB} == false ]] || rmdir /var/lib 2>/dev/null || true
}
trap cleanup EXIT

# The run's memory folder stays the account's own where there is one (pasta and the status file live there)
export HOME="${H}" XDG_CONFIG_HOME="${H}/.config" XDG_STATE_HOME="${H}/.local/state" XDG_CACHE_HOME="${H}/.cache"
[[ -d "${XDG_RUNTIME_DIR:-}" ]] || { export XDG_RUNTIME_DIR="${H}/run"; mkdir -m 700 "${H}/run"; }
unset AMETHYSTORA_CLOSED_RUN AMETHYSTORA_AGENT_PROFILE AMETHYSTORA_AGENT_PROFILE_PIN GIT_DIR GIT_WORK_TREE
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null

mkdir -p "${H}/.ssh" "${H}/code/app" "${H}/other" "${H}/.config/x"
echo SECRETKEY >"${H}/.ssh/id_ed25519"
echo mine >"${H}/other/note"
P="${H}/code/app"
git init -q "${P}"
git -C "${P}" -c user.email=t@example.invalid -c user.name=t commit -q --allow-empty -m first
cd "${P}"

held() { "${RUN}" --quiet --project "${P}" "$@"; }

# What lies beside the home (another account's, a drive's folder) is no leftover of a run's: a sweep that took the home for a
# run's folder would take it away (found 2026-12-23, before it reached an image)
BESIDE="$(mktemp -d -p "${H%/*}" beside.XXXXXX)"
echo kept >"${BESIDE}/file"

# It runs, passes the exit status, and writes the project
held -- sh -c 'echo inside >made' || fail "a plain run failed"
[[ "$(cat "${BESIDE}/file" 2>/dev/null)" == kept ]] || fail "a run took away a folder beside the home"
rm -r "${BESIDE}"
[[ "$(cat "${P}/made")" == inside ]] || fail "the project was not writable"
status=0
held -- sh -c 'exit 42' || status=$?
[[ ${status} -eq 42 ]] || fail "exit status 42 came back as ${status}"
[[ "$(echo through | held -- cat)" == through ]] || fail "standard input did not arrive"

# Keys are not there, by name or through a link
out="$(held -- cat "${H}/.ssh/id_ed25519" 2>&1 || true)"
[[ "${out}" != *SECRETKEY* ]] || fail "a key was read"
ln -s "${H}/.ssh" "${P}/keys"
out="$(held -- sh -c 'cat keys/id_ed25519; cat /proc/1/root'"${H}"'/.ssh/id_ed25519' 2>&1 || true)"
[[ "${out}" != *SECRETKEY* ]] || fail "a key was read through a link"
held -- sh -c 'echo evil >keys/planted' >/dev/null 2>&1 || true
[[ ! -e "${H}/.ssh/planted" ]] || fail "a link led a write out of the project"
rm "${P}/keys"

# A folder the sandbox gives back to the project must not be a link out of it
ln -s "${H}/.ssh" "${P}/.claude"
out="$(held -- sh -c 'cat .claude/id_ed25519' 2>&1 || true)"
[[ "${out}" != *SECRETKEY* ]] || fail "a key was read through .claude"
rm "${P}/.claude"

# ...nor become one while the run starts, between its look at the folder and the mounts (audit 2026-12-26, A-4): another
# program held in this project could do that. A run that meets the swap does not start, one that does not has the folder
mkdir "${P}/real"
echo plain >"${P}/real/id_ed25519"
ln -s "${H}/.ssh" "${P}/link"
python3 -I -c '
import ctypes, os, sys
os.chdir(sys.argv[1])
os.rename("real", ".claude")
libc = ctypes.CDLL(None)
while True:  # RENAME_EXCHANGE: there is always one of the two
    libc.renameat2(-100, b".claude", -100, b"link", 2)' "${P}" &
swapper=$!
listeners+=("${swapper}")
started=0
for _ in $(seq "${CLOSED_TEST_SWAPS:-40}"); do
    out="$(held -- cat .claude/id_ed25519 2>&1 || true)"
    [[ "${out}" != *plain* ]] || started=$((started + 1))
    [[ "${out}" != *SECRETKEY* ]] || fail "a key was read through a link put there while the run started"
done
# None started would have proved nothing
((started > 0)) || fail "no run started while the folder was swapped: ${out}"
kill "${swapper}"
wait "${swapper}" 2>/dev/null || true
rm -rf "${P}/.claude" "${P}/link"

# Nothing outside the project is written, and another folder of the home is not there
held -- sh -c "echo x >'${H}/outside'; echo x >'${H}/other/note'; echo x >../sibling" >/dev/null 2>&1 || true
[[ ! -e "${H}/outside" && ! -e "${H}/code/sibling" && "$(cat "${H}/other/note")" == mine ]] || fail "something outside the project was written"

# Git runs hooks and reads config outside the sandbox later: neither can be changed from inside
held -- sh -c 'echo evil >.git/hooks/pre-commit; git config core.hooksPath /tmp/x; echo "[core]" >>.git/config' >/dev/null 2>&1 || true
[[ ! -e "${P}/.git/hooks/pre-commit" ]] || fail "a git hook was planted"
! git -C "${P}" config --get core.hooksPath >/dev/null || fail "the git config was changed"

# A .git that names a folder git did not make for this project would bring that folder in
cp -a "${P}/.git" "${H}/git-kept"
echo "${H}" >"${P}/.git/commondir"
out="$(held -- cat "${H}/.ssh/id_ed25519" 2>&1 || true)"
[[ "${out}" != *SECRETKEY* ]] || fail "a key was read through .git/commondir"
rm "${P}/.git/commondir"
mv "${P}/.git" "${H}/git-moved"
echo "gitdir: ${H}" >"${P}/.git"
out="$(held -- cat "${H}/.ssh/id_ed25519" 2>&1 || true)"
[[ "${out}" != *SECRETKEY* ]] || fail "a key was read through a .git file"
# Started in it, the run stops and says so: in an empty folder instead, the command would find nothing and not know why
! out="$(cd "${P}" && "${RUN}" --quiet -- true 2>&1)" || fail "a run was started in a folder whose .git names the home"
[[ "${out}" == *".git names"* ]] || fail "the run does not say what is wrong with the .git: ${out}"
rm "${P}/.git"
mv "${H}/git-moved" "${P}/.git"

# Never the home, a hidden folder of it, or /tmp as the folder
for bad in "${H}" "${H}/.ssh" /tmp /etc /; do
    ! "${RUN}" --quiet --project "${bad}" -- true >/dev/null 2>&1 || fail "${bad} was taken as a project"
done

# --empty: a folder of the run's own, and nothing of the account's: not the folder one stands in, its git settings or
# its downloads
echo '[user]
	name = GITSECRET' >"${H}/.gitconfig"
mkdir -p "${H}/.cache/pip"
echo CACHESECRET >"${H}/.cache/pip/private"
out="$("${RUN}" --quiet --empty -- sh -c "cat made '${P}/made' '${H}/.gitconfig' '${H}/.cache/pip/private'; echo x >from-empty; echo x >'${P}/from-empty'; echo done" 2>/dev/null)"
[[ "${out}" == done ]] || fail "--empty let something through: ${out}"
[[ ! -e "${P}/from-empty" ]] || fail "--empty wrote the folder one stands in"
# (a cache that is there is layered over in every later run, which a build's own overlay file system cannot take)
rm -rf "${H}/.gitconfig" "${H}/.cache/pip"

# What one project's held installs keep is not what another builds from
Q="${H}/code/second"
mkdir -p "${Q}" "${H}/.npm"
git init -q "${Q}"
held --held npm -- sh -c "echo brought >'${H}/.npm/mark'" || fail "a run with --held"
[[ "$(held --held npm -- cat "${H}/.npm/mark")" == brought ]] || fail "--held kept nothing"
[[ "$("${RUN}" --quiet --project "${Q}" --held npm -- sh -c "cat '${H}/.npm/mark' || echo none" 2>/dev/null)" == none ]] ||
    fail "another project reads this one's held downloads"
rm -rf "${H}/.npm"

# What the developer tools record, TLS keys among it, is in no sandbox, the open home included
if [[ -x /usr/libexec/amethystora-closed-run ]]; then
    mkdir -p "${H}/Captures" "${XDG_STATE_HOME}/amethystora/watch-run"
    echo CAPSECRET >"${H}/Captures/x.pcapng"
    echo CAPSECRET >"${XDG_STATE_HOME}/amethystora/watch-run/x.trace"
    out="$(held --home open -- sh -c "cat '${H}/Captures/x.pcapng' '${XDG_STATE_HOME}/amethystora/watch-run/x.trace'" 2>&1 || true)"
    [[ "${out}" != *CAPSECRET* ]] || fail "a held program read the captures of earlier runs: ${out}"
fi

# Its own processes only: the test's shell is not to be seen
[[ "$(held -- sh -c "test -e /proc/$$ && echo seen || echo gone")" == gone ]] || fail "another process is visible"

# Networks. A listener of the test's own on this computer's loopback
serve() {
    python3 -I -c '
import http.server, sys
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200); self.send_header("Content-Length", "6"); self.end_headers(); self.wfile.write(b"LISTEN")
    def log_message(self, *a): pass
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
open(sys.argv[1], "w").write(str(server.server_address[1]))
server.serve_forever()' "${H}/port" &
    listeners+=("$!")
    for _ in $(seq 100); do
        [[ -s "${H}/port" ]] && break
        sleep 0.1
    done
    PORT="$(cat "${H}/port")"
}
serve
[[ "$(curl -s --max-time 5 "http://127.0.0.1:${PORT}/")" == LISTEN ]] || fail "the test's listener"
get="curl -s --noproxy '*' --max-time 5 http://127.0.0.1:${PORT}/"

[[ "$(held -- sh -c "${get}" 2>/dev/null || true)" != *LISTEN* ]] || fail "with no network this computer's port was reached"
# (/sys still names the computer's hardware; what counts is what the network namespace holds)
[[ "$(held -- cat /proc/net/dev | awk -F: 'NR > 2 { gsub(/ /, "", $1); print $1 }')" == lo ]] || fail "with no network there is an interface"
out="$(held -- sh -c 'getent hosts dl.fedoraproject.org || echo none')"
[[ "${out}" == none ]] || fail "with no network a name was looked up: ${out}"

# The allow list: a host that is not on it is refused and recorded, and nothing goes around the proxy
report="${H}/report.json"
held --net list --report "${report}" -- sh -c 'curl -s --max-time 10 http://refused.invalid/ >/dev/null; curl -s --max-time 10 https://refused.invalid/ >/dev/null' || true
jq -e '.network == "list" and ([.refused[] | select(contains("refused.invalid"))] | length >= 1)' "${report}" >/dev/null || fail "the refused host was not refused and recorded: $(cat "${report}")"
[[ "$(held --net list -- sh -c "${get}" 2>/dev/null || true)" != *LISTEN* ]] || fail "the list was gone around to this computer"
[[ "$(held --net list -- sh -c "curl -s --max-time 5 http://127.0.0.1:${PORT}/" 2>/dev/null || true)" != *LISTEN* ]] || fail "the proxy reached this computer"
[[ "$(held --net list -- sh -c "getent hosts dl.fedoraproject.org || echo none")" == none ]] || fail "with the list a name was looked up outside the proxy"

# Refused options
! held --net list --local 80 -- true >/dev/null 2>&1 || fail "--local with the list"
! held --pcap "${H}/x.pcap" --net none -- true >/dev/null 2>&1 || fail "a capture with no network"
! held --net open --pcap "${P}/x.pcap" -- true >/dev/null 2>&1 || fail "a capture the command could write over"
ln -s "${H}/.ssh/id_ed25519" "${H}/link.pcap"
! held --net open --pcap "${H}/link.pcap" -- true >/dev/null 2>&1 || fail "a capture through a link"
[[ "$(cat "${H}/.ssh/id_ed25519")" == SECRETKEY ]] || fail "a link was followed for an output"

# The record of what it tried
held --trace "${H}/trace" -- sh -c "cat '${H}/.ssh/id_ed25519' >/dev/null 2>&1; /usr/bin/true" || true
[[ -s "${H}/trace" ]] || fail "no record was written"
/usr/libexec/amethystora-agent-tools closed trace-summary --trace "${H}/trace" --project "${P}" --json "${H}/summary.json" >/dev/null
jq -e '([.secrets[] | tostring | select(contains("id_ed25519"))] | length >= 1) and ([.programs[] | tostring | select(contains("true"))] | length >= 1)' \
    "${H}/summary.json" >/dev/null || fail "the record misses the key that was asked for: $(cat "${H}/summary.json")"

# A program that starts bubblewrap itself is not taken for the sandbox's own setup, here and in a second phase
held --then-offline --trace "${H}/trace2" -- sh -c "/usr/bin/bwrap --version; cat '${H}/.ssh/first'; true" --then sh -c "/usr/bin/bwrap --version; cat '${H}/.ssh/second'" >/dev/null 2>&1 || true
/usr/libexec/amethystora-agent-tools closed trace-summary --trace "${H}/trace2" --project "${P}" --json "${H}/summary2.json" >/dev/null
jq -e '(.secrets | tostring | contains("ssh/first") and contains("ssh/second")) and (.programs | tostring | contains("/usr/bin/bwrap")) and
    (.programs | tostring | contains("agent-tools") | not)' "${H}/summary2.json" >/dev/null || fail "starting bwrap hid what came after it: $(cat "${H}/summary2.json")"

# A file handed in read-only from the memory folder, as ame dev https hands its authority: readable there, never writable
given="${XDG_RUNTIME_DIR}/closed-test.$$"
mkdir -p "${given}"
echo authority >"${given}/ca.pem"
[[ "$(held --ro "${given}/ca.pem" -- cat "${given}/ca.pem")" == authority ]] || fail "--ro: a file of the memory folder did not arrive"
held --ro "${given}/ca.pem" -- sh -c "echo other >>'${given}/ca.pem'" 2>/dev/null && fail "--ro: a read-only file was written"
[[ "$(cat "${given}/ca.pem")" == authority ]] || fail "--ro: the file changed"

if [[ -x /usr/bin/pasta && -e /dev/net/tun ]]; then
    # A network of its own: this computer only for the ports asked for
    [[ "$(held --net open -- sh -c "${get}" 2>/dev/null || true)" != *LISTEN* ]] || fail "open reached a port that was not asked for"
    [[ "$(held --net open --local "${PORT}" -- sh -c "${get}")" == LISTEN ]] || fail "--local did not reach the port"
    [[ "$(held --net open --local "${PORT}" -- curl -s --max-time 5 "http://localhost:${PORT}/")" == LISTEN ]] ||
        fail "--local: a program that says localhost did not reach a service on 127.0.0.1"

    # Ctrl+C, as a terminal sends it to everything in front: the held program answers it itself and nothing stays
    status=0
    python3 -I -c '
import os, signal, subprocess, sys
program = "import signal,sys,time\nsignal.signal(signal.SIGINT, lambda *a: (time.sleep(0.5), sys.exit(7)))\nprint(\"ready\", flush=True); time.sleep(30)"
for net in ("none", "open", "list"):
    run = subprocess.Popen([sys.argv[1], "--quiet", "--project", sys.argv[2], "--net", net, "--", "python3", "-c", program],
                           start_new_session=True, stdout=subprocess.PIPE, preexec_fn=lambda: signal.signal(signal.SIGINT, signal.SIG_DFL))
    assert run.stdout.readline() == b"ready\n", net
    os.killpg(run.pid, signal.SIGINT)
    assert run.wait(timeout=20) == 7, (net, run.returncode)
' "${RUN}" "${P}" || status=$?
    [[ ${status} -eq 0 ]] || fail "Ctrl+C did not reach the held program as its own"

    # --keys: the program's TLS keys, for the person, never readable by another account
    openssl req -x509 -newkey rsa:2048 -nodes -keyout "${H}/tls.key" -out "${P}/tls.crt" -days 1 -subj /CN=localhost \
        -addext subjectAltName=DNS:localhost 2>/dev/null
    openssl s_server -quiet -accept 127.0.0.1:0 -cert "${P}/tls.crt" -key "${H}/tls.key" -www >/dev/null 2>&1 &
    listeners+=("$!")
    tls=""
    for _ in $(seq 100); do
        tls="$(ss -Hltnp 2>/dev/null | awk -v p="pid=${listeners[-1]}," 'index($0, p) { n = split($4, a, ":"); print a[n]; exit }')"
        [[ -n "${tls}" ]] && break
        sleep 0.1
    done
    if [[ -n "${tls}" ]]; then
        held --net open --local "${tls}" --keys "${H}/keys" -- python3 -I -c 'import ssl, sys, urllib.request
context = ssl.create_default_context(cafile="tls.crt")
urllib.request.urlopen("https://localhost:%s/" % sys.argv[1], context=context, timeout=10).read()' "${tls}" || fail "the run with --keys"
        grep -q TRAFFIC_SECRET "${H}/keys" || fail "--keys wrote no TLS keys"
        [[ "$(stat -c %a "${H}/keys")" == 600 ]] || fail "--keys: the file is open to others"
        ! compgen -G "${XDG_RUNTIME_DIR}/amethystora/amethystora-closed-*" >/dev/null || fail "the run's keys stayed in the runtime folder"
    else
        fail "the test's TLS listener"
    fi
    out="$(held --net open -- sh -c 'tc qdisc add dev closed0 root netem delay 1ms 2>&1; ip link set closed0 down 2>&1; echo done')"
    [[ "${out}" == *"not permitted"* ]] || fail "the command could change its own network: ${out}"
    out="$(held --net open -- sh -c 'nft flush ruleset 2>&1 || echo refused')"
    [[ "${out}" == *refused* ]] || fail "the command could open the firewall: ${out}"

    # A service on another address of this computer's (as one listening on all of them answers there) is out of reach, an
    # address got while the run lasts too. Only where the caller gave this test a machine whose addresses it may add to
    # (a throwaway container or VM): CLOSED_TEST_ADDRESSES="ONE LATER"
    if [[ -n "${CLOSED_TEST_ADDRESSES:-}" ]]; then
        read -r one later <<<"${CLOSED_TEST_ADDRESSES}"
        listen_on() {
            rm -f "${H}/port.other"
            python3 -I -c '
import socket, sys
server = socket.socket(); server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); server.bind(("0.0.0.0", 0)); server.listen()
open(sys.argv[1], "w").write(str(server.getsockname()[1]))
while True:
    client, _ = server.accept(); client.recv(1000); client.sendall(b"HTTP/1.0 200 OK\r\nContent-Length: 6\r\n\r\nLISTEN"); client.close()' "${H}/port.other" &
            listeners+=("$!")
            for _ in $(seq 100); do
                [[ -s "${H}/port.other" ]] && break
                sleep 0.1
            done
        }
        listen_on
        other="$(cat "${H}/port.other")"
        ip address add "${one}/32" dev lo
        [[ "$(curl -s --noproxy '*' --max-time 5 "http://${one}:${other}/")" == LISTEN ]] || fail "the listener on the second address"
        [[ "$(held --net open -- curl -s --noproxy '*' --max-time 5 "http://${one}:${other}/" || true)" != *LISTEN* ]] ||
            fail "a service of this computer answered on its second address"
        held --net open -- sh -c "echo up >up; sleep 6; curl -s --noproxy '*' --max-time 5 http://${later}:${other}/ >later || echo cut >later" &
        run=$!
        for _ in $(seq 100); do
            [[ -e "${P}/up" ]] && break
            sleep 0.1
        done
        ip address add "${later}/32" dev lo
        wait "${run}" || fail "the run that got a new address"
        [[ "$(cat "${P}/later")" == cut ]] || fail "an address got during the run was reached: $(cat "${P}/later")"
        rm "${P}/up" "${P}/later"
        ip address delete "${one}/32" dev lo
        ip address delete "${later}/32" dev lo
    else
        echo "test-closed-run: no second address to try (CLOSED_TEST_ADDRESSES)"
    fi

    # The capture holds what this run sent (192.0.2.0/24 is for documentation: nothing answers)
    held --net open --pcap "${H}/out.pcap" -- python3 -I -c 'import socket,time
s=socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.sendto(b"AMETHYSTORA-CAPTURE-TEST", ("192.0.2.1", 9)); time.sleep(0.5)' || fail "the captured run"
    grep -qa AMETHYSTORA-CAPTURE-TEST "${H}/out.pcap" || fail "the capture does not hold what was sent"

    # Then offline: the first part has the network, what comes after --then has none
    out="$(held --net open --local "${PORT}" --then-offline -- sh -c "${get}; echo" --then sh -c "${get} || echo cut")"
    [[ "${out}" == *LISTEN*cut* ]] || fail "--then-offline: ${out}"

    # A bad network is slower, and only for this run
    if modinfo sch_netem >/dev/null 2>&1 || [[ -e /sys/module/sch_netem ]]; then
        took="$(held --net slow:3g --local "${PORT}" -- sh -c "curl -s --noproxy '*' -o /dev/null -w '%{time_total}' http://127.0.0.1:${PORT}/")" ||
            fail "a slow run failed"
        awk -v t="${took}" 'BEGIN { exit !(t > 0.1) }' || fail "slow:3g was not slower: ${took} s"
    fi
else
    echo "::warning::test-closed-run.sh: no pasta or /dev/net/tun here, the open network is not tried"
fi

# A launcher that is killed takes the held program, and its network, with it. (The duration names this run's sleeper.)
nets=(none)
[[ ! -x /usr/bin/pasta || ! -e /dev/net/tun ]] || nets+=(open)
for net in "${nets[@]}"; do
    for trace in "" "${H}/killed.trace"; do
        rm -f "${P}/running"
        nap="3607.$$"
        "${RUN}" --quiet --project "${P}" --net "${net}" ${trace:+--trace "${trace}"} -- sh -c "echo up >running; exec sleep ${nap}" &
        launcher=$!
        for _ in $(seq 100); do
            [[ -e "${P}/running" ]] && break
            sleep 0.1
        done
        pgrep -f "sleep ${nap}" >/dev/null || fail "the program to be orphaned did not start (${net})"
        kill -KILL "${launcher}"
        wait "${launcher}" 2>/dev/null || true
        for _ in $(seq 50); do
            pgrep -f "sleep ${nap}|amethystora-closed-$(id -u)-${launcher}-" >/dev/null || break
            sleep 0.1
        done
        ! pgrep -af "sleep ${nap}|amethystora-closed-$(id -u)-${launcher}-" ||
            fail "the launcher was killed and its program or network lives on (${net}${trace:+, traced})"
    done
done
rm -f "${P}/running"
held -- true

# Nothing is left behind
! compgen -G "/var/tmp/amethystora-closed-$(id -u)-*" >/dev/null || fail "a run's folder was left in /var/tmp"

# What holding a program costs
started="$(date +%s%N)"
for _ in 1 2 3 4 5; do held -- true; done
cost=$((($(date +%s%N) - started) / 5000000))
echo "test-closed-run: a held run of true takes ${cost} ms"
[[ ${cost} -lt ${CLOSED_TEST_LIMIT_MS:-1000} ]] || fail "holding a program takes ${cost} ms"

echo "test-closed-run: passed"
