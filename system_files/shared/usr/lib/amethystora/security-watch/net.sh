# shellcheck shell=bash
# The network part of the security watcher, sourced by amethystora-security-watch: what the network guard
# (amethystora-net-guard) handed over, and in `--part net` what the account readers of the network keys find. The
# guard starts that part (amethystora-security-watch-net.service), so its findings are said while WATCHER is off.
#
# Uses the watcher's add, switched, timed, SETTING, FINDINGS, ALLOWED_HIT, STATE and READERS.

NET_HANDOFF="${STATE}/net-guard.jsonl"
# The most of the hand-off file that is read in one run; the guard never lets it grow past 1 MiB
NET_HANDOFF_MAX=2097152

# Moves what the guard wrote aside, under the lock it writes with, so that no line goes into a file already read. What a
# run that did not finish left is read again, and taken away only as this run finishes (commit_checkpoints).
net_take() {
    local fd
    [[ -f "${NET_HANDOFF}" && ! -L "${NET_HANDOFF}" && -s "${NET_HANDOFF}" ]] || return 0
    exec {fd}<"${NET_HANDOFF}" || return 0
    if flock -w 5 "${fd}"; then
        if [[ -e "${NET_HANDOFF}.reading" ]]; then
            cat -- "${NET_HANDOFF}" >>"${NET_HANDOFF}.reading" && rm -f -- "${NET_HANDOFF}"
        else
            mv -f -- "${NET_HANDOFF}" "${NET_HANDOFF}.reading"
        fi
    fi
    exec {fd}<&-
}

# One finding of the guard's a line. The guard is this image's and root's alone, and what it says is checked all the
# same: names on a network are written by whoever runs it.
read_net_guard() {
    local level key tactic allow allowed noticed text conf
    net_take
    [[ -s "${NET_HANDOFF}.reading" ]] || return 0
    while IFS=$'\x1f' read -r key level tactic allow allowed noticed; IFS= read -r text; do
        conf="${key//-/_}"
        conf="${conf^^}"
        MODE="${SETTING[${conf}]:-off}"
        if [[ "${MODE}" != off ]]; then
            [[ "${allowed}" == yes ]] && ALLOWED_HIT=1
            add "${level}" "${key}" - "${tactic}" "${text}" ${allow:+"allow=${allow}"}
            # The guard already showed this one with its buttons: it is in the lists, and not told a second time
            [[ "${noticed}" != yes ]] || FINDINGS[-1]="$(jq -c '.noticed = "yes"' <<<"${FINDINGS[-1]}")"
        fi
        MODE=on ALLOWED_HIT=0
    done < <(head -c "${NET_HANDOFF_MAX}" -- "${NET_HANDOFF}.reading" | jq -Rr 'fromjson?
        | select(type == "object")
        | select((.key | type) == "string" and (.key | test("^(net-(twin|deauth|router|poison|answers|lookalike|routes|proxy|trust|checks)|clock-jump)$")))
        | select(.level == "quiet" or .level == "normal" or .level == "critical")
        | select((.tactic | type) == "string" and (.tactic | test("^[A-Z][A-Za-z ]{1,40}$")))
        | select((.text | type) == "string" and (.text | length) > 0 and (.text | length) <= 2000)
        | def clean: if type == "string" and length <= 1024 and (test("[[:cntrl:]]") | not) then . else "" end;
          ([.key, .level, .tactic, ((.allow // "") | clean), ((.allowed // "") | clean), ((.noticed // "") | clean)]
             | join("\u001f")),
          (.text | gsub("[[:cntrl:]]"; " "))' 2>/dev/null)
}

# The whole of `--part net`
run_net_part() {
    local key active=false
    read_net_guard
    for key in "${!READERS[@]}"; do
        [[ "${key}" == NET_* ]] || continue
        if [[ "${SETTING[${key}]:-off}" == off ]]; then
            rm -f "${STATE}"/accounts/*/"${READERS[${key}]}.seen"
            continue
        fi
        [[ "${active}" == true ]] || { ACTIVE=" $(active_accounts | tr '\n' ' ') "; active=true; }
        timed "${key}" switched "${key}" read_accounts "${key}"
    done
    # The system's half of what the account readers look for: proxies, authorities, switched-off checks
    timed NET_CONFIG read_net_machine
    # Chains are the watcher's, and read only while it is on
    if [[ ${#FINDINGS[@]} -gt 0 && "${SETTING[WATCHER]:-off}" != off && "${SETTING[CHAINS]:-off}" != off ]]; then
        timed CHAINS switched CHAINS read_chains
    fi
}
