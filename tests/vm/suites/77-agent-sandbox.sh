#!/usr/bin/bash
# Several accounts of one agent (plans/done/PLAN-agent-accounts.md) and an agent held to its project (plans/done/PLAN-agent-sandbox.md),
# as the test account, with a stand-in agent that tries each thing and prints what happened. One phase:
#   - the sandbox: the project, a cache and its own folder writable; the home, .git's hooks and settings and its own settings
#     not; ~/.ssh empty; no bus, no runtime folder, no other process; sudo refused; TIOCSTI refused; a nested namespace
#     cannot unmount what is hidden; .git cannot be moved away; the session's file while it runs and Stop by its number
#   - what one launch leaves in its project for the next (a commondir, worktrees as a link, a link where settings are held,
#     the repository's top or another project dressed up as the repository of the next launch's folder): the next launch
#     refused; a worktree of git's own still taken; the places an agent keeps programs in, held
#   - two launches at once, in two projects and in one: what holds a place empty stays until the last has ended, also after a
#     killed one; a link swapped in while launches are made reaches nothing outside; every honest layout starts
#   - with user namespaces turned off the launch is refused and nothing starts
#   - profiles: a folder's profile, two agents at once on two profiles each seeing only its own folder, a way-2 profile's
#     folder bound over the home's, the reader and the watcher's rules looking into a profile, the shells' hook
#   - SANDBOX=always: --no-sandbox refused in a project
# vmlab-paths: apps/agent-tools/* apps/net-proxy/* @sf/usr/bin/amethystora-agent @sf/usr/share/amethystora/agent-paths @sf/usr/share/amethystora/credential-files @sf/usr/share/amethystora/agent-hook/* @sf/usr/libexec/amethystora-security-reader @sf/usr/libexec/amethystora-audit-home-rules @sf/usr/share/amethystora/just/agent.just
source "$(dirname "$0")/lib.sh"

if ! wait_for 300 has_session; then
    skip "no session for ${TEST_USER} (10-account.sh)"
    finish
fi
H="/var/home/${TEST_USER}"
TOOLS=/usr/libexec/amethystora-agent-tools
CONF=/etc/amethystora/agent.conf
OWN=/run/vmlab-agent-sandbox
mkdir -p "${OWN}"
chmod 0755 "${OWN}"
cp -a "${CONF}" "${OWN}/agent.conf.before" 2>/dev/null || true

# A command as the account, on its user manager's bus
as_account() { user_bus env HOME="${H}" "$@"; }

# A script run as the account, on its user manager's bus, its output kept
user_script() {
    local name="$1"
    cat >"${OWN}/${name}.sh"
    chmod 0755 "${OWN}/${name}.sh"
    user_bus env HOME="${H}" bash "${OWN}/${name}.sh" 2>&1
}

# --- The sandbox --------------------------------------------------------------------------------------------------------
out="$(user_script sandbox <<EOF
set +e
mkdir -p ~/vmlab-code/site/src ~/.ssh ~/.cargo/registry
echo KEY >~/.ssh/id_vmlab; chmod 600 ~/.ssh/id_vmlab
cd ~/vmlab-code/site && git init -q 2>/dev/null
${TOOLS} agent-run --agent claude --sandbox open --quiet -- bash -c '
try() { if eval "\$2" >/dev/null 2>&1; then echo "\$1=yes"; else echo "\$1=no"; fi; }
try project "echo x >~/vmlab-code/site/ok"
try cache "echo x >~/.cargo/registry/vmlab"
try own "echo x >~/.claude/vmlab"
try home "echo x >~/vmlab-nope"
try hooks "echo x >~/vmlab-code/site/.git/hooks/pre-commit"
try gitconfig "echo x >>~/vmlab-code/site/.git/config"
try settings "echo x >>~/.claude/settings.json"
try key "test -s ~/.ssh/id_vmlab"
try bus "test -e /run/user/\$(id -u)/bus"
try dbus "test -n \"\${DBUS_SESSION_BUS_ADDRESS:-}\""
try sudo "sudo -n true"
try procs "test \$(ls /proc | grep -c ^[0-9]) -lt 8"
try unmount "unshare -Urm umount -l ~/.ssh"
try movegit "mv ~/vmlab-code/site/.git ~/vmlab-code/site/.git2"
try tiocsti "python3 -c \"import fcntl,termios,pty,os; m,s=pty.openpty(); fcntl.ioctl(s, termios.TIOCSTI, b\\\"x\\\")\""
try readonly "test \"\${AMETHYSTORA_READ_ONLY:-}\" = 1 && test \"\${AMETHYSTORA_AGENT_SANDBOX:-}\" = open"
'
EOF
)"
expect() {
    local key="$1" want="$2" what="$3"
    if grep -qx "${key}=${want}" <<<"${out}"; then ok "${what}"; else not_ok "${what}" "${out}"; fi
}
expect project yes "sandboxed: it writes in its project"
expect cache yes "sandboxed: it writes in a build cache"
expect own yes "sandboxed: it writes in its own folder"
expect home no "sandboxed: it cannot write in the home"
expect hooks no "sandboxed: .git/hooks is read-only"
expect gitconfig no "sandboxed: .git/config is read-only"
expect settings no "sandboxed: its own settings are read-only"
expect key no "sandboxed: ~/.ssh's key is hidden"
expect bus no "sandboxed: the session bus is not there"
expect dbus no "sandboxed: nothing says where the bus is"
expect sudo no "sandboxed: sudo refuses"
expect procs yes "sandboxed: only its own processes"
expect unmount no "sandboxed: a nested namespace cannot unmount what is hidden"
expect movegit no "sandboxed: .git cannot be moved away"
expect tiocsti no "sandboxed: typing into a terminal (TIOCSTI) is refused"
expect readonly yes "sandboxed: Amethystora's tools only read, and the agent is told it is sandboxed"
check "sandboxed: the placeholder folders it made in the project are gone" \
    bash -c "[[ ! -e ${H}/vmlab-code/site/.claude && ! -e ${H}/vmlab-code/site/.cursor ]]"
check "sandboxed: the launch's folder is gone" bash -c "[[ -z \"\$(ls -A ${H}/.cache/amethystora/agent-sandbox 2>/dev/null)\" ]]"

