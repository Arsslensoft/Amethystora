#!/usr/bin/bash
# What the scanners and the watcher cost, as the maintainer chose it on 2026-12-02: clamd takes a share of the
# processor rather than half a core (VIRUS_SCAN_SPEED, through amethystora-security-generator, brings the cap
# back with background), its idle timer runs only while it does, the signatures wait a quarter of an hour after
# boot, the watcher runs as often as WATCH_EVERY says, the setuid sweep leaves out the homes' caches and keeps
# the rest of them, and root's BPF programs are not blinded. The keys it changes are put back at the end.
# vmlab-paths: @sf/usr/lib/systemd/system/clamd@* @sf/usr/lib/systemd/system/amethystora-clamd-idle.* @sf/usr/lib/systemd/system/amethystora-freshclam.timer @sf/usr/lib/systemd/system/amethystora-security-watch.* @sf/usr/lib/systemd/system-generators/* @sf/usr/libexec/amethystora-security-* @sf/usr/lib/sysctl.d/*
source "$(dirname "$0")/lib.sh"

CONFIG=/usr/libexec/amethystora-security-config
HOME_DIR="/var/home/${TEST_USER}"
PLANTED=("${HOME_DIR}/.local/bin/vmlab-setuid" "${HOME_DIR}/.cache/vmlab/vmlab-setuid")
every_before="$("${CONFIG}" WATCH_EVERY)"
speed_before="$("${CONFIG}" VIRUS_SCAN_SPEED)"

if ! wait_for 300 has_session; then
    skip "no session for ${TEST_USER} (10-account.sh)"
    finish
fi

cleanup() {
    rm -f "${PLANTED[@]}"
    rmdir "${HOME_DIR}/.cache/vmlab" 2>/dev/null
    "${CONFIG}" set WATCH_EVERY "${every_before}" >/dev/null 2>&1
    "${CONFIG}" set VIRUS_SCAN_SPEED "${speed_before}" >/dev/null 2>&1
    systemctl daemon-reload
    systemctl restart amethystora-security-watch.timer
}
trap cleanup EXIT

timers() { systemctl show -P TimersMonotonic "$1"; }
same() { if [[ "$2" == "$3" ]]; then ok "$1"; else not_ok "$1" "expected: $3" "found: $2"; fi; }

same "root's BPF programs are not blinded" "$(sysctl -n net.core.bpf_jit_harden)" 1
timers amethystora-freshclam.timer | grep -q 'OnBootUSec=15min' &&
    ok "the signatures wait a quarter of an hour after boot" || not_ok "the freshclam timer" "$(timers amethystora-freshclam.timer)"

# --- clamd: a share, not a cap, and unloaded five minutes after the last scan ------------------------------------

security_on VIRUS_SCAN
"${CONFIG}" set VIRUS_SCAN_SPEED normal >/dev/null
systemctl daemon-reload
same "clamd's share as the image ships" "$(systemctl show -P CPUWeight clamd@scan.service)" 100
same "and no cap" "$(systemctl show -P CPUQuotaPerSecUSec clamd@scan.service)" infinity
"${CONFIG}" set VIRUS_SCAN_SPEED background >/dev/null
systemctl daemon-reload
same "background caps clamd at half a core" "$(systemctl show -P CPUQuotaPerSecUSec clamd@scan.service)" 500ms
same "with a small share" "$(systemctl show -P CPUWeight clamd@scan.service)" 20
"${CONFIG}" set VIRUS_SCAN_SPEED fast >/dev/null
systemctl daemon-reload
same "fast gives clamd a large share" "$(systemctl show -P CPUWeight clamd@scan.service)" 400
same "and the disk as anything else has it (best-effort)" "$(systemctl show -P IOSchedulingClass clamd@scan.service)" 2
"${CONFIG}" set VIRUS_SCAN_SPEED normal >/dev/null
systemctl daemon-reload

