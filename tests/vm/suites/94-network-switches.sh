#!/usr/bin/bash
# The four network switches (ame security short-names, network-time, known-hosts, adapter-hold): each as it ships and
# switched the other way, as it works, and back. The adapter hold with a USB network adapter plugged in while the
# screen is locked (run.mjs's "nic"): held, asked about once unlocked, let go, used at once by the shell the next
# time, not held when plugged in while unlocked, and let go by the switch going off. Each way back needs no terminal.
#   Phase 1: the switches with no adapter; the screen locked and the adapter plugged in
#   Phase 2: held, as a new one; unlocked, it stays held and asked about; let go as "Use it" does, and NetworkManager
#            restarted; locked, replugged at once
#   Phase 3: in use when it went and back on its port within seconds: not held, though locked; unplugged
#   Phase 4: gone, no record left; plugged in again after longer than the 15 seconds
#   Phase 5: held, as a known one; unlocked, the shell lets it go by itself; unplugged
#   Phase 6: plugged in while unlocked
#   Phase 7: used at once; locked, unplugged
#   Phase 8: plugged in again after longer than the 15 seconds
#   Phase 9: held; the switch turned off lets it go; on again; unlocked and unplugged
#   Phase 10: nothing left switched
# vmlab-paths: @sf/usr/libexec/amethystora-hardening @sf/usr/libexec/amethystora-adapter-hold @sf/usr/libexec/amethystora-known-hosts @sf/usr/lib/udev/rules.d/86-amethystora-adapter-hold.rules @sf/usr/lib/systemd/system/amethystora-adapter-hold-arm.service @sf/usr/lib/systemd/resolved.conf.d/* @sf/etc/sysconfig/network @sf/etc/ssh/ssh_config.d/* @ui/modules/adapters.js
source "$(dirname "$0")/lib.sh"

STATE=/var/lib/vmlab-tests/94-network-switches
mkdir -p "${STATE}"
H=/usr/libexec/amethystora-hardening
HELD=/run/amethystora/adapter-hold/held
MAC=52:54:00:77:00:01
PHASE="$(cat "${STATE}/phase" 2>/dev/null || echo 1)"
next() { echo "$((PHASE + 1))" >"${STATE}/phase"; usb_next "$1"; continue_phase; }
same() { if [[ "$2" == "$3" ]]; then ok "$1"; else not_ok "$1" "expected: $3" "found: $2"; fi; }

if ! wait_for 300 has_session; then
    skip "no session for ${TEST_USER} (10-account.sh)"
    finish
fi
wait_for 120 pgrep -u "${TEST_USER}" -x gnome-shell
SESSION="$(loginctl show-user "${TEST_USER}" -p Display --value)"
locked() { [[ "$(loginctl show-session "${SESSION}" -p LockedHint --value)" == yes ]]; }
unlocked() { ! locked; }
lock() { loginctl lock-session "${SESSION}"; check "the screen locks" wait_for 60 locked; }
unlock() { loginctl unlock-session "${SESSION}"; check "the screen unlocks" wait_for 60 unlocked; }
# The adapter run.mjs plugged in, and whether NetworkManager holds it back
adapter() {
    local device
    for device in /sys/class/net/*; do
        [[ "$(cat "${device}/address" 2>/dev/null)" == "${MAC}" ]] && { echo "${device##*/}"; return 0; }
    done
    return 1
}
state() { nmcli -g GENERAL.STATE device show "$(adapter)" 2>/dev/null; }
held() { [[ "$(state)" == "10 "* ]]; }
managed() { local s; s="$(state)"; [[ -n "${s}" && "${s}" != "10 "* ]]; }
record() { cat "${HELD}/$(cat "/sys/class/net/$(adapter)/ifindex")" 2>/dev/null; }
denials() { journalctl -b --no-pager -o cat | grep -E 'avc: +denied' | grep -E 'adapter-hold|comm="busctl".*udev' | head -5; }

