#!/usr/bin/bash
# The apps layer (layers/apps.Containerfile, plans/done/PLAN-build-layers.md): the Amethystora apps (apps/, a Cargo workspace), built with Fedora's Rust
# on the same base image they run on, so that they link against the GTK and libadwaita the image has. The
# tests run first: the shared crate's, which hold every date, number and list to what the Electron windows
# wrote, and every app's, Notes' among them reading and writing the Electron window's own files. Only the
# program and the licences of the crates built into it leave the stage, in /out (13-apps.sh installs them):
# the toolchain and the crates' sources stay here, and the build itself is cleared away once done. The
# stage's Node runs Notes' tests of the Electron side, and the checks written in JavaScript in 20-tests.sh.
#
# Cargo.lock pins every crate by version and checksum (--locked), and the crates come from crates.io, which
# serves them by that checksum.

echo "::group:: ===$(basename "$0")==="

set -eoux pipefail

# The toolchain and the libraries' headers from Fedora's own repositories alone: the base image also has
# negativo17's, which outranks Fedora's.
# clang, bpftool, libbpf-devel and kernel-devel (for vmlinux.h) build amethystora-sensor's BPF object; the
# sensor links Fedora's libbpf, which the image itself carries, so nothing of libbpf is vendored. pam-devel is for
# pam_amethystora_any.so, which links the image's own libpam.
dnf5 -y install --repo=fedora --repo=updates --setopt=install_weak_deps=False \
    rust cargo gcc gtk4-devel libadwaita-devel jq nodejs clang llvm bpftool libbpf-devel kernel-devel libseccomp-devel \
    mutter-devel pam-devel
# The Vault: the openssl crate (keys and certificates, in the one short-lived child that loads libcrypto) builds against
# openssl-devel, and its tests hold the work to what other programs make of it: openssl, osslsigncode, pdfsig and pdftotext
# (poppler-utils), certutil (nss-tools), ssh-keygen, oathtool, qrencode, a JDK for jarsigner and a private dbus-daemon
# for the service's desktop tests
dnf5 -y install --repo=fedora --repo=updates --setopt=install_weak_deps=False \
    openssl-devel pkgconf-pkg-config openssl osslsigncode poppler-utils nss-tools openssh-clients oathtool qrencode \
    java-latest-openjdk-devel dbus-daemon
# Node's whole ICU data, for 20-tests.sh's checks of numbers and dates in other languages (Fedora's node has only
# English without it); the package is named after the node version, so ask the one that came with nodejs.
# 20-tests.sh points NODE_ICU_DATA at /apps-stage/usr/share/node-*/icudata, since it runs this node from there.
dnf5 -y install --repo=fedora --repo=updates --setopt=install_weak_deps=False \
    "$(rpm -qf --qf '%{NAME}' "$(command -v node)" | sed 's/-bin$//')-full-i18n"

# The workspace is copied out of the read-only context, and built outside it
cp -a /ctx/apps /tmp/apps
cd /tmp/apps
export CARGO_TARGET_DIR=/tmp/target CARGO_HOME=/tmp/cargo CARGO_TERM_COLOR=never
# The crates compiled by the last build of the same lock, this week (the cargo layer), when there is one: cargo
# then compiles only the workspace's own crates. Those it tells apart by their files' times, which are made newer
# than anything in the cache, so that a change is never taken for the build before it
if [[ -d /cargo-cache/cargo/target ]]; then
    cp -a /cargo-cache/cargo/target "${CARGO_TARGET_DIR}"
    cp -a /cargo-cache/cargo/home "${CARGO_HOME}"
    find /tmp/apps -exec touch {} +
fi
cargo fetch --locked