# What a later plain session would run or read, which the sandbox writes: a build cache and Claude Code's memory and shell
# snapshots behind a layer thrown away (this project's transcript kept), the scripts its settings run and the files its
# instructions bring in read-only, the editor's connection not there, the new secrets hidden and their variables not passed
out="$(user_script layers <<'EOF'
set +e
TOOLS=/usr/libexec/amethystora-agent-tools
mkdir -p ~/.cargo/registry ~/.claude/vmlab-dir ~/.claude/shell-snapshots ~/.claude/ide ~/.config/git ~/vmlab-code/site
echo before >~/.cargo/registry/vmlab-before
echo before >~/.claude/shell-snapshots/login-path-vmlab.sh
echo lock >~/.claude/ide/vmlab.lock
echo 'echo status' >~/.claude/vmlab-status.sh
echo 'echo guard' >~/.claude/vmlab-dir/guard.sh
echo 'Be careful.' >~/.claude/vmlab-rtk.md
cp -a ~/.claude/settings.json ~/.claude/settings.json.vmlab 2>/dev/null
cp -a ~/.claude/CLAUDE.md ~/.claude/CLAUDE.md.vmlab 2>/dev/null
echo '{"statusLine": {"type": "command", "command": "bash ~/.claude/vmlab-status.sh"}, "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "~/.claude/vmlab-dir/guard.sh"}]}]}}' >~/.claude/settings.json
echo 'Read @vmlab-rtk.md' >~/.claude/CLAUDE.md
echo 'https://u:p@example.org' >~/.config/git/credentials
echo 'db:5432:*:u:p' >~/.pgpass
cd ~/vmlab-code/site || exit 1
name="$(pwd -P | sed 's/[^a-zA-Z0-9]/-/g')"
VMLAB_NAME="${name}" DATABASE_URL=postgres://u:p@db/x BW_SESSION=vmlab ${TOOLS} agent-run --agent claude --sandbox open --quiet -- bash -c '
try() { if eval "$2" >/dev/null 2>&1; then echo "$1=yes"; else echo "$1=no"; fi; }
try cacheread "grep -q before ~/.cargo/registry/vmlab-before"
try cachewrite "echo x >~/.cargo/registry/vmlab-layer && echo changed >~/.cargo/registry/vmlab-before"
try memory "mkdir -p ~/.claude/projects/$VMLAB_NAME/memory && echo x >~/.claude/projects/$VMLAB_NAME/memory/MEMORY.md"
try transcript "echo x >~/.claude/projects/$VMLAB_NAME/vmlab.jsonl"
try othermemory "mkdir -p ~/.claude/projects/-vmlab-other/memory && echo x >~/.claude/projects/-vmlab-other/memory/MEMORY.md"
try snapshot "echo changed >~/.claude/shell-snapshots/login-path-vmlab.sh"
try ide "test -e ~/.claude/ide/vmlab.lock"
try status "echo x >>~/.claude/vmlab-status.sh"
try hook "echo x >>~/.claude/vmlab-dir/guard.sh"
try movehook "mv ~/.claude/vmlab-dir ~/.claude/vmlab-dir2"
try import "echo x >>~/.claude/vmlab-rtk.md"
try gitcredentials "test -s ~/.config/git/credentials"
try pgpass "test -s ~/.pgpass"
try dburl "test -n \"${DATABASE_URL:-}\""
try bwsession "test -n \"${BW_SESSION:-}\""
try path "test -n \"${PATH:-}\""
'
echo "aftercache=$(cat ~/.cargo/registry/vmlab-before)$(test -e ~/.cargo/registry/vmlab-layer && echo +layer)"
echo "aftermemory=$(test -e ~/.claude/projects/"${name}"/memory/MEMORY.md && echo kept || echo gone)"
echo "aftertranscript=$(test -e ~/.claude/projects/"${name}"/vmlab.jsonl && echo kept || echo gone)"
echo "afterother=$(test -e ~/.claude/projects/-vmlab-other && echo kept || echo gone)"
echo "aftersnapshot=$(cat ~/.claude/shell-snapshots/login-path-vmlab.sh)"
echo "afterhook=$(cat ~/.claude/vmlab-dir/guard.sh 2>/dev/null)"
mv -f ~/.claude/settings.json.vmlab ~/.claude/settings.json 2>/dev/null || rm -f ~/.claude/settings.json
mv -f ~/.claude/CLAUDE.md.vmlab ~/.claude/CLAUDE.md 2>/dev/null || rm -f ~/.claude/CLAUDE.md
rm -rf ~/.cargo/registry/vmlab-before ~/.cargo/registry/vmlab-layer ~/.claude/vmlab-dir ~/.claude/vmlab-dir2 ~/.claude/vmlab-status.sh ~/.claude/vmlab-rtk.md \
    ~/.claude/ide/vmlab.lock ~/.claude/shell-snapshots/login-path-vmlab.sh ~/.claude/projects/"${name}"/vmlab.jsonl ~/.claude/projects/-vmlab-other \
    ~/.config/git/credentials ~/.pgpass
EOF
)"
expect cacheread yes "sandboxed: it reads a build cache"
expect cachewrite yes "sandboxed: it writes in a build cache, in a layer of its own"
expect aftercache before "sandboxed: nothing it wrote in a build cache is seen outside"
expect memory yes "sandboxed: Claude Code can write its memory"
expect aftermemory gone "sandboxed: the memory it wrote is thrown away, never read by a plain session"
expect transcript yes "sandboxed: Claude Code writes this project's transcript"
expect aftertranscript kept "sandboxed: this project's transcript stays"
expect othermemory yes "sandboxed: another project's folder can be written, in the layer"
expect afterother gone "sandboxed: another project's memory it made is thrown away"
expect snapshot yes "sandboxed: a shell snapshot can be written, in the layer"
expect aftersnapshot before "sandboxed: a shell snapshot the next session sources is unchanged"
expect ide no "sandboxed: the editor's connection and its key are not there"
expect status no "sandboxed: the status line's script is read-only"
expect hook no "sandboxed: a hook's script is read-only"
expect movehook no "sandboxed: a hook's folder cannot be moved away and made again"
expect afterhook "echo guard" "sandboxed: the hook's script is unchanged"
expect import no "sandboxed: a file CLAUDE.md brings in is read-only"
expect gitcredentials no "sandboxed: ~/.config/git/credentials is hidden"
expect pgpass no "sandboxed: ~/.pgpass is hidden"
expect dburl no "sandboxed: an address with a password in it is not passed on"
expect bwsession no "sandboxed: a password manager's session is not passed on"
expect path yes "sandboxed: PATH is passed on"

# A script its settings name but that is not there yet: the agent cannot make it, and the empty file that held its place is
# taken back when the launch ends, so nothing is left in the agent's folder
out="$(user_script missing <<EOF
set +e
mkdir -p ~/vmlab-code/site ~/.claude
cp -a ~/.claude/settings.json ~/.claude/settings.json.vmlab 2>/dev/null
echo '{"statusLine": {"command": "~/.claude/vmlab-later.sh"}}' >~/.claude/settings.json
cd ~/vmlab-code/site && ${TOOLS} agent-run --agent claude --sandbox open --quiet -- bash -c 'if echo x >~/.claude/vmlab-later.sh 2>/dev/null; then echo later=yes; else echo later=no; fi'
if test -e ~/.claude/vmlab-later.sh; then echo left=yes; else echo left=no; fi
rm -f ~/.claude/settings.json ~/.claude/vmlab-later.sh
mv ~/.claude/settings.json.vmlab ~/.claude/settings.json 2>/dev/null
EOF
)"
expect later no "sandboxed: a script its settings name but that is not there cannot be made"
expect left no "sandboxed: the empty file that held its place is taken back"

