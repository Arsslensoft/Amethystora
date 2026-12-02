#!/usr/bin/bash
# kitty as the terminal, and the prompt in it. xdg-terminal-exec (Super+Return, amethystora-in-terminal) opens kitty,
# which starts and stays open; the image's kitty.conf loads and includes the theme's colours; switching the theme
# rewrites them and a window that is open reads them again and stays open (SIGUSR1); and the prompt is the powerline
# one, drawn from the same palette: user@host, the folder and, in a git repository, its branch, each followed by
# Nerd Fonts' arrow, then the command on a line of its own. A terminal of `ame agent profile terminal` is on the profile
# itself, and Ctrl+Shift+Return, T and N in a window kitty started on one open the next on it, in the folder in front; in any
# other window they open a plain one, whatever the program there claims.
# vmlab-paths: @sf/usr/libexec/amethystora-terminal-here @sf/etc/xdg/kitty/* @sf/usr/lib/amethystora/kitty/* @sf/usr/bin/amethystora-agent @sf/*themed/kitty* @sf/*themed/starship* @sf/usr/bin/amethystora-theme @sf/usr/lib/amethystora/theme/*
source "$(dirname "$0")/lib.sh"

HOME_DIR="/var/home/${TEST_USER}"
THEME_DIR="${HOME_DIR}/.config/amethystora/current/theme"
ARROW=$''  # U+E0B0, as UTF-8 bytes whatever the locale

if ! wait_for 300 has_session; then
    skip "no session for ${TEST_USER} (10-account.sh)"
    finish
fi

kitty_running() { pgrep -u "${TEST_USER}" -x kitty >/dev/null; }
colour() { sed -n "s/^$2 = \"\(#[0-9a-fA-F]*\)\".*/\1/p" "/usr/share/amethystora/themes/$1/colors.toml"; }
theme_key() { sed -n "s/^$1 \(#[0-9a-fA-F]*\).*/\1/p" "${THEME_DIR}/kitty-theme.conf"; }
# The prompt as starship draws it for the account, in a folder, with the colours left in
prompt_in() { in_session "cd '$1' && STARSHIP_SHELL=bash starship prompt --status 0"; }

# --- The terminal xdg-terminal-exec opens -----------------------------------------------------------------------
check "kitty is installed" rpm -q kitty
check "the Terminal launchers of the image name kitty first" \
    test "$(grep -hv '^#' /etc/xdg/xdg-terminals.list /etc/xdg/gnome-xdg-terminals.list | sort -u | head -n1)" == "kitty.desktop"

check "the app grid has one Terminal, and it opens kitty" \
    test "$(grep -lx 'Name=Terminal' /usr/share/applications/*.desktop | xargs grep -Lx 'NoDisplay=true')" == "/usr/share/applications/kitty.desktop"

check "no other launcher shows kitty's name or icon" \
    test -z "$(grep -lE '^(Name=.*kitty|Icon=kitty$)' /usr/share/applications/*.desktop | xargs -r grep -Lx 'Hidden=true')"

user_bus pkill -x ptyxis 2>/dev/null
user_bus pkill -x kitty 2>/dev/null
user_bus gdbus call --session --dest org.gnome.Ptyxis --object-path /org/gnome/Ptyxis --method org.freedesktop.Application.Open \
    "['file:///var/tmp']" "{}" >/dev/null
check "Files' Open in Console opens kitty" wait_for 30 kitty_running
check "...in the folder asked for" test "$(readlink "/proc/$(pgrep -u "${TEST_USER}" -xn kitty)/cwd")" == "/var/tmp"
check "...and not Ptyxis" test -z "$(pgrep -u "${TEST_USER}" -x ptyxis)"

user_bus pkill -x kitty 2>/dev/null
in_session "xdg-terminal-exec sleep 120" >/dev/null 2>&1 &
if wait_for 60 kitty_running; then
    ok "xdg-terminal-exec opens kitty"
else
    not_ok "xdg-terminal-exec did not open kitty" \
        "$(user_bus journalctl --user -b --since -2min --no-pager -o cat 2>/dev/null | tail -n 12)"
fi
sleep 8
kitty_running && ok "kitty is still open eight seconds later" ||
    not_ok "kitty closed by itself" "$(user_bus journalctl --user -b --since -2min --no-pager -o cat 2>/dev/null | grep -i kitty | tail -n 8)"

