#!/usr/bin/bash

echo "::group:: ===$(basename "$0")==="

set -eoux pipefail

# shellcheck source=build_files/shared/copr-helpers.sh
source /ctx/build_files/shared/copr-helpers.sh

# We do not need anything here but the source packages the kernel layer made (03-install-kernel-akmods.sh), which the
# licence has travel with the image
find /usr/src -mindepth 1 -maxdepth 1 ! -name amethystora -exec rm -rf {} +
# Except the licences. Some 120 of Fedora's packages keep their licence, copyright or NOTICE file among
# their documentation and nowhere else (libX11, pixman, zsh, the Apache NOTICE of httpd and apr), and
# the MIT, BSD and Apache licences ask for that text to travel with the program. So those files move
# beside the other licences, under the same folder name, before the documentation goes.
(
    cd /usr/share/doc
    find . -xtype f \( -iname '*licen[cs]e*' -o -iname '*copying*' -o -iname '*copyright*' -o -iname 'notice*' \
        -o -iname 'patents*' -o -iname 'authors*' -o -iname 'legal*' -o -iname 'third[-_]party*' \) \
        -exec sh -ec 'for file; do
            [ -e "/usr/share/licenses/${file}" ] || install -Dpm0644 "${file}" "/usr/share/licenses/${file}"
        done' sh {} +
)
rm -rf /usr/share/doc
# Remove kernel-devel from rpmdb because all package files are removed from /usr/src
rpm --erase --nodeps kernel-devel

# Multimedia: FFmpeg from Fedora, with RPM Fusion's libavcodec-freeworld for the codecs Fedora leaves
# out, in place of the negativo17 build the base image installs. That build is configured with
# --enable-nonfree, linking GPL encoders with CUDA and the Fraunhofer libraries, and FFmpeg itself
# labels it "nonfree and unredistributable"; Fedora's and RPM Fusion's are GPL-3.0-or-later.
# negativo17's pipewire-libs-extra goes too: its LC3plus plugin links liblc3plus, whose code comes with
# no licence to redistribute it. aptX comes from RPM Fusion instead, and Fedora's own PipeWire carries
# the other Bluetooth codecs (AAC, LDAC, LC3, Opus). negativo17's packages claim Fedora's names at the
# same or higher versions, so they are taken out first, and the replacements come only from the
# repositories named, never from negativo17's (fedora-multimedia, which outranks Fedora's). From 45 its
# libheif, which links x264, x265 and kvazaar, takes the place of Fedora's as well.
NEGATIVO17_MULTIMEDIA=(
    ffmpeg ffmpeg-libs libavcodec libavdevice libavfilter libavformat libavutil libswresample libswscale
    libfdk-aac mpeghdec liblc3plus libfreeaptx pipewire-libs-extra
    davs2-libs kvazaar-libs LCEVCdec libquirc librtmp libxavs svt-jpeg-xs uavs3d-libs vvenc-libs
    x264-libs x265-libs xavs2-libs xevd-libs xeve-libs libheif libde265 uvg266-libs vvdec-libs
)
readarray -t NEGATIVO17_INSTALLED < <(rpm -qa --queryformat '%{NAME}\t%{VENDOR}\n' "${NEGATIVO17_MULTIMEDIA[@]}" |
    awk -F'\t' '$2 == "negativo17.org" { print $1 }')
