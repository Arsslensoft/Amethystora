#!/usr/bin/bash
# An agent in a container of its own (ame agent sandbox use FOLDER container; apps/agent-tools/src/container.rs), as the test account,
# under the image's own SELinux policy, with a stand-in agent that tries each thing and prints what happened:
#   - the type the image's module gives it, a project and a folder allowed worked in with no label changed, a key's folder refused;
#   - the project's git hooks and settings and the agent's settings read-only, the rest of the home not there, nothing to become root with;
#   - its home kept from one start to the next, a run's thrown away; the network open, held to a list and off; a port to this machine;
#   - a profile given to it, with a memory of its own and with the profile's; the Vault's secrets, in no file on disk; its share of the
#     machine; the internet without the network near it;
#   - Stop, and the runner killed: the container goes with it; what the security watcher takes for an agent in a container.
# The image's own system is built from Fedora's packages: where the lab cannot reach them, the suite says so and ends there.
# vmlab-paths: apps/agent-tools/* apps/net-proxy/* @sf/usr/bin/amethystora-agent @sf/usr/share/amethystora/agent-paths @sf/usr/share/amethystora/agent-box/* @sf/usr/share/selinux/packages/amethystora-agent-box.cil @sf/usr/libexec/amethystora-security-watch @sf/usr/share/amethystora/just/agent.just @sf/usr/share/amethystora/agents/skills/amethystora/*
source "$(dirname "$0")/lib.sh"

if ! wait_for 300 has_session; then
    skip "no session for ${TEST_USER} (10-account.sh)"
    finish
fi
H="/var/home/${TEST_USER}"
TOOLS=/usr/libexec/amethystora-agent-tools
OWN=/run/vmlab-agent-container
BEGAN="$(date +%s)"
mkdir -p "${OWN}"
chown "${TEST_USER}" "${OWN}"

# A script run in the account's session, as a terminal there runs it (a process of the lab's own service has another SELinux
# type, which the container's policy lets nowhere near the ssh agent), its output kept
user_script() {
    cat >"${OWN}/$1.sh"
    chmod 0755 "${OWN}/$1.sh"
    user_bus systemd-run --user --pipe --wait --quiet --collect -E "HOME=${H}" -E "TOOLS=${TOOLS}" -E "OWN=${OWN}" \
        bash "${OWN}/$1.sh" 2>&1
}
# One line of the output, whole
says() { if grep -qxF -- "$2" <<<"${out}"; then ok "$1"; else not_ok "$1" "expected the line: $2" "${out}"; fi; }

if printf 'system_u:system_r:amethystora_agent_box_t:s0' >/sys/fs/selinux/context 2>/dev/null; then
    ok "the policy has the container's type"
else
    not_ok "the policy has the container's type"
    finish
fi

out="$(user_script build <<'EOF'
mkdir -p ~/vmlab-box/{site,data,other} ~/.ssh ~/.config/vmlab-tool ~/.config/gh
echo token >~/.config/gh/vmlab
echo set >~/.config/vmlab-tool/conf
git -C ~/vmlab-box/site init -q
git -C ~/vmlab-box/site config user.name Lab
git -C ~/vmlab-box/site config user.email lab@example.org
echo d >~/vmlab-box/data/d
echo o >~/vmlab-box/other/o
echo KEY >~/.ssh/id_vmlab_box
restorecon -R ~/.ssh ~/vmlab-box
timeout 600 "${TOOLS}" sandbox image build
echo "built=$?"
EOF
)"
if ! grep -qx "built=0" <<<"${out}"; then
    if grep -qiE 'pull|resolve|lookup|network|registry|mirror|curl error|unable to copy' <<<"${out}"; then
        skip "the lab cannot build the container's image: $(tail -n 2 <<<"${out}")"
    else
        not_ok "the container's image is built" "$(tail -n 20 <<<"${out}")"
    fi
    finish
fi
ok "the container's image is built"