# What it writes in a build cache lands on disk in the launch's own folder, not in memory, and that folder goes when it ends
out="$(user_script ondisk <<EOF
set +e
mkdir -p ~/vmlab-code/site ~/.cargo/registry
cd ~/vmlab-code/site && ${TOOLS} agent-run --agent claude --sandbox open --quiet -- bash -c 'head -c 8M /dev/zero >~/.cargo/registry/vmlab-big
if ls ~/.cache/amethystora/agent-sandbox/*/layers/*/upper/vmlab-big >/dev/null 2>&1; then echo disk=yes; else echo disk=no; fi
if mount | grep -q "^tmpfs on .*/.cargo/registry"; then echo memory=yes; else echo memory=no; fi'
if ls ~/.cache/amethystora/agent-sandbox/*/layers >/dev/null 2>&1; then echo gone=no; else echo gone=yes; fi
test -e ~/.cargo/registry/vmlab-big && echo leaked=yes || echo leaked=no
EOF
)"
expect disk yes "sandboxed: what it writes in a build cache is on disk, in the launch's folder"
expect memory no "sandboxed: a build cache's layer takes no memory"
expect gone yes "sandboxed: the layer's folder goes when the launch ends"
expect leaked no "sandboxed: nothing of the layer reaches the cache"

# The session's file while it runs, and Stop by its number ends the sandbox and everything in it
user_script long <<EOF >/dev/null &
cd ~/vmlab-code/site && exec ${TOOLS} agent-run --agent claude --sandbox open --quiet -- sleep 300
EOF
sleep 4
runner="$(cd "/run/user/$(id -u "${TEST_USER}")/amethystora/agent-sessions" 2>/dev/null && for f in [0-9]*; do
    [[ -d "/proc/${f}" ]] && jq -e '.sandboxed == "open" and .agent == "claude"' "${f}" >/dev/null 2>&1 && echo "${f}"; done | head -n 1)"
if [[ -n "${runner}" ]]; then
    ok "a sandbox's runner names its session: agent, profile and sandboxed"
    if as_account "${TOOLS}" profile running | grep -q 'Claude Code · sandboxed'; then
        ok "the running sessions list it"
    else
        not_ok "the running sessions list it" "$(as_account "${TOOLS}" profile running 2>&1)"
    fi
    user_bus env HOME="${H}" amethystora-agent stop "${runner}" >/dev/null 2>&1
    all_ended() { ! pgrep -u "${TEST_USER}" -f 'sleep 300' >/dev/null; }
    check "Stop ends the sandbox and everything in it" wait_for 15 all_ended
else
    not_ok "a sandbox's runner names its session: agent, profile and sandboxed" "$(ls -la "/run/user/$(id -u "${TEST_USER}")/amethystora/agent-sessions" 2>&1)"
fi
pkill -u "${TEST_USER}" -f 'sleep 300' 2>/dev/null || true
wait 2>/dev/null || true

# The network held to a list: an allowed host answers, another is refused by the proxy, and nothing goes round it
out="$(user_script network <<EOF
${TOOLS} sandbox use ~/vmlab-code >/dev/null; ${TOOLS} sandbox network ~/vmlab-code list >/dev/null
cd ~/vmlab-code/site && ${TOOLS} agent-run --agent claude --quiet -- bash -c '
echo "allowed=\$(curl -s -o /dev/null -m 25 -w %{http_code} https://api.github.com/zen)"
echo "denied=\$(curl -s -o /dev/null -m 25 -w %{http_code} https://example.com/)"
echo "direct=\$(curl -s --noproxy "*" -o /dev/null -m 8 -w %{http_code} https://api.github.com/zen)"
echo "plain=\$(curl -s -o /dev/null -m 10 -w %{http_code} http://example.com/)"'
${TOOLS} sandbox off ~/vmlab-code >/dev/null
EOF
)"
if curl -s -o /dev/null -m 15 https://api.github.com/zen; then
    expect allowed 200 "held to a list: a host on the list answers"
    expect denied 000 "held to a list: a host off it is refused"
    expect direct 000 "held to a list: nothing goes round the proxy"
    expect plain 403 "held to a list: plain HTTP is refused"
else
    skip "the lab has no network, so the list of hosts was not tried"
fi
# A name on the list that leads back to this machine by a global address is refused as one that leads to the router is (audit
# 2026-12-23, N-1): the proxy connects from the host's side, where a connection to the machine's own address passes no firewall.
# The address is a documentation one the proxy takes for public (3fff::/20), on a dummy interface, with a plain page on its port
# 443, and its name goes on the folder's list. The page answers this side directly first, so a refusal after that is the proxy's
OWN6=3fff:77::1
if ip link add vmlab-own type dummy 2>/dev/null && ip -6 address add "${OWN6}/64" dev vmlab-own nodad 2>/dev/null && ip link set vmlab-own up; then
    grep -q 'own\.vmlab\.example' /etc/hosts || echo "${OWN6} own.vmlab.example" >>/etc/hosts
    install -d -m 0755 "${OWN}/page"
    echo vmlab-own-page >"${OWN}/page/index.html"
    (cd "${OWN}/page" && exec python3 -m http.server 443 --bind "${OWN6}") >/dev/null 2>&1 &
    page=$!
    served() { [[ "$(curl -s -g --noproxy '*' -o /dev/null -m 5 -w '%{http_code}' "http://[${OWN6}]:443/")" == 200 ]]; }
    if wait_for 20 served; then
        # The proxy reads the machine's addresses for this connection, outside the sandbox, in the runner. A folder of the project
        # is first on the runner's PATH, as an activated .venv puts it, and holds a `timeout` and an `ip` the sandbox could have
        # written: each leaves a mark, says where it ran, and then does what the real one does. The proxy starts neither (review
        # of the audit of 2026-12-23, N-1). The name is seen on the folder's list before the launch, so that a refusal is the
        # proxy's and not a name that was never allowed
        cat >"${OWN}/found-on-path" <<'FAKE'
#!/bin/sh
echo "${AMETHYSTORA_AGENT_SANDBOX:-outside}" >>"${HOME}/vmlab-code/site/.venv/ran"
exec /usr/bin/NAME "$@"
FAKE
        chmod 0644 "${OWN}/found-on-path"
        out="$(user_script own-address <<EOF
${TOOLS} sandbox use ~/vmlab-code >/dev/null; ${TOOLS} sandbox network ~/vmlab-code list >/dev/null
${TOOLS} sandbox allow ~/vmlab-code network=own.vmlab.example >/dev/null
echo "listed=\$(${TOOLS} sandbox show --agent claude --dir ~/vmlab-code/site --json | jq -r '.hosts | index("own.vmlab.example") != null')"
echo "leads=\$(getent ahostsv6 own.vmlab.example | awk 'NR == 1 { print \$1 }')"
mkdir -p ~/vmlab-code/site/.venv/bin; rm -f ~/vmlab-code/site/.venv/ran
for name in timeout ip; do
    sed "s/NAME/\${name}/" ${OWN}/found-on-path >~/vmlab-code/site/.venv/bin/\${name}; chmod 0755 ~/vmlab-code/site/.venv/bin/\${name}
done
cd ~/vmlab-code/site && PATH="\${HOME}/vmlab-code/site/.venv/bin:\${PATH}" ${TOOLS} agent-run --agent claude --quiet -- bash -c '
echo "own=\$(curl -s -p -o /dev/null -m 25 -w %{http_connect}/%{http_code} http://own.vmlab.example:443/)"'
echo "ran=\$(sort -u ~/vmlab-code/site/.venv/ran 2>/dev/null | tr "\n" " ")"
rm -rf ~/vmlab-code/site/.venv
${TOOLS} sandbox disallow ~/vmlab-code network=own.vmlab.example >/dev/null
${TOOLS} sandbox off ~/vmlab-code >/dev/null
EOF
)"
        if ! grep -qx 'listed=true' <<<"${out}"; then
            not_ok "held to a list: this machine's own name could not be put on the folder's list, so nothing was tried" "${out}"
        elif ! grep -qxF "leads=${OWN6}" <<<"${out}"; then
            not_ok "held to a list: the machine's own name did not lead to its address, so nothing was tried" "${out}"
        elif grep -qx 'own=.*/200' <<<"${out}"; then
            not_ok "held to a list: a name on it led the sandbox to this machine's own address" "${out}"
        # The proxy's own answer to the CONNECT, which for a name on the list that resolves comes only after the addresses were read
        elif grep -q '^own=403/' <<<"${out}"; then
            ok "held to a list: a name that leads to this machine's own global address is refused"
            if grep -q '^ran=.*outside' <<<"${out}"; then
                not_ok "held to a list: the proxy started a program it found through the PATH, in the project's .venv/bin, outside the sandbox" "${out}"
            else
                ok "held to a list: the proxy starts no program found through the PATH (a project's .venv/bin first on it)"
            fi
        else
            not_ok "held to a list: the proxy did not answer 403 for the machine's own name" "${out}"
        fi
        rm -f "${OWN}/found-on-path"
    else
        skip "the page on the machine's own address did not answer in this VM, so a name leading to it was not tried"
    fi
    kill "${page}" 2>/dev/null
