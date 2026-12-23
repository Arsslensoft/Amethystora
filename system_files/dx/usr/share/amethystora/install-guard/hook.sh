# shellcheck shell=bash

# Installs that cannot read your keys, while `ame dev install-guard` is on (read when the shell starts): the package
# managers typed here run their install and build commands in the closed run (/usr/libexec/amethystora-dev-install-guard).
# Off, nothing is defined. bash and zsh; fish has its own in vendor_conf.d.
if [ -e "${XDG_CONFIG_HOME:-$HOME/.config}/amethystora/install-guard" ] && [ -x /usr/libexec/amethystora-dev-install-guard ]; then
	case "$-" in
	*i*)
		# The `function` form: with an alias of the same name already there, `npm() {` is a syntax error
		function npm { /usr/libexec/amethystora-dev-install-guard run npm "$@"; }
		function npx { /usr/libexec/amethystora-dev-install-guard run npx "$@"; }
		function pnpm { /usr/libexec/amethystora-dev-install-guard run pnpm "$@"; }
		function pnpx { /usr/libexec/amethystora-dev-install-guard run pnpx "$@"; }
		function yarn { /usr/libexec/amethystora-dev-install-guard run yarn "$@"; }
		function pip { /usr/libexec/amethystora-dev-install-guard run pip "$@"; }
		function pip3 { /usr/libexec/amethystora-dev-install-guard run pip3 "$@"; }
		function uv { /usr/libexec/amethystora-dev-install-guard run uv "$@"; }
		function uvx { /usr/libexec/amethystora-dev-install-guard run uvx "$@"; }
		function cargo { /usr/libexec/amethystora-dev-install-guard run cargo "$@"; }
		function gem { /usr/libexec/amethystora-dev-install-guard run gem "$@"; }
		function bundle { /usr/libexec/amethystora-dev-install-guard run bundle "$@"; }
		function composer { /usr/libexec/amethystora-dev-install-guard run composer "$@"; }
		function go { /usr/libexec/amethystora-dev-install-guard run go "$@"; }
		;;
	esac
fi
