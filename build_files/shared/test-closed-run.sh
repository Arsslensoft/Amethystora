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
/usr/bin/bwrap --unshare-user --unshare-net --ro-bind / / true 2>/dev/null || skip "no namespaces here"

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

# It runs, passes the exit status, and writes the project
held -- sh -c 'echo inside >made' || fail "a plain run failed"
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
rm "${P}/.git"
mv "${H}/git-moved" "${P}/.git"

# Never the home, a hidden folder of it, or /tmp as the folder
for bad in "${H}" "${H}/.ssh" /tmp /etc /; do
    ! "${RUN}" --quiet --project "${bad}" -- true >/dev/null 2>&1 || fail "${bad} was taken as a project"
done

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

# Nothing is left behind
! compgen -G "/var/tmp/amethystora-closed-$(id -u)-*" >/dev/null || fail "a run's folder was left in /var/tmp"

# What holding a program costs
started="$(date +%s%N)"
for _ in 1 2 3 4 5; do held -- true; done
cost=$((($(date +%s%N) - started) / 5000000))
echo "test-closed-run: a held run of true takes ${cost} ms"
[[ ${cost} -lt ${CLOSED_TEST_LIMIT_MS:-1000} ]] || fail "holding a program takes ${cost} ms"

echo "test-closed-run: passed"