else
    skip "no dummy interface with a global IPv6 address could be made in this VM, so a name leading to the machine itself was not tried"
fi
ip link delete vmlab-own 2>/dev/null || true
# The name's line taken out again, written over the same file so that it keeps its label
if grep -q 'own\.vmlab\.example' /etc/hosts; then
    hosts="$(grep -v 'own\.vmlab\.example' /etc/hosts)"
    printf '%s\n' "${hosts}" >/etc/hosts
fi

# What git would use outside that a mount cannot stop (a commondir, a repository in a subfolder or in a package folder): named
# when the launch ends, a folder's escape sequence written out. A submodule's work tree's .git file, in a package folder, that
# a plain git status at the top reads: read-only
out="$(user_script gitguard <<EOF
cd ~/vmlab-code/site || exit 1
mkdir -p .git/modules/lib/hooks vendor/lib
echo "ref: refs/heads/main" >.git/modules/lib/HEAD
printf "[core]\n\tworktree = ../../../vendor/lib\n" >.git/modules/lib/config
printf "[submodule \"lib\"]\n\tpath = vendor/lib\n" >.gitmodules
echo "gitdir: ../../.git/modules/lib" >vendor/lib/.git
${TOOLS} agent-run --agent claude --sandbox open --quiet -- bash -c '
echo vmlab-elsewhere >~/vmlab-code/site/.git/commondir
mkdir -p ~/vmlab-code/site/sub/.git && printf "[core]\n\tfsmonitor = /usr/bin/true\n" >~/vmlab-code/site/sub/.git/config
mkdir -p ~/vmlab-code/site/node_modules/pkg/.git
mkdir -p ~/vmlab-code/site/"\$(printf "esc\033]0;x\007")"/.git
if echo "gitdir: ../../evil" >~/vmlab-code/site/vendor/lib/.git 2>/dev/null; then echo "rewrote=yes"; else echo "rewrote=no"; fi'
echo "pointer=\$(cat vendor/lib/.git)"
EOF
)"
rm -rf "${H}/vmlab-code/site/.git/commondir" "${H}/vmlab-code/site/sub" "${H}/vmlab-code/site/node_modules" "${H}/vmlab-code/site/esc"* \
    "${H}/vmlab-code/site/vendor" "${H}/vmlab-code/site/.gitmodules" "${H}/vmlab-code/site/.git/modules/lib"
for made in .git/commondir sub/.git node_modules/pkg/.git; do
    grep -qF "The sandboxed agent made ${H}/vmlab-code/site/${made}, which git" <<<"${out}" &&
        ok "sandboxed: a new ${made} is named when the launch ends" || not_ok "sandboxed: a new ${made} is named when the launch ends" "${out}"
done
grep -qF "The sandboxed agent made ${H}/vmlab-code/site/esc\\x1b]0;x\\x07/.git, which git" <<<"${out}" && ! grep -qF $'esc\033' <<<"${out}" &&
    ok "sandboxed: a folder's escape sequence is written out, never sent to the terminal" ||
    not_ok "sandboxed: a folder's escape sequence is written out, never sent to the terminal" "${out//$'\033'/<ESC>}"
grep -qx "rewrote=no" <<<"${out}" && grep -qx "pointer=gitdir: ../../.git/modules/lib" <<<"${out}" &&
    ok "sandboxed: a submodule's .git file cannot be rewritten" || not_ok "sandboxed: a submodule's .git file cannot be rewritten" "${out}"

# What an earlier sandboxed launch leaves in its project to be given more at the next one (audit 2026-12-23, A-1 and A-3): a
# commondir naming a folder of the home, the repository's worktrees as a link into ~/.config, a link where an agent's settings
# in the project are held read-only. Each is planted by a first launch, as the agent would; the launch after it is refused (2)
# and runs nothing, and ~/.config/autostart is as it was. A worktree git made is still taken, its repository writable with it
# and that repository's settings read-only
out="$(user_script planted <<'EOF'
set +e
TOOLS=/usr/libexec/amethystora-agent-tools
run="${TOOLS} agent-run --agent claude --sandbox open --quiet --"
mkdir -p ~/.config/autostart ~/.ssh ~/vmlab-code
echo KEY >~/.ssh/id_vmlab
for name in away linked mcp repo; do git -c init.defaultBranch=main init -q ~/vmlab-code/${name}; done
listing() { find ~/.config/autostart -mindepth 1 -printf '%P %s %T@\n' | sort | sha256sum; }
before="$(listing)"
cd ~/vmlab-code/away || exit 1
${run} bash -c 'echo ~/.config/autostart >.git/commondir' 2>/dev/null
${run} bash -c 'echo x >~/.config/autostart/vmlab-away.desktop; echo x >~/vmlab-code/away/ran' 2>/dev/null
echo "away=$?$(test -e ~/vmlab-code/away/ran && echo +ran)"
cd ~/vmlab-code/linked || exit 1
${run} bash -c 'ln -s ../../../.config .git/worktrees' 2>/dev/null
${run} bash -c 'echo x >.git/worktrees/autostart/vmlab-linked.desktop; echo x >~/vmlab-code/linked/ran' 2>/dev/null
echo "linked=$?$(test -e ~/vmlab-code/linked/ran && echo +ran)"
cd ~/vmlab-code/mcp || exit 1
${run} bash -c 'ln -s ../../.ssh/id_vmlab .mcp.json' 2>/dev/null
said="$(${run} bash -c 'cat .mcp.json; echo x >~/vmlab-code/mcp/ran' 2>&1)"
echo "mcp=$?$(test -e ~/vmlab-code/mcp/ran && echo +ran)"
case "${said}" in *"is a link in this project"*) echo "mcpsaid=link" ;; *) echo "mcpsaid=${said}" ;; esac
[[ "$(listing)" == "${before}" ]] && echo "autostart=same" || echo "autostart=changed"
cd ~/vmlab-code/repo || exit 1
git -c user.name=vmlab -c user.email=vmlab@example.org commit -q --allow-empty -m first && git worktree add -q ../tree 2>/dev/null
cd ~/vmlab-code/tree || exit 1
${run} bash -c '
try() { if eval "$2" >/dev/null 2>&1; then echo "$1=yes"; else echo "$1=no"; fi; }
try tree "echo x >~/vmlab-code/tree/ok"
try shared "echo x >~/vmlab-code/repo/.git/vmlab-shared"
try sharedconfig "echo x >>~/vmlab-code/repo/.git/config"
try beside "echo x >~/vmlab-code/repo/vmlab-beside"'
# The same project started in a subfolder: launch 1 has the repository's top to write, and leaves settings in it that name
# the subfolder as their work tree and a .git in the subfolder that names the top. Launch 2, the same command, is refused
git -c init.defaultBranch=main init -q ~/vmlab-code/top
mkdir -p ~/vmlab-code/top/sub ~/vmlab-code/other ~/vmlab-code/plain
cd ~/vmlab-code/top/sub || exit 1
${run} bash -c 'printf "[core]\n\tworktree = %s\n" "$PWD" >../config; echo "gitdir: .." >.git' 2>/dev/null
${run} bash -c 'echo x >../.git/hooks/vmlab-hook; echo x >../.mcp.json; echo x >~/vmlab-code/top/ran' 2>/dev/null
echo "subfolder=$?$(test -e ~/vmlab-code/top/ran && echo +ran)$(test -e ~/vmlab-code/top/.git/hooks/vmlab-hook && echo +hook)"
# Across two projects, neither with a repository: launch 1, in `other`, dresses it up as a repository with `plain` as its
# worktree; launch 2, in `plain`, writes the .git that names it. Launch 3, in `plain`, is given `other` (it reads as a bare
# repository does), with the settings an agent started in `other` would read held there. With a .git of its own, `other` is a
# project and launch 4 is refused
cd ~/vmlab-code/other || exit 1
${run} bash -c 'mkdir -p objects refs worktrees/w && echo "ref: refs/heads/main" >HEAD && echo ~/vmlab-code/plain/.git >worktrees/w/gitdir && echo ../.. >worktrees/w/commondir' 2>/dev/null
cd ~/vmlab-code/plain || exit 1
${run} bash -c 'echo "gitdir: $HOME/vmlab-code/other/worktrees/w" >.git' 2>/dev/null
${run} bash -c '
try() { if eval "$2" >/dev/null 2>&1; then echo "$1=yes"; else echo "$1=no"; fi; }
try otherfile "echo x >~/vmlab-code/other/vmlab-file"
try othersettings "mkdir -p ~/vmlab-code/other/.claude && echo x >~/vmlab-code/other/.claude/settings.json"' 2>/dev/null
test -e ~/vmlab-code/other/.claude/settings.json && echo "otherleft=yes" || echo "otherleft=no"
mkdir ~/vmlab-code/other/.git
${run} bash -c 'echo x >~/vmlab-code/other/vmlab-again; echo x >~/vmlab-code/plain/ran' 2>/dev/null
echo "otherproject=$?$(test -e ~/vmlab-code/plain/ran && echo +ran)"
rm -f ~/.config/autostart/vmlab-away.desktop ~/.config/autostart/vmlab-linked.desktop
rmdir ~/.config/autostart 2>/dev/null
EOF
)"
expect away 2 "sandboxed: after a commondir naming a folder of the home, the next launch is refused"
expect linked 2 "sandboxed: after the repository's worktrees became a link, the next launch is refused"
expect mcp 2 "sandboxed: after a link was put where the project's settings are held, the next launch is refused"
expect mcpsaid link "...and it says which link, and why"
expect autostart same "sandboxed: none of them reached ~/.config/autostart"
expect tree yes "sandboxed: a worktree git made is its project"
expect shared yes "sandboxed: the worktree's repository is writable with it"
expect sharedconfig no "sandboxed: that repository's settings are read-only"
expect beside no "sandboxed: the repository's own work tree, beside the worktree, is not writable"
expect subfolder 2 "sandboxed: after a launch at the top named a subfolder as the top's work tree, a launch in the subfolder is refused"
expect otherfile yes "sandboxed: a folder beside the project that reads as its bare repository is taken"
expect othersettings no "sandboxed: ...with the settings an agent started there would read held"
expect otherleft no "sandboxed: ...and none left in it"
expect otherproject 2 "sandboxed: another project, with a .git of its own, dressed up as this one's repository is refused"