MULTIMEDIA_DEPENDENTS=()
if ((${#NEGATIVO17_INSTALLED[@]})); then
    # Whatever needs them now has to be satisfied by the replacements, which is checked below
    readarray -t MULTIMEDIA_DEPENDENTS < <(rpm -q --provides "${NEGATIVO17_INSTALLED[@]}" | awk '{ print $1 }' |
        sort -u | xargs -d '\n' rpm -q --whatrequires --queryformat '%{NAME}\n' | grep -v '^no package requires' |
        sort -u | grep -vxF -f <(printf '%s\n' "${NEGATIVO17_INSTALLED[@]}"))
    rpm --erase --nodeps "${NEGATIVO17_INSTALLED[@]}"
fi
dnf -y install --repo=fedora --repo=updates \
    ffmpeg-free fdk-aac-free libavcodec-free libavfilter-free libavformat-free libavutil-free \
    libswresample-free libswscale-free libheif libheif-ffmpeg
rpmfusion_release_install free
# Its repository files are in /etc/yum.repos.d before 45 and /usr/share/dnf5/repos.d from 45-1
dnf5 repo list --enabled --json | jq -r '.[].id | select(startswith("rpmfusion-free"))' |
    xargs -r -I{} dnf5 config-manager setopt "{}.enabled=0"
readarray -t RPMFUSION_MASTER < <(rpmfusion_master)
dnf -y install "${RPMFUSION_MASTER[@]}" --repo=fedora --repo=updates --repo=rpmfusion-free --repo=rpmfusion-free-updates \
    libavcodec-freeworld pipewire-codec-aptx
if ((${#MULTIMEDIA_DEPENDENTS[@]})); then
    rpm --verify --nofiles --noscripts "${MULTIMEDIA_DEPENDENTS[@]}"
fi

# Starship Shell Prompt, from a pinned release. STARSHIP_SHA256 is the SHA-256 of the release's
# .sha256 file, not of the tarball: that file holds the tarball's SHA-256 alone, with no file name,
# and for such a file Renovate's github-release-attachments datasource digests the file itself.
# Pinning the file's digest pins the tarball's through it, and is the value Renovate bumps it to
# (.github/renovate.json5)
STARSHIP_TAG="v1.28.1"
STARSHIP_SHA256="39f3b83fc0cd8427d8494a3c061851ca10451f5e5f5e166ef755614e93b3c248"
STARSHIP_URL="https://github.com/starship/starship/releases/download/${STARSHIP_TAG}/starship-x86_64-unknown-linux-gnu.tar.gz"
ghcurl "${STARSHIP_URL}.sha256" --fail --retry 3 --retry-all-errors -o /tmp/starship.tar.gz.sha256
echo "${STARSHIP_SHA256}  /tmp/starship.tar.gz.sha256" | sha256sum -c -
ghcurl "${STARSHIP_URL}" --fail --retry 3 --retry-all-errors -o /tmp/starship.tar.gz
STARSHIP_TARBALL_SHA256="$(cut -c1-64 /tmp/starship.tar.gz.sha256)"
echo "${STARSHIP_TARBALL_SHA256}  /tmp/starship.tar.gz" | sha256sum -c -
tar -xzf /tmp/starship.tar.gz -C /tmp
install -c -m 0755 /tmp/starship /usr/bin
# Its setup for each shell, as `starship init` prints it, written once here rather than by two runs of
# starship in every new terminal (profile.d/90-amethystora-starship.sh, /etc/zsh/zshrc,
# fish/vendor_conf.d/amethystora-starship.fish)
install -d /usr/share/amethystora/starship
for shell in bash zsh fish; do
    /usr/bin/starship init "${shell}" --print-full-init >"/usr/share/amethystora/starship/init.${shell}" 2>/dev/null
    grep -q "starship prompt" "/usr/share/amethystora/starship/init.${shell}"
done
# Fedora's zsh reads /etc/zshrc and never /etc/zsh, where the image's configuration is. Only zshrc is taken: the
# folder's zprofile would set LC_ALL to English in every login
echo 'source /etc/zsh/zshrc' >>/etc/zshrc

# Remove desktop entries
if [[ -f /usr/share/applications/gnome-system-monitor.desktop ]]; then
    sed -i 's@\[Desktop Entry\]@\[Desktop Entry\]\nHidden=true@g' /usr/share/applications/gnome-system-monitor.desktop
fi
if [[ -f /usr/share/applications/org.gnome.SystemMonitor.desktop ]]; then
    sed -i 's@\[Desktop Entry\]@\[Desktop Entry\]\nHidden=true@g' /usr/share/applications/org.gnome.SystemMonitor.desktop
fi

echo "::endgroup::"
