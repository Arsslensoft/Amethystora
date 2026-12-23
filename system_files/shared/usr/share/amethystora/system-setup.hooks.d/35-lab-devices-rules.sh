#!/usr/bin/env bash

source /usr/lib/amethystora/setup-services/libsetup.sh

version-script lab-devices-rules system 1 || exit 0

set -x

# With lab devices on, /etc holds a byte copy of the image's rules, and the watcher takes any other content for a
# change. An update that changes the rules replaces a copy that is an earlier image's, and nothing else.
/usr/libexec/amethystora-lab-devices refresh
exit 0