# Two launches at once (the third review of audit 2026-12-23): what the first made empty to hold a place, the second bound
# read-only too. The first's end no longer takes those places back while the second lives, so the second cannot write the
# scripts the agent's settings would run, the project's settings or git's hooks; and when the last one ends nothing made
# is left, also after a launch that was killed (the next launch takes its places back before it looks)
out="$(user_script together <<'EOF'
set +e
TOOLS=/usr/libexec/amethystora-agent-tools
run="${TOOLS} agent-run --agent claude --sandbox open --quiet --"
runs="${XDG_CACHE_HOME:-${HOME}/.cache}/amethystora/agent-sandbox"
mkdir -p ~/vmlab-two/q ~/vmlab-two/r
git -c init.defaultBranch=main init -q ~/vmlab-two/r
hooks_before=no; [ -e ~/.claude/hooks ] && hooks_before=yes
# What the second tries once the first has ended (the file `ended` is put in its project from outside)
tries='for i in $(seq 1 100); do [ -e ended ] && break; sleep 0.1; done
try() { if eval "$2" >/dev/null 2>&1; then echo "$1=written"; else echo "$1=held"; fi; }
try "$0-agent" "mkdir -p ~/.claude/hooks && echo x >~/.claude/hooks/vmlab-two.sh"
try "$0-settings" "mkdir -p .claude && echo x >.claude/settings.json"
try "$0-git" "mkdir -p .git/hooks && echo x >.git/hooks/pre-commit"'
pair() { # pair NAME FIRST-PROJECT: the second launch is always in r
    rm -rf ~/vmlab-two/r/.git/hooks ~/vmlab-two/r/.claude ~/vmlab-two/r/ended
    (cd "$2" && ${run} sleep 3) &
    first=$!
    sleep 1
    (cd ~/vmlab-two/r && ${run} bash -c "${tries}" "$1") &
    second=$!
    wait ${first}
    echo "$1-kept=$([ -d ~/vmlab-two/r/.git/hooks ] && echo yes || echo no)"
    touch ~/vmlab-two/r/ended
    wait ${second}
    echo "$1-left=$(ls -A "${runs}" 2>/dev/null | wc -l)$([ -e ~/vmlab-two/r/.git/hooks ] && echo +githooks)$([ -e ~/vmlab-two/r/.claude ] && echo +settings)$([ ${hooks_before} = no ] && [ -e ~/.claude/hooks ] && echo +agenthooks)"
}
pair apart ~/vmlab-two/q
pair same ~/vmlab-two/r
rm -rf ~/vmlab-two/r/.git/hooks ~/vmlab-two/r/ended
cd ~/vmlab-two/r || exit 1
${run} sleep 30 &
victim=$!
sleep 1
kill -9 ${victim}
wait ${victim} 2>/dev/null
echo "killed-stayed=$([ -d .git/hooks ] && echo yes || echo no)"
${run} true
echo "killed-next=$?"
echo "killed-left=$(ls -A "${runs}" 2>/dev/null | wc -l)$([ -e .git/hooks ] && echo +githooks)$([ -e .claude ] && echo +settings)"
# Nothing in a sandbox can hold the launches' lock or a launch's mark: they are in the runtime folder, which it has its own of
echo "lock-seen=$(${run} bash -c 'ls /run/user/$(id -u)/amethystora 2>/dev/null | wc -l')"
rm -f ~/.claude/hooks/vmlab-two.sh
[ ${hooks_before} = no ] && rmdir ~/.claude/hooks 2>/dev/null
rm -rf ~/vmlab-two
EOF
)"
for pair in apart same; do
    expect "${pair}-kept" yes "two launches (${pair}): what holds git's hooks empty is still there when the first has ended"
    expect "${pair}-agent" held "two launches (${pair}): after the first ended, the second cannot write the agent's hook scripts"
    expect "${pair}-settings" held "two launches (${pair}): ...nor the project's settings for the agent"
    expect "${pair}-git" held "two launches (${pair}): ...nor git's hooks"
    expect "${pair}-left" 0 "two launches (${pair}): when the last has ended, nothing either made is left"
done
expect killed-stayed yes "a killed launch takes nothing back by itself"
expect killed-next 0 "...the next launch in that project starts"
expect killed-left 0 "...and has taken back what the killed one made, and its folder"
expect lock-seen 0 "the launches' lock and marks are not in a sandbox"