case "${PHASE}" in
1)
    # --- Short names -----------------------------------------------------------------------------------------------
    llmnr() { resolvectl llmnr 2>/dev/null | awk '/^Global:/ { print $2 }'; }
    same "short names are not asked of the network as the image ships" "$(llmnr)" no
    "${H}" set short-names on
    check "short names on asks them again" wait_for 30 bash -c '[[ "$(resolvectl llmnr | awk "/^Global:/ { print \$2 }")" != no ]]'
    check "what short names on wrote is the switch's own" \
        cmp <("${H}" expected systemd/resolved.conf.d/50-amethystora-short-names.conf) /etc/systemd/resolved.conf.d/50-amethystora-short-names.conf
    "${H}" set short-names off
    check "short names off: not asked" wait_for 30 bash -c '[[ "$(resolvectl llmnr | awk "/^Global:/ { print \$2 }")" == no ]]'

    # --- A network's time servers ----------------------------------------------------------------------------------
    # NetworkManager's own hook, handed a time server as a DHCP answer would hand it
    hook() {
        rm -f /run/chrony-dhcp/vmlab0.sources
        DHCP4_NTP_SERVERS=192.0.2.123 /usr/lib/NetworkManager/dispatcher.d/20-chrony-dhcp vmlab0 dhcp4-change >/dev/null 2>&1
        grep -qs 192.0.2.123 /run/chrony-dhcp/vmlab0.sources
    }
    if hook; then not_ok "a network's time server is used as the image ships"; else ok "a network's time server is ignored"; fi
    "${H}" set network-time off
    check "network-time use: the network's time server is used" hook
    "${H}" set network-time on
    if hook; then not_ok "a network's time server is used after network-time ignore"; else ok "network-time ignore again"; fi
    rm -f /run/chrony-dhcp/vmlab0.sources

    # --- The code hosts' keys --------------------------------------------------------------------------------------
    knows() { ssh -G github.com | grep -q '^knownhostscommand /usr/libexec/amethystora-known-hosts '; }
    check "ssh asks for the code hosts' keys" knows
    "${H}" set known-hosts off
    if knows; then not_ok "ssh still asks with known-hosts off"; else ok "known-hosts off: ssh is as Fedora has it"; fi
    "${H}" set known-hosts on
    check "known-hosts on again" knows
    same "the file is the image's again" "$(cmp /etc/ssh/ssh_config.d/40-amethystora-known-hosts.conf /usr/etc/ssh/ssh_config.d/40-amethystora-known-hosts.conf && echo same)" same

    # --- The adapter hold ------------------------------------------------------------------------------------------
    check "armed once started up" wait_for 60 test -e /run/amethystora/adapter-hold/armed
    # QEMU's adapter answers to two drivers: the first of them to load takes it, and cdc_subset gives it an address of its own
    modprobe cdc_ether
    # An adapter a run before let go is a known one
    rm -f /var/lib/amethystora/adapter-hold/known
    lock
    next '{"plug": ["nic"]}'
    ;;
2)
    check "the adapter is there" wait_for 30 adapter
    check "held while locked" wait_for 30 held
    same "recorded as a new one" "$(record | cut -c1)" 0
    check "the lock was read" test ! -e /run/amethystora/adapter-hold/failed
    same "SELinux let udev hold it" "$(denials)" ""
    unlock
    sleep 10
    check "a new adapter stays held after the unlock" held
    # "Use it": the release the shell asks for
    check "it can be let go" /usr/libexec/amethystora-adapter-hold release "$(adapter)"
    check "used once let go" wait_for 30 managed
    systemctl restart NetworkManager
    nm-online -q -t 30
    sleep 5
    check "a restarted NetworkManager uses a released adapter too" managed
    lock
    next '{"unplug": ["nic"], "plug": ["nic"]}'
    ;;
3)
    check "the adapter is back" wait_for 30 adapter
    check "in use when it went and back at once: used, though the screen is locked" wait_for 30 managed
    check "with no record of holding it" test -z "$(record)"
    check "the screen is still locked" locked
    same "SELinux let udev see it go" "$(denials)" ""
    next '{"unplug": ["nic"]}'
    ;;
4)
    check "the adapter is gone" bash -c '! grep -qs '"${MAC}"' /sys/class/net/*/address'
    check "no record of a held adapter" bash -c '! compgen -G "/run/amethystora/adapter-hold/held/*"'
    # Longer than the 15 seconds an adapter in use may be away
    sleep 20
    next '{"plug": ["nic"]}'
    ;;
5)
    check "held again while locked, after longer away" wait_for 30 held
    same "recorded as a known one" "$(record | cut -c1)" 1
    same "only root reads the list of adapters used" "$(stat -c %a /var/lib/amethystora/adapter-hold/known)" 600
    unlock
    check "the shell lets a known adapter go by itself at the unlock" wait_for 60 managed
    next '{"unplug": ["nic"]}'
    ;;
6)
    next '{"plug": ["nic"]}'
    ;;
7)
    check "used at once when plugged in while unlocked" wait_for 30 managed
    lock
    next '{"unplug": ["nic"]}'
    ;;
8)
    sleep 20
    next '{"plug": ["nic"]}'
    ;;
9)
    check "held while locked" wait_for 30 held
    "${H}" set adapter-hold off
    check "the switch turned off lets it go" wait_for 30 managed
    check "off keeps no list of adapters" test ! -e /var/lib/amethystora/adapter-hold/known
    check "off masks the rules" test -L /etc/udev/rules.d/86-amethystora-adapter-hold.rules
    "${H}" set adapter-hold on
    check "on again: armed" test -e /run/amethystora/adapter-hold/armed
    check "on again: the image's rules" test ! -e /etc/udev/rules.d/86-amethystora-adapter-hold.rules
    unlock
    next '{"unplug": ["nic"]}'
    ;;
*)
    check "every switch is as the image ships it" bash -c \
        '! "'"${H}"'" managed | grep -E "short-names|sysconfig/network|known-hosts|adapter-hold"'
    finish
    ;;
esac
