# Installs that cannot read your keys, while ame dev install-guard is on (read when the shell starts), as
# /usr/share/amethystora/install-guard/hook.sh gives bash and zsh. Off, nothing is defined.
set -l __config $HOME/.config
set -q XDG_CONFIG_HOME; and test -n "$XDG_CONFIG_HOME"; and set __config $XDG_CONFIG_HOME
if status is-interactive; and test -e $__config/amethystora/install-guard; and test -x /usr/libexec/amethystora-dev-install-guard
    for __manager in npm npx pnpm pnpx yarn pip pip3 uv uvx cargo gem bundle composer go
        function $__manager --inherit-variable __manager --description "held while ame dev install-guard is on"
            /usr/libexec/amethystora-dev-install-guard run $__manager $argv
        end
    end
    set -e __manager
end