# The AI agent's search ranks passages by meaning with potion-base-8M (MIT), pinned in model.sh: its files come
# from the model layer (layers/model.Containerfile, mounted at /model), never from Hugging Face here, and are
# checked against their SHA-256 again. The agent tools' tests compare their tokenizer and vectors with it, and
# their golden questions are asked of an index of the source tree's pages (AMETHYSTORA_ROOT).
# shellcheck source=build_files/shared/model.sh
source /ctx/build_files/shared/model.sh
mkdir -p /out/model
cp /model/* /out/model/
model_check /out/model
# The few files of system_files the tests compare the apps with (the layer's COPY lines). The golden questions skip
# here, without the manual: 20-tests.sh asks every one of them of the image's own index
export AMETHYSTORA_MODEL=/out/model AMETHYSTORA_ROOT=/ctx/system_files/shared

# A tool a Vault test needs and the stage lacks fails the build, where it would otherwise skip with a line and pass
export VAULT_VERIFIERS_REQUIRED=1

# The Vault's PDF test signs through the real PKCS#11 module, which `cargo test` does not build: build it first. (The test backend's
# run below writes the same file; the last build of the module, further down, makes the real one again.)
cargo build --release --locked -p amethystora-vault-pkcs11
# The golden tests of the shared crate compare with what Chromium wrote in UTC. One thread: Notes' tests
# run its timers on GLib's default main context, which only one thread may own
TZ=UTC cargo test --release --locked --workspace -- --test-threads=1
# The PKCS#11 module signs a PDF through pdfsig only with its test backend, which is never built into the image
TZ=UTC cargo test --release --locked -p amethystora-vault-pkcs11 --features amethystora-vault-pkcs11/test-backend -- --test-threads=1
cargo build --release --locked -p amethystora-apps
# The sensor is a binary of its own (no GTK): it loads a BPF object and writes audit records for the
# security watcher (plans/done/PLAN-audit-cost.md).
cargo build --release --locked -p amethystora-sensor
# Ask before connect's daemon (no GTK): it answers the packet queue for an app's first connection
cargo build --release --locked -p amethystora-outbound
# The network guard (no GTK): says when a network looks like someone is in the middle
cargo build --release --locked -p amethystora-net-guard
# The agent's tools are two more (no GTK): its MCP server and the helper that runs its root commands
cargo build --release --locked -p amethystora-agent-tools
# And one more for Amethystora Clipboard, the GNOME Shell extension, which seals its history with it
cargo build --release --locked -p amethystora-clipboard-seal
# The phone link's program (no GTK): it speaks the KDE Connect protocol, so that the phone's app works with it
cargo build --release --locked -p amethystora-connect
# Move to this computer: the two ends of a move over the home network (no GTK)
cargo build --release --locked -p amethystora-move
# The freeze guard (no GTK): it pauses the program that takes all of the memory, and answers the rescue key
cargo build --release --locked -p amethystora-freeze-guard
# `ame dev share`, `ame dev names` and the developer image's project commands (no GTK): build-dx.sh installs them
cargo build --release --locked -p amethystora-dev-names
cargo build --release --locked -p amethystora-dev-project
# The plugin system (plans/done/PLAN-plugins.md): the host that runs plugins in a sandbox, the root helper that is the only writer of
# their store, and the sandbox's seccomp filter, written by a small C program with libseccomp (the version the image has)
cargo build --release --locked -p amethystora-plugin-host
gcc -Wall -O2 -o /tmp/seccomp-gen /tmp/apps/plugin-host/seccomp/gen.c -lseccomp
/tmp/seccomp-gen /out/seccomp.bpf
# An AI agent's sandbox (plans/done/PLAN-agent-sandbox.md): the same program, allowing the agent's own namespaces
/tmp/seccomp-gen --agent /out/agent-sandbox.bpf
# The Vault (plans/done/PLAN-vault.md): the service, its command line and the child that does its libcrypto work,
# the PKCS#11 module pdfsig loads, and the network service that sync reaches a server through (no key, no state)
cargo build --release --locked -p amethystora-vault-service -p amethystora-vault-pkcs11 -p amethystora-vault-net
# The glass's paint in native code (plans/PLAN-shell-performance.md, phase 3): a library GNOME Shell loads through
# introspection, linked against the image's own Mutter (whose libraries carry GNOME's major version), and its typelib,
# compiled from the hand-written GIR against Mutter's
cargo build --release --locked -p amethystora-glass
# polkit's prompt with the fingerprint, a security key and the password at the same time (etc/pam.d/polkit-1): a PAM module,
# loaded into polkit's root helper, with nothing in it but libc
cargo build --release --locked -p amethystora-pam-any
MUTTER_API="$(pkg-config --list-package-names | sed -n 's/^mutter-clutter-\([0-9]*\)$/\1/p' | sort -n | tail -n 1)"
[[ -n "${MUTTER_API}" ]]
sed -e "s|@LIBRARY@|/usr/lib64/amethystora/libamethystora_glass.so|" -e "s|@MUTTER@|${MUTTER_API}|g" \
    /tmp/apps/glass/AmethystoraGlass-1.gir.in >/tmp/AmethystoraGlass-1.gir
gi-compile-repository --includedir "/usr/lib64/mutter-${MUTTER_API}" -o /tmp/AmethystoraGlass-1.typelib /tmp/AmethystoraGlass-1.gir
ldd "${CARGO_TARGET_DIR}/release/libamethystora_glass.so" | grep -q "libmutter-clutter-${MUTTER_API}\.so" ||
    { echo "::error::libamethystora_glass.so is not linked against Mutter ${MUTTER_API}'s Clutter"; exit 1; }

mkdir -p /out/licenses
install -Dpm0755 "${CARGO_TARGET_DIR}/release/amethystora-apps" /out/amethystora-apps
install -Dpm0755 "${CARGO_TARGET_DIR}/release/amethystora-sensor" /out/amethystora-sensor
install -Dpm0755 "${CARGO_TARGET_DIR}/release/amethystora-outbound" /out/amethystora-outbound
for program in amethystora-agent-tools amethystora-agent-root amethystora-clipboard-seal amethystora-connect amethystora-freeze-guard amethystora-move amethystora-plugin-host amethystora-plugin-root \
    amethystora-vault-service amethystora-vault-cli amethystora-vault-work amethystora-vault-net \
    git-credential-amethystora docker-credential-amethystora amethystora-net-guard \
    amethystora-dev-names amethystora-dev-project; do
    install -Dpm0755 "${CARGO_TARGET_DIR}/release/${program}" "/out/${program}"
done
install -Dpm0755 "${CARGO_TARGET_DIR}/release/libamethystora_vault_pkcs11.so" /out/libamethystora_vault_pkcs11.so
install -Dpm0755 "${CARGO_TARGET_DIR}/release/libamethystora_glass.so" /out/libamethystora_glass.so
install -Dpm0755 "${CARGO_TARGET_DIR}/release/libpam_amethystora_any.so" /out/pam_amethystora_any.so
install -Dpm0644 /tmp/AmethystoraGlass-1.typelib /out/AmethystoraGlass-1.typelib
# The service holds every open vault's keys and must never map libcrypto (its memory is 8 MB, and libcrypto parses what it is
# given): the openssl crate is the work child's and the command line's alone
for program in amethystora-vault-service; do
    ! ldd "${CARGO_TARGET_DIR}/release/${program}" | grep -q libcrypto ||
        { echo "::error::${program} is linked against libcrypto"; exit 1; }
done
# It must link the image's own libbpf, not a vendored copy, or the version it was built against travels with
# it: the image carries libbpf and the apps stage built against the same Fedora release.
ldd "${CARGO_TARGET_DIR}/release/amethystora-sensor" | grep -q 'libbpf\.so\.1' ||
    { echo "::error::amethystora-sensor is not linked against the system libbpf"; exit 1; }

# Every crate built into the program (its normal dependencies: build tools and test-only crates are not in
# it), with its licence, and the licence and notice files it ships: most are MIT or Apache-2.0, whose
# terms ask for their notices to travel with the program
cargo tree --locked -p amethystora-apps -p amethystora-sensor -p amethystora-outbound -p amethystora-agent-tools -p amethystora-clipboard-seal -p amethystora-connect -p amethystora-freeze-guard \
    -p amethystora-move -p amethystora-plugin-host -p amethystora-vault-service -p amethystora-vault-pkcs11 -p amethystora-vault-net -p amethystora-glass \
    -p amethystora-pam-any -p amethystora-net-guard -p amethystora-dev-names -p amethystora-dev-project -e normal --prefix none --format '{p}' |
    sed -n 's/^\([^ ]*\) v\([^ ]*\)\( (\*)\)\{0,1\}$/\1\t\2/p' | sort -u >/tmp/built.tsv
cargo metadata --locked --format-version 1 >/tmp/metadata.json
jq -r '.packages[] | select(.source != null)
    | [.name, .version, (.license // "see its licence file"), (.repository // ""), (.manifest_path | sub("/Cargo.toml$"; ""))]
    | @tsv' /tmp/metadata.json | sort -u >/tmp/packages.tsv
printf '# The Rust crates built into the Amethystora apps, amethystora-sensor, the agent tools, the clipboard seal, the phone link, the freeze guard, the move, the plugin host, the Vault, the glass, the polkit PAM module and the network guard: name, version, licence, source\n' \
    >/out/licenses/CRATES
missing=()
while IFS=$'\t' read -r name version licence repository folder; do
    grep -qxF "${name}"$'\t'"${version}" /tmp/built.tsv || continue
    printf '%s\t%s\t%s\t%s\n' "${name}" "${version}" "${licence}" "${repository}" >>/out/licenses/CRATES
    mkdir -p "/out/licenses/${name}-${version}"
    find "${folder}" -maxdepth 1 -type f \( -iname 'LICEN[CS]E*' -o -iname 'COPYING*' -o -iname 'NOTICE*' -o -iname 'COPYRIGHT*' -o -iname 'UNLICENSE*' \) \
        -exec install -pm0644 -t "/out/licenses/${name}-${version}" {} +
    rmdir "/out/licenses/${name}-${version}" 2>/dev/null && missing+=("${name}-${version}")
done </tmp/packages.tsv
# Every crate in the program is listed, and one that ships no licence file of its own stops the build, so
# that its licence is looked at before it reaches the image
[[ "$(($(wc -l </out/licenses/CRATES) - 1))" == "$(wc -l </tmp/built.tsv)" ]]
if ((${#missing[@]})); then
    echo "::error::crates with no licence file of their own: ${missing[*]}"
    exit 1
fi
ls -l /out
echo "$(($(wc -l </out/licenses/CRATES) - 1)) crates, each with its licence"

# The layer: /out, and the Node that 20-tests.sh runs from /apps-stage with its own libraries (not glibc's, which
# the image has), and its whole ICU data
mkdir -p /stage/usr/bin /stage/usr/lib64
mv /out /stage/out
NODE="$(readlink -f "$(command -v node)")"
cp -L "${NODE}" /stage/usr/bin/node
ldd "${NODE}" | awk '$3 ~ /^\// { print $3 }' | grep -Ev '/(libc|libm|libpthread|libdl|librt|ld-linux[^/]*)\.so' |
    xargs -r cp -L -t /stage/usr/lib64
for icu in /usr/share/node-*/icudata; do
    mkdir -p "/stage${icu%/*}"
    cp -a "${icu}" "/stage${icu}"
