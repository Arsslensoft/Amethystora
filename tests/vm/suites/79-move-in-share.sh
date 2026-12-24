#!/usr/bin/bash
# The share of Move in from another computer closes (R9-02, `ame system move-in share`: /usr/libexec/amethystora-move-in-share; plans/
# PLAN-ui-ideas-r8-r9-build.md, Tests of the constraints: The share closes), with the real Samba and the real firewall of the lab's VM, which
# is the one place where that is safe: nothing here reaches past the VM's own network. build_files/shared/test-move-in-share.sh holds the helper to
# its promises against stand-ins; this is what the machine shows. The helper runs on a terminal of its own (a pty), in the test account's user
# manager, as a window's terminal would, and the polkit question for the firewall (an administrator's password, never kept) is answered by a
# rule that lets the account through for hold-port alone while the suite runs, as 79-move-in.sh does for udisks.
#   0. Before: no smbd, nothing listening on 44599, no rule, no folder; the machine's listeners are written down.
#   1. Open: the code is shown, smbd runs as the account and listens on the one address (never every address), its configuration is in the
#      account's runtime folder, and the firewall has rules for 44599 (runtime ones).
#   2. Enter closes it. 3. The helper killed (kill -9) while it is open. 4. The session ended (loginctl terminate-user) while it is open.
#   After each: smbd and Samba's own helpers are gone, port 44599 is closed, the configuration is deleted, the firewall's rules for it are
#   gone, and no listener is new since before. The session is brought back after the last, and the login keyring unlocked again as the
#   lab does at its first login (lib.sh), so that the suites after this one start clean.
# In the third case logind does part of the work (terminate-user ends every process of the account and removes /run/user/UID), so there smbd's
#   and the folder's going say little; what only the helper's own end can do is the firewall's rules, which are the case's point.
# A machine whose firewall is not running is said and the firewall left out; one without smbd or the helper skips the suite.
# vmlab-paths: @sf/usr/libexec/amethystora-move-in-share @sf/usr/libexec/amethystora-hardening @sf/usr/share/polkit-1/actions/org.amethystora.hardening.policy @sf/usr/share/amethystora/allow.d/listeners @sf/*just/system.just
source "$(dirname "$0")/lib.sh"

HELPER=/usr/libexec/amethystora-move-in-share
PORT=44599
POLKIT=/etc/polkit-1/rules.d/00-vmlab-79-share.rules
WORK=/run/vmlab-79-share
UID_T="$(id -u "${TEST_USER}")"
RUNTIME="/run/user/${UID_T}/amethystora/move-in-share"
same() { if [[ "$2" == "$3" ]]; then ok "$1"; else not_ok "$1" "expected: $3" "found: $2"; fi; }

if [[ ! -x "${HELPER}" ]] || ! command -v smbd >/dev/null || ! command -v pkexec >/dev/null; then
    skip "Move in's share is not in this image yet (${HELPER}, smbd, pkexec)"
    finish
fi
if ! wait_for 300 has_session; then
    skip "no session for ${TEST_USER} (10-account.sh)"
    finish
fi
FIREWALL=false
firewall-cmd --state >/dev/null 2>&1 && FIREWALL=true
$FIREWALL || skip "the firewall is not running in this VM: the rules are left out of every check"

# The account's own: driver.py, which runs as it, writes there what it saw
install -d -m 0755 -o "${TEST_USER}" -g "${TEST_USER}" "${WORK}"
ENDED=false
# The account's session back, and the login keyring unlocked as the lab does it once a boot (lib.sh): a session that ended leaves the marker
# of the unlocking behind with a new, locked keyring, and the first Flatpak of a later suite would bring up GNOME's unlock dialog
restore_session() {
    has_session || systemctl restart gdm
    wait_for 120 has_session || { systemctl restart gdm; wait_for 120 has_session; } || { not_ok "the session did not come back"; return 1; }
    rm -f /run/vmlab-keyring
    if rpm -q oo7-daemon gnome-keyring 2>/dev/null | grep -qv 'not installed'; then
        unlock_login_keyring && touch /run/vmlab-keyring
    fi
    ENDED=false
}
# A rule for the share's own port left by a case that failed is taken away: firewalld would keep it for four hours
drop_rules() {
    local zone rule
    ${FIREWALL} || return 0
    for zone in $(firewall-cmd --get-zones 2>/dev/null); do
        while IFS= read -r rule; do
            [[ "${rule}" == *"port=\"${PORT}\""* ]] && firewall-cmd --zone="${zone}" --remove-rich-rule="${rule}" >/dev/null 2>&1
        done < <(firewall-cmd --zone="${zone}" --list-rich-rules 2>/dev/null)
    done
}
cleanup() {
    rm -f "${POLKIT}"
    user_systemctl stop 'vmlab-79-share-*.service' >/dev/null 2>&1
    drop_rules
    ! ${ENDED} || restore_session
    rm -rf "${WORK}"
}
trap cleanup EXIT
# The account is let through for hold-port alone, and for the next hour only (the rule says so itself, so that a suite killed before its trap
# runs leaves nothing that lets anyone through later). Rules an earlier run left are taken away
rm -f /etc/polkit-1/rules.d/00-vmlab-79-share*.rules
cat >"${POLKIT}" <<EOF
polkit.addRule(function (action, subject) {
    if (subject.user == "${TEST_USER}" && action.id == "org.amethystora.hardening.hold-port" && Date.now() < $((($(date +%s) + 3600) * 1000))) { return polkit.Result.YES; }
});
EOF
# The helper on a terminal of its own, as a window gives it; Enter on SIGUSR1, its pid and its end written down
cat >"${WORK}/driver.py" <<'EOF'
import os
import pty
import select
import signal
import sys