# --- The configuration and the theme in it ----------------------------------------------------------------------
settings="$(in_session "kitty +runpy 'from kitty.cli import create_default_opts; o = create_default_opts(); print(o.font_size, o.tab_bar_style, o.update_check_interval, o.allow_remote_control)'" 2>&1)"
[[ "${settings}" == "11.0 powerline 0.0 "* ]] && ok "the image's kitty.conf is what kitty reads (${settings})" ||
    not_ok "kitty does not read the image's kitty.conf" "${settings}"

original="$(runuser -u "${TEST_USER}" -- amethystora-theme current 2>/dev/null || echo amethystora)"
for theme in nord amethystora-light; do
    out="$(in_session "AMETHYSTORA_THEME_QUIET=1 AMETHYSTORA_THEME_SKIP_BACKGROUND=1 amethystora-theme set ${theme}" 2>&1)" ||
        not_ok "${theme} did not apply" "${out}"
    check "${theme}: kitty's background is the theme's" test "$(theme_key background)" == "$(colour "${theme}" background)"
    check "${theme}: kitty's accent tab is the theme's" test "$(theme_key active_tab_background)" == "$(colour "${theme}" accent)"
    check "${theme}: kitty's palette is the theme's" test "$(theme_key color4)" == "$(colour "${theme}" color4)"
    sleep 2
    kitty_running && ok "${theme}: the open kitty took the colours and stayed open" ||
        not_ok "${theme}: the open kitty closed when the theme was switched"
    rendered="$(in_session "KT='${THEME_DIR}/kitty-theme.conf' kitty +runpy 'import os; from kitty.config import load_config; b = []; load_config(os.environ[\"KT\"], accumulate_bad_lines=b); print(len(b))'" 2>&1)"
    [[ "${rendered}" == 0 ]] && ok "${theme}: kitty accepts every line of its theme" || not_ok "${theme}: kitty rejects lines of its theme" "${rendered}"
done

# --- The prompt --------------------------------------------------------------------------------------------------
check "the prompt is the theme's: ~/.config/starship.toml leads into the account's theme" \
    test "$(readlink "${HOME_DIR}/.config/starship.toml")" == "${THEME_DIR}/starship.toml"
repo="${HOME_DIR}/vmlab-terminal/rasa"
runuser -u "${TEST_USER}" -- sh -c "mkdir -p '${repo}/sub' && cd '${repo}' && git init -q -b master . && \
    git -c user.name=vmlab -c user.email=vmlab@example.org commit -q --allow-empty -m first && echo x >new"
inside="$(prompt_in "${repo}/sub")"
outside="$(prompt_in "${HOME_DIR}")"
plain() { sed 's/\x1b\[[0-9;]*m//g; s/\\\[//g; s/\\\]//g' <<<"$1"; }
inside_plain="$(plain "${inside}")"
outside_plain="$(plain "${outside}")"
echo "# in a repository: ${inside_plain}"
echo "# outside one:     ${outside_plain}"
[[ "${inside_plain}" == *"${TEST_USER}"* && "${inside_plain}" == *rasa/sub* && "${inside_plain}" == *master* ]] &&
    ok "in a repository the prompt names the account, the folder and the branch" ||
    not_ok "the prompt in a repository is missing a part" "${inside_plain}"
[[ "$(grep -o "${ARROW}" <<<"${inside_plain}" | wc -l)" == 3 ]] &&
    ok "in a repository every segment is followed by an arrow (account, folder, branch)" ||
    not_ok "in a repository the arrows are not three" "${inside_plain}"
[[ "$(grep -o "${ARROW}" <<<"${outside_plain}" | wc -l)" == 2 && "${outside_plain}" != *master* ]] &&
    ok "outside a repository there is no branch segment, and the folder's arrow closes the line" ||
    not_ok "outside a repository the prompt is not account and folder" "${outside_plain}"
[[ "${inside}" == *"48;2;"* && "${inside}" == *"38;2;"* ]] && ok "the segments are drawn in the theme's true colours" ||
    not_ok "the prompt has no true colours" "${inside}"
[[ "$(tail -n 1 <<<"${inside_plain}")" == *"▶"* || "${inside_plain}" == *"▶"* ]] && ok "the command goes on a line of its own, after ▶" ||
    not_ok "no ▶ line for the command" "${inside_plain}"