# --- What it is given -------------------------------------------------------------------------------------------------------
# What the stand-in agent tries, which its container reads as a file of the project
cat >"${H}/vmlab-box/site/try.sh" <<'EOF'
try() { if eval "$2" >/dev/null 2>&1; then echo "$1=yes"; else echo "$1=no"; fi; }
echo "type=$(tr -d '\0' </proc/self/attr/current | cut -d: -f3-4)"
try proc "cat /proc/meminfo /proc/cpuinfo /proc/filesystems /proc/net/dev"
try project "echo x >ok && rm ok && mkdir -p src && echo y >src/a && mv src/a src/b"
try run-here "printf '#!/bin/sh\necho hi\n' >t.sh && chmod +x t.sh && ./t.sh && rm t.sh"
try allowed "cat ~/vmlab-box/data/d && echo x >~/vmlab-box/data/n"
try commit "git add -A && git commit -qm lab"
try hooks "echo x >.git/hooks/pre-commit"
try gitconfig "echo x >>.git/config"
try settings "touch .claude/x"
try movegit "mv .git .git2"
try other "ls ~/vmlab-box/other"
try ssh "ls ~/.ssh"
try root "sudo -n true || su -c true"
try home "echo kept >~/kept"
try beside "echo x >~/vmlab-box/beside"
try guide "grep -q 'sandbox memory' ~/.claude/skills/amethystora/references/sandbox.md"
try compile "echo 'int main(){return 0;}' >~/a.c && gcc ~/a.c -o ~/a && ~/a"
cat >~/s.py <<'PY'
import os, socket
path = os.path.expanduser("~/s.sock")
if os.path.exists(path):
    os.unlink(path)
server = socket.socket(socket.AF_UNIX)
server.bind(path)
server.listen()
socket.socket(socket.AF_UNIX).connect(path)
PY
try socket "python3 ~/s.py"
exit 7
EOF
chown "${TEST_USER}:" "${H}/vmlab-box/site/try.sh"
out="$(user_script given <<'EOF'
SITE=~/vmlab-box/site
"${TOOLS}" sandbox use "${SITE}" container >/dev/null
"${TOOLS}" sandbox allow "${SITE}" write="${HOME}/vmlab-box/data" >/dev/null
labels() { ls -dZ ~/vmlab-box/site ~/vmlab-box/site/try.sh ~/vmlab-box/data ~/vmlab-box/data/d | cut -d' ' -f1; }
before="$(labels)"
"${TOOLS}" agent-run --agent claude --quiet --dir "${SITE}" -- bash try.sh
echo "exit=$?"
[[ "$(labels)" == "${before}" ]] && echo "labels=same" || echo "labels=changed"
label() { ls -Z "$1" | cut -d' ' -f1 | cut -d: -f3-; }
[[ "$(label "${SITE}/src/b")" == "$(label "${SITE}/try.sh")" ]] && echo "new-label=same" || echo "new-label=$(label "${SITE}/src/b")"
echo "left=$(ls -A "${SITE}" | tr '\n' ' ')"
"${TOOLS}" agent-run --agent claude --quiet --dir "${SITE}" -- bash -c 'cat ~/kept'
volumes() { podman volume ls -q | sort; }
before="$(volumes)"
"${TOOLS}" agent-run --agent none --sandbox run --quiet --dir "${SITE}" -- bash -c 'test -e ~/kept && echo run-home=shared || echo run-home=own'
echo "containers=$(podman ps -aq --filter name=amethystora-agent- | wc -l)"
for _ in $(seq 50); do [[ "$(volumes)" == "${before}" ]] && break; sleep .2; done
[[ "$(volumes)" == "${before}" ]] && echo "run-home-left=no" || echo "run-home-left=yes"
"${TOOLS}" sandbox allow "${SITE}" show="${HOME}/.ssh" >/dev/null
"${TOOLS}" agent-run --agent claude --quiet --dir "${SITE}" -- true 2>&1 | grep -q 'SELinux keeps .*/\.ssh' && echo "keys=refused"
"${TOOLS}" sandbox disallow "${SITE}" show="${HOME}/.ssh" >/dev/null
# A folder with a login in it, and the ssh agent's keys with none of them read
"${TOOLS}" sandbox allow "${SITE}" write="${HOME}/.config" >/dev/null
"${TOOLS}" agent-run --agent claude --quiet --dir "${SITE}" -- bash -c 'cat ~/.config/vmlab-tool/conf; cat ~/.config/gh/vmlab || echo login=hidden' 2>/dev/null
"${TOOLS}" sandbox disallow "${SITE}" write="${HOME}/.config" >/dev/null
ssh-keygen -qt ed25519 -N '' -C vmlab-agent-key -f "${OWN}/key"
eval "$(ssh-agent -s)" >/dev/null
ssh-add -q "${OWN}/key"
"${TOOLS}" sandbox allow "${SITE}" ssh-agent >/dev/null
"${TOOLS}" agent-run --agent claude --quiet --dir "${SITE}" -- bash -c 'ssh-add -l | grep -o vmlab-agent-key'
"${TOOLS}" sandbox disallow "${SITE}" ssh-agent >/dev/null
ssh-agent -k >/dev/null
EOF
)"
says "it runs as the type of its own, at the plain level" "type=amethystora_agent_box_t:s0"
for name in proc project run-here allowed commit home beside guide socket compile; do says "it can: ${name}" "${name}=yes"; done
for name in hooks gitconfig settings movegit other ssh root; do says "it cannot: ${name}" "${name}=no"; done
says "its exit is the command's" "exit=7"
says "no label of the project's or a folder's is changed" "labels=same"
says "nothing of the launch is left in the project" "left=.git src try.sh "
says "its home is kept for the next start" "kept"
says "a command nobody has read has a home of its own" "run-home=own"
says "...which is gone with it" "run-home-left=no"
says "no container is left" "containers=0"
says "a folder of keys is refused by name" "keys=refused"
says "a new file has its neighbours' label" "new-label=same"
says "a folder allowed is there" "set"
says "...with the login in it hidden" "login=hidden"
says "the ssh agent answers where it was allowed" "vmlab-agent-key"