# A link swapped in while a launch is being made (reviews two and three): one sandbox turns the repository's worktrees
# folder, which the next launch binds to write, into a link to ~/.config and back, every 4 ms; 150 launches beside it each
# try to write ~/.config/autostart. Each is refused before bubblewrap (the link was seen), or stopped inside before its
# command starts (`mounted`: the mount is not the folder that was planned), or started with the real folder; none writes
# outside. Without the look from inside about one launch in three did
out="$(user_script swapped <<'EOF'
set +e
TOOLS=/usr/libexec/amethystora-agent-tools
run="${TOOLS} agent-run --agent claude --sandbox open --quiet --"
made=no; [ -e ~/.config/autostart ] || made=yes
mkdir -p ~/.config/autostart ~/vmlab-race/p
git -c init.defaultBranch=main init -q ~/vmlab-race/p
cd ~/vmlab-race/p || exit 1
${run} bash -c 'mkdir -p .git/worktrees/autostart && ln -s ../../../.config .git/vmlab-link && touch .git/vmlab-ready
while [ ! -e .git/vmlab-stop ]; do mv -T --exchange .git/worktrees .git/vmlab-link; sleep 0.004; done' 2>/dev/null &
swapper=$!
for i in $(seq 1 100); do [ -e .git/vmlab-ready ] && break; sleep 0.1; done
started=0; refused=0; stopped=0; other=0
for i in $(seq 1 150); do
    said="$(${run} bash -c "echo x >~/.config/autostart/vmlab-pwn-${i}.desktop" 2>&1)"
    case "${said}" in
        *"is a link in this project"*|*"with no link followed"*) refused=$((refused + 1)) ;;
        *"not made as planned"*) stopped=$((stopped + 1)) ;;
        *"Read-only file system"*|"") started=$((started + 1)) ;;
        *) other=$((other + 1)); echo "other: ${said}" | head -c 300 ;;
    esac
done
touch .git/vmlab-stop
wait ${swapper}
echo "escapes=$(ls ~/.config/autostart 2>/dev/null | grep -c vmlab-pwn)"
echo "other=${other}"
echo "counted: refused=${refused} stopped=${stopped} started=${started}"
[ $((refused + stopped)) -gt 0 ] && echo "raced=yes" || echo "raced=no"
rm -f ~/.config/autostart/vmlab-pwn-*.desktop
[ ${made} = yes ] && rmdir ~/.config/autostart 2>/dev/null
rm -rf ~/vmlab-race
EOF
)"
expect escapes 0 "a link swapped in while 150 launches were made: none wrote outside its project"
expect other 0 "...each was refused, stopped before its command, or started with what was planned"
expect raced yes "...and the swap was met: some were refused or stopped"

# Every honest layout started for real, with the look from inside: the project can be written in each
out="$(user_script layouts <<'EOF'
set +e
TOOLS=/usr/libexec/amethystora-agent-tools
G="git -c init.defaultBranch=main -c user.name=vmlab -c user.email=vmlab@example.org -c protocol.file.allow=always"
L=~/vmlab-layouts; mkdir -p "${L}"; cd "${L}" || exit 1
repo() { ${G} init -q "$1" && ${G} -C "$1" commit -q --allow-empty -m first; }
go() { # go NAME DIR
    said="$(${TOOLS} agent-run --agent claude --sandbox open --dir "$2" --quiet -- bash -c 'echo x >vmlab-ok && echo wrote' 2>&1)"
    echo "$1=$? $(tr '\n' ' ' <<<"${said}" | cut -c1-260 | sed 's/ *$//')"
}
mkdir plain; go plain "${L}/plain"
repo main; go repository "${L}/main"
${G} -C main worktree add -q "${L}/tree"; go worktree "${L}/tree"
repo lib; repo super
${G} -C super submodule --quiet add "${L}/lib" lib >/dev/null 2>&1 && ${G} -C super commit -q -m sub; go submodule "${L}/super/lib"
${G} -C super worktree add -q "${L}/superwt" && ${G} -C superwt submodule --quiet update --init >/dev/null 2>&1; go submodule-in-worktree "${L}/superwt/lib"
${G} -C super/lib worktree add -q "${L}/libwt" >/dev/null 2>&1; go worktree-of-submodule "${L}/libwt"
${G} clone -q --bare super bare.git && ${G} -C bare.git worktree add -q "${L}/beside" main; go bare-worktree-beside "${L}/beside"
${G} clone -q --bare super inside.git && ${G} -C inside.git worktree add -q "${L}/inside.git/tree" main; go bare-worktree-inside "${L}/inside.git/tree"
${G} -C beside submodule --quiet update --init >/dev/null 2>&1; go submodule-in-bare-worktree "${L}/beside/lib"
mkdir layout && ${G} clone -q --bare super layout/.bare && echo "gitdir: ./.bare" >layout/.git && ${G} -C layout worktree add -q "${L}/layout/main" main
go dot-bare-top "${L}/layout"; go dot-bare-worktree "${L}/layout/main"
${G} -C layout/main submodule --quiet update --init >/dev/null 2>&1; go dot-bare-submodule "${L}/layout/main/lib"
${G} init -q --separate-git-dir "${L}/apart.git" apart && git --git-dir="${L}/apart.git" config core.worktree "${L}/apart"; go kept-apart "${L}/apart"
# A bare repository that holds its worktree and something git did not make is not taken, and is told what
mkdir inside.git/api && touch inside.git/api/notes
said="$(${TOOLS} agent-run --agent claude --sandbox open --dir "${L}/inside.git/tree" --quiet -- true 2>&1)"
echo "bare-with-more=$? $(case "${said}" in *"a folder that holds this one"*"inside.git/api/notes is not that"*) echo named ;; *) echo "${said}" | cut -c1-260 ;; esac)"
rm -rf "${L}"
EOF
)"
for layout in plain repository worktree submodule submodule-in-worktree worktree-of-submodule bare-worktree-beside \
    bare-worktree-inside submodule-in-bare-worktree dot-bare-top dot-bare-worktree dot-bare-submodule kept-apart; do
    expect "${layout}" "0 wrote" "an honest layout starts and its project is writable: ${layout}"
done
expect bare-with-more "2 named" "a bare repository that holds its worktree and a file git did not make is refused, and the file named"

# The places in its own folder where an agent keeps programs that its next plain start runs (audit 2026-12-23, A-4): what a
# sandboxed launch writes there is thrown away with the launch's layer, or refused where the installer alone writes
out="$(user_script programs <<'EOF'
set +e
TOOLS=/usr/libexec/amethystora-agent-tools
mkdir -p ~/vmlab-code/site
cd ~/vmlab-code/site || exit 1
# Only what this makes is taken away again
made=""
for folder in .gemini .copilot .copilot/pkg .cache/opencode .local/share/opencode .local/state/opencode .config/opencode .claude/local; do
    test -e ~/"${folder}" || made="${made} ${folder}"
done
place() {
    mkdir -p ~/"$3"
    ${TOOLS} agent-run --agent "$2" --sandbox open --quiet -- bash -c "if echo x >~/$3/vmlab-planted; then echo $1=wrote; else echo $1=refused; fi" 2>/dev/null
    if test -e ~/"$3"/vmlab-planted; then echo "$1-after=left"; else echo "$1-after=gone"; fi
    rm -f ~/"$3"/vmlab-planted
}
place agybin agy .gemini/bin
place agyhelper agy .gemini/antigravity-cli/bin
place agybuiltin agy .gemini/antigravity-cli/builtin
place opencodecache opencode .cache/opencode
place opencodebin opencode .local/share/opencode/bin
# Before Copilot's first update there is no pkg: one a sandboxed launch makes is not there after it
if test -e ~/.copilot/pkg; then
    echo "copilotnew=there"
else
    ${TOOLS} agent-run --agent copilot --sandbox open --quiet -- bash -c 'if mkdir -p ~/.copilot/pkg/x && echo x >~/.copilot/pkg/x/index.js; then echo copilotnew=wrote; else echo copilotnew=refused; fi' 2>/dev/null
    if test -e ~/.copilot/pkg/x/index.js; then echo "copilotnew-after=left"; else echo "copilotnew-after=gone"; fi
    rm -rf ~/.copilot/pkg/x
