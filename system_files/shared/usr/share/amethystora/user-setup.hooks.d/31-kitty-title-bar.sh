#!/usr/bin/env bash
#
# kitty runs the hook that draws an agent's profile and folder on each split's bar (/etc/xdg/kitty/window_title_bar.py)
# from its config folder alone, which is ~/.config/kitty once the account has a kitty.conf of its own: a link there to
# the image's makes it run either way. An account that has a window_title_bar.py of its own keeps it.

source /usr/lib/amethystora/setup-services/libsetup.sh

version-script kitty-title-bar user 1 || exit 0

FILE="${XDG_CONFIG_HOME:-${HOME}/.config}/kitty/window_title_bar.py"
[[ -e "${FILE}" || -L "${FILE}" ]] && exit 0
mkdir -p "$(dirname "${FILE}")"
ln -s /etc/xdg/kitty/window_title_bar.py "${FILE}"

exit 0