# --- The network ------------------------------------------------------------------------------------------------------------
cat >"${H}/vmlab-box/site/net.sh" <<'EOF'
get() { if curl -so /dev/null -m10 "$@"; then echo yes; else echo no; fi; }
case "$1" in
    open)
        echo "open=$(get https://registry.npmjs.org/)"
        echo "localhost=$(get http://127.0.0.1:45999) $(get http://host.containers.internal:45999) $(get http://169.254.1.2:45999)"
        ;;
    serve)
        echo inside >index.html
        python3 -m http.server 45173 --bind 127.0.0.1 >/dev/null 2>&1 &
        for _ in $(seq 150); do [[ -e done ]] && break; sleep .2; done
        rm -f done index.html
        ;;
    list)
        echo "listed=$(get https://registry.npmjs.org/)"
        echo "unlisted=$(get https://example.com)"
        echo "past-proxy=$(get --noproxy '*' https://registry.npmjs.org/)"
        echo "interfaces=$(ls /sys/class/net | tr '\n' ' ')"
        ;;
    none) echo "none=$(get https://registry.npmjs.org/)" ;;
esac
EOF
chown "${TEST_USER}:" "${H}/vmlab-box/site/net.sh"
out="$(user_script network <<'EOF'
SITE=~/vmlab-box/site
go() { "${TOOLS}" agent-run --agent claude --quiet --dir "${SITE}" -- bash net.sh "$1"; }
cd ~/vmlab-box/other
python3 -m http.server 45999 --bind 127.0.0.1 >/dev/null 2>&1 &
here=$!
"${TOOLS}" sandbox allow "${SITE}" port=45173 >/dev/null
go open
go serve &
box=$!
for _ in $(seq 100); do said="$(curl -sm2 http://127.0.0.1:45173/index.html)" && [[ -n "${said}" ]] && break; sleep .2; done
echo "port=${said}"
touch "${SITE}/done"
wait "${box}"
"${TOOLS}" sandbox network "${SITE}" list >/dev/null
go list
sleep 1
echo "forwarders=$(pgrep -fc 'amethystora-agent-tools net-forward')"
"${TOOLS}" sandbox network "${SITE}" none >/dev/null
go none
"${TOOLS}" sandbox network "${SITE}" open >/dev/null
kill "${here}"
EOF
)"
says "an open network reaches the internet" "open=yes"
says "...and nothing on this machine's localhost" "localhost=no no no"
says "a port allowed is seen from this machine" "port=inside"
says "a list lets its hosts through" "listed=yes"
says "...no other" "unlisted=no"
says "...and nothing that goes round the proxy" "past-proxy=no"
says "...with no interface but its own loopback" "interfaces=lo "
says "...and no forwarder left after it" "forwarders=0"
says "with no network nothing is reached" "none=no"

