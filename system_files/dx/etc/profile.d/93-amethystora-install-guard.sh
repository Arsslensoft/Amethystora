# shellcheck shell=sh
# Installs that cannot read your keys, while ame dev install-guard is on: /usr/share/amethystora/install-guard/hook.sh
if [ -r /usr/share/amethystora/install-guard/hook.sh ]; then
    . /usr/share/amethystora/install-guard/hook.sh
fi
