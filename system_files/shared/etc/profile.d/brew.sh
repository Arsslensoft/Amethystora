# shellcheck shell=sh
# Homebrew in an interactive shell, in place of Homebrew's own setup file. Sourced by sh, bash and zsh, so POSIX.
# Modified by Amethystora from https://github.com/ublue-os/brew (Apache-2.0)
#
# /home/linuxbrew/.linuxbrew belongs to the account brew-setup.service gave it to, the first one made, so
# everything in it is that account's program. Only that account gets Homebrew's own variables, which are what
# `brew shellenv` prints for this prefix, written out here so that opening a terminal starts no Homebrew
# program at all (shellenv took a brew process and a grep in every new terminal). Every other account gets
# Homebrew's commands after the system's, and runs nothing from the folder just by opening a shell; root gets
# nothing, as sudo's PATH does not (08-hardening.sh). The system's commands come first either way, so that
# Homebrew never stands in for one of them, such as dbus.
_brew_prefix=/home/linuxbrew/.linuxbrew
# EUID where the shell has it (bash, zsh), id -u where not (dash); test -O is in every sh Fedora has (bash, zsh, dash, busybox)
# shellcheck disable=SC3028,SC3067
case $- in
  *i*)
    if [ -z "${HOMEBREW_PREFIX:-}" ] && [ -d "${_brew_prefix}" ] && [ "${EUID:-$(id -u)}" -ne 0 ]; then
      if [ -O "${_brew_prefix}" ]; then
        export HOMEBREW_PREFIX="${_brew_prefix}"
        export HOMEBREW_CELLAR="${_brew_prefix}/Cellar"
        export HOMEBREW_REPOSITORY="${_brew_prefix}/Homebrew"
        # As shellenv: a MANPATH already set ends in one ':' and starts with one, so man still reads its own
        [ -z "${MANPATH-}" ] || { export MANPATH="${MANPATH%"${MANPATH##*[!:]}"}"; export MANPATH=":${MANPATH#"${MANPATH%%[!:]*}"}"; }
        export INFOPATH="${_brew_prefix}/share/info:${INFOPATH:-}"
      fi
      case ":${PATH}:" in
        *":${_brew_prefix}/bin:"*) ;;
        *) export PATH="${PATH}:${_brew_prefix}/bin:${_brew_prefix}/sbin" ;;
      esac
    fi
    ;;
esac
unset _brew_prefix