# --- The internet alone -----------------------------------------------------------------------------------------------------
# A network near this machine, with something that answers on it, as a router or a NAS does
ip link add vmlab-near type dummy && ip addr add 10.99.7.1/24 dev vmlab-near && ip link set vmlab-near up
(cd "${OWN}" && exec python3 -m http.server 45998 --bind 10.99.7.1 >/dev/null 2>&1) &
near=$!
cat >"${H}/vmlab-box/site/near.sh" <<'EOF'
get() { if curl -so /dev/null -m8 "$@"; then echo yes; else echo no; fi; }
echo "$1-near=$(get http://10.99.7.1:45998/)"
echo "$1-internet=$(get https://registry.npmjs.org/)"
[[ $1 == internet ]] || exit 0
echo "six=$(get -6 https://registry.npmjs.org/)"
{ nft flush ruleset; nft delete table inet amethystora; iptables -F; ip route add 10.99.7.0/24 dev eth0; } >/dev/null 2>&1
unshare -rn nft flush ruleset >/dev/null 2>&1
echo "undone=$(get http://10.99.7.1:45998/)"
EOF
chown "${TEST_USER}:" "${H}/vmlab-box/site/near.sh"
out="$(user_script near <<'EOF'
SITE=~/vmlab-box/site
go() { "${TOOLS}" agent-run --agent claude --quiet --dir "${SITE}" -- bash near.sh "$1"; }
go open
"${TOOLS}" sandbox network "${SITE}" internet >/dev/null
go internet
"${TOOLS}" sandbox use "${SITE}" open >/dev/null 2>&1 || echo "loosened=refused"
"${TOOLS}" agent-run --agent claude --sandbox open --quiet --dir "${SITE}" -- true >/dev/null 2>&1 || echo "elsewhere=refused"
"${TOOLS}" sandbox network "${SITE}" open >/dev/null
EOF
)"
kill "${near}"
ip link del vmlab-near
says "an open network reaches what is near" "open-near=yes"
says "the internet alone does not" "internet-near=no"
says "...and reaches the internet" "internet-internet=yes"
says "...over IPv4 only" "six=no"
says "...and nothing in the container takes that back" "undone=no"
says "...nor does another sandbox start in its place" "elsewhere=refused"
says "...or a change of the rule loosen it" "loosened=refused"

