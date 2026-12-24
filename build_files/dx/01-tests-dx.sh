#!/usr/bin/bash

echo "::group:: ===$(basename "$0")==="

set -eoux pipefail

IMPORTANT_PACKAGES_DX=(
    bpftool
    codium
    containerd.io
    docker-ce
    docker-buildx-plugin
    docker-compose-plugin
    flatpak-builder
    gdb
    libvirt
    ltrace
    perf
    qemu
    rr
    strace
    valgrind
    wireshark
)

for package in "${IMPORTANT_PACKAGES_DX[@]}"; do
    rpm -q "${package}" >/dev/null || { echo "Missing package: ${package}... Exiting"; exit 1 ; }
done

# genisoimage is Fedora's, not negativo17's CDDL mkisofs (00-dx.sh)
[[ "$(rpm -q --queryformat '%{VENDOR}' genisoimage)" == "Fedora Project" ]]
rpm -q mkisofs >/dev/null && false

# The development apps are installed on the first boot, beside the ones every image comes with
grep -q "^\[Flatpak Preinstall org.gnome.Builder\]$" /usr/share/flatpak/preinstall.d/amethystora-dx.preinstall

IMPORTANT_UNITS=(
    podman.socket
    virtqemud.socket
)

for unit in "${IMPORTANT_UNITS[@]}"; do
    if ! systemctl is-enabled "$unit" 2>/dev/null | grep -q "^enabled$"; then
        echo "${unit} is not enabled"
        exit 1
    fi
done

# Docker's socket is off until `ame dev docker on` (amethystora-docker-socket), and the update keeps it on for a
# machine whose docker group has a member (test-docker-socket.sh)
[[ "$(systemctl is-enabled docker.socket 2>/dev/null)" == disabled ]] || { echo "docker.socket is not disabled"; exit 1; }
test -x /usr/libexec/amethystora-docker-socket
test -x /usr/share/amethystora/system-setup.hooks.d/35-docker-socket.sh
bash /ctx/build_files/shared/test-docker-socket.sh

for unit in virtqemud.service virtlxcd.service virtvboxd.service virtxend.service; do
    if systemctl is-enabled "$unit" 2>/dev/null | grep -q "^enabled$"; then
        echo "${unit} should be socket-activated, not enabled at boot"
        exit 1
    fi
done


# Passing a USB device to a virtual machine asks an administrator: the rule names the action spice-glib ships
grep -rqF 'action id="org.spice-space.lowlevelusbaccess"' /usr/share/polkit-1/actions
grep -qF 'org.spice-space.lowlevelusbaccess' /usr/share/polkit-1/rules.d/50-amethystora-spice-usb.rules
grep -qF 'polkit.Result.AUTH_ADMIN' /usr/share/polkit-1/rules.d/50-amethystora-spice-usb.rules

# qemu-bridge-helper (setuid root) is allowed no bridge, for any account
if grep -qE '^[[:space:]]*allow' /etc/qemu/bridge.conf; then
    echo "/etc/qemu/bridge.conf allows a bridge"
    exit 1
fi

# incus-workaround copies the right files and is enabled by nothing
grep -qF 'cp /usr/bin/incus-agent /usr/local/bin/overrides/incus-agent' /usr/lib/systemd/system/incus-workaround.service
grep -qF 'cp -R /usr/lib/incus /usr/local/lib/overrides/incus' /usr/lib/systemd/system/incus-workaround.service
if systemctl is-enabled incus-workaround.service 2>/dev/null | grep -q "^enabled$"; then
    echo "incus-workaround.service is enabled"
    exit 1
fi

# `ame security drill` against a stand-in machine with the real watcher, and `ame security coverage` against its table
bash /ctx/build_files/shared/test-coverage.sh /usr
bash /ctx/build_files/shared/test-drill.sh /usr

