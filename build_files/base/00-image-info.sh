#!/usr/bin/env bash

echo "::group:: ===$(basename "$0")==="

set -xeuo pipefail

IMAGE_PRETTY_NAME="Amethystora"
IMAGE_LIKE="fedora"
HOME_URL="https://github.com/arsslensoft/amethystora"
DOCUMENTATION_URL="https://github.com/arsslensoft/amethystora#readme"
SUPPORT_URL="https://github.com/arsslensoft/amethystora/issues/"
BUG_SUPPORT_URL="https://github.com/arsslensoft/amethystora/issues/"
CODE_NAME="Amethystora"
VERSION="${VERSION:-00.00000000}"

IMAGE_INFO="/usr/share/amethystora/image-info.json"
IMAGE_REF="ostree-image-signed:docker://ghcr.io/$IMAGE_VENDOR/$IMAGE_NAME"

# Image Flavor: the Justfile's flavor, which ends the image's name (amethystora-dx-nvidia-lts)
image_flavor="main"
if [[ "${IMAGE_NAME}" =~ -(nvidia-open|nvidia-lts)$ ]]; then
  image_flavor="${BASH_REMATCH[1]}"
fi

# When the base image was built, in seconds since the epoch: the created date of its image configuration,
# which the Justfile reads with skopeo (Universal Blue's images carry no org.opencontainers.image.created
# label). The report's image-age check reads it beside the image's own date, since packages that come
# with the base move only when image-versions.yml does, and 20-tests.sh warns of a base gone stale.
[[ "${BASE_IMAGE_CREATED:-}" =~ ^[0-9]+$ ]]

cat >$IMAGE_INFO <<EOF
{
  "image-name": "$IMAGE_NAME",
  "image-flavor": "$image_flavor",
  "image-vendor": "$IMAGE_VENDOR",
  "image-ref": "$IMAGE_REF",
  "image-tag":"$UBLUE_IMAGE_TAG",
  "base-image-name": "$BASE_IMAGE_NAME",
  "base-created": $BASE_IMAGE_CREATED,
  "fedora-version": "$FEDORA_MAJOR_VERSION"
}
EOF

# OS Release File. Every field that names the system is set whatever the base had there: Universal Blue's base
# images change their own identity from time to time (ID=fedora became ID="fedora-remix", quoted, with an ID_LIKE
# and a CPE_NAME of their own, in December 2026), and a sed that only matched the old text left them in place, which
# the identity checks of 20-tests.sh then failed on every update of the base. A field is set by deleting every line
# of it, quoted or not, and writing ours; what the base says of its own version (VERSION_ID, PLATFORM_ID,
# SUPPORT_END, VARIANT...) is kept as it is.
OS_RELEASE=/usr/lib/os-release
set_release() {
  local key="$1" value="$2" tmp
  tmp="$(mktemp)"
  grep -v "^${key}=" "${OS_RELEASE}" >"${tmp}" || true
  printf '%s=%s\n' "${key}" "${value}" >>"${tmp}"
  cat "${tmp}" >"${OS_RELEASE}"
  rm -f "${tmp}"
}
set_release NAME "\"${IMAGE_PRETTY_NAME}\""
set_release ID "${IMAGE_PRETTY_NAME,}"
set_release ID_LIKE "\"${IMAGE_LIKE}\""
set_release PRETTY_NAME "\"${IMAGE_PRETTY_NAME} (Version: ${VERSION})\""
set_release VERSION "\"${VERSION}\""
set_release VERSION_CODENAME "\"${CODE_NAME}\""
set_release VARIANT_ID "${IMAGE_NAME}"
set_release CPE_NAME "\"cpe:/o:${IMAGE_VENDOR}:${IMAGE_PRETTY_NAME,}:${FEDORA_MAJOR_VERSION}\""
set_release DEFAULT_HOSTNAME "\"${IMAGE_PRETTY_NAME,}\""
set_release HOME_URL "\"${HOME_URL}\""
set_release DOCUMENTATION_URL "\"${DOCUMENTATION_URL}\""
set_release SUPPORT_URL "\"${SUPPORT_URL}\""
set_release BUG_REPORT_URL "\"${BUG_SUPPORT_URL}\""
set_release LOGO amethystora-logo
sed -i "/^REDHAT_BUGZILLA_PRODUCT=/d; /^REDHAT_BUGZILLA_PRODUCT_VERSION=/d; /^REDHAT_SUPPORT_PRODUCT=/d; /^REDHAT_SUPPORT_PRODUCT_VERSION=/d" "${OS_RELEASE}"
# rpm-ostree reads it on an ostree image, where the base always has one
if grep -q '^OSTREE_VERSION=' "${OS_RELEASE}"; then
  set_release OSTREE_VERSION "'${VERSION}'"