done
env LD_LIBRARY_PATH=/stage/usr/lib64 NODE_ICU_DATA="$(echo /stage/usr/share/node-*/icudata)" /stage/usr/bin/node \
    -e 'if (new Intl.NumberFormat("de").format(1234.5) !== "1.234,5") process.exit(1)'

# The crates compiled, for the cargo layer: the workspace's own crates are left out, which cargo compiles anyway
if [[ -n "${CARGO_SAVE:-}" ]]; then
    for crate in $(jq -r '.packages[] | select(.source == null) | .name' /tmp/metadata.json | tr - _ | sort -u); do
        # build/CRATE-HASH before cargo 1.100, build/CRATE/HASH in its build-dir layout
        rm -rf "${CARGO_TARGET_DIR}"/release/deps/{,lib}"${crate}"-* "${CARGO_TARGET_DIR}"/release/.fingerprint/"${crate//_/-}"-* \
            "${CARGO_TARGET_DIR}"/release/build/"${crate//_/-}"-* "${CARGO_TARGET_DIR}/release/build/${crate//_/-}"
    done
    rm -rf "${CARGO_TARGET_DIR}/release/incremental"
    mkdir -p "${CARGO_SAVE}"
    mv "${CARGO_TARGET_DIR}" "${CARGO_SAVE}/target"
    mv "${CARGO_HOME}" "${CARGO_SAVE}/home"
    du -sh "${CARGO_SAVE}"/*
fi

cd /
rm -rf /tmp/apps /tmp/target /tmp/cargo /tmp/AmethystoraGlass-1.gir /tmp/AmethystoraGlass-1.typelib /tmp/built.tsv /tmp/packages.tsv /tmp/metadata.json /tmp/amethystora-notes-test-*

echo "::endgroup::"