# Check this download (ame security verify): its refusals and what it may send, against real signatures and stand-ins; the
# fetched cosign's manifest is one amethystora-fetch reads
test -x /usr/libexec/amethystora-verify
test -x /usr/share/amethystora/user-setup.hooks.d/25-files-menu-dev.sh
grep -q 'amethystora-dx-only "ame security verify"' /usr/share/amethystora/just/security.just
jq -e '.name == "cosign" and .kind == "binary" and (.sha256 | test("^[0-9a-f]{64}$")) and (.url | startswith("https://"))' /usr/share/amethystora/fetch/cosign.json >/dev/null
bash /ctx/build_files/shared/test-sec-verify.sh

# The test browser (ame security test-browser): a throwaway profile with the proxy and its authority, and nothing else
command -v certutil firefox >/dev/null
grep -q 'amethystora-dx-only "ame security test-browser"' /usr/share/amethystora/just/security.just
bash /ctx/build_files/shared/test-sec-browser.sh

# The security lab (ame lab): its template and fetch manifest pin one image by digest; its scope refusals, the rules a
# room gets and that a room which cannot hold them is torn down, with a stand-in podman (the VM suite proves the room)
test -x /usr/libexec/amethystora-lab
command -v nft ip nsenter >/dev/null
grep -q '^mod lab$' /usr/share/amethystora/just/00-entry.just
bash /ctx/build_files/shared/test-sec-lab.sh

# The developer commands (dev-security): their programs are here, port 443 is taken by nothing until `ame dev names on`, the
# names' root half holds to its promises, and the search's `project:` is on
for program in amethystora-dev-names amethystora-dev-project amethystora-dev-names-setup amethystora-dev-container-open; do
    test -x "/usr/libexec/${program}"
done
# Not grep -q: it stops at the first match, and what still writes (this script's own trace too) then dies of SIGPIPE
{ /usr/libexec/amethystora-dev-names || true; } 2>&1 | grep '^usage:' >/dev/null
# The port it shares on is the image's own to the watcher, in this image alone (build-dx.sh)
[[ "$(grep -cxF '/usr/libexec/amethystora-dev-names 44597' /usr/share/amethystora/allow.d/listeners)" == 1 ]]
{ /usr/libexec/amethystora-dev-project || true; } 2>&1 | grep '^usage:\|never runs as root' >/dev/null
bash /ctx/build_files/shared/test-dev-names.sh
[[ "$(systemctl is-enabled amethystora-dev-names.socket 2>/dev/null)" != enabled ]]
[[ "$(systemctl --global is-enabled amethystora-dev-names-proxy.socket 2>/dev/null)" != enabled ]]
grep -qx 'projects=true' /usr/share/glib-2.0/schemas/zz2-amethystora-dx-project.gschema.override
for tool in bwrap qrencode ssh-keygen; do
    command -v "${tool}" >/dev/null
done

