# Ctrl+Shift+Return, Ctrl+Shift+T and Ctrl+Shift+N in kitty (/etc/xdg/kitty/kitty.conf): a split, a tab or a window in the
# folder of the window in front, by the very actions those keys had before (launch --cwd=current --location=split,
# new_tab_with_cwd, new_os_window_with_cwd), except that a window kitty started on an agent profile gives the new one
# that profile (ame agent profile terminal, manual agent-profiles.md).
#
# A profile terminal kitty opened by itself was started with the profile in kitty's env option (kitty -o env=...),
# which every window it opens takes: that needs nothing here but a check that the profile is still there. A split
# `ame agent profile terminal` asked of a kitty that takes remote control (the account's own kitty.conf turned it on)
# has it as that window's own variables, the ones kitty itself started it with (launch --env), and those are what the
# new window is given, so that one made from it does the same. Never what runs in the window says now: not its
# environment in /proc, which kitty's --copy-env reads and the program there can rewrite, not a user variable, which
# anything printed to the terminal sets, and not a clone's (clone-in-kitty), whose variables are what its shell printed.
# So nothing in a window, a sandboxed agent included, can make these keys open a terminal on another profile or with a
# variable of its own choosing.
#
# The folder is that of the program you started in the window (kitty's --cwd=oldest), or the shell's own while it is at
# its prompt, never kitty's --cwd=current's newest process in the window's foreground group: an AI agent such as Claude
# Code keeps its helpers in that group (an MCP server's watchdog started in /tmp), and the newest one's folder, /tmp, is
# where a split from an agent's window opened.
import os
import re
from typing import Any

from kittens.tui.handler import result_handler

PIN = 'AMETHYSTORA_AGENT_PROFILE_PIN'
# A profile's name as `ame agent profile add` takes one (agents.rs profile_name), or default. kitty's mark for a
# variable taken away (_delete_this_env_var_) is not one
NAME = re.compile('[a-z0-9][a-z0-9-]{0,31}')
PROFILES = '~/.local/share/amethystora/agent-profiles'
WHERE = {'split': ['--location=split'], 'tab': ['--type=tab'], 'os-window': ['--type=os-window']}


def main(args: list[str]) -> None:
    pass


def source(boss: Any, target_window_id: int) -> Any:
    """The window the keys were pressed in: the one an overlay in front (Ctrl+Shift+G's output, the hints) belongs to.
    A key press dispatches to the window taking the keys, which is the overlay itself, so the group's main window is
    taken from kitty's own layout, as its active_window_for_cwd does"""
    window = boss.window_for_dispatch or boss.active_window_for_cwd or boss.window_id_map.get(target_window_id)
    tab = window.tabref() if window is not None else None
    group = tab.windows.group_for_window(window) if tab is not None else None
    return boss.window_id_map.get(group.main_window_id, window) if group is not None else window


def profile_name(value: Any) -> str | None:
    return value if isinstance(value, str) and NAME.fullmatch(value) else None


def window_env(window: Any) -> dict[str, Any] | None:
    """The variables kitty started WINDOW with (launch --env), when they put it on a profile; None for any other window"""
    child = getattr(window, 'child', None)
    env = getattr(child, 'env', None)
    if getattr(child, 'is_clone_launch', '') or not isinstance(env, dict) or not profile_name(env.get(PIN)):
        return None
    # Each as kitty keeps it, a variable to take away included (kitty's own mark for one)
    return dict(env)


def kitty_profile() -> str | None:
    """The profile kitty itself was started on (its env option), whose variables every window it opens takes"""
    from kitty.child import default_env

    return profile_name(default_env().get(PIN))


def gone(name: str) -> bool:
    return name != 'default' and not os.path.isdir(os.path.join(os.path.expanduser(PROFILES), name))


def shell_folder(window: Any) -> str | None:
    """The shell's own folder when the program in front sees another place at the path kitty would take from it (a
    sandboxed agent in its own /tmp, which is not this side's); None when kitty's --cwd=current is right, and when the
    program cannot be looked at (a root shell, a setuid program), which kitty decides for as it always did"""
    child = window.child
    pid = child.get_pid_for_cwd(oldest=True)
    if pid is None or pid == child.pid:
        return None
    try:
        theirs = os.stat(f'/proc/{pid}/cwd')
    except OSError:
        return None
    try:
        ours = os.stat(os.readlink(f'/proc/{pid}/cwd'))
        if (theirs.st_dev, theirs.st_ino) == (ours.st_dev, ours.st_ino):
            return None
    except OSError:
        pass
    return child.current_cwd or child.cwd


def plain(boss: Any, where: str, window: Any, folder: str | None) -> None:
    if window is not None:
        # In the window's session, as kitty's own actions put what they open
        boss.launch(f'--cwd={folder or "oldest"}', f'--source-window=id:{window.id}', '--add-to-session=.', *WHERE[where])
    elif where == 'tab':
        boss.new_tab_with_cwd()
    elif where == 'os-window':
        boss.new_os_window_with_cwd()
    else:
        boss.launch('--cwd=current', '--location=split')


@result_handler(no_ui=True)
def handle_result(args: list[str], answer: Any, target_window_id: int, boss: Any) -> None:
    where = args[1] if len(args) > 1 and args[1] in WHERE else 'split'
    window = source(boss, target_window_id)
    if window is None:
        plain(boss, where, None, None)
        return
    env = window_env(window)
    name = profile_name(env[PIN]) if env else kitty_profile()
    # A profile removed since: nothing opens, rather than a terminal whose agents would make its folders again
    if name and gone(name):
        boss.show_error('Agent profile', f'The profile {name} is not there any more, so no terminal opens on it.')
        return
    folder = shell_folder(window)
    if env is None:
        plain(boss, where, window, folder)
        return
    from kitty.launch import launch, parse_launch_args

    opts, rest = parse_launch_args([f'--cwd={folder or "oldest"}', *WHERE[where]])
    opts.source_window = opts.next_to = f'id:{window.id}'
    opts.add_to_session = '.'
    launch(boss, opts, rest, base_env=env)