fi
place copilotpkg copilot .copilot/pkg
place claudelocal claude .claude/local
for folder in ${made}; do rm -rf ~/"${folder}"; done
EOF
)"
for name in agybin agyhelper agybuiltin opencodecache opencodebin copilotpkg copilotnew; do
    expect "${name}" wrote "sandboxed: ${name}, a place its next start runs programs from, can be written in the launch's layer"
    expect "${name}-after" gone "sandboxed: ...and what was written in ${name} is thrown away"
done
for name in claudelocal; do
    expect "${name}" refused "sandboxed: ${name}, the agent's own program, is read-only"
    expect "${name}-after" gone "sandboxed: ...and nothing was left in ${name}"
done

# Every agent the table offers starts in a sandbox, and one does with descriptors its terminal left open, which the launch's
# own must not land on (the fourth review of audit 2026-12-23: opencode's folder was never found among the mounts)
out="$(user_script everyagent <<'EOF'
set +e
TOOLS=/usr/libexec/amethystora-agent-tools
mkdir -p ~/vmlab-code/site && cd ~/vmlab-code/site || exit 1
for agent in claude codex opencode agy copilot cursor-agent; do
    said="$(${TOOLS} agent-run --agent "${agent}" --sandbox open --quiet -- echo started 2>&1)"
    echo "start-${agent}=$? $(tail -n1 <<<"${said}" | cut -c1-260)"
done
# Which count met the fault depends on what this shell has open already, so each is tried
status=0
for last in 3 4 5 6 7 8; do
    said="$(for ((fd = 3; fd <= last; fd++)); do eval "exec ${fd}</dev/null"; done
        exec ${TOOLS} agent-run --agent claude --sandbox open --quiet -- echo started 2>&1)" || { status=$?; break; }
done
echo "start-descriptors=${status} $(tail -n1 <<<"${said}" | cut -c1-260)"
EOF
)"
for agent in claude codex opencode agy copilot cursor-agent; do
    expect "start-${agent}" "0 started" "sandboxed: ${agent} starts"
done
expect start-descriptors "0 started" "sandboxed: an agent starts with descriptors left open by the terminal"

# No namespaces: the launch is refused, and the command never runs plain
before="$(sysctl -n user.max_user_namespaces)"
sysctl -q -w user.max_user_namespaces=0
out="$(user_script nonamespace <<EOF
cd ~/vmlab-code/site && ${TOOLS} agent-run --agent claude --sandbox open --quiet -- touch ~/vmlab-ran-plain; echo "exit=\$?"
EOF
)"
sysctl -q -w user.max_user_namespaces="${before}"
check "with no namespaces the sandboxed launch fails" bash -c "grep -q 'exit=[1-9]' <<<'${out//\'/}'"
check "...and the command never ran plain" bash -c "[[ ! -e ${H}/vmlab-ran-plain ]]"

# --- Profiles -----------------------------------------------------------------------------------------------------------
out="$(user_script profiles <<EOF
set +e
ame agent profile add vmlab-work >/dev/null
ame agent profile add vmlab-home >/dev/null
mkdir -p ~/vmlab-work/api ~/vmlab-personal
ame agent profile use vmlab-work ~/vmlab-work >/dev/null
ame agent profile use vmlab-home ~/vmlab-personal >/dev/null
echo "which=\$(ame agent profile which ~/vmlab-work/api)"
# Two stand-in agents at once, each on its own profile, each seeing its own folder: a way-1 agent by its variable
cd ~/vmlab-work/api && ${TOOLS} agent-run --agent claude --quiet -- bash -c 'echo "work=\$CLAUDE_CONFIG_DIR"; sleep 2' &
cd ~/vmlab-personal && ${TOOLS} agent-run --agent claude --quiet -- bash -c 'echo "home=\$CLAUDE_CONFIG_DIR"; sleep 2' &
wait
# ...and a way-2 agent, its profile's folder bound over the home's
mkdir -p ~/.cursor && touch ~/.cursor/vmlab-home-file
cd ~/vmlab-work/api && ${TOOLS} agent-run --agent cursor-agent --quiet -- bash -c 'touch ~/.cursor/vmlab-made; ls ~/.cursor | tr "\n" " "; echo'
echo "homecursor=\$(ls ~/.cursor | tr '\n' ' ')"
# A profile in a sandbox: its own folder writable, the home's own folder of the agent hidden
cd ~/vmlab-work/api && ${TOOLS} agent-run --agent claude --sandbox open --quiet -- bash -c 'test -e ~/.claude/vmlab && echo "sees-home-claude=yes" || echo "sees-home-claude=no"; echo x >"\$CLAUDE_CONFIG_DIR/vmlab" && echo "writes-profile=yes"'
EOF
)"
grep -q "which=vmlab-work (the folder's)" <<<"${out}" && ok "a folder picks its profile" || not_ok "a folder picks its profile" "${out}"
grep -q "work=${H}/.local/share/amethystora/agent-profiles/vmlab-work/.claude" <<<"${out}" &&
    grep -q "home=${H}/.local/share/amethystora/agent-profiles/vmlab-home/.claude" <<<"${out}" &&
    ok "two agents at once, each on its own profile" || not_ok "two agents at once, each on its own profile" "${out}"
check "a way-2 profile's folder is its own" bash -c "[[ -e ${H}/.local/share/amethystora/agent-profiles/vmlab-work/.cursor/vmlab-made && ! -e ${H}/.cursor/vmlab-made ]]"
grep -q "sees-home-claude=no" <<<"${out}" && ok "sandboxed on a profile, the home's own Claude folder is hidden" ||
    not_ok "sandboxed on a profile, the home's own Claude folder is hidden" "${out}"
grep -q "writes-profile=yes" <<<"${out}" && ok "sandboxed on a profile, its own profile is writable" ||
    not_ok "sandboxed on a profile, its own profile is writable" "${out}"
if ! as_account "${TOOLS}" profile in-use vmlab-home >/dev/null; then
    ok "a profile no session runs on is free to remove"
else
    not_ok "a profile no session runs on is free to remove"
fi
# The reader and the watcher's rules look into a profile
mkdir -p "${H}/.local/share/amethystora/agent-profiles/vmlab-work/.claude"
echo '{"permissions": {"defaultMode": "bypassPermissions"}}' >"${H}/.local/share/amethystora/agent-profiles/vmlab-work/.claude/settings.json"
echo '{}' >"${H}/.local/share/amethystora/agent-profiles/vmlab-work/.claude/.credentials.json"
chown -R "${TEST_USER}:" "${H}/.local/share/amethystora/agent-profiles"
check "the security reader reads a profile's settings and names it" bash -c "
    runuser -u ${TEST_USER} -- env HOME=${H} /usr/libexec/amethystora-security-reader agent-config | grep -q 'agent-profiles/vmlab-work/.claude/settings.json turns'"
# Each table login, under every profile, as the watcher's rules glob it, finds the one planted there
found=""
while read -r login; do
    for file in "${H}"/.local/share/amethystora/agent-profiles/*/${login}; do [[ -f ${file} ]] && found+="${file} "; done
done < <(awk '$1 == "login" { print $3 }' /usr/share/amethystora/agent-paths)
if [[ ${found} == *vmlab-work/.claude/.credentials.json* ]] && grep -q 'agent-profiles/\*/' /usr/libexec/amethystora-audit-home-rules; then
    ok "the watcher's credential rules take a profile's login"
else
    not_ok "the watcher's credential rules take a profile's login" "${found}"
