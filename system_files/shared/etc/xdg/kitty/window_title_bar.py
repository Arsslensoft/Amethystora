# kitty's own hook for the bar over each split (window_title_template's {custom}, /etc/xdg/kitty/kitty.conf): when what
# runs in front in the split is an agent harness (Claude Code, Opencode, Codex...), two chips after its title, the agent
# profile it runs on and the folder it works in, so that several agents side by side can be told apart. Any other
# program gets none. kitty reads it from its config folder only, which is this one while the account has no kitty.conf
# of its own and ~/.config/kitty once it has: user-setup links ~/.config/kitty/window_title_bar.py here for that
# (31-kitty-title-bar.sh).
#
# What is shown is only shown: nothing here opens a window or starts a program, so a profile read from the agent's
# own variables (when kitty did not start the window on one) is good enough to name it.
import os
from typing import Any

# The harnesses `ame agent` starts (amethystora-agent's AGENTS), and others like them
HARNESSES = frozenset({
    'claude', 'opencode', 'codex', 'agy', 'copilot', 'cursor-agent', 'gemini', 'aider', 'goose', 'amp', 'crush',
    'qwen', 'droid', 'kiro-cli', 'cline', 'kimi',
})
# Programs a harness may run under, whose script is the next word
RUNNERS = frozenset({'node', 'bun', 'deno', 'python', 'python3', 'npx', 'uv', 'uvx'})
PIN = 'AMETHYSTORA_AGENT_PROFILE_PIN'
PROFILE = 'AMETHYSTORA_AGENT_PROFILE'
FOLDER_MOST = 32


def _name(word: str) -> str:
    base = os.path.basename(word)
    for suffix in ('.js', '.mjs', '.cjs', '.py', '.exe'):
        if base.endswith(suffix):
            base = base[:-len(suffix)]
    return base


def _harness(cmdline: list[str] | None) -> bool:
    if not cmdline:
        return False
    first = _name(cmdline[0])
    if first in HARNESSES:
        return True
    if first.rstrip('0123456789.') in RUNNERS:
        # node /path/to/codex.js, python -m aider: the first word that is not an option
        for word in cmdline[1:3]:
            if not word.startswith('-'):
                return _name(word) in HARNESSES
    return False


def _agent(window: Any) -> dict[str, Any] | None:
    """The agent harness in front in WINDOW, as kitty describes a process (pid, cmdline, cwd); None when there is none"""
    child = getattr(window, 'child', None)
    if child is None:
        return None
    # The oldest first: a harness's own helpers run after it in the same group
    for desc in sorted(child.foreground_processes, key=lambda d: d['pid']):
        if _harness(desc.get('cmdline')):
            return desc
    return None


def _profile(window: Any, pid: int) -> str | None:
    """The profile the window was started on (kitty's launch --env, or kitty's own env option), else the agent's own"""
    env = getattr(window.child, 'env', None)
    if isinstance(env, dict) and isinstance(env.get(PIN), str) and env[PIN]:
        return env[PIN]
    try:
        from kitty.child import default_env
        name = default_env().get(PIN)
        if name:
            return name
    except Exception:
        pass
    try:
        with open(f'/proc/{pid}/environ', 'rb') as f:
            for item in f.read().split(b'\0'):
                key, _, value = item.partition(b'=')
                if key in (PIN.encode(), PROFILE.encode()) and value:
                    return value.decode('utf-8', 'replace')
    except OSError:
        pass
    return None


def _folder(path: str | None) -> str | None:
    if not path:
        return None
    home = os.path.expanduser('~')
    if path == home:
        return '~'
    if path.startswith(home + '/'):
        path = '~' + path[len(home):]
    if len(path) > FOLDER_MOST:
        parts = path.split('/')
        path = '…/' + '/'.join(parts[-2:])
        if len(path) > FOLDER_MOST:
            path = '…' + path[-(FOLDER_MOST - 1):]
    return path


def _sgr(which: str, color: Any) -> str:
    from kitty.rgb import color_as_sgr
    return f'\x1b[{which}8{color_as_sgr(color)}m'


def draw_window_title(data: Any) -> str:
    from kitty.fast_data_types import get_boss, get_options
    from kitty.window_title_bar import WindowTitleFormatter as fmt

    window = get_boss().window_id_map.get(data.window_id)
    agent = _agent(window) if window is not None else None
    if agent is None:
        return ''
    opts = get_options()
    chips = []
    # The theme's colours (kitty-theme.conf.tpl): the profile in its accent, the folder in its blue
    profile = _profile(window, agent['pid'])
    if profile and profile != 'default':
        chips.append((opts.color5, f' {profile}'))
    folder = _folder(agent.get('cwd'))
    if folder:
        chips.append((opts.color4, f' {folder}'))
    out = ''
    for color, text in chips:
        out += f' {_sgr("4", color)}{_sgr("3", opts.background)} {text} {fmt.bg.window}{fmt.fg.window}'
    return out