# --- A terminal on an agent profile, and the windows opened from it (agent-profiles.md#two-at-once) -------------
PROFILE=vmlab-term
PROFILE_DIR="${HOME_DIR}/.local/share/amethystora/agent-profiles/${PROFILE}"
PROJECT="${HOME_DIR}/vmlab-terminal/project"
ON_PROFILE="${PROJECT}/sub ${PROFILE} ${PROFILE_DIR}/.claude"
SOCKET="unix:/run/user/$(id -u "${TEST_USER}")/vmlab-kitty"
KITTEN="kitten /usr/lib/amethystora/kitty/profile_window.py"
runuser -u "${TEST_USER}" -- mkdir -p "${PROJECT}/sub"
in_session "/usr/libexec/amethystora-agent-tools profile add ${PROFILE}" >/dev/null 2>&1
lines() { tr '\0' '\n' <"$1"; }
# Driving a kitty: remote control on a socket of the test's, which the image's kitty.conf leaves off
rc() { in_session "kitty @ --to ${SOCKET} $*"; }
# What kitty says of a window: its folder, then its profile and Claude Code's folder from its environment (every
# variable: without --all-env-vars, ls leaves out those all its windows share, as the profile is when all are on it)
window() {
    rc ls --all-env-vars 2>/dev/null | python3 -c 'import json, sys
for o in json.load(sys.stdin):
    for t in o["tabs"]:
        for w in t["windows"]:
            if w["id"] == int(sys.argv[1]):
                print(w["cwd"], w["env"].get("AMETHYSTORA_AGENT_PROFILE_PIN", "-"), w["env"].get("CLAUDE_CONFIG_DIR", "-"))' "$1"
}
newest() { rc ls 2>/dev/null | python3 -c 'import json, sys; print(max(w["id"] for o in json.load(sys.stdin) for t in o["tabs"] for w in t["windows"]))'; }
in_folder() { [[ "$(window "$1")" == "$2 "* ]]; }
# The keys' kitten as a key press runs it (on the window in front, no window named): the id of the window it opened, or none
by_key() {
    local before
    before="$(newest)"
    rc "action ${KITTEN} $1" >/dev/null 2>&1
    sleep 2
    [[ "$(newest)" != "${before}" ]] && newest || echo none
}

# Its own terminal: kitty started on the profile by its env option, which every window takes, and without the agents'
# keys, though the user manager that starts it has one; kitty's own environment, which a link it opens gets, is not on it
user_bus pkill -x kitty 2>/dev/null
user_systemctl set-environment ANTHROPIC_API_KEY=vmlab-manager-key
in_session "env -u ANTHROPIC_API_KEY amethystora-agent profile terminal ${PROFILE} '${PROJECT}'" >/dev/null 2>&1
profile_kitty() {
    local pid
    for pid in $(pgrep -u "${TEST_USER}" -x kitty); do
        lines "/proc/${pid}/cmdline" | grep -qx "env=AMETHYSTORA_AGENT_PROFILE_PIN=${PROFILE}" && echo "${pid}"
    done
    return 0
}
has_profile_kitty() { [[ -n "$(profile_kitty)" ]]; }
if wait_for 60 has_profile_kitty && pid="$(profile_kitty | head -n1)" && [[ -n ${pid} ]]; then
    lines "/proc/${pid}/cmdline" | grep -qx "env=CLAUDE_CONFIG_DIR=${PROFILE_DIR}/.claude" &&
        lines "/proc/${pid}/cmdline" | grep -qx "env=ANTHROPIC_API_KEY" &&
        ! lines "/proc/${pid}/environ" | grep -qE "^(AMETHYSTORA_AGENT_PROFILE_PIN|CLAUDE_CONFIG_DIR)=" &&
        ok "a profile terminal is a kitty whose windows are on the profile, and whose own environment is not" ||
        not_ok "the profile terminal's kitty is not started on the profile by its env option" "$(lines "/proc/${pid}/cmdline")"
    # kitty forks its shell a moment after it starts
    profile_shell() { pgrep -P "${pid}" -x bash | head -n1; }
    has_profile_shell() { [[ -n "$(profile_shell)" ]]; }
    wait_for 20 has_profile_shell
    shell="$(profile_shell)"
    environ="$(lines "/proc/${shell:-0}/environ" 2>/dev/null)"
    grep -qx "CLAUDE_CONFIG_DIR=${PROFILE_DIR}/.claude" <<<"${environ}" && ! grep -q "^ANTHROPIC_API_KEY=" <<<"${environ}" &&
        ok "...its shell is on the profile, with no agent key" ||
        not_ok "the profile terminal's shell is not on the profile alone" "$(grep -E '^(AMETHYSTORA|CLAUDE|ANTHROPIC)' <<<"${environ}")"
    # The same kitty, driven: the keys in its window, after a cd, give a split, a tab and a window on the profile, there
    mapfile -t started < <(lines "/proc/${pid}/cmdline")
    user_bus pkill -x kitty 2>/dev/null
    printf -v again '%q ' "${started[@]:1}"
    in_session "cd '${PROJECT}' && kitty -o allow_remote_control=socket-only --listen-on ${SOCKET} ${again}" >/dev/null 2>&1 &
    if wait_for 60 rc ls; then
        first="$(newest)"
        rc "send-text --match id:${first} 'cd ${PROJECT}/sub\\r'" >/dev/null 2>&1
        wait_for 20 in_folder "${first}" "${PROJECT}/sub"
        for where in split tab os-window; do
            check "Ctrl+Shift+Return, T or N (${where}) in a profile terminal opens one on the profile, in its shell's folder" \
                test "$(window "$(by_key "${where}")")" == "${ON_PROFILE}"
        done
    else
        not_ok "the profile terminal's kitty with remote control did not start" "$(rc ls 2>&1 | tail -n 5)"
    fi
