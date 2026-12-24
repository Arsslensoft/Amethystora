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
    local level key tactic allow allowed noticed network text conf
    net_take
    [[ -s "${NET_HANDOFF}.reading" ]] || return 0
    while IFS=$'\x1f' read -r key level tactic allow allowed noticed network; IFS= read -r text; do
        conf="${key//-/_}"
        conf="${conf^^}"
        MODE="${SETTING[${conf}]:-off}"
        if [[ "${MODE}" != off ]]; then
            [[ "${allowed}" == yes ]] && ALLOWED_HIT=1
            add "${level}" "${key}" - "${tactic}" "${text}" ${allow:+"allow=${allow}"}
            # The guard already showed this one with its buttons: it is in the lists, and not told a second time. The
            # network's name is kept beside it, so that `ame security network forget` finds it.
            [[ "${noticed}" != yes && -z "${network}" ]] ||
                FINDINGS[-1]="$(jq -c --arg noticed "${noticed}" --arg network "${network}" \
                    '. + if $noticed == "yes" then {noticed: "yes"} else {} end
                    | . + if $network != "" then {network: $network} else {} end' <<<"${FINDINGS[-1]}")"
        fi
        MODE=on ALLOWED_HIT=0
    done < <(head -c "${NET_HANDOFF_MAX}" -- "${NET_HANDOFF}.reading" | jq -Rr 'fromjson?
        | select(type == "object")
        | select((.key | type) == "string" and (.key | test("^(net-(twin|deauth|router|poison|answers|lookalike|routes|proxy|trust|checks)|clock-jump)$")))
        | select(.level == "quiet" or .level == "normal" or .level == "critical")
        | select((.tactic | type) == "string" and (.tactic | test("^[A-Z][A-Za-z ]{1,40}$")))
        | select((.text | type) == "string" and (.text | length) > 0 and (.text | length) <= 2000)
        | def clean: if type == "string" and length <= 1024 and (test("[[:cntrl:]]") | not) then . else "" end;
          ([.key, .level, .tactic, ((.allow // "") | clean), ((.allowed // "") | clean), ((.noticed // "") | clean),
              ((.network // "") | clean)] | join("\u001f")),
          (.text | gsub("[[:cntrl:]]"; " "))' 2>/dev/null)
}

# The network modes of every account in one run of the reader each, its lines then put apart, one file a mode, for
# read_accounts to take. A mode it did not read to the end has no file, and is read by itself.
read_accounts_together() {
    local key modes="" mode user uid gid home groups rc dir
    for key in NET_PROXY NET_TRUST NET_CHECKS; do
        [[ "${SETTING[${key}]:-off}" == off ]] || modes+="${modes:+,}${READERS[${key}]}"
    done
    [[ "${modes}" == *,* ]] || return 0
    while IFS=: read -r user _ uid gid _ home _; do
        [[ " ${ACTIVE} " == *" ${uid} "* ]] || continue
        home="$(realpath -q "${home}" || true)"
        [[ -n "${home}" && -d "${home}" ]] || continue
        [[ "${gid}" =~ ^[0-9]+$ ]] || gid="$(stat -c %g "${home}")"
        groups=--init-groups
        id -nu "${uid}" >/dev/null 2>&1 || groups=--clear-groups
        dir="${STATE}/accounts/${uid}"
        run_reader "${user}" "${uid}" "${gid}" "${home}" "${groups}" "${modes}" "${dir}/together.out"
        [[ "$(stat -c %s "${dir}/together.out" 2>/dev/null || echo 0)" -le 4194304 ]] || rm -f "${dir}/together.out"
        for mode in ${modes//,/ }; do
            rm -f "${dir}/${mode}.ready"
            grep -qF -- "{\"mode\":\"${mode}\",\"done\":\"yes\"}" "${dir}/together.out" 2>/dev/null || continue
            (umask 077
                jq -Rc --arg mode "${mode}" 'fromjson? | select(type == "object" and .mode == $mode and .done != "yes")' \
                    "${dir}/together.out" >"${dir}/${mode}.ready")
        done
        rm -f "${dir}/together.out"
    done < <(accounts)
}

# What a network can set up (a proxy, an authority, a switched-off check), each account's and the machine's
read_net_settings() {
    local key active=false
    for key in "${!READERS[@]}"; do
        [[ "${key}" == NET_* ]] || continue
        if [[ "${SETTING[${key}]:-off}" == off ]]; then
            rm -f "${STATE}"/accounts/*/"${READERS[${key}]}.seen"
            continue
        fi
        if [[ "${active}" == false ]]; then
            ACTIVE=" $(active_accounts | tr '\n' ' ') "
            active=true
            read_accounts_together
        fi
        timed "${key}" switched "${key}" read_accounts "${key}"
    done
    # The system's half of what the account readers look for: proxies, authorities, switched-off checks
    timed NET_CONFIG read_net_machine
}

# The whole of `--part net`: what the guard saw, and, when it asked (a network was joined), what that network may have
# set up. A finding costs no more than itself.
run_net_part() {
    read_net_guard
    if [[ -e "${STATE}/net-guard.readers" ]]; then
        rm -f "${STATE}/net-guard.readers"
        read_net_settings
    fi
    # Chains are the watcher's, and read only while it is on
    if [[ ${#FINDINGS[@]} -gt 0 && "${SETTING[WATCHER]:-off}" != off && "${SETTING[CHAINS]:-off}" != off ]]; then
        timed CHAINS switched CHAINS read_chains
    fi
}
