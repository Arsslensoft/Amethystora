# shellcheck shell=bash

# Installs that cannot read your keys, while `ame dev install-guard` is on (read when the shell starts): the package
# managers typed here run their install and build commands in the closed run (/usr/libexec/amethystora-dev-install-guard).
# Off, nothing is defined. bash and zsh; fish has its own in vendor_conf.d.
if [ -e "${XDG_CONFIG_HOME:-$HOME/.config}/amethystora/install-guard" ] && [ -x /usr/libexec/amethystora-dev-install-guard ]; then
	case "$-" in
	*i*)
		npm() { /usr/libexec/amethystora-dev-install-guard run npm "$@"; }
		pnpm() { /usr/libexec/amethystora-dev-install-guard run pnpm "$@"; }
		yarn() { /usr/libexec/amethystora-dev-install-guard run yarn "$@"; }
		pip() { /usr/libexec/amethystora-dev-install-guard run pip "$@"; }
		pip3() { /usr/libexec/amethystora-dev-install-guard run pip3 "$@"; }
		uv() { /usr/libexec/amethystora-dev-install-guard run uv "$@"; }
		cargo() { /usr/libexec/amethystora-dev-install-guard run cargo "$@"; }
		gem() { /usr/libexec/amethystora-dev-install-guard run gem "$@"; }
		bundle() { /usr/libexec/amethystora-dev-install-guard run bundle "$@"; }
		composer() { /usr/libexec/amethystora-dev-install-guard run composer "$@"; }
		go() { /usr/libexec/amethystora-dev-install-guard run go "$@"; }
		;;
	esac
fi