run, work = sys.argv[1], sys.argv[2]
pid, fd = pty.fork()
if pid == 0:
    os.execv("/usr/libexec/amethystora-move-in-share", ["amethystora-move-in-share"])
with open(f"{work}/helper.{run}", "w") as handle:
    handle.write(str(pid))
signal.signal(signal.SIGUSR1, lambda *_: os.write(fd, b"\n"))
with open(f"{work}/out.{run}", "wb", buffering=0) as out:
    while True:
        try:
            ready, _w, _x = select.select([fd], [], [], 2)
            if ready:
                data = os.read(fd, 4096)
                if not data:
                    break
                out.write(data)
        except OSError:
            break
_, status = os.waitpid(pid, 0)
with open(f"{work}/exit.{run}", "w") as handle:
    handle.write(str(os.waitstatus_to_exitcode(status)))
EOF
chmod 0755 "${WORK}/driver.py"
# A pkexec of somebody else's first on the helper's PATH: never started, since the helper names /usr/bin/pkexec (audit
# 2026-12-23, E-2)
PLANTED=/tmp/vmlab-79-pkexec.ran
rm -f "${PLANTED}"
install -d -m 0755 "${WORK}/path"
printf '#!/usr/bin/bash\n: >%s\nexit 126\n' "${PLANTED}" >"${WORK}/path/pkexec"
chmod 0755 "${WORK}/path/pkexec"

# What is there of the share
smbd_running() { pgrep -u "${TEST_USER}" -x 'smbd|samba-dcerpcd|rpcd_.*' >/dev/null || pgrep -u "${TEST_USER}" -f 'move-in-share/smb\.conf' >/dev/null; }
no_smbd() { ! smbd_running; }
port_open() { [[ -n "$(ss -Htln "sport = :${PORT}")" ]]; }
port_closed() { ! port_open; }
no_conf() { [[ ! -e "${RUNTIME}" && ! -e "${RUNTIME}/smb.conf" ]]; }
rules_open() { firewall-cmd --list-all-zones 2>/dev/null | grep -q "port=\"${PORT}\""; }
no_rules() { ! rules_open; }
listeners() { ss -Htln | awk '{ print $4 }' | sort -u; }
BEFORE="$(listeners)"
# What listens now that did not before: other programs' listeners coming and going are not the share's
new_listeners() { comm -13 <(echo "${BEFORE}") <(listeners); }

# --- 0. Before ---------------------------------------------------------------------------------------------------------
no_smbd && ok "before: no smbd runs for the account" || not_ok "before: smbd runs" "$(pgrep -a -u "${TEST_USER}" smbd)"
port_closed && ok "before: nothing listens on ${PORT}" || not_ok "before: something listens on ${PORT}" "$(ss -Htlnp "sport = :${PORT}")"
no_conf && ok "before: the share has no folder or configuration" || not_ok "before: the share's folder is there"
if $FIREWALL; then no_rules && ok "before: no rule of the firewall names ${PORT}" || not_ok "before: a rule of the firewall names ${PORT}"; fi
[[ "$(systemctl is-active smb.service 2>/dev/null)" != active ]] && ok "before: the system's own Samba service is not what shares" || not_ok "before: the system's smb.service is active"