systemctl stop clamd@scan.service 2>/dev/null
same "the idle timer is stopped with clamd" "$(systemctl is-active amethystora-clamd-idle.timer)" inactive
if /usr/libexec/amethystora-clamav-signature-age >/dev/null 2>&1; then
    if timeout 180 systemctl start clamd@scan.service; then
        same "clamd's start starts the idle timer" "$(systemctl is-active amethystora-clamd-idle.timer)" active
        timers amethystora-clamd-idle.timer | grep -q 'OnUnitInactiveUSec=5min' &&
            ok "which stops clamd five minutes after the last scan" || not_ok "the idle timer" "$(timers amethystora-clamd-idle.timer)"
        systemctl stop clamd@scan.service
        same "and its stop stops it" "$(systemctl is-active amethystora-clamd-idle.timer)" inactive
    else
        not_ok "clamd did not start" "$(systemctl status clamd@scan.service --no-pager 2>&1 | tail -n 8)"
    fi
else
    skip "clamd is not started: there are no current signatures"
fi

# --- How often the watcher runs ---------------------------------------------------------------------------------

timers amethystora-security-watch.timer | grep -q 'OnUnitActiveUSec=15min' &&
    ok "the watcher runs every 15 minutes as the image ships" || not_ok "the watcher's timer" "$(timers amethystora-security-watch.timer)"
# The longer intervals are times of the clock, which go on counting while the machine sleeps
for pair in 'hourly:*-*-* *:00:00' '6h:*-*-* 00/6:00:00' 'daily:*-*-* 00:00:00'; do
    "${CONFIG}" set WATCH_EVERY "${pair%%:*}" >/dev/null
    systemctl daemon-reload
    systemctl restart amethystora-security-watch.timer
    calendar="$(systemctl show -P TimersCalendar amethystora-security-watch.timer)"
    grep -qF "OnCalendar=${pair#*:} ;" <<<"${calendar}" && ! timers amethystora-security-watch.timer | grep -q OnUnitActiveUSec &&
        timers amethystora-security-watch.timer | grep -q 'OnBootUSec=5min' &&
        ok "WATCH_EVERY=${pair%%:*} reaches the timer" || not_ok "WATCH_EVERY=${pair%%:*}" "${calendar}" "$(timers amethystora-security-watch.timer)"
done
"${CONFIG}" set WATCH_EVERY 15min >/dev/null
systemctl daemon-reload
[[ -z "$(ls -A /run/systemd/generator/amethystora-security-watch.timer.d 2>/dev/null)" ]] &&
    ok "back to 15min leaves no drop-in" || not_ok "a drop-in is left" "$(ls /run/systemd/generator/amethystora-security-watch.timer.d)"
# ON_BATTERY still decides for a timed run: the service's own condition, which the drop-in leaves alone
systemctl cat amethystora-security-watch.service | grep -q 'ON_BATTERY run || systemd-ac-power' &&
    ok "a timed run still waits for mains power while ON_BATTERY=skip" || not_ok "the battery condition is gone"

# --- The setuid sweep ---------------------------------------------------------------------------------------------

security_on WATCHER SETUID_SWEEP
install -d -o "${TEST_USER}" -m 0700 "${HOME_DIR}/.local/bin" "${HOME_DIR}/.cache/vmlab"
for file in "${PLANTED[@]}"; do install -m 4755 /dev/null "${file}"; done
rm -f /var/lib/amethystora/security/swept
timeout 600 systemctl start amethystora-security-watch.service
list="$(cat /var/lib/amethystora/security/setuid.list 2>/dev/null)"
grep -qxF "${PLANTED[0]}" <<<"${list}" && ok "a setuid file in a home is found" || not_ok "the sweep missed ${PLANTED[0]}" "${list}"
grep -qxF "${PLANTED[1]}" <<<"${list}" && not_ok "the sweep read a cache" || ok "a home's cache is left out"
seconds="$(jq -r '.timings.SETUID_SWEEP // empty' /var/lib/amethystora/security/status.json 2>/dev/null)"
echo "# the sweep took ${seconds:-?} ms"
finish