# --- A profile, its memory, and its share of the machine --------------------------------------------------------------------
cat >"${H}/vmlab-box/site/profile.sh" <<'EOF'
C="${CLAUDE_CONFIG_DIR}"
M="${C}/projects/$(pwd | tr -c 'A-Za-z0-9\n' -)/memory"
try() { if eval "$2" >/dev/null 2>&1; then echo "$1-$3=yes"; else echo "$1-$3=no"; fi; }
echo "$1-login=$(cat "${C}/.credentials.json")"
try "$1" "echo renewed-$1 >${C}/.new && mv ${C}/.new ${C}/.credentials.json" renews
try "$1" "echo x >${C}/settings.json" settings
try "$1" "echo x >${C}/skills/x || echo x >${C}/hooks/x" programs
echo "$1-sees=$(cat "${C}/history.jsonl" "${C}"/projects/-other/memory/MEMORY.md "${C}/unknown/f" 2>/dev/null | tr '\n' ' ')"
echo "$1-others=$(grep -c other-project "${C}/.claude.json")"
echo "$1-memory=$(cat "${M}/MEMORY.md" 2>/dev/null)"
mkdir -p "${M}"
echo "from-$1" >"${M}/MEMORY.md"
try "$1" "grep -q 'sandbox memory' ${C}/skills/amethystora/references/sandbox.md" guide
echo "$1-memory-max=$(cat /sys/fs/cgroup/memory.max)"
EOF
chown "${TEST_USER}:" "${H}/vmlab-box/site/profile.sh"
out="$(user_script profile <<'EOF'
SITE=~/vmlab-box/site
C=~/.local/share/amethystora/agent-profiles/vmlab-work/.claude
mkdir -p "${C}"/{projects/-other/memory,skills,unknown}
echo first >"${C}/.credentials.json"
echo '{}' >"${C}/settings.json"
echo OTHER | tee "${C}/history.jsonl" "${C}/projects/-other/memory/MEMORY.md" >"${C}/unknown/f"
echo '{"projects":{"/other-project":{}}}' >"${C}/.claude.json"
# As the launcher links it in every profile
ln -s /usr/share/amethystora/agents/skills/amethystora "${C}/skills/amethystora"
restorecon -R ~/.local/share/amethystora
"${TOOLS}" sandbox profile "${SITE}" vmlab-work >/dev/null
"${TOOLS}" sandbox limit "${SITE}" memory=600M cpus=1 >/dev/null
go() { "${TOOLS}" agent-run --agent claude --quiet --dir "${SITE}" -- bash profile.sh "$1"; }
go own
echo "outside-login=$(cat "${C}/.credentials.json")"
echo "outside-memory=$(cat "${C}"/projects/*vmlab-box-site/memory/MEMORY.md 2>/dev/null)"
echo "outside-settings=$(cat "${C}/settings.json") $(cat "${C}/history.jsonl")"
go again
"${TOOLS}" sandbox memory "${SITE}" shared >/dev/null
go shared
echo "outside-shared=$(cat "${C}"/projects/*vmlab-box-site/memory/MEMORY.md)"
"${TOOLS}" agent-run --agent claude --profile default --quiet --dir "${SITE}" -- bash -c 'echo "another=${CLAUDE_CONFIG_DIR:-none}"'
"${TOOLS}" agent-run --agent claude --quiet --dir "${SITE}" -- python3 -c 'bytearray(2 * 10**9)' 2>&1 | grep -q 'more than the 600M of memory' && echo "past-memory=said"
"${TOOLS}" sandbox profile "${SITE}" none >/dev/null
"${TOOLS}" sandbox limit "${SITE}" default >/dev/null
EOF
)"
says "a profile given: its login is there" "own-login=first"
says "...and is renewed where it is" "outside-login=renewed-own"
says "...its settings are not changed" "own-settings=no"
says "...nor its skills and hooks" "own-programs=no"
says "...and the system's own guide is among them" "own-guide=yes"
says "...nor anything of them outside" "outside-settings={} OTHER"
says "nothing it keeps of other projects is there" "own-sees="
says "...nor their names" "own-others=0"
says "its own memory starts empty" "own-memory="
says "...is never the profile's" "outside-memory="
says "...and is kept" "again-memory=from-own"
says "shared, it is the profile's" "outside-shared=from-shared"
says "a launch on another profile is not given it" "another=none"
says "its memory is held to its limit" "own-memory-max=629145600"
says "...and a program past it is said" "past-memory=said"

