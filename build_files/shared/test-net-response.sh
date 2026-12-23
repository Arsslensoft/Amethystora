#!/usr/bin/bash
# NET_RESPONSE's table, asked of the network guard itself (amethystora-net-guard react): only a critical finding of the
# detectors that see a middleman, never a drill's, gets a button or a disconnect; Ask asks, Away disconnects away from
# home and asks at home, Always disconnects.
#
#   bash test-net-response.sh [GUARD]

set -euo pipefail

GUARD="${1:-/usr/libexec/amethystora-net-guard}"
# Built with the image: an older published image in CI has none yet
[[ -x "${GUARD}" ]] || { echo "test-net-response: skipped, ${GUARD} is not in this image"; exit 0; }
fail() { echo "test-net-response: $*" >&2; exit 1; }

KEYS="NET_TWIN NET_DEAUTH NET_ROUTER NET_POISON NET_ANSWERS NET_LOOKALIKE NET_ROUTES NET_PROXY NET_TRUST NET_CHECKS CLOCK_JUMP"
MIDDLEMAN=" NET_TWIN NET_DEAUTH NET_ROUTER NET_POISON NET_ROUTES "
checked=0
for response in ask away always; do
    for key in ${KEYS}; do
        for level in quiet normal critical; do
            for where in home away; do
                for drill in drill real; do
                    want=nothing
                    if [[ "${level}" == critical && "${drill}" == real && "${MIDDLEMAN}" == *" ${key} "* ]]; then
                        case "${response}:${where}" in
                            ask:* | away:home) want=ask ;;
                            *) want=disconnect ;;
                        esac
                    fi
                    got="$("${GUARD}" react "${response}" "${key}" "${level}" "${where}" "${drill}")"
                    [[ "${got}" == "${want}" ]] ||
                        fail "${response} ${key} ${level} ${where} ${drill}: ${got}, not ${want}"
                    checked=$((checked + 1))
                done
            done
        done
    done
done
"${GUARD}" react never NET_TWIN critical away real 2>/dev/null && fail "an unknown response is taken"
echo "test-net-response: ${checked} cases of the reaction table hold"
