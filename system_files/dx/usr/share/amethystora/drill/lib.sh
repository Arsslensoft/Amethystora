#!/usr/bin/bash
# What the fire drill's stand-ins share (sourced, never run). `ame security drill` (amethystora-drill) and the VM
# suite 35-detection-coverage.sh use the same files: one stand-in a file, each harmless, each saying which switch
# should speak, what the watcher says when it does, and how it is taken away again.
#
# A stand-in is sourced into a subshell and one of its functions run:
#   standin_what     one line: what it does, for the report
#   standin_ready    0 when it can be tried here, else one line saying why not
#   standin_plant    does it
#   standin_release  optional: something harmless again, after three seconds, so the audit log hands over the events
#                    before it
#   standin_clean    takes away everything it made
# and sets KEY (the switch in security.conf), FINDING (the watcher's key), TECHNIQUE (ATT&CK), NEEDS (other switches).
#
# The caller sets DRILL_TOKEN (8 hex), DRILL_DIR (a folder only root writes, holding drill-sleep, drill-cat and
# drill-true), DRILL_STATE (a folder of its own), DRILL_ACCOUNT, DRILL_UID, DRILL_HOME (real path) and, when it
# runs the stand-ins another way than setpriv, its own as_account, spawn_account, stop_account and as_account_stdin.

# as_account_stdin SCRIPT [ARG]...: bash SCRIPT run as the account, in its session's login, so that the audit rules
# (auid at 1000 and up) see it. What the account chose never goes into SCRIPT: it is "$1" and on
declare -F as_account_stdin >/dev/null || as_account_stdin() {
    local script="$1"
    shift
    setpriv --reuid="${DRILL_UID:?}" --regid="$(id -g "${DRILL_ACCOUNT:?}")" --init-groups -- \
        /usr/bin/env -i HOME="${DRILL_HOME:?}" USER="${DRILL_ACCOUNT}" LOGNAME="${DRILL_ACCOUNT}" \
        PATH=/usr/bin:/usr/sbin LANG=C.UTF-8 /usr/bin/bash --norc --noprofile -c "${script}" drill "$@"
}
# ...with no stdin, so that a stand-in's program cannot drain the caller's
declare -F as_account >/dev/null || as_account() { as_account_stdin "$@" </dev/null; }

# spawn_account NAME SCRIPT [ARG]...: a program that stays, as the account, its process ID kept to stop it by and
# what it prints in DRILL_STATE/NAME.out
declare -F spawn_account >/dev/null || spawn_account() {
    local name="$1" script="$2"
    shift 2
    as_account "${script}" "$@" >"${DRILL_STATE:?}/${name:?}.out" 2>/dev/null &
    echo "$!" >"${DRILL_STATE:?}/${name:?}.pid"
}
# stop_account NAME PROGRAM: only the process this run started, and only while it still runs PROGRAM: a number
# given out again since belongs to somebody else
declare -F stop_account >/dev/null || stop_account() {
    local pid
    pid="$(cat "${DRILL_STATE:?}/$1.pid" 2>/dev/null)" || return 0
    [[ "${pid}" =~ ^[0-9]+$ && "$(readlink "/proc/${pid}/exe" 2>/dev/null)" == "$2"* ]] && kill "${pid}" 2>/dev/null
    rm -f "${DRILL_STATE:?}/${1:?}.pid"
    return 0
}

# drill_create PATH NAME: a new file of the account's from stdin, never over one that is there and never through a
# link; the folders it had to make are remembered, and taken away again if nothing else is in them
drill_create() {
    local path="$1" name="$2" dir
    dir="${path%/*}"
    while [[ "${dir}" == "${DRILL_HOME:?}"/* && ! -e "${dir}" ]]; do
        printf '%s\n' "${dir}" >>"${DRILL_STATE:?}/${name:?}.dirs"
        dir="${dir%/*}"
    done
    # shellcheck disable=SC2016 # $1 is the script's own argument
    as_account_stdin 'umask 022; mkdir -p -- "${1%/*}" && set -C && cat >"$1"' "${path:?}"
}
# drill_remove NAME PATH...: the files a stand-in made, and the folders drill_create had to make for them
drill_remove() {
    local name="$1" path dir
    shift
    for path in "$@"; do
        # shellcheck disable=SC2016
        as_account 'rm -f -- "${1:?}"' "${path:?}"
    done
    [[ -s "${DRILL_STATE:?}/${name:?}.dirs" ]] || return 0
    while IFS= read -r dir; do
        # shellcheck disable=SC2016
        [[ -n "${dir}" ]] && as_account 'rmdir -- "${1:?}" 2>/dev/null || true' "${dir}"
    done <"${DRILL_STATE:?}/${name:?}.dirs"
    rm -f "${DRILL_STATE:?}/${name:?}.dirs"
}

# Whether the audit rules, or the file-watch sensor's list, watch PATH: rules are written at start-up, for the folders
# that were there then
drill_watched() {
    grep -qF -- "$1" /etc/audit/rules.d/60-amethystora.rules /etc/audit/rules.d/61-amethystora-home.rules \
        /run/amethystora/sensor/watch.list 2>/dev/null
}

# A string as a regex that means only itself
drill_re() { sed 's/[][\\.*^$+?(){}|]/\\&/g' <<<"$1"; }
# The mark's lines (amethystora-drill-mark): what the watcher may call the drill's, and the files it planted
drill_expect() { printf 'match\t%s\t%s\t%s\n' "$1" "$2" "$3" >>"${DRILL_STATE:?}/mark.lines"; }
drill_planted() { printf 'file\t%s\t%s\t%s\n' "$1" "$(drill_sum "$1")" "$(drill_ctime "$1")" >>"${DRILL_STATE:?}/mark.lines"; }
drill_removed() { printf 'file\t%s\t%s\t0\n' "$1" "$(drill_sum "$1")" >>"${DRILL_STATE:?}/mark.lines"; }
# What an audit sentence about PATH reads like: one program of the system's, and no other path before it
drill_audit_sentence() {
    printf '^%s: [^/]* %s using /usr/[^ ]+( \\([0-9]+ times\\))?$' "$(drill_re "$1")" "$(drill_re "$2")"
}
