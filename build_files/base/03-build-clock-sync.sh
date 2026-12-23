#!/usr/bin/bash
# Builds tscsync.efi (https://github.com/Zanasin/tscsync, MIT), which amethystora-clock-sync has GRUB run before Linux on
# machines whose firmware starts the processor's cores with clocks that disagree. It runs in the `clock-sync` stage of
# layers/kernel.Containerfile: Fedora's own image, pinned by digest, with a compiler and without any key. The source is one
# commit and gnu-efi one release, each checked by its sum: a newer one is read before the sums here are changed, since it
# runs before Linux with nothing under it (src/tscsync.c is one file).
#   fetch   downloads both, with the network on
#   build   with no network: /out/usr/lib/amethystora/clock-sync/tscsync.efi, unsigned

echo "::group:: ===$(basename "$0")==="

set -eoux pipefail

COMMIT=6edd6b479efd04348d92672b9d62970a0e253398 # v2.2.4
SOURCE_SHA256=401c865137d86822a90334003f10a58d48ab85ab5787c73fcf2ea823c69bae04
GNUEFI_VERSION=4.0.2
GNUEFI_SHA256=f31488c3fc7d64257ec8fcad470ec75a936a4db77350fabaf043c52a7acbae72
SRC=/src/tscsync

case "${1:?step}" in
fetch)
    mkdir -p "${SRC}"
    curl -fsSL --retry 3 -o /src/tscsync.tar.gz "https://github.com/Zanasin/tscsync/archive/${COMMIT}.tar.gz"
    echo "${SOURCE_SHA256}  /src/tscsync.tar.gz" | sha256sum -c -
    tar -xzf /src/tscsync.tar.gz -C "${SRC}" --strip-components=1
    # Where its Makefile looks for it before it would download it
    mkdir -p "${SRC}/build"
    curl -fsSL --retry 3 -o "${SRC}/build/gnu-efi.tar.gz" "https://github.com/ncroxon/gnu-efi/archive/refs/tags/${GNUEFI_VERSION}.tar.gz"
    echo "${GNUEFI_SHA256}  ${SRC}/build/gnu-efi.tar.gz" | sha256sum -c -
    ;;
build)
    make -C "${SRC}" build/tscsync.efi
    # The build for virtual machines sets the clocks wrong on purpose: never that one
    [[ "$(tr -d '\000' <"${SRC}/build/tscsync.efi" | grep -caF 'TEST BUILD' || true)" == 0 ]]
    install -Dpm0644 "${SRC}/build/tscsync.efi" /out/usr/lib/amethystora/clock-sync/tscsync.efi
    ;;
*)
    echo "unknown step $1" >&2
    exit 1
    ;;
esac

echo "::endgroup::"
