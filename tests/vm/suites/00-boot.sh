#!/usr/bin/bash
# The machine as it first boots: everything started, Secure Boot and lockdown on, the TPM there, the image's
# own kernel modules loading under Secure Boot (make-disk.sh enrolls its certificates, as an owner would),
# and nothing crashed.
# vmlab-paths: @sf/usr/lib/systemd/* @sf/etc/systemd/* @sf/usr/lib/bootc/* @sf/usr/lib/modprobe.d/* @sf/usr/lib/sysctl.d/* apps/sensor/* @sf/usr/libexec/amethystora-start-times @sf/usr/libexec/amethystora-boot-guard
source "$(dirname "$0")/lib.sh"

state="$(systemctl is-system-running --wait 2>/dev/null)"
if [[ "${state}" == running ]]; then
    ok "every unit started"
else
    failed="$(systemctl --failed --no-legend --plain | awk '{print $1}')"
    not_ok "the system is ${state}: $(paste -sd ' ' <<<"${failed}")" \
        "$(for unit in ${failed}; do journalctl -b -u "${unit}" -p warning --no-pager -o cat | tail -n 3; done)"
fi
check "Secure Boot is on" sh -c 'mokutil --sb-state | grep -q "SecureBoot enabled"'
check "the kernel is locked down" grep -qE '\[(integrity|confidentiality)\]' /sys/kernel/security/lockdown
check "a TPM 2.0 is there" test -c /dev/tpmrm0
check "the booted deployment is the image under test" sh -c 'rpm-ostree status --booted --json | jq -e ".deployments[0].\"container-image-reference\" | test(\"amethystora\")"'
check "the image's own kernel module loads under Secure Boot (v4l2loopback)" modprobe v4l2loopback
# The audit log, the security watcher, the virus scanner and the settings audit ship off (security.conf): auditd,
# the audit rules' generator and the file-watch sensor each end at their ExecCondition= at boot, and nothing is
# watched until the owner turns them on. 39-old-audit-rules.sh, 32-sensor-parity.sh and 30-detection.sh turn the
# audit log on and check the rules and the sensor at boot.
check "the watcher, the audit log, the virus scanner and the settings audit ship off" sh -c \
    '[ "$(/usr/libexec/amethystora-security-config --all | grep -E "^(WATCHER|AUDIT_LOG|VIRUS_SCAN|SETTINGS_AUDIT|ADVISORIES)=" | sort | paste -sd " ")" = \
        "ADVISORIES=off AUDIT_LOG=off SETTINGS_AUDIT=off VIRUS_SCAN=off WATCHER=off" ]'
for unit in auditd.service amethystora-audit-rules.service amethystora-sensor.service; do
    check "${unit} was skipped at boot by its ExecCondition=" sh -c \
        "[ \"\$(systemctl show -P ActiveState ${unit}) \$(systemctl show -P Result ${unit})\" = 'inactive exec-condition' ]"
done
check "no audit rule is loaded" sh -c '[ "$(auditctl -l 2>&1)" = "No rules" ]'
# kargs.d put it there; the system setup's step for machines rpm-ostree updates ran, found it and did nothing
check "the console is not asked its size at boot" grep -qwF systemd.tty.term.console=dumb /proc/cmdline
check "the system setup ran its console step" wait_for 60 jq -e '.version.system."console-query" == "1"' \
    /root/.local/share/amethystora/setup_versioning.json
check "network stack uses BBR congestion control" sh -c '[[ "$(sysctl -n net.ipv4.tcp_congestion_control)" == bbr ]]'
check "network stack uses Fair Queue qdisc" sh -c '[[ "$(sysctl -n net.core.default_qdisc)" == fq ]]'
check "dirty page writeback limits are set in bytes" sh -c '[[ "$(sysctl -n vm.dirty_bytes)" == 268435456 && "$(sysctl -n vm.dirty_background_bytes)" == 67108864 ]]'
# Nothing the start pulls in wants network-online.target, which NetworkManager-wait-online then holds multi-user.target
# back for. Without --all, list-dependencies follows only a target's wants and never saw the timers that did (uupd's,
# dnf's cache timer); with it, every unit of the start is there, and a timer's wants count even when its condition fails
boot_units="$(systemctl list-dependencies --all --plain default.target | awk '{print $1}' | sort -u)"
pullers="$(for unit in $(systemctl show -p WantedBy,RequiredBy --value network-online.target); do
    grep -qx "${unit}" <<<"${boot_units}" && echo "${unit}"
done)"
if [[ -z "${pullers}" ]] && ! grep -qx network-online.target <<<"${boot_units}"; then
    ok "boot units do not pull Wants=network-online.target"
else
    not_ok "boot units pull Wants=network-online.target" "${pullers:-network-online.target is part of the start}"
fi
# ...and the start did reach multi-user.target before the network was waited for, if it ever was (a timer's service later)
check "multi-user.target is reached without waiting for the network" sh -c 'online="$(systemctl show -p ActiveEnterTimestampMonotonic --value network-online.target)"
    [[ "${online}" == 0 || "$(systemctl show -p ActiveEnterTimestampMonotonic --value multi-user.target)" -lt "${online}" ]]'
dumps="$(coredumpctl list --no-legend --no-pager 2>/dev/null)"
if [[ -z "${dumps}" ]]; then ok "nothing crashed"; else not_ok "something crashed" "${dumps}"; fi
finish
