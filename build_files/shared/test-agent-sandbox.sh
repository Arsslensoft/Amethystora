#!/usr/bin/bash
# Profiles and the sandbox of the AI agents (plans/done/PLAN-agent-accounts.md, plans/done/PLAN-agent-sandbox.md), against a stand-in
# home, from 20-tests.sh. Nothing here runs bubblewrap, which the image's build may not give namespaces: the recipe is held to
# what it says (`sandbox show --json`, the same function `agent-run` runs), and tests/vm/suites/77-agent-sandbox.sh runs it.
set -euo pipefail

# Needs the tool program's newer subcommands (profile, sandbox, agent-run): in the Unit and Integration workflows, which run the last
# published image with only this change's system_files over it, this waits for the image that has them (tests/ci/in-image.sh).
# Asked of the program's own words, as its usage line lists neither: looking there skipped all of this every time (found 2026-12-23).
# An older one cannot read this change's agent-paths either
if ! grep -qaF 'container-watch' /usr/libexec/amethystora-agent-tools; then
    echo "::warning::test-agent-sandbox.sh waits for an image whose amethystora-agent-tools has the container mode"
    exit 0
fi

TOOLS=/usr/libexec/amethystora-agent-tools
TABLE=/usr/share/amethystora/agent-paths
CREDENTIALS=/usr/share/amethystora/credential-files
fail() { echo "test-agent-sandbox: $*" >&2; exit 1; }

