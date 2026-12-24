#!/usr/bin/bash
# The file-watch sensor (amethystora-sensor, plans/done/PLAN-audit-cost.md) covers the always-on keys:
# a write to a watched file or folder is recorded by the sensor, read back by the security watcher, and said,
# exactly as the audit rules would have. A boot the sensor did not take fails it (the maintainer's Q3): the
# lab runs the image's own kernel, so the default keys falling back to the audit rules here means they will
# on the machines too, with the cost back. A machine set to keep the audit rules is skipped, and 30-detection
# covers the audit path.
# vmlab-paths: apps/sensor/* @sf/usr/libexec/amethystora-security-* @sf/usr/share/amethystora/audit/* @sf/usr/libexec/amethystora-audit-* @sf/usr/libexec/amethystora-hardening
source "$(dirname "$0")/lib.sh"

HISTORY=/var/log/amethystora-security-events.jsonl
plan=/run/amethystora/sensor/plan

# The audit log and the watcher ship off, and the sensor runs only with both on: on, as `ame security settings`
# turns them on, then a restart, since the sensor takes the boot
security_on WATCHER AUDIT_LOG || reboot_and_continue

if ! grep -qx 'identity sensor' "${plan}" 2>/dev/null; then
    if /usr/libexec/amethystora-hardening is-on audit-locked 2>/dev/null ||
        /usr/libexec/amethystora-security-config --is AUDIT_LOG off; then
        skip "this machine keeps the audit rules (audit-locked, or the audit log off)"
    else
        not_ok "the default keys fell back to the audit rules: the sensor did not load on this kernel" \
            "plan: $(paste -sd' ' "${plan}" 2>/dev/null)" \
            "probe: $(cat /var/lib/amethystora/security/sensor-probe 2>/dev/null)" \
            "$(journalctl -b -u amethystora-audit-rules.service -u amethystora-sensor.service --no-pager 2>/dev/null | tail -n 15)"
    fi
    finish
fi

check "the sensor service is running" systemctl is-active --quiet amethystora-sensor.service
# It is watching only once it has registered every folder, after its BPF load; wait for it to say so before
# making the changes below, so they are not missed in that window.
wait_for 120 test -f /run/amethystora/sensor/ready &&
    ok "the sensor finished registering" || not_ok "the sensor did not become ready within 120 s"
# Nobody could log in before it was watching: it said so (READY=1) before systemd-user-sessions started. Only
# for the instance that started at boot; a restart since moves its timestamp past the logins.
if [[ "$(systemctl show -p NRestarts --value amethystora-sensor.service)" == 0 ]]; then
    ready_at="$(systemctl show -p ActiveEnterTimestampMonotonic --value amethystora-sensor.service)"
    logins_at="$(systemctl show -p ExecMainStartTimestampMonotonic --value systemd-user-sessions.service)"
    check "the logins waited until the sensor was watching" test "${ready_at}" -le "${logins_at}"
else
    skip "the sensor restarted since boot; its start no longer tells when the logins opened"
fi
# What it registers as /tmp and /var/tmp is the real ones, not a private copy of its own
sensor_pid="$(systemctl show -p MainPID --value amethystora-sensor.service)"
check "the sensor sees the real /tmp and /var/tmp" sh -c \
    "[ \"\$(nsenter -t ${sensor_pid} -m stat -c %d:%i /tmp /var/tmp)\" = \"\$(stat -c %d:%i /tmp /var/tmp)\" ]"
# With the sensor active the kernel audits no system call: auditctl is just the task filter
check "no per-syscall audit rule is loaded" sh -c 'auditctl -l | grep -qE -- "(never,task|task,never)" && ! auditctl -l | grep -qE -- "^-[wa] .*(-k |key=)"'
check "the sensor is writing its log" test -f /var/log/amethystora-sensor/audit.log

# Prime the watcher so it has a point to read on from, then make the changes, so they fall after it.
check "the security watcher primes" systemctl start amethystora-security-watch.service
before="$(wc -l <"${HISTORY}" 2>/dev/null || echo 0)"

# A write to each always-on key's watched place, as root (these keys record any actor): a write-open of an
# account file, and a file made then removed in each watched folder. Nothing's content changes.
bash -c ': >>/etc/passwd'
touch /etc/sudoers.d/amethystora-sensor-test && rm -f /etc/sudoers.d/amethystora-sensor-test
touch /etc/systemd/system/amethystora-sensor-test.service && rm -f /etc/systemd/system/amethystora-sensor-test.service
touch /etc/amethystora/amethystora-sensor-test && rm -f /etc/amethystora/amethystora-sensor-test
# A folder made and removed, and a link made and removed: the system calls whose kernel functions took one more
# argument in 6.19 (struct delegated_inode), which a stale signature read as the result and the new name
mkdir /etc/systemd/system/amethystora-sensor-test.d && rmdir /etc/systemd/system/amethystora-sensor-test.d
ln -s /dev/null /etc/systemd/system/amethystora-sensor-link.service && rm -f /etc/systemd/system/amethystora-sensor-link.service
# A later write, so ausearch releases the ones above (it holds an event until a newer one), then settle
sleep 4
: >>/etc/passwd
sleep 3