else
    not_ok "ame agent profile terminal opened no kitty on the profile" \
        "$(user_bus journalctl --user -b --since -2min --no-pager -o cat 2>/dev/null | tail -n 8)"
fi
user_systemctl unset-environment ANTHROPIC_API_KEY
user_bus pkill -x kitty 2>/dev/null

# A split of a kitty that takes remote control (the account's own kitty.conf can turn it on)
in_session "kitty -o allow_remote_control=socket-only --listen-on ${SOCKET} -d /var/tmp" >/dev/null 2>&1 &
if wait_for 60 rc ls; then
    plain="$(newest)"
    in_session "cd /var/tmp && KITTY_WINDOW_ID=${plain} KITTY_LISTEN_ON=${SOCKET} amethystora-agent profile terminal ${PROFILE} '${PROJECT}'" >/dev/null 2>&1
    split="$(newest)"
    check "ame agent profile terminal in such a kitty splits it, on the profile" \
        test "$(window "${split}")" == "${PROJECT} ${PROFILE} ${PROFILE_DIR}/.claude"
    # The folder the shell is in now, not the one it started in, with an overlay in front (as Ctrl+Shift+G's output is)
    rc "send-text --match id:${split} 'cd ${PROJECT}/sub\\r'" >/dev/null 2>&1
    wait_for 20 in_folder "${split}" "${PROJECT}/sub"
    rc "focus-window --match id:${split}" >/dev/null 2>&1
    rc "launch --type=overlay sleep 300" >/dev/null 2>&1
    check "Ctrl+Shift+Return in it opens a split on the same profile, in its shell's folder, an overlay in front or not" \
        test "$(window "$(by_key split)")" == "${ON_PROFILE}"
    check "...and in that one too" test "$(window "$(by_key split)")" == "${ON_PROFILE}"
    # A plain window whose shell claims the profile, in its environment and in a user variable (which anything printed
    # to the terminal can set)
    rc "send-text --match id:${plain} 'export AMETHYSTORA_AGENT_PROFILE_PIN=${PROFILE}\\r'" >/dev/null 2>&1
    rc "set-user-vars --match id:${plain} AMETHYSTORA_AGENT_PROFILE_PIN=${PROFILE}" >/dev/null 2>&1
    rc "focus-window --match id:${plain}" >/dev/null 2>&1
    check "in a plain window it opens a plain split, whatever the window claims" test "$(window "$(by_key split)")" == "/var/tmp - -"
else
    not_ok "a kitty with remote control did not start" "$(rc ls 2>&1 | tail -n 5)"
fi
user_bus pkill -x kitty 2>/dev/null
rm -rf "${PROFILE_DIR}"

# --- Back as it was -----------------------------------------------------------------------------------------------
in_session "AMETHYSTORA_THEME_QUIET=1 AMETHYSTORA_THEME_SKIP_BACKGROUND=1 amethystora-theme set ${original}" >/dev/null 2>&1
user_bus pkill -x kitty 2>/dev/null
rm -rf "${HOME_DIR}/vmlab-terminal"
finish