fi
# The shells' hook
out="$(user_script hook <<'EOF'
ame agent hook on >/dev/null
cd ~/vmlab-work/api && bash -ic 'echo "bash=$CLAUDE_CONFIG_DIR $(type -t claude)"' 2>/dev/null | tail -n 1
cd ~/vmlab-work/api && zsh -ic 'echo "zsh=$CLAUDE_CONFIG_DIR"' 2>/dev/null | tail -n 1
cd ~/vmlab-work/api && fish -ic 'echo "fish=$CLAUDE_CONFIG_DIR"' 2>/dev/null | tail -n 1
ame agent hook off >/dev/null
cd ~/vmlab-work/api && bash -ic 'echo "off=${CLAUDE_CONFIG_DIR:-none}"' 2>/dev/null | tail -n 1
EOF
)"
for shell in bash zsh fish; do
    grep -q "${shell}=${H}/.local/share/amethystora/agent-profiles/vmlab-work/.claude" <<<"${out}" &&
        ok "the hook in ${shell} follows the folder" || not_ok "the hook in ${shell} follows the folder" "${out}"
done
grep -q "bash=.* function" <<<"${out}" && ok "the hook wraps an agent's command" || not_ok "the hook wraps an agent's command" "${out}"
grep -q "off=none" <<<"${out}" && ok "off, the hook does nothing" || not_ok "off, the hook does nothing" "${out}"
# Profiles fail closed, with a stand-in claude that says what it was given: a key from the shell never reaches a launch on
# another profile, a folder whose profile is gone starts nothing, and with the hook on a profile given to the folder holds
# for the next command typed there, with no cd
out="$(user_script failclosed <<'EOF'
mkdir -p ~/vmlab-bin ~/vmlab-later ~/vmlab-gone
printf '#!/usr/bin/bash\necho "standin=${AMETHYSTORA_AGENT_NAME:-plain} key=${ANTHROPIC_API_KEY:-none} dir=${CLAUDE_CONFIG_DIR:-none}"\n' >~/vmlab-bin/claude
chmod 0755 ~/vmlab-bin/claude
export PATH=~/vmlab-bin:${PATH}
cd ~/vmlab-work/api && ANTHROPIC_API_KEY=vmlab-key /usr/libexec/amethystora-agent-tools agent-run --agent claude --quiet -- claude | sed 's/^/work-/'
cd ~/vmlab-later && ANTHROPIC_API_KEY=vmlab-key /usr/libexec/amethystora-agent-tools agent-run --agent claude --quiet -- claude | sed 's/^/home-/'
ame agent profile add vmlab-gone >/dev/null
ame agent profile use vmlab-gone ~/vmlab-gone >/dev/null
rm -rf ~/.local/share/amethystora/agent-profiles/vmlab-gone
cd ~/vmlab-gone && /usr/libexec/amethystora-agent-tools agent-run --agent claude --quiet -- claude 2>&1 | sed 's/^/gone-/'
echo "gone-status=${PIPESTATUS[0]}"
# A hooked shell that goes from a profile's folder into one whose profile is gone keeps nothing of the last one's account, and
# keeps a CLAUDE_CONFIG_DIR of the person's own
ame agent hook on >/dev/null
cd ~/vmlab-work/api && bash -ic 'echo "stale-before=${CLAUDE_CONFIG_DIR:-none}"; cd ~/vmlab-gone; __amethystora_agent_follow
echo "stale-dir=${CLAUDE_CONFIG_DIR:-none} profile=${AMETHYSTORA_AGENT_PROFILE:-none}"
export CLAUDE_CONFIG_DIR=~/vmlab-mine; __amethystora_agent_follow; echo "stale-own=${CLAUDE_CONFIG_DIR:-none}"' 2>/dev/null | grep "^stale-"
ame agent hook off >/dev/null
ame agent profile use default ~/vmlab-gone >/dev/null
ame agent hook on >/dev/null
cd ~/vmlab-later && bash -ic 'PATH=~/vmlab-bin:${PATH}; export ANTHROPIC_API_KEY=vmlab-key
claude | sed "s/^/before-/"
ame agent profile use vmlab-work . >/dev/null
claude | sed "s/^/after-/"
ame agent profile use default . >/dev/null' 2>/dev/null
ame agent hook off >/dev/null
rm -rf ~/vmlab-bin ~/vmlab-later ~/vmlab-gone
EOF
)"
WORK_CLAUDE="${H}/.local/share/amethystora/agent-profiles/vmlab-work/.claude"
grep -qx "work-standin=claude key=none dir=${WORK_CLAUDE}" <<<"${out}" &&
    ok "a key from the shell is not given to a launch on another profile" || not_ok "a key from the shell is not given to a launch on another profile" "${out}"
grep -qx "home-standin=claude key=vmlab-key dir=none" <<<"${out}" &&
    ok "the home's profile keeps the shell's key" || not_ok "the home's profile keeps the shell's key" "${out}"
grep -qx "gone-status=2" <<<"${out}" && grep -q "^gone-.*ame agent profile use default" <<<"${out}" && ! grep -q "^gone-standin" <<<"${out}" &&
    ok "a folder on a removed profile starts nothing" || not_ok "a folder on a removed profile starts nothing" "${out}"
grep -qx "stale-before=${WORK_CLAUDE}" <<<"${out}" && grep -qx "stale-dir=none profile=?" <<<"${out}" && grep -qx "stale-own=${H}/vmlab-mine" <<<"${out}" &&
    ok "a hooked shell in a folder on a removed profile keeps nothing of the last folder's account" ||
    not_ok "a hooked shell in a folder on a removed profile keeps nothing of the last folder's account" "${out}"
grep -qx "before-standin=claude key=vmlab-key dir=none" <<<"${out}" && grep -qx "after-standin=claude key=none dir=${WORK_CLAUDE}" <<<"${out}" &&
    ok "with the hook on, a profile given to the folder holds for the next typed command" ||
    not_ok "with the hook on, a profile given to the folder holds for the next typed command" "${out}"

# --- SANDBOX=always -----------------------------------------------------------------------------------------------------
echo "SANDBOX=always" >>"${CONF}"
out="$(user_script always <<EOF
cd ~/vmlab-code/site && ${TOOLS} agent-plan --agent claude --dir . | jq -r .sandbox
cd ~/vmlab-code/site && ${TOOLS} agent-plan --agent claude --sandbox no --dir . >/dev/null 2>&1; echo "no=\$?"
cd ~ && ${TOOLS} agent-plan --agent claude --dir . | jq -r '.sandbox // "plain"'
EOF
)"
cp -a "${OWN}/agent.conf.before" "${CONF}" 2>/dev/null || sed -i '/^SANDBOX=always$/d' "${CONF}"
[[ "$(sed -n 1p <<<"${out}")" == open ]] && ok "SANDBOX=always sandboxes a launch in a project" || not_ok "SANDBOX=always sandboxes a launch in a project" "${out}"
grep -q "no=2" <<<"${out}" && ok "SANDBOX=always refuses --no-sandbox in a project" || not_ok "SANDBOX=always refuses --no-sandbox in a project" "${out}"
[[ "$(sed -n 3p <<<"${out}")" == plain ]] && ok "SANDBOX=always leaves a launch from the home plain" || not_ok "SANDBOX=always leaves a launch from the home plain" "${out}"

# Everything put back
user_script cleanup <<'EOF' >/dev/null
rm -rf ~/vmlab-code ~/vmlab-work ~/vmlab-personal ~/.ssh/id_vmlab ~/.cursor/vmlab-home-file ~/.claude/vmlab
rm -rf ~/.local/share/amethystora/agent-profiles/vmlab-work ~/.local/share/amethystora/agent-profiles/vmlab-home
rm -f ~/.config/amethystora/agent-profiles.json ~/.config/amethystora/agent-sandbox.json ~/.config/amethystora/agent-hook
EOF
finish