# The table names every agent the launcher offers, each with its way and its folder; every login is a credential the watcher
# watches and the sandbox hides; the watcher's rules read both files
mapfile -t agents < <(sed -n 's/^AGENTS=(\(.*\))$/\1/p' /usr/bin/amethystora-agent | tr ' ' '\n')
[[ ${#agents[@]} -eq 6 ]] || fail "the launcher's AGENTS"
for agent in "${agents[@]}"; do
    awk -v a="${agent}" '$1 == "way" && $2 == a { found = 1 } END { exit !found }' "${TABLE}" || fail "${agent} has no way line"
    awk -v a="${agent}" '$1 == "dir" && $2 == a { found = 1 } END { exit !found }' "${TABLE}" || fail "${agent} has no dir line"
done
while read -r login; do
    grep -qxF -- "${login}" "${CREDENTIALS}" || fail "${login} is in the table but not in credential-files"
done < <(awk '$1 == "login" { print $3 }' "${TABLE}")
grep -q '/usr/share/amethystora/credential-files' /usr/libexec/amethystora-audit-home-rules || fail "the watcher's rules do not read credential-files"
grep -q 'agent-profiles/\*/' /usr/libexec/amethystora-audit-home-rules || fail "the watcher's rules do not read each profile's logins"
test -s /usr/share/amethystora/agent-sandbox.bpf || fail "the sandbox's seccomp filter is missing"
test -x /usr/bin/bwrap || fail "bubblewrap is missing"
# The build caches and the agent's memory are each a layer of the launch's own, on disk (--overlay-src, --overlay: bubblewrap 0.10)
[[ "$(/usr/bin/bwrap --help 2>&1)" == *"--overlay RWSRC"* ]] || fail "bubblewrap has no --overlay, which the sandbox's layers need"

# A stand-in home, outside /tmp (which a sandbox has its own of, and never takes a project from). The image's build has no
# /var/lib yet: what this makes there is taken away again, /var/lib with it, so that nothing is left in /var
[[ -d /var/lib ]] && MADE_VAR_LIB=false || MADE_VAR_LIB=true
BASE=/var/lib/amethystora-agent-sandbox-test
mkdir -p "${BASE}"
H="$(mktemp -d -p "${BASE}" home.XXXXXX)"
trap 'rm -rf "${BASE}"; [[ ${MADE_VAR_LIB} == false ]] || rmdir /var/lib 2>/dev/null' EXIT
export HOME="${H}" XDG_CONFIG_HOME="${H}/.config" XDG_STATE_HOME="${H}/.local/state" XDG_CACHE_HOME="${H}/.cache" XDG_RUNTIME_DIR="${H}/run"
unset AMETHYSTORA_AGENT_PROFILE AMETHYSTORA_AGENT_PROFILE_PIN CLAUDE_CONFIG_DIR CODEX_HOME
mkdir -p "${H}/run" "${H}/work/api" "${H}/workshop" "${H}/code/site/.git/hooks" "${H}/code/site/src" "${H}/.ssh" "${H}/.cursor" "${H}/.config/x"
echo key >"${H}/.ssh/id_ed25519"
echo "[core]" >"${H}/code/site/.git/config"

# Profiles: made, bound to a folder, picked by the longest real path, never by a name that only begins the same
"${TOOLS}" profile add work >/dev/null
! "${TOOLS}" profile add default 2>/dev/null || fail "default became a profile"
! "${TOOLS}" profile add 'Bad/Name' 2>/dev/null || fail "a bad name became a profile"
"${TOOLS}" profile use work "${H}/work" >/dev/null
[[ "$("${TOOLS}" profile which "${H}/work/api")" == "work (the folder's)" ]] || fail "the folder's profile"
[[ "$("${TOOLS}" profile which "${H}/workshop")" == "default (the home's)" ]] || fail "a folder that only begins the same"
ln -s "${H}/work" "${H}/link"
[[ "$("${TOOLS}" profile which "${H}/link/api")" == "work (the folder's)" ]] || fail "a link into the folder"
[[ "$(AMETHYSTORA_AGENT_PROFILE_PIN=default "${TOOLS}" profile which "${H}/work/api")" == "default (the terminal's)" ]] || fail "the pin"
! AMETHYSTORA_AGENT_PROFILE_PIN=nope "${TOOLS}" profile which "${H}/work/api" 2>/dev/null || fail "a pin that is not a profile"
plan="$("${TOOLS}" agent-plan --agent claude --dir "${H}/work/api")"
jq -e --arg dir "${H}/.local/share/amethystora/agent-profiles/work/.claude" \
    '.profile == "work" and .env.CLAUDE_CONFIG_DIR == $dir and .login == ".local/share/amethystora/agent-profiles/work/.claude/.credentials.json" and .wrapped == false' \
    <<<"${plan}" >/dev/null || fail "the plan of a way-1 profile: ${plan}"
jq -e '.wrapped == true' <<<"$("${TOOLS}" agent-plan --agent cursor-agent --dir "${H}/work/api")" >/dev/null || fail "a way-2 profile is not wrapped"
! "${TOOLS}" agent-plan --agent copilot --dir "${H}/work/api" 2>/dev/null || fail "Copilot CLI got a profile"
# The hook's lines for a folder, quoted
# (what it prints is taken whole first: grep -q stops reading at its match, and the program, writing its next line to a
# closed pipe, then fails the pipe: seen once on a loaded machine, 2026-12-23, when this script first ran at all)
grep -qx "export CLAUDE_CONFIG_DIR='${H}/.local/share/amethystora/agent-profiles/work/.claude'" <<<"$("${TOOLS}" profile env --shell bash --dir "${H}/work/api")" ||
    fail "the hook's variable"
grep -qx "set -gx AMETHYSTORA_AGENT_PROMPT 'work'" <<<"$("${TOOLS}" profile env --shell fish --dir "${H}/work/api")" || fail "the hook's prompt, for fish"
# ...and the shells' functions only while the hook is on
bash --norc --noprofile -ic "source /usr/share/amethystora/agent-hook/hook.sh; ! type -t claude >/dev/null" 2>/dev/null || fail "the hook ran while off"
touch "${H}/.config/amethystora/agent-hook"
[[ "$(cd "${H}/work/api" && bash --norc --noprofile -ic 'source /usr/share/amethystora/agent-hook/hook.sh; echo "$(type -t claude) ${CLAUDE_CONFIG_DIR}"' 2>/dev/null)" == "function ${H}/.local/share/amethystora/agent-profiles/work/.claude" ]] ||
    fail "the hook in bash"
# A running session on a profile keeps it from being removed; the session's own file says its agent and profile
mkdir -p "${H}/run/amethystora/agent-sessions"
echo "{\"pid\": $$, \"agent\": \"claude\", \"profile\": \"work\", \"started\": 1}" >"${H}/run/amethystora/agent-sessions/$$"
"${TOOLS}" profile in-use work >/dev/null || fail "a running session is not seen"
[[ "$("${TOOLS}" profile running)" == "$$: Claude Code · work, since"* ]] || fail "the running sessions"
rm "${H}/run/amethystora/agent-sessions/$$"
! "${TOOLS}" profile in-use work >/dev/null || fail "an ended session is still seen"
# The security reader reads a profile's settings as the home's, and names the profile
mkdir -p "${H}/.local/share/amethystora/agent-profiles/work/.claude"
echo '{"permissions": {"defaultMode": "bypassPermissions"}}' >"${H}/.local/share/amethystora/agent-profiles/work/.claude/settings.json"
/usr/libexec/amethystora-security-reader agent-config | jq -e 'select(.tactic == "Defense Impairment") | select(.text | startswith("~/.local/share/amethystora/agent-profiles/work/.claude/settings.json"))' \
    >/dev/null || fail "the reader did not look into the profile"

# The sandbox: the project is the repository, never the home, a dot-folder of it or a hidden place; its keys hidden, the other
# agents' folders hidden, the repository's hooks and settings read-only after the project is bound, the filter given
"${TOOLS}" sandbox use "${H}/code" >/dev/null
! "${TOOLS}" sandbox use "${H}" 2>/dev/null || fail "the home got a rule"
shown="$("${TOOLS}" sandbox show --agent claude --dir "${H}/code/site/src" --json)"
jq -e --arg h "${H}" '.sandbox == "open" and .project == "\($h)/code/site" and (.hidden | index("\($h)/.ssh")) and (.hidden | index("\($h)/.cursor"))
    and (.writable | index("\($h)/code/site")) and (.writable | index("\($h)/.claude"))' <<<"${shown}" >/dev/null || fail "the recipe's places: ${shown}"
command="$(jq -r .command <<<"${shown}")"
[[ ${command} == *"--bind ${H}/code/site ${H}/code/site "*"--ro-bind ${H}/code/site/.git/hooks ${H}/code/site/.git/hooks "* ]] || fail "hooks read-only after the project"
[[ ${command} == *"--ro-bind ${H}/code/site/.git/config ${H}/code/site/.git/config "* ]] || fail "the repository's settings"
[[ ${command} == *"--tmpfs ${H}/.ssh "*"--remount-ro ${H}/.ssh "* ]] || fail ".ssh hidden and read-only"
[[ ${command} == *" --seccomp 9 "* && ${command} == *" --unshare-pid "* && ${command} != *"--share-net"* ]] || fail "the filter and the namespaces"
[[ ${command} == *"--tmpfs /run "* && ${command} != *"/run/user/"*"/bus"* ]] || fail "the bus"
# A closed sandbox replaces the home
[[ "$("${TOOLS}" sandbox show --agent claude --dir "${H}/code/site" --sandbox closed --json | jq -r .command)" == *"--tmpfs ${H} "* ]] || fail "a closed sandbox"
# A .git is a file of the folder's: one that names the home, which would then be bound over the hiding, stops the launch
# (an image from before this check accepts it: the Unit and Integration workflows run the published tools)
if [[ "$("${TOOLS}" closed 2>&1 || true)" == *"closed run|"* ]]; then
    mkdir -p "${H}/code/borrowed"
    echo "gitdir: ${H}" >"${H}/code/borrowed/.git"
    jq -e --arg home "${H}" '((.error // .refused) | type == "string" and contains($home + " as this folder")) and (has("command") or has("writable") | not)' \
        <<<"$("${TOOLS}" sandbox show --agent claude --dir "${H}/code/borrowed" --sandbox closed --json)" >/dev/null ||
        fail "a .git that names the home was taken"
    rm -rf "${H}/code/borrowed"
fi
# A build cache is a layer of the launch's own, never writable: a package changed there would run at the next plain build
mkdir -p "${H}/.cargo/registry"
shown="$("${TOOLS}" sandbox show --agent claude --dir "${H}/code/site/src" --json)"
command="$(jq -r .command <<<"${shown}")"
[[ ${command} == *"--overlay-src ${H}/.cargo/registry --overlay ${H}/.cache/amethystora/agent-sandbox/"*"/upper ${H}/.cache/amethystora/agent-sandbox/"*"/work ${H}/.cargo/registry "* ]] ||
    fail "the cache a layer on disk: ${command}"
[[ ${command} != *"--tmp-overlay"* ]] || fail "a layer in memory: ${command}"
[[ ${command} != *"--bind ${H}/.cargo/registry "* ]] || fail "the cache bound writable"
jq -e --arg h "${H}" '.writable | index("\($h)/.cargo/registry") | not' <<<"${shown}" >/dev/null || fail "the cache said writable"
# Claude Code's projects a layer, this project's folder in it (and the launch's) the real one, its memory a layer again, the
# shell's snapshots a layer, the editor's connection an empty folder of its own
name="${H}/code/site"
name="${name//[^a-zA-Z0-9]/-}"
below="${H}/code/site/src"
below="${below//[^a-zA-Z0-9]/-}"
P="${H}/.claude/projects"
[[ ${command} == *"--overlay-src ${P} --overlay "*"/work ${P} "*"--bind ${P}/${name} ${P}/${name} "*"--overlay-src ${P}/${name}/memory --overlay "*"/work ${P}/${name}/memory "* ]] ||
    fail "Claude Code's memory: ${command}"
[[ ${command} == *"--bind ${P}/${below} ${P}/${below} "* ]] || fail "the launch's own folder of projects"
[[ ${command} == *"--overlay-src ${H}/.claude/shell-snapshots --overlay "*"/work ${H}/.claude/shell-snapshots "* ]] || fail "the shell's snapshots"
[[ ${command} == *"--tmpfs ${H}/.claude/ide "* && ${command} == *"--tmpfs ${H}/.claude/sessions "* ]] || fail "the editor's connection and the other sessions"
# What its settings run and what its instructions bring in, read-only, the folder on the way a mount of its own first
mkdir -p "${H}/.claude/scripts"
echo x >"${H}/.claude/statusline.sh"
echo x >"${H}/.claude/scripts/guard.sh"
echo x >"${H}/.claude/RTK.md"
echo '{"statusLine": {"type": "command", "command": "bash ~/.claude/statusline.sh"}, "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "$HOME/.claude/scripts/guard.sh"}]}]}}' \
    >"${H}/.claude/settings.json"
echo 'Read @RTK.md' >"${H}/.claude/CLAUDE.md"
command="$("${TOOLS}" sandbox show --agent claude --dir "${H}/code/site" --json | jq -r .command)"
for file in statusline.sh scripts/guard.sh RTK.md; do
    [[ ${command} == *"--ro-bind ${H}/.claude/${file} ${H}/.claude/${file} "* ]] || fail "${file}, which a later session runs or reads, is writable: ${command}"
done
[[ ${command} == *"--bind ${H}/.claude/scripts ${H}/.claude/scripts "*"--ro-bind ${H}/.claude/scripts/guard.sh "* ]] || fail "the folder on the way to a script"
# ...and a link there stops the launch, which a mount cannot hold
ln -s "${H}/.claude/scripts/guard.sh" "${H}/.claude/linked.sh"
echo '{"statusLine": {"command": "~/.claude/linked.sh"}}' >"${H}/.claude/settings.local.json"
jq -e '.refused | test("link")' <<<"$("${TOOLS}" sandbox show --agent claude --dir "${H}/code/site" --json)" >/dev/null || fail "a link to run was not refused"
rm -f "${H}/.claude/linked.sh" "${H}/.claude/settings.local.json"
# The secrets the table names hidden, in an open sandbox and inside a closed one's toolchains (git's own credentials file)
mkdir -p "${H}/.config/git" "${H}/.config/glab-cli" "${H}/.azure"
echo "[user]" >"${H}/.config/git/config"
for file in .config/git/credentials .pgpass .my.cnf .vault-token .cargo/credentials.toml .config/glab-cli/config.yml .azure/msal_token_cache.json; do
    echo secret >"${H}/${file}"
done
shown="$("${TOOLS}" sandbox show --agent claude --dir "${H}/code/site" --json)"
for place in .config/git/credentials .pgpass .my.cnf .vault-token .cargo/credentials.toml .config/glab-cli .azure; do
    jq -e --arg p "${H}/${place}" '.hidden | index($p)' <<<"${shown}" >/dev/null || fail "${place} is not hidden"
done
command="$("${TOOLS}" sandbox show --agent claude --dir "${H}/code/site" --sandbox closed --json | jq -r .command)"
[[ ${command} == *"--ro-bind ${H}/.config/git ${H}/.config/git "*"--ro-bind /dev/null ${H}/.config/git/credentials "* ]] ||
    fail "git's credentials inside a closed sandbox's toolchains: ${command}"
rm -rf "${H}/.config/git" "${H}/.config/glab-cli" "${H}/.azure" "${H}/.pgpass" "${H}/.my.cnf" "${H}/.vault-token" "${H}/.cargo/credentials.toml"
rm -f "${H}/.claude/settings.json" "${H}/.claude/CLAUDE.md" "${H}/.claude/RTK.md" "${H}/.claude/statusline.sh"
rm -rf "${H}/.claude/scripts"
# A script its settings name that is not there yet, and a folder of a PATH-like value, are held by an empty file read-only
# (made only at the launch, never by show); a link in a read-only folder to a place the agent writes stops the launch
echo '{"statusLine": {"command": "~/.claude/later.sh"}, "env": {"PATH": "~/.claude/bin:/usr/bin"}}' >"${H}/.claude/settings.json"
command="$("${TOOLS}" sandbox show --agent claude --dir "${H}/code/site" --json | jq -r .command)"
for file in later.sh bin; do
    [[ ${command} == *"--ro-bind ${H}/.claude/${file} ${H}/.claude/${file} "* ]] || fail "${file}, named but not there, is not held: ${command}"
done
[[ ! -e ${H}/.claude/later.sh ]] || fail "show made a file"
mkdir -p "${H}/.claude/hooks" "${H}/.claude/scripts"
echo x >"${H}/.claude/scripts/guard.sh"
ln -s "${H}/.claude/scripts/guard.sh" "${H}/.claude/hooks/guard.sh"
jq -e '.refused | test("link")' <<<"$("${TOOLS}" sandbox show --agent claude --dir "${H}/code/site" --json)" >/dev/null ||
    fail "a link in a read-only folder to where the agent writes was not refused"
rm -rf "${H}/.claude/hooks" "${H}/.claude/scripts" "${H}/.claude/settings.json"
# A project inside a build cache (Go's is not a dot-folder) would lose every change with the cache's layer: refused
mkdir -p "${H}/go/pkg/mod/example.org/x"
jq -e '.refused | test("inside the build cache")' <<<"$("${TOOLS}" sandbox show --agent claude --dir "${H}/go/pkg/mod/example.org/x" --sandbox open --json)" >/dev/null ||
    fail "a project inside a build cache"
rm -rf "${H}/go"
# Never a project that is the home, a dot-folder of it, or above it
! "${TOOLS}" agent-plan --agent claude --sandbox open --dir "${H}" 2>/dev/null || fail "the home as a project"
! "${TOOLS}" agent-plan --agent claude --sandbox open --dir "${H}/.config/x" 2>/dev/null || fail "a dot-folder as a project"
! "${TOOLS}" agent-plan --agent claude --sandbox open --dir / 2>/dev/null || fail "/ as a project"
# The places in its own folder where an agent keeps programs that its next plain start runs (audit 2026-12-23, A-4): a layer of
# the launch's own where it must still write them, read-only where its installer puts them, and none of them bound writable
mkdir -p "${H}/.gemini/bin" "${H}/.gemini/antigravity-cli/bin" "${H}/.gemini/antigravity-cli/builtin" "${H}/.cache/opencode" \
    "${H}/.local/share/opencode/bin" "${H}/.copilot/pkg" "${H}/.claude/local"
while read -r kind agent place; do
    awk -v k="${kind}" -v a="${agent}" -v p="${place}" '$1 == k && $2 == a && $3 == p { found = 1 } END { exit !found }' "${TABLE}" ||
        fail "the table has no ${kind} line for ${agent}'s ${place}"
    command="$("${TOOLS}" sandbox show --agent "${agent}" --dir "${H}/code/site" --json | jq -r '.command // .refused')"
    if [[ ${kind} == layer ]]; then
        [[ ${command} == *"--overlay-src ${H}/${place} --overlay "*"/work ${H}/${place} "* || ${command} == *"--overlay-src ${H}/${place} --overlay "*"/work ${H}/${place}/ "* ]] ||
            fail "${agent}'s ${place}, which its next plain start runs, is no layer: ${command}"
    else
        [[ ${command} == *" --ro-bind ${H}/${place} ${H}/${place} "* ]] || fail "${agent}'s ${place}, its own program, is not read-only: ${command}"
    fi
    # (Opencode's cache is a folder of its own whole: bound, then the layer over it)
    [[ ${place} == .cache/opencode || ${command} != *" --bind ${H}/${place} ${H}/${place} "* ]] || fail "${agent}'s ${place} is bound writable: ${command}"
done <<'LINES'
layer agy .gemini/bin
layer agy .gemini/antigravity-cli/bin
layer agy .gemini/antigravity-cli/builtin
layer opencode .cache/opencode
layer opencode .local/share/opencode/bin
layer copilot .copilot/pkg
program claude .claude/local
LINES
rm -rf "${H}/.gemini" "${H}/.cache/opencode" "${H}/.local/share/opencode" "${H}/.copilot" "${H}/.claude/local"
# A layer holds a place that is not there yet, which a program line does not: before Copilot's first update it has no pkg, and
# one a sandbox made there would be what its next plain start runs
command="$("${TOOLS}" sandbox show --agent copilot --dir "${H}/code/site" --json | jq -r '.command // .refused')"
[[ ${command} == *"--overlay-src ${H}/.copilot/pkg --overlay "*"/work ${H}/.copilot/pkg "* ]] || fail "copilot's pkg is not held while it is not there: ${command}"
# What a project's own files say of its repository (audit 2026-12-23, A-1), and a link on a path that is mounted (A-3). An
# earlier sandboxed launch could have written each of these, to have the next one given a folder outside the project to write
# or a mount made where a link leads: the launch is refused, by show and by the launch itself, with no recipe that names the
# folder, and SANDBOX=always never starts it plain instead. A real worktree and a real submodule still get their repository.
# This needs the tool program that refuses them. The image's build has its own, and 20-tests.sh says so
# (AMETHYSTORA_TEST_OWN_TOOLS=1): there nothing is skipped, so a refusal that is reworded or taken out fails the build. The
# Unit and Integration workflows run the last published image's program, which may not have them yet: there, and only
# there, the program is asked by the words of its refusals, and this waits for the image built from this change
if [[ ${AMETHYSTORA_TEST_OWN_TOOLS:-} == 1 ]] ||
    { grep -qaF 'nothing there says that it is' "${TOOLS}" && grep -qaF 'is a link in this project' "${TOOLS}" && grep -qaF 'has a .git of its own' "${TOOLS}" &&
        grep -qaF 'the likely cause is a stray' "${TOOLS}"; }; then
    R="${H}/repos"
    AWAY="${H}/.config/autostart"
    CONF=/etc/amethystora/agent.conf
    mkdir -p "${R}" "${AWAY}" /etc/amethystora
    # The administrator's SANDBOX=always for these launches, the file put back as it was whatever happens
    [[ -e ${CONF} ]] && cp -a "${CONF}" "${BASE}/agent.conf.before"
    conf_back() { if [[ -e ${BASE}/agent.conf.before ]]; then cp -a "${BASE}/agent.conf.before" "${CONF}"; else rm -f "${CONF}"; fi; }
    trap 'conf_back; rm -rf "${BASE}"; [[ ${MADE_VAR_LIB} == false ]] || rmdir /var/lib 2>/dev/null' EXIT
    printf '\nSANDBOX=always\n' >>"${CONF}"
    repo() {
        { git -c init.defaultBranch=main init -q "$1" && git -C "$1" -c user.name=test -c user.email=test@example.org commit -q --allow-empty -m first; } ||
            fail "git made no repository in $1"
    }
    # not_taken DIR WHAT: no recipe for a launch in DIR and none run, by an option, by the folder's rule or by SANDBOX=always
    not_taken() {
        local dir="$1" what="$2" shown said status=0
        shown="$("${TOOLS}" sandbox show --agent claude --dir "${dir}" --sandbox open --json)" || true
        jq -e '((.error // .refused) | type == "string") and (has("command") or has("writable") | not)' <<<"${shown}" >/dev/null ||
            fail "${what}: show gave a recipe: ${shown}"
        said="$("${TOOLS}" agent-run --agent claude --dir "${dir}" --quiet -- touch "${H}/ran" 2>&1)" || status=$?
        [[ ${status} -eq 2 && ! -e ${H}/ran ]] || fail "${what}: SANDBOX=always did not refuse the launch (${status}): ${said}"
        said="$("${TOOLS}" agent-plan --agent claude --dir "${dir}" 2>/dev/null)" || true
        [[ ${said} != *'"wrapped": false'* && ${said} != *'"wrapped":false'* ]] || fail "${what}: SANDBOX=always planned a plain launch: ${said}"
    }
    # A commondir in a real repository, and a .git file, each naming a folder of the home
    repo "${R}/common"
    echo "${AWAY}" >"${R}/common/.git/commondir"
    not_taken "${R}/common" "a commondir naming a folder of the home"
    mkdir -p "${R}/pointer"
    echo "gitdir: ${AWAY}" >"${R}/pointer/.git"
    not_taken "${R}/pointer" "a .git file naming a folder of the home"
    # ...and one naming a folder in the agent's own, dressed as this project's repository kept apart
    mkdir -p "${R}/dressed" "${H}/.claude/kept/objects" "${H}/.claude/kept/refs"
    echo "ref: refs/heads/main" >"${H}/.claude/kept/HEAD"
    printf '[core]\n\tworktree = %s\n' "${R}/dressed" >"${H}/.claude/kept/config"
    echo "gitdir: ${H}/.claude/kept" >"${R}/dressed/.git"
    not_taken "${R}/dressed" "a .git file naming a folder of the agent's own"
    rm -rf "${H}/.claude/kept"
    # worktrees as a link, through which every folder of ~/.config would be bound writable
    repo "${R}/linked"
    ln -s ../../../.config "${R}/linked/.git/worktrees"
    not_taken "${R}/linked" "a repository's worktrees as a link"
    # A project in a folder that is only named worktrees, whose own files say the folder above is its repository; and a launch
    # in that folder itself
    mkdir -p "${R}/worktrees/feature" "${R}/worktrees/x"
    echo "gitdir: ." >"${R}/worktrees/feature/.git"
    echo "${R}/worktrees/feature/.git" >"${R}/worktrees/feature/gitdir"
    not_taken "${R}/worktrees/feature" "a project under a folder named worktrees"
    echo "gitdir: x" >"${R}/worktrees/.git"
    echo "${R}/worktrees/.git" >"${R}/worktrees/x/gitdir"
    not_taken "${R}/worktrees" "a launch in a folder named worktrees"
    # A link where an agent's settings in the project are held read-only, and where git's settings of a worktree are
    repo "${R}/mcp"
    ln -s ../../.ssh/id_ed25519 "${R}/mcp/.mcp.json"
    not_taken "${R}/mcp" "a link at the project's .mcp.json"
    rm "${R}/mcp/.mcp.json"
    ln -s ../../../.ssh/id_ed25519 "${R}/mcp/.git/config.worktree"
    not_taken "${R}/mcp" "a link at .git/config.worktree"
    rm "${R}/mcp/.git/config.worktree"
    # Taken as before: the repository with the links gone, a worktree git made, a submodule, and one with a sparse checkout
    # (its settings then say its work tree in config.worktree)
    taken() {
        local dir="$1" repository="$2" what="$3" shown
        shown="$("${TOOLS}" sandbox show --agent claude --dir "${dir}" --json)" || fail "${what}: ${shown}"
        jq -e --arg d "${dir}" --arg r "${repository}" '.sandbox == "open" and .project == $d and (.writable | index($d)) and (.writable | index($r))' <<<"${shown}" >/dev/null ||
            fail "${what}: ${shown}"
        [[ "$(jq -r .command <<<"${shown}")" == *" --bind ${repository} ${repository} "*" --ro-bind ${repository}/config ${repository}/config "* ]] ||
            fail "${what}: its repository's settings are not read-only after it is bound: ${shown}"
        [[ ${shown} != *"${AWAY}"* ]] || fail "${what}: ${AWAY} is in its recipe"
    }
    jq -e --arg d "${R}/mcp" '.project == $d and (.writable | index($d)) and (has("refused") | not)' \
        <<<"$("${TOOLS}" sandbox show --agent claude --dir "${R}/mcp" --json)" >/dev/null || fail "a repository whose links are gone"
    repo "${R}/main"
    git -C "${R}/main" worktree add -q "${R}/tree" || fail "git worktree add"
    taken "${R}/tree" "${R}/main/.git" "a worktree made by git worktree add"
    repo "${R}/lib"
    repo "${R}/super"
    git -C "${R}/super" -c protocol.file.allow=always submodule --quiet add "${R}/lib" lib >/dev/null 2>&1 || fail "git submodule add"
    taken "${R}/super/lib" "${R}/super/.git/modules/lib" "a submodule"
    git -C "${R}/super/lib" sparse-checkout set docs >/dev/null 2>&1 || fail "git sparse-checkout"
    taken "${R}/super/lib" "${R}/super/.git/modules/lib" "a submodule with a sparse checkout"
    # A repository kept apart (--separate-git-dir): git writes nothing there that names the project, so it is refused, with the
    # command that says so once; after it, taken
    git -c init.defaultBranch=main init -q --separate-git-dir "${R}/apart.git" "${R}/apart" || fail "git init --separate-git-dir"
    not_taken "${R}/apart" "a repository kept apart that does not name its project"
    said="$("${TOOLS}" agent-plan --agent claude --dir "${R}/apart" 2>&1)" || true
    [[ ${said} == *"git --git-dir=${R}/apart.git config core.worktree ${R}/apart"* ]] || fail "the refusal of a repository kept apart does not give its command: ${said}"
    git --git-dir="${R}/apart.git" config core.worktree "${R}/apart"
    taken "${R}/apart" "${R}/apart.git" "a repository kept apart, once it names its project"
    # What the far side says of itself is the word of whoever could write there, and an agent sandboxed in an earlier launch
    # could (the second review). The same project, started in a subfolder: launch 1 has the top B, and leaves settings in B
    # that name B/sub as their work tree and a .git in B/sub that names B. Launch 2, the same command, would have all of B
    # to write, its .git/hooks and its .claude with it
    repo "${R}/b"
    mkdir -p "${R}/b/sub" "${R}/b/x" "${R}/b/y"
    printf '[core]\n\tworktree = %s\n' "${R}/b/sub" >"${R}/b/config"
    echo "gitdir: .." >"${R}/b/sub/.git"
    not_taken "${R}/b/sub" "a repository's top named as the repository of a folder in it"
    said="$("${TOOLS}" agent-plan --agent claude --dir "${R}/b/sub" 2>&1)" || true
    [[ ${said} == *"holds this one"* && ${said} != *"config core.worktree"* ]] || fail "the refusal of a repository's top named by a folder in it: ${said}"
    # ...or B dressed up as a repository with B/sub as its worktree
    mkdir -p "${R}/b/objects" "${R}/b/refs" "${R}/b/worktrees/w"
    echo "ref: refs/heads/main" >"${R}/b/HEAD"
    echo "${R}/b/sub/.git" >"${R}/b/worktrees/w/gitdir"
    echo "../.." >"${R}/b/worktrees/w/commondir"
    echo "gitdir: ../worktrees/w" >"${R}/b/sub/.git"
    not_taken "${R}/b/sub" "a repository's top dressed up as the repository of a folder in it"
    said="$("${TOOLS}" agent-plan --agent claude --dir "${R}/b/sub" 2>&1)" || true
    [[ ${said} == *".git of its own"* ]] || fail "the refusal of a project dressed up as a repository: ${said}"
    rm "${R}/b/sub/.git"
    # ...or a folder of B's work tree named by a folder beside it, which would be given with what B holds in it
    printf '[core]\n\tworktree = ../y\n' >"${R}/b/x/config"
    echo "gitdir: ../x" >"${R}/b/y/.git"
    not_taken "${R}/b/y" "a folder in a repository's work tree named as a repository"
    rm "${R}/b/y/.git"
    jq -e --arg d "${R}/b" '.project == $d and (.writable | index($d)) and (has("refused") | not)' \
        <<<"$("${TOOLS}" sandbox show --agent claude --dir "${R}/b/sub" --json)" >/dev/null || fail "the repository's top, with what was left in it gone"
    # Across two projects: launch 1, in `other`, which has no repository, dresses it up as one with `plain` as its worktree.
    # With a .git of its own `other` is a project, refused. With none it is what a bare repository looks like and is taken:
    # the settings an agent started in `other` would read are then held there as the project's own are
    mkdir -p "${R}/other/objects" "${R}/other/refs" "${R}/other/worktrees/w" "${R}/plain"
    echo "ref: refs/heads/main" >"${R}/other/HEAD"
    echo "${R}/plain/.git" >"${R}/other/worktrees/w/gitdir"
    echo "../.." >"${R}/other/worktrees/w/commondir"
    echo "{}" >"${R}/other/.mcp.json"
    echo "gitdir: ${R}/other/worktrees/w" >"${R}/plain/.git"
    mkdir "${R}/other/.git"
    not_taken "${R}/plain" "another project dressed up as this one's repository"
    rmdir "${R}/other/.git"
    taken_beside() {
        local dir="$1" beside="$2" what="$3" shown line
        shown="$("${TOOLS}" sandbox show --agent claude --dir "${dir}" --json)" || fail "${what}: ${shown}"
        for line in .claude .mcp.json; do
            [[ "$(jq -r '.command // .refused' <<<"${shown}")" == *" --bind ${beside} ${beside} "*" --ro-bind ${beside}/${line} ${beside}/${line} "* ]] ||
                fail "${what}: ${line} is not held in ${beside} after it is bound: ${shown}"
        done
    }
    taken_beside "${R}/plain" "${R}/other" "a folder beside the project that reads as a bare repository"
    # The .bare layout: a bare repository inside the project, named by the .git file beside it, its worktrees beside it. A
    # launch at the top has the project and no more, with the repository's settings held; one in a worktree has that repository
    mkdir -p "${R}/layout"
    git clone -q --bare "${R}/main" "${R}/layout/.bare" || fail "git clone --bare"
    echo "gitdir: ./.bare" >"${R}/layout/.git"
    git -C "${R}/layout" worktree add -q "${R}/layout/tree" main || fail "git worktree add in the .bare layout"
    shown="$("${TOOLS}" sandbox show --agent claude --dir "${R}/layout" --json)" || fail "the .bare layout at its top: ${shown}"
    jq -e --arg d "${R}/layout" '.project == $d and .writable[0] == $d and (.writable | index($d + "/.bare") | not)' <<<"${shown}" >/dev/null &&
        [[ "$(jq -r .command <<<"${shown}")" == *" --ro-bind ${R}/layout/.bare/config ${R}/layout/.bare/config "* ]] || fail "the .bare layout at its top: ${shown}"
    taken "${R}/layout/tree" "${R}/layout/.bare" "a worktree beside the bare repository it is of"
    # ...and a submodule in that worktree, whose repository is in the worktree's own folder inside .bare: the .git at the top
    # names the folder that holds it (the third review: it was refused, and told to move git's own folder out)
    M="${R}/layout/.bare/worktrees/tree/modules/lib"
    mkdir -p "${M}/objects" "${M}/refs" "${R}/layout/tree/lib"
    echo "ref: refs/heads/main" >"${M}/HEAD"
    printf '[core]\n\tworktree = ../../../../../tree/lib\n' >"${M}/config"
    echo "gitdir: ../../.bare/worktrees/tree/modules/lib" >"${R}/layout/tree/lib/.git"
    taken "${R}/layout/tree/lib" "${M}" "a submodule in a worktree of the .bare layout"
    # A repository's folder that holds the project. A bare repository with its worktree inside it is taken while nothing
    # else is in it: a folder with no repository of its own that an agent dressed up as one, with a folder in it as its
    # worktree, reads the same, and every later launch there would be given all of it, with what is cloned into it after
    git clone -q --bare "${R}/main" "${R}/holds" || fail "git clone --bare"
    git -C "${R}/holds" worktree add -q "${R}/holds/tree" main || fail "git worktree add inside a bare repository"
    taken "${R}/holds/tree" "${R}/holds" "a worktree inside the bare repository it is of"
    mkdir -p "${R}/holds/api/.git/hooks"
    not_taken "${R}/holds/tree" "a repository's folder that holds the project and a clone beside it"
    said="$("${TOOLS}" agent-run --agent claude --sandbox open --dir "${R}/holds/tree" --quiet -- true 2>&1)" || true
    [[ ${said} == *"a folder that holds this one"*"${R}/holds/api is not that"* ]] || fail "the refusal of a repository's folder that holds more than git's: ${said}"
    rm -rf "${R}/holds/api"
    mkdir -p "${R}/dress/plain" "${R}/dress/objects" "${R}/dress/refs" "${R}/dress/worktrees/w"
    echo "ref: refs/heads/main" >"${R}/dress/HEAD"
    echo "${R}/dress/plain/.git" >"${R}/dress/worktrees/w/gitdir"
    echo "../.." >"${R}/dress/worktrees/w/commondir"
    echo "gitdir: ${R}/dress/worktrees/w" >"${R}/dress/plain/.git"
    not_taken "${R}/dress/plain" "a folder dressed up as a repository with a folder in it as its worktree"
    # A repository under a stray .git (a git init run one folder up by mistake) is refused as before, and the sentence
    # names that .git as the likely cause, and never tells to remove this project's own
    repo "${R}/stray"
    { git clone -q --bare "${R}/main" "${R}/stray/b.git" && git -C "${R}/stray/b.git" worktree add -q "${R}/stray/wt" main; } || fail "a bare repository and its worktree"
    not_taken "${R}/stray/wt" "a bare repository in the work tree of another"
    said="$("${TOOLS}" agent-plan --agent claude --dir "${R}/stray/wt" 2>&1)" || true
    [[ ${said} == *"the likely cause is a stray ${R}/stray/.git"* ]] || fail "the refusal under a stray .git does not name it: ${said}"
    # The refusal gives its command only where the command puts things right: for a bare repository elsewhere, git would
    # refuse to work there after it
    mkdir -p "${R}/points"
    echo "gitdir: ${R}/layout/.bare" >"${R}/points/.git"
    not_taken "${R}/points" "a .git file naming a bare repository elsewhere"
    said="$("${TOOLS}" agent-plan --agent claude --dir "${R}/points" 2>&1)" || true
    [[ ${said} == *"bare repository"* && ${said} != *"config core.worktree"* ]] || fail "the refusal for a bare repository gives a command that breaks it: ${said}"
    # A permission is the real path that was allowed. An agent sandboxed where it lies can put a link in its place: the rule
    # is then refused where it is read, with the commands that allow the path as it is now, and no launch is given the place
    # the link leads to
    mkdir -p "${R}/lib/build" "${R}/app"
    "${TOOLS}" sandbox allow "${R}/app" "write=${R}/lib/build" >/dev/null
    jq -e --arg p "${R}/lib/build" '.writable | index($p)' <<<"$("${TOOLS}" sandbox show --agent claude --dir "${R}/app" --json)" >/dev/null || fail "a second place to write"
    rmdir "${R}/lib/build"
    ln -s "${AWAY}" "${R}/lib/build"
    not_taken "${R}/app" "a permission whose path became a link"
    said="$("${TOOLS}" agent-plan --agent claude --dir "${R}/app" 2>&1)" || true
    [[ ${said} == *"ame agent sandbox disallow ${R}/app write=${R}/lib/build, then ame agent sandbox allow ${R}/app write=${AWAY}"* ]] ||
        fail "the refusal of a permission whose path became a link: ${said}"
    [[ ${said} != *"  "* ]] || fail "the refusal of a permission whose path became a link has a run of spaces: ${said}"
    "${TOOLS}" sandbox disallow "${R}/app" "write=${R}/lib/build" >/dev/null
    jq -e '(.writable | length) > 0 and (has("refused") | not)' <<<"$("${TOOLS}" sandbox show --agent claude --dir "${R}/app" --json)" >/dev/null || fail "the rule with the old permission taken away"
    "${TOOLS}" sandbox off "${R}/app" >/dev/null
    # The look at the mounts from inside, before the command starts (`mounted`): bubblewrap is not run here, so it is given a
    # list by hand, against this place's own mounts. /proc is a mount, as planned; with another inode noted (what a source
    # read through a link gives), or a place that is no mount of its own (what a mount that went where a link led leaves),
    # nothing starts
    listed() { printf '%s\0' "$@" end >"${BASE}/mounts"; }
    listed b $(stat -c '%d %i' /proc) 1 /proc c 0 0 1 /proc
    [[ "$("${TOOLS}" mounted 8 -- echo it-ran 8<"${BASE}/mounts" 2>&1)" == it-ran ]] || fail "mounted did not start the command behind mounts that are as planned"
    listed b $(stat -c '%d' /proc) 987654321 1 /proc
    said="$("${TOOLS}" mounted 8 -- echo it-ran 8<"${BASE}/mounts" 2>&1)" && fail "mounted started the command behind a mount of another thing: ${said}"
    [[ ${said} == *"not made as planned"*"/proc is not what the sandbox planned"* && ${said} != *it-ran* ]] || fail "mounted, another thing mounted: ${said}"
    listed b $(stat -c '%d %i' "${H}") 1 "${H}"
    said="$("${TOOLS}" mounted 8 -- echo it-ran 8<"${BASE}/mounts" 2>&1)" && fail "mounted started the command with a mount missing: ${said}"
    [[ ${said} == *"not made as planned"* && ${said} != *it-ran* ]] || fail "mounted, a mount missing: ${said}"
    # A list that is empty or cut short (another file at its descriptor) is no list with nothing to say
    for list in "" "$(stat -c '%d %i' /proc)"; do
        printf '%s' "${list}" >"${BASE}/mounts"
        said="$("${TOOLS}" mounted 8 -- echo it-ran 8<"${BASE}/mounts" 2>&1)" && fail "mounted started the command with no whole list: ${said}"
        [[ ${said} == *"is not whole"* && ${said} != *it-ran* ]] || fail "mounted, no whole list: ${said}"
    done
    # The running system's sockets, processes and devices are no permission, to write or to be shown
    for place in write=/run show=/run show=/proc write=/dev show=/sys; do
        said="$("${TOOLS}" sandbox allow "${R}/app" "${place}" 2>&1)" && fail "allowed ${place}: ${said}"
        [[ ${said} == *"which a sandbox is never given"* ]] || fail "the refusal of ${place}: ${said}"
    done
    conf_back
    trap 'rm -rf "${BASE}"; [[ ${MADE_VAR_LIB} == false ]] || rmdir /var/lib 2>/dev/null' EXIT
    rm -rf "${R}" "${AWAY}"
else
    echo "::warning::test-agent-sandbox.sh: the repository and link refusals (audit 2026-12-23, A-1 and A-3) wait for an image whose amethystora-agent-tools has them"
fi
# Permissions say what they give away, and an unknown one is refused
grep -q "every key" <<<"$("${TOOLS}" sandbox cost ssh-agent)" || fail "ssh-agent's cost"
! "${TOOLS}" sandbox allow "${H}/code" network=any 2>/dev/null || fail "an unknown permission"
"${TOOLS}" sandbox allow "${H}/code" gpu >/dev/null
[[ "$("${TOOLS}" sandbox show --agent claude --dir "${H}/code/site" --json | jq -r .command)" == *"--dev-bind-try /dev/dri /dev/dri "* ]] || fail "gpu"
# The network held to a list: a network of its own, the proxy's socket bound in, the command behind the forwarder, the shipped hosts
# for the agent and the folder's own, each a name and never an address
"${TOOLS}" sandbox network "${H}/code" list >/dev/null
! "${TOOLS}" sandbox allow "${H}/code" network=10.0.0.1 2>/dev/null || fail "an address as a host"
"${TOOLS}" sandbox allow "${H}/code" "network=*.example.org" >/dev/null
held="$("${TOOLS}" sandbox show --agent claude --dir "${H}/code/site" --json)"
jq -e '.network == "list" and (.hosts | index("api.anthropic.com")) and (.hosts | index("github.com")) and (.hosts | index("*.example.org"))
    and (.hosts | index("api.openai.com") | not)' <<<"${held}" >/dev/null || fail "the hosts of a held network: ${held}"
command="$(jq -r .command <<<"${held}")"
[[ ${command} == *" --unshare-net "* && ${command} == *" /run/amethystora-agent-proxy.sock "* ]] || fail "a held network is not its own"
[[ ${command} == *"-- /usr/libexec/amethystora-agent-tools net-shim /run/amethystora-agent-proxy.sock -- claude" ]] || fail "the forwarder in front of the command"
# Not even the resolver's socket: a name looked up there carries data past the list (the tools of an image from before
# this still bind it; tests/vm/suites/77-closed-run.sh makes the call)
if [[ "$("${TOOLS}" closed run --help 2>&1 || true)" == *"--empty"* ]]; then
    [[ ${command} != *"/run/systemd/resolve"* ]] || fail "the resolver's socket in a network held to a list"
fi
while read -r who host; do
    [[ ${host} =~ ^(\*\.)?[a-z0-9-]+(\.[a-z0-9-]+)+$ && ! ${host} =~ ^[0-9.]+$ ]] || fail "${host} in agent-network-hosts is not a name"
    [[ ${who} == - || " ${agents[*]} " == *" ${who} "* ]] || fail "${who} in agent-network-hosts is not an agent"
done < <(grep -v -e "^#" -e "^[[:space:]]*$" /usr/share/amethystora/agent-network-hosts)
"${TOOLS}" sandbox network "${H}/code" open >/dev/null
jq -e '.network == "open"' <<<"$("${TOOLS}" sandbox show --agent claude --dir "${H}/code/site" --json)" >/dev/null || fail "the network given back"
# No network at all: a namespace of its own, and no way out of it
"${TOOLS}" sandbox network "${H}/code" none >/dev/null 2>&1 || true
shown="$("${TOOLS}" sandbox show --agent claude --dir "${H}/code/site" --json)"
if jq -e '.network == "none"' <<<"${shown}" >/dev/null; then
    [[ "$(jq -r .command <<<"${shown}")" == *" --unshare-net "* && "$(jq -r .command <<<"${shown}")" != *"agent-proxy.sock"* ]] || fail "a sandbox with no network: ${shown}"
fi
"${TOOLS}" sandbox network "${H}/code" open >/dev/null
# A container (container.rs): podman's own options, as `show` prints them without ever running podman, which must leave no state in the
# image. This needs the tool program that has the mode: with the last published image's it waits for the image built from this change
if "${TOOLS}" sandbox use "${H}/code" container >/dev/null 2>&1; then
    BOX=/usr/share/amethystora/agent-box/Containerfile
    grep -qE '^FROM registry\.fedoraproject\.org/fedora:[0-9]+@sha256:[0-9a-f]{64}$' "${BOX}" || fail "the container's image does not start from a pinned Fedora"
    test -s /usr/share/selinux/packages/amethystora-agent-box.cil || fail "the container's SELinux module is missing"
    test -x /usr/bin/podman && test -x /usr/bin/nsenter && test -x /usr/bin/pasta && test -x /usr/sbin/nft || fail "podman, nsenter, pasta or nft is missing"
    mkdir -p "${H}/data/.aws" "${H}/reference"
    "${TOOLS}" sandbox allow "${H}/code" "show=${H}/reference" >/dev/null
    "${TOOLS}" sandbox allow "${H}/code" port=5173 >/dev/null
    ! "${TOOLS}" sandbox allow "${H}/code" port=80 2>/dev/null || fail "a port an account cannot open"
    shown="$(ANTHROPIC_API_KEY=sk-not-said GH_TOKEN=not-said "${TOOLS}" sandbox show --agent claude --dir "${H}/code/site/src" --json)"
    command="$(jq -r '.command // .refused' <<<"${shown}")"
    jq -e --arg h "${H}" --arg i "localhost/amethystora-agent-box:$(sha256sum "${BOX}" | cut -c1-12)" \
        '.sandbox == "container" and .image == $i and .login == null and (.writable == ["\($h)/code/site"]) and (.volume | startswith("code-"))' <<<"${shown}" >/dev/null || fail "a container's plan: ${shown}"
    for option in "--cap-drop=all" "--security-opt no-new-privileges" "--security-opt label=type:amethystora_agent_box_t" "--userns=keep-id" "--log-driver=none" \
        "--pull=never" "--network=pasta:--host-lo-to-ns-lo" "--publish 127.0.0.1:5173:5173" "src=${H}/code/site,dst=${H}/code/site " \
        "src=${H}/code/site/.git/hooks,dst=${H}/code/site/.git/hooks,ro=true" "src=${H}/code/site/.git/config,dst=${H}/code/site/.git/config,ro=true" \
        "src=${H}/reference,dst=${H}/reference,ro=true" "dst=/run/amethystora-secrets,ro=true,relabel=shared"; do
        [[ "${command} " == *"${option}"* ]] || fail "a container without ${option}: ${command}"
    done
    # The key goes in as a file in memory, whose folder alone is given the container's label: podman writes a variable's value to disk
    command="${command//dst=\/run\/amethystora-secrets,ro=true,relabel=shared/}"
    for never in sk-not-said not-said GH_TOKEN ANTHROPIC_API_KEY "${H}/.ssh" "src=${H}," "src=${H}/.claude" label=disable relabel --privileged --cap-add; do
        [[ ${command} != *"${never}"* ]] || fail "a container with ${never}: ${command}"
    done
    # A secret inside a folder it was allowed is covered, a hidden place is never made writable, and another image and volume are the rule's
    "${TOOLS}" sandbox allow "${H}/code" "write=${H}/.config" >/dev/null 2>&1 || true
    "${TOOLS}" sandbox allow "${H}/code" "write=${H}/.ssh" >/dev/null 2>&1 || true
    jq -e '.refused | test("hidden place")' <<<"$("${TOOLS}" sandbox show --agent claude --dir "${H}/code/site" --json)" >/dev/null || fail "a key's folder made writable in a container"
    "${TOOLS}" sandbox disallow "${H}/code" "write=${H}/.ssh" >/dev/null
    "${TOOLS}" sandbox image "${H}/code" docker.io/library/node:22 >/dev/null
    "${TOOLS}" sandbox volume share "${H}/code" bots >/dev/null
    ! "${TOOLS}" sandbox image "${H}/code" --privileged 2>/dev/null || fail "an option as an image"
    ! "${TOOLS}" sandbox volume share "${H}/code" ../x 2>/dev/null || fail "a path as a volume"
    for network in list none; do
        "${TOOLS}" sandbox network "${H}/code" "${network}" >/dev/null
        shown="$("${TOOLS}" sandbox show --agent claude --dir "${H}/code/site" --json)"
        jq -e --arg n "${network}" '.network == $n and .image == "docker.io/library/node:22" and (.command | contains("--network=none") and contains("--volume amethystora-agent-bots:")
            and (contains("--publish") | not))' <<<"${shown}" >/dev/null || fail "a container whose network is ${network}: ${shown}"
    done
    # An agent on another profile is another account, so another home
    "${TOOLS}" profile use work "${H}/code" >/dev/null
    [[ "$("${TOOLS}" sandbox show --agent claude --dir "${H}/code/site" --json | jq -r .command)" == *"--volume amethystora-agent-bots.work:"* ]] || fail "a profile's own volume"
    "${TOOLS}" profile use default "${H}/code" >/dev/null
    # The internet alone is a container's: no other mode starts in its place, and the rule is not loosened by a change of mode
    "${TOOLS}" sandbox network "${H}/code" internet >/dev/null
    shown="$("${TOOLS}" sandbox show --agent claude --dir "${H}/code/site" --json)"
    jq -e '.network == "internet" and (.command | contains("--network=pasta:--ipv4-only"))' <<<"${shown}" >/dev/null || fail "the internet without the local network: ${shown}"
    ! "${TOOLS}" sandbox use "${H}/code" open 2>/dev/null || fail "a network only a container holds, loosened by a change of mode"
    ! "${TOOLS}" agent-plan --agent claude --sandbox closed --dir "${H}/code/site" >/dev/null 2>&1 || fail "another sandbox in place of a container's network"
    "${TOOLS}" sandbox network "${H}/code" open >/dev/null
    # Its share of the machine
    "${TOOLS}" sandbox limit "${H}/code" memory=1G >/dev/null
    ! "${TOOLS}" sandbox limit "${H}/code" memory=lots 2>/dev/null || fail "a limit that is not one"
    [[ "$("${TOOLS}" sandbox show --agent claude --dir "${H}/code/site" --json | jq -r .command)" == *"--memory 1024m --memory-swap 1024m"* ]] || fail "a container's memory"
    # A profile given to it: its login, its settings read-only, and a memory of its own unless the person shares it
    ! "${TOOLS}" sandbox memory "${H}/code" shared 2>/dev/null || fail "a memory shared with no profile given"
    ! "${TOOLS}" sandbox profile "${H}/code" not-there 2>/dev/null || fail "a profile that is not there"
    "${TOOLS}" sandbox profile "${H}/code" work >/dev/null
    W="${H}/.local/share/amethystora/agent-profiles/work/.claude"
    mkdir -p "${W}/skills" && : >"${W}/history.jsonl"
    given() { "${TOOLS}" sandbox show --agent claude --dir "${H}/code/site" --json; }
    shown="$(given)"
    jq -e --arg w "${W}" '.profile == "work" and .memory == "isolated" and (.given_login | endswith("work/.claude/.credentials.json")) and .login == null
        and (.command | contains("src=\($w),dst=\($w) ") and contains("src=\($w)/skills,dst=\($w)/skills,ro=true") and contains("--env CLAUDE_CONFIG_DIR=\($w)")
            and contains("type=volume,src=amethystora-agent-bots.work,dst=\($w)/projects,subpath=")
            and contains("type=volume,src=amethystora-agent-bots.work,dst=\($w)/history.jsonl,subpath="))' <<<"${shown}" >/dev/null || fail "a profile given to a container: ${shown}"
    "${TOOLS}" sandbox memory "${H}/code" shared >/dev/null
    shown="$(given)"
    jq -e --arg w "${W}" '.memory == "shared" and (.command | test("type=bind,src=[^ ]*/projects/[^/, ]*,dst=[^ ]*/projects/[^/, ]* "))' <<<"${shown}" >/dev/null || fail "a profile's memory shared: ${shown}"
    jq -e '.given_login == null and .memory == null' <<<"$("${TOOLS}" agent-plan --agent claude --profile default --dir "${H}/code/site")" >/dev/null || fail "a profile given to a launch on another"
    "${TOOLS}" sandbox profile "${H}/code" none >/dev/null
    # A secret of the Vault's, kept by its name and shown by it; the variables that are the sandbox's own are not one's to take
    "${TOOLS}" sandbox allow "${H}/code" secret="deploy token" >/dev/null
    ! "${TOOLS}" sandbox allow "${H}/code" secret=AMETHYSTORA_AGENT_SANDBOX=x 2>/dev/null || fail "a secret in place of the sandbox's own variable"
    jq -e '.folders[].allow | index("secret=DEPLOY_TOKEN=deploy token")' "${H}/.config/amethystora/agent-sandbox.json" >/dev/null || fail "a secret's rule"
    [[ "$(given | jq -r .command)" == *"dst=/run/amethystora-secrets,"* ]] || fail "a container with a secret has nowhere to read it"
    # ...and with no Vault that opens, no launch. Asked of the open sandbox: a container's would run podman
    said="$("${TOOLS}" agent-run --agent claude --sandbox open --quiet --dir "${H}/code/site" -- echo started 2>&1)" && fail "a launch without the secret it was allowed"
    [[ ${said} == *"DEPLOY_TOKEN could not be had from the Vault"* && ${said} != *started* ]] || fail "a launch without its secret says: ${said}"
    "${TOOLS}" sandbox disallow "${H}/code" secret=DEPLOY_TOKEN >/dev/null
    # A site only read, one kept for a program, and a token the agent never has: a container held to a list opens them, with an authority
    # of the launch's own, and nothing else starts. This too needs the tool program that has it
    if "${TOOLS}" sandbox allow "${H}/code" network=github.com,read >/dev/null 2>&1; then
        jq -e '(.error // .refused) | contains("only a container held to a list can keep") and contains("list. Or take that away")' <<<"$(given)" >/dev/null || fail "a site only read, on an open network: $(given)"
        "${TOOLS}" sandbox network "${H}/code" list >/dev/null
        "${TOOLS}" sandbox allow "${H}/code" network=github.com,by=git >/dev/null
        "${TOOLS}" sandbox allow "${H}/code" token=GH_TOKEN="a token"@api.example.org >/dev/null
        ! "${TOOLS}" sandbox allow "${H}/code" token=OTHER="a token" 2>/dev/null || fail "a token for no site"
        shown="$(GH_TOKEN=not-said given)"
        jq -e '(.hosts | index("api.example.org")) and (.command | contains("dst=/run/amethystora-trust.pem,ro=true,relabel=shared") and contains("--env SSL_CERT_FILE=/run/amethystora-trust.pem")
            and contains("--network=none") and (contains("not-said") or contains("a token") or contains("GH_TOKEN") | not))' <<<"${shown}" >/dev/null || fail "a container whose sites are opened: ${shown}"
        jq -e '.folders[].allow | index("network=github.com,read") and index("network=github.com,by=git") and index("token=GH_TOKEN=a token@api.example.org")' \
            "${H}/.config/amethystora/agent-sandbox.json" >/dev/null || fail "the rules of a container's sites"
        said="$("${TOOLS}" agent-run --agent claude --sandbox open --quiet --dir "${H}/code/site" -- echo started 2>&1)" && fail "a sandbox that cannot keep a site only read"
        [[ ${said} != *started* ]] || fail "started without its rule: ${said}"
        "${TOOLS}" sandbox disallow "${H}/code" network=github.com >/dev/null
        "${TOOLS}" sandbox disallow "${H}/code" token=GH_TOKEN >/dev/null
        ! grep -qE 'github|GH_TOKEN' "${H}/.config/amethystora/agent-sandbox.json" || fail "a site's rules and a token taken away"
        [[ "$(given | jq -r .command)" != *amethystora-trust* ]] || fail "an authority in a container that needs none"
        [[ "$("${TOOLS}" sandbox blocked)" == "No sandbox"* && "$("${TOOLS}" sandbox blocked --json)" == "[]" ]] || fail "what was refused, where nothing was"
        "${TOOLS}" sandbox network "${H}/code" open >/dev/null
    else
        echo "::warning::test-agent-sandbox.sh: a container's sites only read and its tokens wait for an image whose amethystora-agent-tools has them"
    fi
    [[ ! -e ${H}/.local/share/containers ]] || fail "showing a container ran podman"
    rm -rf "${H}/data" "${H}/reference"
else
    echo "::warning::test-agent-sandbox.sh: the container mode waits for an image whose amethystora-agent-tools has it"
fi
"${TOOLS}" sandbox off "${H}/code" >/dev/null
jq -e '.wrapped == false' <<<"$("${TOOLS}" agent-plan --agent claude --dir "${H}/code/site")" >/dev/null || fail "a rule taken off"
echo "test-agent-sandbox: ok"
