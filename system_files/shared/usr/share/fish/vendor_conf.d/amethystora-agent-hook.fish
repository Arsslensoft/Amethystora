# The shells follow the folder for the AI agent (ame agent hook), as /usr/share/amethystora/agent-hook/hook.sh gives bash and
# zsh: before each prompt claude's and codex's own variables point at the folder's profile and the prompt says it and the
# sandbox, and each agent's command typed here goes through amethystora-agent-tools agent-run, which works them out again as
# it starts and refuses when it cannot. Off, nothing here runs but the test, and agent-profile in a pinned terminal.
set -l __config $HOME/.config
set -q XDG_CONFIG_HOME; and test -n "$XDG_CONFIG_HOME"; and set __config $XDG_CONFIG_HOME
# On, the whole hook; off, agent-profile alone in a terminal of `ame agent profile terminal` (one started pinned), so that it
# can be switched to another profile in place
set -g __amethystora_agent_hooked
test -e $__config/amethystora/agent-hook; and set __amethystora_agent_hooked 1
if status is-interactive; and begin
        test -n "$__amethystora_agent_hooked"; or test -n "$AMETHYSTORA_AGENT_PROFILE_PIN"
    end
    # This shell on one profile wherever it goes (agent-profile NAME), back to the folder's (agent-profile off), or which
    # (alone). On a profile other than default the agents' own key variables go (profile env --keys), as from a terminal of
    # `ame agent profile terminal`: a key wins over the profile's login. Going back to default does not bring them back.
    function agent-profile
        switch "$argv[1]"
            case ''
                set -q AMETHYSTORA_AGENT_PROFILE; and echo $AMETHYSTORA_AGENT_PROFILE; or echo default
                return
            case off
                if test -z "$__amethystora_agent_hooked"
                    echo "this terminal follows no folder while ame agent profile hook is off: agent-profile default puts it on the home's" >&2
                    return 1
                end
                set -e AMETHYSTORA_AGENT_PROFILE_PIN
            case '*'
                if test "$argv[1]" != default; and not /usr/libexec/amethystora-agent-tools profile root $argv[1] >/dev/null 2>&1
                    echo "there is no profile $argv[1] (ame agent profile list)" >&2
                    return 1
                end
                set -gx AMETHYSTORA_AGENT_PROFILE_PIN $argv[1]
        end
        # Said here, not by the prompt: the keys that go, and what could not be worked out
        /usr/libexec/amethystora-agent-tools profile env --shell fish --dir "$PWD" --keys | source
        set -g __amethystora_agent_said "$__amethystora_agent_warning"
        test -z "$__amethystora_agent_warning"
    end
end
if status is-interactive; and test -n "$__amethystora_agent_hooked"
    function __amethystora_agent_follow --on-event fish_prompt
        # Our own set and erase lines, each value quoted, and in __amethystora_agent_warning what could not be worked out (the
        # prompt then says agent ?), said here once until it changes. An event's handler leaves $status as it was.
        /usr/libexec/amethystora-agent-tools profile env --shell fish --dir "$PWD" 2>/dev/null | source
        if test -n "$__amethystora_agent_warning"; and test "$__amethystora_agent_warning" != "$__amethystora_agent_said"
            printf 'ame agent: %s\n' "$__amethystora_agent_warning" >&2
        end
        set -g __amethystora_agent_said "$__amethystora_agent_warning"
    end

    # An agent typed here: always through agent-run, which starts it plain when the folder has neither a profile nor a
    # sandbox rule
    function __amethystora_agent_run
        set -l name $argv[1]
        set -e argv[1]
        /usr/libexec/amethystora-agent-tools agent-run --agent $name -- $name $argv
    end
    for __agent in claude codex opencode agy copilot cursor-agent
        function $__agent --inherit-variable __agent
            __amethystora_agent_run $__agent $argv
        end
    end

    __amethystora_agent_follow
end