check "the security watcher runs" systemctl start amethystora-security-watch.service
found="$(tail -n +"$((before + 1))" "${HISTORY}" 2>/dev/null)"
expect() {
    local what="$1" filter="$2"
    if jq -e -s "any(.[]; ${filter})" <<<"${found}" >/dev/null 2>&1; then
        ok "the sensor recorded: ${what}"
    else
        not_ok "the sensor did not record: ${what}" "$(jq -r -s '.[] | "\(.key) \(.level): \(.text)"' <<<"${found}" | tail -n 20)"
    fi
}
expect "a write to an account file (identity)" '.key == "identity" and (.text | contains("/etc/passwd"))'
expect "a change to the sudoers folder (privilege)" '.key == "privilege" and (.text | contains("amethystora-sensor-test"))'
expect "a change to what starts by itself (persistence)" '.key == "persistence" and (.text | contains("amethystora-sensor-test.service"))'
expect "a change to a security setting (hardening)" '.key == "hardening" and (.text | contains("amethystora-sensor-test"))'
expect "a folder made, by its own name, as done" \
    '.key == "persistence" and (.text | contains(" successfully created-directory /etc/systemd/system/amethystora-sensor-test.d using "))'
# ausearch's sentence names a symlink by its folder alone
expect "a link made, as done" \
    '.key == "persistence" and (.text | contains(" successfully symlinked to /etc/systemd/system/ using /usr/bin/ln"))'
expect "a folder removed, as done" \
    '.key == "persistence" and (.text | contains(" successfully deleted /etc/systemd/system/amethystora-sensor-test.d using "))'

# The loop that drains the ring buffer says it is alive, with or without an event (heartbeat, in seconds since boot
# as /proc/uptime counts them), and registering new folders does not hold it up: a tree of folders moved into a
# watched place is registered by a worker, while a write to a watched file is still recorded at once.
beat_age() { echo $(($(cut -d. -f1 /proc/uptime) - $(cat /run/amethystora/sensor/heartbeat 2>/dev/null || echo 0))); }
check "the sensor's heartbeat is fresh" test "$(beat_age)" -le 15
before="$(wc -l <"${HISTORY}" 2>/dev/null || echo 0)"
tree=/etc/systemd/amethystora-sensor-tree
mkdir -p "${tree}"
for i in $(seq 1 1500); do mkdir -p "${tree}/d${i}/sub"; done
mkdir -p "${tree}/m/mnt"
mount -t tmpfs none "${tree}/m/mnt"
mv "${tree}" /etc/systemd/system/amethystora-sensor-tree.d
bash -c ': >>/etc/passwd'
check "the sensor's heartbeat is fresh while it registers a tree" test "$(beat_age)" -le 15
# The tree's folders are watched once the worker has opened them; a mount inside it is not the tree
sleep 10
touch /etc/systemd/system/amethystora-sensor-tree.d/d1500/sub/amethystora-sensor-deep.service
touch /etc/systemd/system/amethystora-sensor-tree.d/m/mnt/amethystora-sensor-mounted.service
sleep 4
: >>/etc/passwd
sleep 3
systemctl start amethystora-security-watch.service
found="$(tail -n +"$((before + 1))" "${HISTORY}" 2>/dev/null)"
expect "a write to an account file while a tree is registered" '.key == "identity" and (.text | contains("/etc/passwd"))'
expect "a file in the deepest folder of a tree moved in" '.key == "persistence" and (.text | contains("amethystora-sensor-deep.service"))'
if jq -e -s 'any(.[]; (.text | contains("amethystora-sensor-mounted.service")))' <<<"${found}" >/dev/null 2>&1; then
    not_ok "a mount inside a watched tree was registered as part of it"
else
    ok "a mount inside a watched tree is not registered as part of it"
fi
umount "/etc/systemd/system/amethystora-sensor-tree.d/m/mnt" 2>/dev/null
rm -rf /etc/systemd/system/amethystora-sensor-tree.d

test_past() { (($(date +%s) > $1)); }
# How much the sensor's maps and ring buffer cost, for the record
rss="$(systemctl show -p MemoryCurrent --value amethystora-sensor.service 2>/dev/null)"
[[ "${rss}" =~ ^[0-9]+$ ]] && echo "# sensor memory: $((rss / 1024 / 1024)) MB"

# What is done to the sensor is said: a signal it lives through, which it records itself, and a kill, which
# systemd undoes within a second and the watcher says by the restart. Last, since it restarts the sensor.
# What happens within two minutes of a switch's own command (security_on, at the start) is taken for the person's, and only
# recorded: on a fast machine this comes that soon
noted_at="$(cut -f1 /var/lib/amethystora/security/notes 2>/dev/null | tail -n 1)"
[[ "${noted_at}" =~ ^[0-9]+$ ]] && wait_for 130 test_past "$((noted_at + 122))"
before="$(wc -l <"${HISTORY}" 2>/dev/null || echo 0)"
# Counted from here: the sensor may have been restarted already this boot (a live push of a new sensor kills it)
restarts="$(systemctl show -p NRestarts --value amethystora-sensor.service)"
kill -CONT "${sensor_pid}"
sleep 2
kill -KILL "${sensor_pid}"
check "systemd started the sensor again after a kill" wait_for 60 sh -c \
    "[ \"\$(systemctl show -p NRestarts --value amethystora-sensor.service)\" -gt ${restarts} ] && systemctl is-active --quiet amethystora-sensor.service"
check "the security watcher runs after the kill" systemctl start amethystora-security-watch.service
found="$(tail -n +"$((before + 1))" "${HISTORY}" 2>/dev/null)"
expect "a signal sent to it" '.key == "hardening" and .level == "critical" and (.text | contains("reached for the file-watch sensor itself"))'
expect "its restart after a kill" '.key == "hardening" and .level == "critical" and (.text | contains("stopped and was started again"))'

finish