# --- The Vault's secrets ----------------------------------------------------------------------------------------------------
# A stand-in for the Vault's command, which would ask a person: over the real one while this runs
VAULT=/usr/libexec/amethystora-vault-cli
MADE_VAULT=""
[[ -e ${VAULT} ]] || { : >"${VAULT}" && MADE_VAULT=1; }
cat >"${OWN}/vault" <<'EOF'
#!/usr/bin/bash
[[ $1 == run && $3 == -- && -e /run/vmlab-agent-container/vault-open ]] || { echo "The Vault is closed." >&2; exit 2; }
export "${2%%=*}=$(printf 'vmlab-marker of %s\nand $HOME' "${2#*=}")"
shift 3
exec "$@"
EOF
chmod 0755 "${OWN}/vault"
chcon --reference="${TOOLS}" "${OWN}/vault"
mount --bind "${OWN}/vault" "${VAULT}"
out="$(user_script secrets <<'EOF'
SITE=~/vmlab-box/site
"${TOOLS}" sandbox allow "${SITE}" secret="deploy token" >/dev/null
"${TOOLS}" agent-run --agent claude --quiet --dir "${SITE}" -- touch started 2>/dev/null
echo "closed=$? $(ls "${SITE}/started" 2>/dev/null)"
touch "${OWN}/vault-open"
"${TOOLS}" agent-run --agent claude --quiet --dir "${SITE}" -- bash -c 'printf "%s" "${DEPLOY_TOKEN}" | tr "\n" "/"; echo'
ANTHROPIC_API_KEY=vmlab-marker-key "${TOOLS}" agent-run --agent claude --quiet --dir "${SITE}" -- \
    bash -c 'echo "key=${ANTHROPIC_API_KEY}"; touch up; for _ in $(seq 150); do [[ -e done ]] && break; sleep .2; done; rm -f up done' &
run=$!
for _ in $(seq 150); do [[ -e "${SITE}/up" ]] && break; sleep .2; done
S=~/.local/share/containers/storage
# Plain files alone: podman's folders have pipes in them, which a read would wait on
echo "read-podman=$(find "${S}/db.sql" "${S}/overlay-containers" "${XDG_RUNTIME_DIR}/crun" -type f 2>/dev/null | grep -cE '/db.sql$|/config.json$' | sed 's/^[2-9]$/both/')"
echo "written=$(find "${S}"/db.sql* "${S}/overlay-containers" "${XDG_RUNTIME_DIR}/crun" -type f -exec cat {} + 2>/dev/null | grep -ac vmlab-marker)"
echo "command-lines=$(cat /proc/[0-9]*/cmdline 2>/dev/null | grep -ac 'vmlab-marke[r]')"
touch "${SITE}/done"
wait "${run}"
echo "left=$(ls "${XDG_RUNTIME_DIR}"/amethystora/agent-proxy 2>/dev/null | wc -l)"
"${TOOLS}" agent-run --agent none --sandbox run --quiet --dir "${SITE}" -- bash -c 'echo "unread=${DEPLOY_TOKEN:-none}"'
"${TOOLS}" agent-run --agent claude --sandbox closed --quiet --dir "${SITE}" -- bash -c 'echo "closed-sandbox=${DEPLOY_TOKEN%% *}"'
"${TOOLS}" sandbox show --agent claude --dir "${SITE}" | grep -q vmlab-marker && echo "shown=yes" || echo "shown=no"
# The agent's tools answer only while its features are on
AGENTIC=~/.config/amethystora/agentic
[[ -e ${AGENTIC} ]] || { : >"${AGENTIC}" && MADE=1; }
"${TOOLS}" state agent-sandbox "${SITE}" | grep -c 'the secret DEPLOY_TOKEN' | sed 's/^/state=/'
[[ -z ${MADE:-} ]] || rm -f "${AGENTIC}"
"${TOOLS}" sandbox disallow "${SITE}" secret=DEPLOY_TOKEN >/dev/null
grep -c DEPLOY_TOKEN ~/.config/amethystora/agent-sandbox.json | sed 's/^/rule=/'
EOF
)"
umount "${VAULT}"
[[ -z ${MADE_VAULT} ]] || rm -f "${VAULT}"
says "a closed Vault starts nothing" "closed=2 "
says "a secret reaches the agent whole" 'vmlab-marker of deploy token/and $HOME'
says "...and the agent's own key as well" "key=vmlab-marker-key"
says "...in nothing podman writes" "written=0"
says "...which was looked at" "read-podman=both"
says "...and in no command line" "command-lines=0"
says "...with nothing left after it" "left=0"
says "a command nobody has read is given none" "unread=none"
says "the closed sandbox is given it too" "closed-sandbox=vmlab-marker"
says "what a launch gets is shown without it" "shown=no"
says "the agent's tools name the variable" "state=1"
says "taken away by its variable" "rule=0"

# --- Two at once ------------------------------------------------------------------------------------------------------------
out="$(user_script two <<'EOF'
SITE=~/vmlab-box/two
mkdir -p "${SITE}" && git -C "${SITE}" init -q
"${TOOLS}" sandbox use "${SITE}" container >/dev/null
go() { "${TOOLS}" agent-run --agent claude --quiet --dir "${SITE}" -- bash -c "$1"; }
until_there() { for _ in $(seq 300); do [[ -e "$1" ]] && return; sleep .2; done; }
# The place of .claude is made for the first and taken away at its end, while the second still runs
go 'touch first; for _ in $(seq 300); do [[ -e end-first ]] && break; sleep .2; done' &
first=$!
until_there "${SITE}/first"
go 'touch second; for _ in $(seq 300); do [[ -e look ]] && break; sleep .2; done; mkdir -p .claude; if echo x >.claude/x; then echo "held=no"; else echo "held=yes"; fi' 2>/dev/null &
second=$!
until_there "${SITE}/second"
touch "${SITE}/end-first"
wait "${first}"
touch "${SITE}/look"
wait "${second}"
rm -rf "${SITE:?}"/{first,second,look,end-first}
echo "after=$(ls -A "${SITE}" | tr '\n' ' ')"
EOF
)"
says "one agent's end takes nothing from another in the same project" "held=yes"
says "...and the last one leaves nothing behind" "after=.git "