# open RUN: the helper started in the user manager; true once it shows the code, false (with what it said) when it ended or never did
open_share() {
    local run="$1"
    user_bus systemd-run --user --collect --quiet --unit="vmlab-79-share-${run}" --description=vmlab-79 --setenv=PATH="${WORK}/path:/usr/local/bin:/usr/bin" \
        /usr/bin/python3 "${WORK}/driver.py" "${run}" "${WORK}" >/dev/null 2>&1
    shown() { grep -aq 'Password:' "${WORK}/out.${run}" 2>/dev/null || [[ -e "${WORK}/exit.${run}" ]]; }
    wait_for 90 shown && grep -aq 'Password:' "${WORK}/out.${run}"
}
helper_pid() { cat "${WORK}/helper.$1" 2>/dev/null; }
driver_pid() { user_systemctl show "vmlab-79-share-$1.service" -p MainPID --value; }
# Everything closed, from what the machine shows, within SECONDS
closed() {
    local how="$1" seconds="$2"
    wait_for "${seconds}" no_smbd && ok "${how}: smbd and Samba's own helpers are gone" || not_ok "${how}: smbd still runs" "$(pgrep -a -u "${TEST_USER}" -f 'smbd|smb\.conf|rpcd_|samba-dcerpcd' | head -n 6)"
    wait_for 10 port_closed && ok "${how}: port ${PORT} is closed" || not_ok "${how}: port ${PORT} still listens" "$(ss -Htlnp "sport = :${PORT}")"
    wait_for 10 no_conf && ok "${how}: the configuration is deleted" || not_ok "${how}: the share's folder is still there" "$(ls -la "${RUNTIME}" 2>&1 | head -n 8)"
    if $FIREWALL; then
        wait_for 20 no_rules && ok "${how}: the firewall's rules for ${PORT} are removed" || not_ok "${how}: a rule of the firewall still names ${PORT}" "$(firewall-cmd --list-all-zones 2>/dev/null | grep "port=\"${PORT}\"" | head -n 4)"
    fi
    local now
    now="$(new_listeners)"
    [[ -z "${now}" ]] && ok "${how}: nothing listens that did not before" || not_ok "${how}: something listens that did not before" "${now}"
}
# Open, and what is true while it is
while_open() {
    local run="$1" out
    if ! open_share "${run}"; then
        not_ok "${run}: the share did not open" "$(tail -c 600 "${WORK}/out.${run}" 2>/dev/null)"
        return 1
    fi
    ok "${run}: the share opened and showed its code"
    smbd_running && ok "${run}: smbd runs, as the account" || not_ok "${run}: smbd does not run"
    [[ -n "$(pgrep -u "${TEST_USER}" -x smbd)" ]] && ! pgrep -u root -x smbd >/dev/null && ok "${run}: no smbd runs as root" || not_ok "${run}: smbd runs as root, or not as the account"
    wait_for 15 port_open && ok "${run}: port ${PORT} listens" || not_ok "${run}: port ${PORT} does not listen"
    out="$(ss -Htln "sport = :${PORT}" | awk '$4 ~ /^(0\.0\.0\.0|\*|\[::\]):/ { print $4 }')"
    [[ -z "${out}" ]] && ok "${run}: it listens on the network's own address, never on every address" || not_ok "${run}: it listens on every address" "${out}"
    [[ -s "${RUNTIME}/smb.conf" ]] && ok "${run}: its configuration is in the account's runtime folder (memory)" || not_ok "${run}: no configuration in ${RUNTIME}"
    if $FIREWALL; then rules_open && ok "${run}: the firewall holds rules for ${PORT}" || not_ok "${run}: the firewall holds no rule for ${PORT}"; fi
}

# --- 1/2. Enter closes it ----------------------------------------------------------------------------------------------
if while_open enter; then
    [[ ! -e "${PLANTED}" ]] && ok "enter: a pkexec planted first on PATH was not started" || not_ok "enter: the helper started the pkexec found on PATH"
    kill -USR1 "$(driver_pid enter)"
    exits() { [[ -e "${WORK}/exit.enter" ]]; }
    wait_for 60 exits && same "enter: the helper ended well" "$(<"${WORK}/exit.enter")" 0 || not_ok "enter: the helper did not end after Enter" "$(tail -c 400 "${WORK}/out.enter")"
    grep -aq 'The code no longer works' "${WORK}/out.enter" && ok "enter: it says the code no longer works" || not_ok "enter: it did not say the code no longer works"
    closed enter 30
fi

# --- 3. The helper killed ----------------------------------------------------------------------------------------------
if while_open kill9; then
    kill -9 "$(helper_pid kill9)"
    # Nothing of ours is left to clean up: smbd's parent-death signal, the guard and the firewall helper's pipe do it
    closed kill9 60
fi

# --- 4. The session ended ----------------------------------------------------------------------------------------------
if while_open session; then
    ENDED=true
    loginctl terminate-user "${TEST_USER}"
    closed session 120
    # The session back for the suites after this one, the keyring unlocked again
    restore_session
fi
finish