fi

if [[ -n "${SHA_HEAD_SHORT:-}" ]]; then
  echo "BUILD_ID=\"$SHA_HEAD_SHORT\"" >>/usr/lib/os-release
fi

# Added in systemd 249.
# https://www.freedesktop.org/software/systemd/man/latest/os-release.html#IMAGE_ID=
echo "IMAGE_ID=\"${IMAGE_NAME}\"" >> /usr/lib/os-release
echo "IMAGE_VERSION=\"${VERSION}\"" >> /usr/lib/os-release

# The rest of what Fedora's release packages wrote under Fedora's name (build.sh hands their place in
# the package database to generic-release): the line /etc/system-release and /etc/redhat-release show,
# the CPE beside it, and the software identification tags that call this system Fedora
echo "${IMAGE_PRETTY_NAME} release ${FEDORA_MAJOR_VERSION} (${CODE_NAME})" >/usr/lib/fedora-release
echo "cpe:/o:${IMAGE_VENDOR}:${IMAGE_PRETTY_NAME,}:${FEDORA_MAJOR_VERSION}" >/usr/lib/system-release-cpe
rm -rf /usr/lib/swidtag/fedoraproject.org /etc/swid/swidtags.d/fedoraproject.org

# What the system calls itself, read as systemd and every other reader reads it: here, at the first step, rather than
# at the tests at the end of the build, so that a base that changes its identity again fails at once and says how
(
  set +x
  # shellcheck source=/dev/null
  . "${OS_RELEASE}"
  said=""
  [[ "${ID:-}" == "${IMAGE_PRETTY_NAME,}" ]] || said+=" ID=${ID:-}"
  [[ "${ID_LIKE:-}" == "${IMAGE_LIKE}" ]] || said+=" ID_LIKE=${ID_LIKE:-}"
  [[ "${NAME:-}" == "${IMAGE_PRETTY_NAME}" ]] || said+=" NAME=${NAME:-}"
  [[ "${CPE_NAME:-}" == "cpe:/o:${IMAGE_VENDOR}:"* ]] || said+=" CPE_NAME=${CPE_NAME:-}"
  [[ -n "${VERSION_ID:-}" ]] || said+=" VERSION_ID missing"
  dup="$(cut -s -d= -f1 "${OS_RELEASE}" | sort | uniq -d | paste -sd' ')"
  [[ -z "${dup}" ]] || said+=" twice: ${dup}"
  if [[ -n "${said}" ]]; then
    echo "::error::${OS_RELEASE} does not name the system as Amethystora:${said}. The base image changed its os-release: see 00-image-info.sh"
    exit 1
  fi
)

# Fix issues caused by ID no longer being fedora
sed -i "s|^EFIDIR=.*|EFIDIR=\"fedora\"|" /usr/sbin/grub2-switch-to-blscfg


# bazaar weekly downloads used for fastfetch
curl -X 'GET' \
'https://flathub.org/api/v2/stats/io.github.kolunmi.Bazaar?all=false&days=1' \
-H 'accept: application/json' | jq -r ".installs_last_7_days" | numfmt --to=si --round=nearest > /usr/share/amethystora/bazaar-install-count

echo "::endgroup::"