# --- Its end, and the watcher -----------------------------------------------------------------------------------------------
user_script ends >"${OWN}/ends.out" <<'EOF' &
SITE=~/vmlab-box/site
for signal in TERM KILL; do
    rm -f "${SITE}/up"
    "${TOOLS}" agent-run --agent claude --quiet --dir "${SITE}" -- bash -c 'touch up; exec sleep 300' &
    run=$!
    for _ in $(seq 150); do [[ -e "${SITE}/up" ]] && break; sleep .2; done
    name="$(podman ps --filter name=amethystora-agent- --format '{{.Names}}')"
    if [[ ${signal} == TERM ]]; then
        podman inspect --format '{{.State.Pid}}' "${name}" >"${OWN}/pid.new" && mv "${OWN}/pid.new" "${OWN}/pid"
        for _ in $(seq 100); do [[ -e "${OWN}/looked" ]] && break; sleep .2; done
    fi
    kill -"${signal}" "${run}"
    wait "${run}" 2>/dev/null
    for _ in $(seq 100); do podman container exists "${name}" || break; sleep .2; done
    if [[ -z ${name} ]]; then echo "${signal}=never-ran"; elif podman container exists "${name}"; then echo "${signal}=left"; else echo "${signal}=gone"; fi
done
# podman's own process killed under the launch, which leaves the container up: gone all the same before the launch is over, since
# what its mounts stand on is taken away then
rm -f "${SITE}/up"
"${TOOLS}" agent-run --agent claude --quiet --dir "${SITE}" -- bash -c 'touch up; exec sleep 300' &
run=$!
for _ in $(seq 150); do [[ -e "${SITE}/up" ]] && break; sleep .2; done
name="$(podman ps --filter name=amethystora-agent- --format '{{.Names}}')"
pkill -KILL -f "^/usr/bin/podman start --attach .*${name}" || name=
wait "${run}" 2>/dev/null
if [[ -z ${name} ]]; then echo "CLIENT=never-ran"; elif podman container exists "${name}"; then echo "CLIENT=left"; else echo "CLIENT=gone"; fi
rm -f "${SITE}/up"
EOF
ending=$!
if wait_for 60 test -s "${OWN}/pid"; then
    # The watcher's own function, on the container's first process and on one that is in none
    eval "$(sed -n '/^in_agent_container() {/,/^}/p' /usr/libexec/amethystora-security-watch)"
    if in_agent_container "$(cat "${OWN}/pid")"; then ok "the watcher knows an agent in a container"; else not_ok "the watcher knows an agent in a container"; fi
    if in_agent_container "$$"; then not_ok "...and takes nothing else for one"; else ok "...and takes nothing else for one"; fi
else
    not_ok "the watcher knows an agent in a container" "no container ran"
fi
touch "${OWN}/looked"
wait "${ending}"
out="$(cat "${OWN}/ends.out")"
says "Stop ends the container" "TERM=gone"
says "a runner killed takes its container with it" "KILL=gone"
says "podman killed under it, the container is gone when the launch is over" "CLIENT=gone"

# What SELinux refused the container while it did all of that, for whoever reads a failure
if journalctl --since "@${BEGAN}" --no-pager -g 'avc: *denied.*amethystora_agent_box_t' -o cat 2>/dev/null | sort -u | head -n 10 | grep .; then echo "(what SELinux refused, above)"; fi

# Everything put back
user_script cleanup <<'EOF' >/dev/null
podman volume ls -q | grep '^amethystora-agent-' | xargs -r podman volume rm
rm -rf ~/vmlab-box ~/.config/vmlab-tool ~/.config/gh/vmlab ~/.ssh/id_vmlab_box ~/.config/amethystora/agent-sandbox.json \
    ~/.local/share/amethystora/agent-profiles/vmlab-work
EOF
rm -rf "${OWN}"
finish