# Every setuid, setgid and file-capability program of the image is named below. A package that brings another one
# is said in the build until somebody has looked at what it gives and added it here.
ALLOWED_PRIVILEGED=(
    # the base image's
    /usr/bin/fusermount
    /usr/bin/fusermount3
    /usr/bin/unix_chkpwd
    /usr/bin/pam_timestamp_check
    /usr/bin/pkexec
    /usr/bin/grub2-set-bootflag
    /usr/bin/umount
    /usr/bin/mount
    /usr/bin/mount.nfs
    /usr/bin/vmware-user-suid-wrapper
    /usr/bin/passwd
    /usr/bin/su
    /usr/bin/sudo
    /usr/bin/lockdev
    /usr/libexec/lxc/lxc-user-nic
    /usr/libexec/utempter/utempter
    /usr/lib/polkit-1/polkit-agent-helper-1
    /usr/bin/arping
    /usr/bin/clockdiff
    /usr/bin/mtr-packet
    /usr/bin/newuidmap
    /usr/bin/newgidmap
    /usr/bin/suexec
    /usr/libexec/sssd/krb5_child
    /usr/libexec/sssd/ldap_child
    /usr/libexec/sssd/selinux_child
    /usr/libexec/sssd/sssd_pam
    /usr/libexec/gstreamer-1.0/gst-ptp-helper
    /usr/libexec/gvfsd-nfs
    # dx's, read from Fedora 45's packages: spice-glib (setuid, with a polkit rule above), qemu-common (setuid,
    # with no bridge allowed above) and wireshark-cli (capabilities, runnable by the group wireshark only)
    /usr/libexec/spice-gtk-x86_64/spice-client-glib-usb-acl-helper
    /usr/libexec/qemu-bridge-helper
    /usr/bin/dumpcap
    # not read from a package: VSCodium's Electron sandbox and NVIDIA's module loader, which the first build
    # that has them shows
    /usr/share/codium/chrome-sandbox
    /usr/bin/nvidia-modprobe
)
command -v getcap >/dev/null
CAPS_FOUND=$(getcap -r /usr)
mapfile -t PRIVILEGED < <({ find /usr -type f \( -perm -4000 -o -perm -2000 \); awk '{print $1}' <<<"$CAPS_FOUND"; } | sort -u)
echo "Setuid, setgid and file-capability programs:"
printf '%s\n' "${PRIVILEGED[@]}"
UNEXPECTED=0
for program in "${PRIVILEGED[@]}"; do
    [[ -z "$program" ]] && continue
    if ! printf '%s\n' "${ALLOWED_PRIVILEGED[@]}" | grep -qxF -- "$program"; then
        echo "::warning::${program} is setuid, setgid or has file capabilities, and is not in the list of 01-tests-dx.sh"
        UNEXPECTED=1
    fi
done
# A warning until a dx build has shown the list whole (it was first written from Fedora's packages, without a dx
# image at hand): then this line becomes [[ "$UNEXPECTED" == 0 ]]
[[ "$UNEXPECTED" == 0 ]] || echo "::warning::01-tests-dx.sh: the list of privileged programs is not complete"

# What `ame dev` fetches and runs beyond the image (amethystora-fetch, the tools container) and the virtual machines of `ame dev vm`,
# against stand-ins: nothing fetched without a yes and unchecked, a tool with no network, a guest that cannot reach this computer
bash /ctx/build_files/shared/test-fetch.sh /usr/libexec /usr/libexec /usr/share/amethystora/fetch
test -x /usr/libexec/amethystora-dev-vm
test -x /usr/libexec/virtiofsd
for program in /usr/bin/qemu-system-x86_64 /usr/bin/qemu-img /usr/bin/genisoimage /usr/bin/passt /usr/share/edk2/ovmf/OVMF_CODE.fd \
    /usr/share/edk2/ovmf/OVMF_VARS.fd /usr/share/edk2/ovmf/OVMF_CODE.secboot.fd /usr/share/edk2/ovmf/OVMF_VARS.secboot.fd \
    /usr/lib64/qemu/ui-sdl.so /usr/lib64/libdecor/plugins-1/libdecor-cairo.so; do
    test -e "${program}"
done
bash /ctx/build_files/shared/test-dev-vm.sh
bash /ctx/build_files/shared/test-dev-rr.sh

# `ame system try-image`: signed images only, asked before a download, root's part taking nothing but a signed digest
test -x /usr/libexec/amethystora-try-image
test -x /usr/libexec/amethystora-try-image-disk
bash /ctx/build_files/shared/test-try-image.sh
# Security tools of the developer image: erase a drive, freeze what happened, a record of your work, ame dev audit. Each
# helper against stand-ins; no drive is touched and nothing is fetched
for helper in amethystora-erase amethystora-freeze amethystora-evidence-record amethystora-vault-sign amethystora-dev-audit amethystora-while-away; do
    test -x "/usr/libexec/${helper}"
done
ame --show security erase | grep -F /usr/libexec/amethystora-erase >/dev/null
ame --show security freeze | grep -F /usr/libexec/amethystora-freeze >/dev/null
ame --show security record | grep -F /usr/libexec/amethystora-evidence-record >/dev/null
ame --show dev audit | grep -F /usr/libexec/amethystora-dev-audit >/dev/null
jq -e '.sha256 | test("^[0-9a-f]{64}$")' /usr/share/amethystora/fetch/avml.json /usr/share/amethystora/fetch/osv-scanner.json >/dev/null
# The weekly refresh of the audit's lists is off until asked for
test ! -e /etc/systemd/user/timers.target.wants/amethystora-audit-lists.timer
bash /ctx/build_files/shared/test-erase.sh
bash /ctx/build_files/shared/test-freeze.sh
bash /ctx/build_files/shared/test-evidence-record.sh
bash /ctx/build_files/shared/test-dev-audit.sh
# While you were away: off as shipped, its start measurement a timer whose service is skipped while off
[[ "$(/usr/libexec/amethystora-security-config WHILE_AWAY)" == off ]]
systemctl is-enabled --quiet amethystora-boot-measure.timer
grep -q "^ExecCondition=/usr/libexec/amethystora-security-config --is WHILE_AWAY on$" \
    /usr/lib/systemd/system/amethystora-boot-measure.service
ame --show security while-away | grep -F /usr/libexec/amethystora-while-away >/dev/null
bash /ctx/build_files/shared/test-while-away.sh

# The developer commands (ame dev ...): each helper against stand-ins of its own (their tests say what)
bash /ctx/build_files/shared/test-dev-clean.sh
bash /ctx/build_files/shared/test-dev-profile.sh
bash /ctx/build_files/shared/test-dev-states.sh
bash /ctx/build_files/shared/test-dev-identity.sh
bash /ctx/build_files/shared/test-dev-doctor.sh
bash /ctx/build_files/shared/test-dev-crash.sh
bash /ctx/build_files/shared/test-dev-secrets.sh
# The developer image turns the crash card and the developer answers on, where the shell reads its keys
ui=/usr/share/gnome-shell/extensions/amethystora-ui@arsslensoft.github.io/schemas
[[ "$(GSETTINGS_BACKEND=memory gsettings --schemadir "${ui}" get org.gnome.shell.extensions.amethystora-ui.pill crash-card)" == true ]]
[[ "$(GSETTINGS_BACKEND=memory gsettings --schemadir "${ui}" get org.gnome.shell.extensions.amethystora-ui.search dev-answers)" == true ]]
[[ "$(GSETTINGS_BACKEND=memory gsettings get org.gnome.shell.extensions.amethystora-ui.pill crash-card)" == true ]]
test -s /usr/share/amethystora/agents/knowledge/playbooks/wont-work-here.md
# The developer commands run in the folder they were typed in, not in the recipes' (projects, clean, the profile's command,
# identity, a service's branch)
just --justfile /usr/share/amethystora/just/dev.just --dump --dump-format json |
    jq -e '[.recipes[] | select(.name | IN("audit", "ci", "clean", "container", "doctor", "https", "identity", "open", "profile", "projects", "record", "replay", "run-closed",
        "secrets", "service", "slow", "try", "vm")) | .attributes | index("no-cd")] | length == 18 and all(. != null)' >/dev/null

# Running code that is not trusted (ame dev run-closed and what is built on it): the programs it needs, its helpers,
# and the run itself where the build gives namespaces (tests/vm/suites/77-closed-run.sh runs it under SELinux)
for program in pasta tc bwrap strace tshark editcap; do
    command -v "${program}" >/dev/null || { echo "Missing program: ${program}"; exit 1; }
done
for helper in closed-run dev-run-closed dev-try dev-slow dev-install-guard dev-https sec-capture sec-watch-run sec-inspect sec-dissect sec-dissect-in; do
    test -x "/usr/libexec/amethystora-${helper}"
done
bash /ctx/build_files/shared/test-closed-helpers.sh
bash /ctx/build_files/shared/test-closed-run.sh

echo "::endgroup::"
