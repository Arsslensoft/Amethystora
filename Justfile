repo_organization := "arsslensoft"
rechunker_image := "ghcr.io/ublue-os/legacy-rechunk:v1.0.1-x86_64@sha256:2627cbf92ca60ab7372070dcf93b40f457926f301509ffba47a04d6a9e1ddaf7"
brew_image := "ghcr.io/ublue-os/brew:latest"
# Fedora's own image, for sbverify where the host has none (secureboot). From Fedora's registry, which
# keeps serving a digest after the tag moves on, as quay.io does not: Fedora moves the tag daily
fedora_image := "registry.fedoraproject.org/fedora:45@sha256:074216df519cc535eb1e659be3c9a3f9286f5d178c87bc28f2e366de364261aa"
images := '(
    [amethystora]=amethystora
    [amethystora-dx]=amethystora-dx
)'
flavors := '(
    [main]=main
    [nvidia-open]=nvidia-open
    [nvidia-lts]=nvidia-lts
)'
tags := '(
    [stable]=stable
    [latest]=latest
    [beta]=beta
)'
export SUDOIF := if `id -u` == "0" { "" } else { "sudo" }
export PODMAN := if path_exists("/usr/bin/podman") == "true" { env("PODMAN", "/usr/bin/podman") } else if path_exists("/usr/bin/docker") == "true" { env("PODMAN", "docker") } else { env("PODMAN", "exit 1 ; ") }
export PULL_POLICY := if PODMAN =~ "docker" { "missing" } else { "newer" }
just := just_executable()

[private]
default:
    @{{ just }} --list

# Check Just Syntax
[group('Just')]
check:
    #!/usr/bin/bash
    find . -type f -name "*.just" | while read -r file; do
    	echo "Checking syntax: $file"
    	{{ just }} --unstable --fmt --check -f $file
    done
    echo "Checking syntax: Justfile"
    {{ just }} --unstable --fmt --check -f Justfile

# Validate Shell Scripts with ShellCheck (requires: shellcheck)
[group('Just')]
validate-scripts:
    #!/usr/bin/bash
    set -eoux pipefail
    shellcheck build_files/**/*.sh

# Fix Just Syntax
[group('Just')]
fix:
    #!/usr/bin/bash
    find . -type f -name "*.just" | while read -r file; do
    	echo "Checking syntax: $file"
    	{{ just }} --unstable --fmt -f $file
    done
    echo "Checking syntax: Justfile"
    {{ just }} --unstable --fmt -f Justfile || { exit 1; }

# Clean Repo
[group('Utility')]
clean:
    #!/usr/bin/bash
    set -eoux pipefail
    touch _build
    find *_build* -exec rm -rf {} \;
    rm -f previous.manifest.json
    rm -f changelog.md
    rm -f output.env

# Check if valid combo
[group('Utility')]
[private]
validate $image $tag $flavor:
    #!/usr/bin/bash
    set -eou pipefail
    declare -A images={{ images }}
    declare -A tags={{ tags }}
    declare -A flavors={{ flavors }}

    # Handle Stable Daily
    if [[ "${tag}" == "stable-daily" ]]; then
        tag="stable"
    fi

    checkimage="${images[${image}]-}"
    checktag="${tags[${tag}]-}"
    checkflavor="${flavors[${flavor}]-}"

    # Validity Checks
    if [[ -z "$checkimage" ]]; then
        echo "Invalid Image..."
        exit 1
    fi
    if [[ -z "$checktag" ]]; then
        echo "Invalid tag..."
        exit 1
    fi
    if [[ -z "$checkflavor" ]]; then
        echo "Invalid flavor..."
        exit 1
    fi

# Build Image
[group('Image')]
build $image="amethystora" $tag="latest" $flavor="main" rechunk="0" ghcr="0" pipeline="0" $kernel_pin="":
    #!/usr/bin/bash

    echo "::group:: Build Prep"
    set -eoux pipefail

    # Validate
    {{ just }} validate "${image}" "${tag}" "${flavor}"

    # Image Name
    image_name=$({{ just }} image_name {{ image }} {{ tag }} {{ flavor }})

    # image-versions.yml is data: a pinned digest is a sha256 digest or the build stops here, before the
    # value reaches a registry reference, a build argument or another recipe (audit 2026-12-23, C-2)
    brew_image_sha=$(yq -r '.images[] | select(.name == "brew") | .digest' image-versions.yml)
    if ! [[ "${brew_image_sha}" =~ ^sha256:[0-9a-f]{64}$ ]]; then
        echo "The digest pinned for brew in image-versions.yml is not a sha256 digest." >&2
        exit 1
    fi

    # Base Image
    base_image_name="silverblue"


    # AKMODS Flavor and Kernel Version
    if [[ "${flavor}" =~ hwe ]]; then
        akmods_flavor="bazzite"
    else
        # Every stream takes Fedora's own kernel. Stable followed Fedora CoreOS's until 2026-11-12, which held it on an
        # old Fedora until CoreOS and Universal Blue's coreos-stable akmods both moved
        akmods_flavor="main"
    fi

    # Fedora Version
    if [[ {{ ghcr }} == "0" ]]; then
        rm -f /tmp/manifest.json
    fi
    fedora_version=$({{ just }} fedora_version '{{ image }}' '{{ tag }}' '{{ flavor }}' '{{ kernel_pin }}')

    # Base image digest pin, keyed by the resolved Fedora version so the pinned
    # digest can never disagree with the version everything else is built for.
    base_image_entry="${base_image_name}-main-${fedora_version}"
    base_image_sha=$(yq -r ".images[] | select(.name == \"${base_image_entry}\") | .digest" image-versions.yml)
    if [[ -z "${base_image_sha}" || "${base_image_sha}" == "null" ]]; then
        echo "No digest pinned for ${base_image_entry} in image-versions.yml." >&2
        echo "Add an entry for Fedora ${fedora_version} before building." >&2
        exit 1
    fi
    if ! [[ "${base_image_sha}" =~ ^sha256:[0-9a-f]{64}$ ]]; then
        echo "The digest pinned for ${base_image_entry} in image-versions.yml is not a sha256 digest." >&2
        exit 1
    fi

    # Verify Base Image with cosign, pinned by digest
    {{ just }} verify-container "${base_image_name}-main:${fedora_version}@${base_image_sha}"
    # When it was built, from its image configuration (Universal Blue's images carry no created label),
    # for image-info.json, which the report reads, and for 20-tests.sh, which warns of a stale base
    base_created="$(date -d "$(skopeo inspect --retry-times 3 "docker://ghcr.io/ublue-os/${base_image_name}-main@${base_image_sha}" | jq -r .Created)" +%s)"

    # Kernel Release/Pin
    if [[ -z "${kernel_pin:-}" ]]; then
        kernel_release=$(skopeo inspect --retry-times 3 docker://ghcr.io/ublue-os/akmods:"${akmods_flavor}"-"${fedora_version}" | jq -r '.Labels["ostree.linux"]')
    else
        kernel_release="${kernel_pin}"
    fi

    # Verify Containers with Cosign. The kernel and module images are resolved to a digest once, checked
    # by that digest, and the build copies them by it (03-install-kernel-akmods.sh), so the tag cannot
    # move between the check and the build
    akmods_tag="${akmods_flavor}-${fedora_version}-${kernel_release}"
    akmods_sha="$(skopeo inspect --retry-times 3 "docker://ghcr.io/ublue-os/akmods:${akmods_tag}" | jq -r .Digest)"
    {{ just }} verify-container "akmods@${akmods_sha}"
    # akmods-nvidia-open or akmods-nvidia-lts, the image the flavor is named after (03-install-kernel-akmods.sh)
    akmods_nvidia_sha=""
    if [[ "${flavor}" =~ ^nvidia-(open|lts)$ ]]; then
        akmods_nvidia_sha="$(skopeo inspect --retry-times 3 "docker://ghcr.io/ublue-os/akmods-${flavor}:${akmods_tag}" | jq -r .Digest)"
        {{ just }} verify-container "akmods-${flavor}@${akmods_nvidia_sha}"
    fi

    {{ just }} verify-container "brew:latest@${brew_image_sha}"

    # Kernel module signing key, from the file AKMODS_PRIVKEY_FILE names, so that the key is never on a
    # command line or in this trace. Without it (pull requests, local builds), evdi is signed with a
    # throwaway key made here, whose certificate goes in beside it so that the signing is still tested;
    # no machine trusts it, and CI publishes nothing built without the release key (reusable-build.yml).
    # Only the kernel layer's build sees either (layers/kernel.Containerfile)
    module_keys="$(mktemp -d)"
    trap 'rm -rf "${module_keys}"' EXIT
    KERNEL_LAYER_ARGS=(
        --build-arg "AKMODS_FLAVOR=${akmods_flavor}"
        --build-arg "AKMODS_DIGEST=${akmods_sha}"
        --build-arg "AKMODS_NVIDIA_DIGEST=${akmods_nvidia_sha}"
        --build-arg "BASE_IMAGE_NAME=${base_image_name}"
        --build-arg "KERNEL=${kernel_release}"
        --build-arg "UBLUE_IMAGE_TAG=${tag}"
    )
    if [[ -s "${AKMODS_PRIVKEY_FILE:-}" ]]; then
        echo "Adding kernel module signing key as build secret"
        MODULE_KEY=release
        KERNEL_LAYER_ARGS+=(--secret "id=AKMODS_PRIVKEY,src=${AKMODS_PRIVKEY_FILE}")
    else
        echo "No kernel module signing key: evdi is signed with a throwaway key and will not load with Secure Boot"
        MODULE_KEY=throwaway
        openssl req -new -x509 -newkey rsa:2048 -nodes -sha256 -days 1 \
            -subj "/CN=Amethystora throwaway module key/" \
            -keyout "${module_keys}/key" -outform DER -out "${module_keys}/cert.der" 2>/dev/null
        KERNEL_LAYER_ARGS+=(--secret "id=AKMODS_PRIVKEY,src=${module_keys}/key")
        KERNEL_LAYER_ARGS+=(--secret "id=AKMODS_CERT,src=${module_keys}/cert.der")
    fi

    # The layers the image builds on, found here, on GHCR or built (layers/lib.sh, plans/done/PLAN-build-layers.md).
    # AMETHYSTORA_LAYERS=shared, flavor or fetch stops after them
    echo "::endgroup::"
    echo "::group:: Layers"
    LAYER_REGISTRY="ghcr.io/{{ repo_organization }}"
    REPO_ORGANIZATION="{{ repo_organization }}"
    source layers/lib.sh
    layers_run
    echo "::endgroup::"
    if [[ -n "${AMETHYSTORA_LAYERS:-}" ]]; then
        exit 0
    fi
    echo "::group:: Build Prep"

    # Get Version
    if [[ "${tag}" =~ stable ]]; then
        ver="${fedora_version}.$(date +%Y%m%d)"
    else
        ver="${tag}-${fedora_version}.$(date +%Y%m%d)"
    fi
    # Every build gets its own version tag: the first build of the day is 42.20260918, later ones
    # 42.20260918.1, 42.20260918.2, ... (one more than the highest published today).
    # The package does not exist on GHCR until the first push, so treat a failed lookup as "no tags yet"
    skopeo list-tags docker://ghcr.io/{{ repo_organization }}/${image_name} > /tmp/repotags.json || echo '{"Tags":[]}' > /tmp/repotags.json
    POINT=$(jq -r --arg ver "${ver}" '
        [.Tags[] | select(startswith($ver)) | ltrimstr($ver) | select(. == "" or test("^[.][0-9]+$"))
            | ltrimstr(".") | if . == "" then 0 else tonumber end]
        | if length == 0 then "" else max + 1 end
    ' < /tmp/repotags.json)
    if [[ -n "${POINT}" ]]; then
        ver="${ver}.${POINT}"
    fi

    # What's new: this build's notes and the stream's last few releases', which the build makes into the Manual's
    # page and the pill's card and which go into a label for the next build (release-commits.sh). Without git, the
    # registry or the tools, or offline, there are no notes and the build goes on; the file is gitignored
    REPO_ORGANIZATION={{ repo_organization }} bash build_files/shared/release-commits.sh "${image_name}" "${tag}" "${ver}" \
        > build_files/whats-new.json 2>/dev/null || true
    whats_new="$(jq -c '.releases // []' build_files/whats-new.json 2>/dev/null || echo '[]')"

    # Build Arguments
    BUILD_ARGS=()
    # dx is built by build.sh inside the one stage, from this argument -- there is no separate
    # Containerfile target for it
    if [[ "${image}" =~ dx ]]; then
        BUILD_ARGS+=("--build-arg" "IMAGE_FLAVOR=dx")
    fi
    BUILD_ARGS+=("--build-arg" "PACKAGES_IMAGE=${PACKAGES_REF}")
    BUILD_ARGS+=("--build-arg" "APPS_IMAGE=${APPS_REF}")
    BUILD_ARGS+=("--build-arg" "ASSETS_IMAGE=${ASSETS_REF}")
    BUILD_ARGS+=("--build-arg" "BASE_IMAGE_NAME=${base_image_name}")
    BUILD_ARGS+=("--build-arg" "BASE_IMAGE_CREATED=${base_created}")
    BUILD_ARGS+=("--build-arg" "BREW_IMAGE={{ brew_image }}")
    BUILD_ARGS+=("--build-arg" "BREW_IMAGE_SHA=${brew_image_sha}")
    BUILD_ARGS+=("--build-arg" "FEDORA_MAJOR_VERSION=${fedora_version}")
    BUILD_ARGS+=("--build-arg" "IMAGE_NAME=${image_name}")
    BUILD_ARGS+=("--build-arg" "IMAGE_VENDOR={{ repo_organization }}")
    BUILD_ARGS+=("--build-arg" "KERNEL=${kernel_release}")
    BUILD_ARGS+=("--build-arg" "VERSION=${ver}")
    if [[ -z "$(git status -s)" ]]; then
        BUILD_ARGS+=("--build-arg" "SHA_HEAD_SHORT=$(git rev-parse --short HEAD)")
    fi
    BUILD_ARGS+=("--build-arg" "UBLUE_IMAGE_TAG=${tag}")
    if [[ "${PODMAN}" =~ docker && "${TERM}" == "dumb" ]]; then
        BUILD_ARGS+=("--progress" "plain")
    fi

    # Labels
    LABELS=()
    LABELS+=("--label" "org.opencontainers.image.title=${image_name}")
    LABELS+=("--label" "org.opencontainers.image.version=${ver}")
    # The commit it was built from, which the next build's What's new counts from, and the notes it carries forward
    # (release-commits.sh)
    if head_sha="$(git rev-parse --verify -q HEAD 2>/dev/null)" && [[ -z "$(git status -s 2>/dev/null)" ]]; then
        LABELS+=("--label" "org.opencontainers.image.revision=${head_sha}")
    fi
    LABELS+=("--label" "org.amethystora.whats-new=${whats_new:-[]}")
    LABELS+=("--label" "ostree.linux=${kernel_release}")
    # When the base image was built, for security-rebuild.yml to tell which fixes a rebuild brings in
    LABELS+=("--label" "org.amethystora.base-created=${base_created}")
    LABELS+=("--label" "io.artifacthub.package.readme-url=https://raw.githubusercontent.com/{{ repo_organization }}/amethystora/refs/heads/main/README.md")
    LABELS+=("--label" "io.artifacthub.package.logo-url=https://github.com/{{ repo_organization }}.png")
    LABELS+=("--label" "org.opencontainers.image.description=The next generation Linux workstation, designed for reliability, performance, and sustainability.")
    LABELS+=("--label" "containers.bootc=1")
    LABELS+=("--label" "org.opencontainers.image.created=$(date -u +%Y\-%m\-%d\T%H\:%M\:%S\Z)")
    LABELS+=("--label" "org.opencontainers.image.source=https://raw.githubusercontent.com/{{ repo_organization }}/amethystora/refs/heads/main/Containerfile")
    LABELS+=("--label" "org.opencontainers.image.url=https://github.com/{{ repo_organization }}/amethystora")
    LABELS+=("--label" "org.opencontainers.image.vendor={{ repo_organization }}")
    LABELS+=("--label" "io.artifacthub.package.deprecated=false")
    LABELS+=("--label" "io.artifacthub.package.keywords=bootc,amethystora,gnome")
    LABELS+=("--label" "io.artifacthub.package.maintainers=[{\"name\": \"Arsslen Idadi\", \"email\": \"arsslens021@gmail.com\"}]")

    echo "::endgroup::"
    echo "::group:: Build Container"

    # Build Image
    PODMAN_BUILD_ARGS=("${BUILD_ARGS[@]}" "${LABELS[@]}" --tag localhost/"${image_name}:${tag}" --file Containerfile)

    ${PODMAN} build "${PODMAN_BUILD_ARGS[@]}" .
    # The older tags of the layers it used, which a prune then reclaims
    layers_untag_old
    echo "::endgroup::"

    # Rechunk
    if [[ "{{ rechunk }}" == "1" && "{{ ghcr }}" == "1" && "{{ pipeline }}" == "1" ]]; then
        ${SUDOIF} {{ just }} rechunk "${image}" "${tag}" "${flavor}" 1 1
    elif [[ "{{ rechunk }}" == "1" && "{{ ghcr }}" == "1" ]]; then
        ${SUDOIF} {{ just }} rechunk "${image}" "${tag}" "${flavor}" 1
    elif [[ "{{ rechunk }}" == "1" ]]; then
        ${SUDOIF} {{ just }} rechunk "${image}" "${tag}" "${flavor}"
    fi

# Build Image and Rechunk
[group('Image')]
build-rechunk image="amethystora" tag="latest" flavor="main" kernel_pin="":
    @{{ just }} build {{ image }} {{ tag }} {{ flavor }} 1 0 0 {{ kernel_pin }}

# Build Image with GHCR Flag
[group('Image')]
build-ghcr image="amethystora" tag="latest" flavor="main" kernel_pin="":
    #!/usr/bin/bash
    if [[ "${UID}" -gt "0" ]]; then
        echo "Must Run with sudo or as root..."
        exit 1
    fi
    {{ just }} build {{ image }} {{ tag }} {{ flavor }} 0 1 0 {{ kernel_pin }}

# Build Image for Pipeline:
[group('Image')]
build-pipeline image="amethystora" tag="latest" flavor="main" kernel_pin="":
    #!/usr/bin/bash
    ${SUDOIF} {{ just }} build {{ image }} {{ tag }} {{ flavor }} 1 1 1 {{ kernel_pin }}

# Seal a built image: its kernel, initramfs and the digest of every file in one signed UKI (Containerfile.sealed)
[group('Image')]
seal $image="amethystora" $tag="stable" $flavor="main":
    #!/usr/bin/bash
    echo "::group:: Seal"
    set -eou pipefail

    {{ just }} validate "${image}" "${tag}" "${flavor}"
    image_name=$({{ just }} image_name {{ image }} {{ tag }} {{ flavor }})
    if [[ "${PODMAN}" =~ docker ]]; then
        echo "Sealing needs podman: Containerfile.sealed reads chunkah's output back with FROM oci:"
        exit 1
    fi
    base="localhost/${image_name}:${tag}"
    if ! ${PODMAN} image exists "${base}"; then
        {{ just }} build "${image}" "${tag}" "${flavor}"
    fi

    # The Secure Boot key. Published images are signed with the release key, the SECUREBOOT_KEY secret
    # in the file SECUREBOOT_KEY_FILE names, whose certificate is secure-boot.crt; every other build with
    # a throwaway key made here, which no machine trusts, so that what it seals can be tested in a VM but
    # never published. Never traced: the key is only ever in a file of its own, outside the repository.
    keys="$(mktemp -d)"
    trap 'rm -rf "${keys}" sealed_build' EXIT
    if [[ -s "${SECUREBOOT_KEY_FILE:-}" && -s secure-boot.crt ]]; then
        cp "${SECUREBOOT_KEY_FILE}" "${keys}/key"
        cp secure-boot.crt "${keys}/cert"
        if ! cmp -s <(openssl pkey -in "${keys}/key" -pubout) <(openssl x509 -in "${keys}/cert" -noout -pubkey); then
            echo "::error::SECUREBOOT_KEY is not the key of secure-boot.crt, the certificate machines trust"
            exit 1
        fi
        key=release
    else
        echo "Not both SECUREBOOT_KEY_FILE and secure-boot.crt: sealing with a throwaway key, for testing only"
        openssl req -new -x509 -newkey rsa:2048 -nodes -sha256 -days 30 \
            -subj "/CN=Amethystora throwaway Secure Boot key/" \
            -keyout "${keys}/key" -out "${keys}/cert" 2>/dev/null
        key=throwaway
    fi
    chmod 0600 "${keys}/key"

    # The built image's labels, but ostree's own: the sealed image is not an ostree commit
    readarray -t LABELS < <(${PODMAN} inspect "${base}" | jq -r '.[0].Config.Labels // {} | to_entries[]
        | select(.key == "ostree.linux" or (.key | startswith("ostree.") | not)) | "--label=\(.key)=\(.value)"')

    # chunkah writes the rechunked tree into sealed_build, and the second build reads it back with FROM
    # oci:, starting from the first's tools. Two builds, since buildah does not wait for a FROM oci: (see
    # Containerfile.sealed). The stages built from the image are removed afterwards, or `just rechunk`
    # could not remove the image itself.
    rm -rf sealed_build
    mkdir sealed_build
    tools="localhost/${image_name}:${tag}-sealed-tools"
    trap 'rm -rf "${keys}" sealed_build; ${PODMAN} rmi --ignore "${tools}" >/dev/null' EXIT
    echo "::endgroup::"
    ${PODMAN} build --file Containerfile.sealed \
        --build-arg "BASE_IMAGE=${base}" \
        --secret "id=SECUREBOOT_KEY,src=${keys}/key" \
        --secret "id=SECUREBOOT_CERT,src=${keys}/cert" \
        --volume "${PWD}/sealed_build:/run/src" --security-opt label=disable \
        --skip-unused-stages=false --layers=false \
        --tag "${tools}" .
    ${PODMAN} build --file Containerfile.sealed-uki \
        --build-arg "TOOLS_IMAGE=${tools}" \
        --secret "id=SECUREBOOT_KEY,src=${keys}/key" \
        --secret "id=SECUREBOOT_CERT,src=${keys}/cert" \
        --security-opt label=disable \
        --skip-unused-stages=false --layers=false \
        "${LABELS[@]}" \
        --label "org.opencontainers.image.created=$(date -u +%Y\-%m\-%d\T%H\:%M\:%S\Z)" \
        --label "org.amethystora.secure-boot-key=${key}" \
        --tag "localhost/${image_name}:${tag}-sealed" .
    ${PODMAN} rmi "${tools}"
    ${PODMAN} image prune -f
    echo "Sealed localhost/${image_name}:${tag}-sealed with the ${key} key"

# Make the Secure Boot key sealed images are signed with, once: its certificate goes in the repository
[group('Admin')]
secure-boot-key:
    #!/usr/bin/bash
    set -eou pipefail
    if [[ -e secure-boot.crt ]]; then
        echo "secure-boot.crt is there already. Every sealed machine trusts it: replacing it means each"
        echo "of them enrolling the new one before an update signed with it will start."
        exit 1
    fi
    umask 077
    key="$(mktemp -d)/secure-boot.key"
    openssl req -new -x509 -newkey rsa:2048 -nodes -sha256 -days 36500 \
        -subj "/CN=Amethystora Secure Boot/C=CA/OU=Amethystora/O=Arsslen Idadi/" \
        -addext "basicConstraints=critical,CA:FALSE" -addext "keyUsage=critical,digitalSignature" \
        -addext "extendedKeyUsage=codeSigning" \
        -keyout "${key}" -out secure-boot.crt
    chmod 0644 secure-boot.crt
    echo "Made secure-boot.crt: commit it. The key is ${key}. Make it the repository's SECUREBOOT_KEY"
    echo "secret (gh secret set SECUREBOOT_KEY < ${key}), keep a copy offline, then delete it here."

# Rechunk Image
[group('Image')]
[private]
rechunk $image="amethystora" $tag="latest" $flavor="main" ghcr="0" pipeline="0":
    #!/usr/bin/bash

    echo "::group:: Rechunk Prep"
    set -eoux pipefail

    # Validate
    {{ just }} validate "${image}" "${tag}" "${flavor}"

    # Image Name
    image_name=$({{ just }} image_name {{ image }} {{ tag }} {{ flavor }})

    # Check if image is already built
    ID=$(${PODMAN} images --filter reference=localhost/"${image_name}":"${tag}" --format "'{{ '{{.ID}}' }}'")
    if [[ -z "$ID" ]]; then
        {{ just }} build "${image}" "${tag}" "${flavor}"
    fi

    # Load into Rootful Podman
    ID=$(${SUDOIF} ${PODMAN} images --filter reference=localhost/"${image_name}":"${tag}" --format "'{{ '{{.ID}}' }}'")
    if [[ -z "$ID" && ! ${PODMAN} =~ docker ]]; then
        COPYTMP=$(mktemp -p "${PWD}" -d -t podman_scp.XXXXXXXXXX)
        ${SUDOIF} TMPDIR=${COPYTMP} ${PODMAN} image scp ${UID}@localhost::localhost/"${image_name}":"${tag}" root@localhost::localhost/"${image_name}":"${tag}"
        rm -rf "${COPYTMP}"
    fi

    # Prep Container
    CREF=$(${SUDOIF} ${PODMAN} create localhost/"${image_name}":"${tag}" bash)
    OLD_IMAGE=$(${SUDOIF} ${PODMAN} inspect $CREF | jq -r '.[].Image')
    OUT_NAME="${image_name}_build"
    MOUNT=$(${SUDOIF} ${PODMAN} mount "${CREF}")

    # Fedora Version
    fedora_version=$(${SUDOIF} ${PODMAN} inspect $CREF | jq -r '.[].Config.Labels["ostree.linux"]' | grep -oP 'fc\K[0-9]+')

    # Label Version
    VERSION=$(${SUDOIF} ${PODMAN} inspect $CREF | jq -r '.[].Config.Labels["org.opencontainers.image.version"]')

    # Git SHA: the commit the workflow builds (AMETHYSTORA_REVISION, reusable-build.yml), which the files a build
    # leaves in the checkout cannot hide (every stable image said dedbeef, and its release listed no commits); else
    # HEAD, when nothing in the checkout differs from it
    SHA="dedbeef"
    if [[ "${AMETHYSTORA_REVISION:-}" =~ ^[0-9a-f]{40}$ ]]; then
        SHA="${AMETHYSTORA_REVISION}"
    elif [[ -z "$(git status -s)" ]]; then
        SHA=$(git rev-parse HEAD)
    else
        echo "::warning::The checkout differs from HEAD, so the image names no commit (dedbeef):"
        git status -s | head -20
    fi

    # Rest of Labels
    LABELS="
        io.artifacthub.package.deprecated=false
        io.artifacthub.package.keywords=bootc,amethystora,gnome
        io.artifacthub.package.logo-url=https://github.com/{{ repo_organization }}.png
        io.artifacthub.package.maintainers=[{\"name\": \"Arsslen Idadi\", \"email\": \"arsslens021@gmail.com\"}]
        io.artifacthub.package.readme-url=https://raw.githubusercontent.com/{{ repo_organization }}/amethystora/refs/heads/main/README.md
        org.opencontainers.image.created=$(date -u +%Y\-%m\-%d\T%H\:%M\:%S\Z)
        org.opencontainers.image.source=https://raw.githubusercontent.com/{{ repo_organization }}/amethystora/refs/heads/main/Containerfile
        org.opencontainers.image.title=${image_name}
        org.opencontainers.image.url=https://github.com/{{ repo_organization }}/amethystora
        org.opencontainers.image.vendor={{ repo_organization }}
        ostree.linux=$(${SUDOIF} ${PODMAN} inspect $CREF | jq -r '.[].Config.Labels["ostree.linux"]')
        org.amethystora.base-created=$(${SUDOIF} ${PODMAN} inspect $CREF | jq -r '.[].Config.Labels["org.amethystora.base-created"]')
        containers.bootc=1
    "

    # Cleanup Space during Github Action
    if [[ "{{ ghcr }}" == "1" ]]; then
        base_image_name=silverblue-main
        if [[ "${tag}" =~ stable ]]; then
            tag="stable-daily"
        fi
        ID=$(${SUDOIF} ${PODMAN} images --filter reference=ghcr.io/ublue-os/"${base_image_name}":${fedora_version} --format "{{ '{{.ID}}' }}")
        if [[ -n "$ID" ]]; then
            ${PODMAN} rmi "$ID"
        fi
    fi

    # Rechunk Container
    rechunker="{{ rechunker_image }}"

    echo "::endgroup::"
    echo "::group:: Prune"

    # Run Rechunker's Prune
    ${SUDOIF} ${PODMAN} run --rm \
        --pull=${PULL_POLICY} \
        --security-opt label=disable \
        --volume "$MOUNT":/var/tree \
        --env TREE=/var/tree \
        --user 0:0 \
        "${rechunker}" \
        /sources/rechunk/1_prune.sh

    echo "::endgroup::"
    echo "::group:: Create ostree tree"

    # Run Rechunker's Create
    ${SUDOIF} ${PODMAN} run --rm \
        --security-opt label=disable \
        --volume "$MOUNT":/var/tree \
        --volume "cache_ostree:/var/ostree" \
        --env TREE=/var/tree \
        --env REPO=/var/ostree/repo \
        --env RESET_TIMESTAMP=1 \
        --user 0:0 \
        "${rechunker}" \
        /sources/rechunk/2_create.sh

    # Cleanup Temp Container Reference
    ${SUDOIF} ${PODMAN} unmount "$CREF"
    ${SUDOIF} ${PODMAN} rm "$CREF"
    ${SUDOIF} ${PODMAN} rmi "$OLD_IMAGE"

    echo "::endgroup::"
    echo "::group:: Rechunker"

    # Run Rechunker
    ${SUDOIF} ${PODMAN} run --rm \
        --pull=${PULL_POLICY} \
        --security-opt label=disable \
        --volume "$PWD:/workspace" \
        --volume "$PWD:/var/git" \
        --volume cache_ostree:/var/ostree \
        --env REPO=/var/ostree/repo \
        --env PREV_REF=ghcr.io/{{ repo_organization }}/"${image_name}":"${tag}" \
        --env OUT_NAME="$OUT_NAME" \
        --env LABELS="${LABELS}" \
        --env "DESCRIPTION='Amethystora, a cloud-native desktop with GNOME'" \
        --env "VERSION=${VERSION}" \
        --env VERSION_FN=/workspace/version.txt \
        --env OUT_REF="oci:$OUT_NAME" \
        --env GIT_DIR="/var/git" \
        --env REVISION="$SHA" \
        --user 0:0 \
        "${rechunker}" \
        /sources/rechunk/3_chunk.sh

    # Fix Permissions of OCI
    ${SUDOIF} find ${OUT_NAME} -type d -exec chmod 0755 {} \; || true
    ${SUDOIF} find ${OUT_NAME}* -type f -exec chmod 0644 {} \; || true

    if [[ "${UID}" -gt "0" ]]; then
        ${SUDOIF} chown "${UID}:${GROUPS}" -R "${PWD}"
    elif [[ -n "${SUDO_UID:-}" ]]; then
        chown "${SUDO_UID}":"${SUDO_GID}" -R "${PWD}"
    fi

    # Remove cache_ostree
    ${SUDOIF} ${PODMAN} volume rm cache_ostree

    echo "::endgroup::"

    # Pipeline Checks
    if [[ {{ pipeline }} == "1" && -n "${SUDO_USER:-}" ]]; then
        sudo -u "${SUDO_USER}" {{ just }} load-rechunk "${image}" "${tag}" "${flavor}"
        sudo -u "${SUDO_USER}" {{ just }} secureboot "${image}" "${tag}" "${flavor}"
    fi

# Load OCI into Podman Store
[group('Image')]
load-rechunk image="amethystora" tag="latest" flavor="main":
    #!/usr/bin/bash
    set -eou pipefail

    # Validate
    {{ just }} validate {{ image }} {{ tag }} {{ flavor }}

    # Image Name
    image_name=$({{ just }} image_name {{ image }} {{ tag }} {{ flavor }})

    # Load Image
    OUT_NAME="${image_name}_build"
    IMAGE=$(${PODMAN} pull oci:"${PWD}"/"${OUT_NAME}")
    ${PODMAN} tag ${IMAGE} localhost/"${image_name}":{{ tag }}

    # Cleanup
    rm -rf "${OUT_NAME}*"
    rm -f previous.manifest.json

# Run Container
[group('Image')]
run $image="amethystora" $tag="latest" $flavor="main":
    #!/usr/bin/bash
    set -eoux pipefail

    # Validate
    {{ just }} validate "${image}" "${tag}" "${flavor}"

    # Image Name
    image_name=$({{ just }} image_name {{ image }} {{ tag }} {{ flavor }})

    # Check if image exists
    ID=$(${PODMAN} images --filter reference=localhost/"${image_name}":"${tag}" --format "'{{ '{{.ID}}' }}'")
    if [[ -z "$ID" ]]; then
        {{ just }} build "$image" "$tag" "$flavor"
    fi

    # Run Container
    ${PODMAN} run -it --rm localhost/"${image_name}":"${tag}" bash

# Test Changelogs
[group('Changelogs')]
changelogs $branch="stable" $handwritten="":
    #!/usr/bin/bash
    set -eou pipefail
    # From the environment rather than written into the script: the handwritten text is free text
    python3 ./.github/changelogs.py "${branch}" ./output.env ./changelog.md --workdir . --handwritten "${handwritten}"

# Verify Container with Cosign
[group('Utility')]
verify-container $container="" $registry="ghcr.io/ublue-os" $key="keys/ublue-os-cosign.pub":
    #!/usr/bin/bash
    set -eou pipefail

    # The arguments come from the environment, never written into this script: what names an image is
    # read from image-versions.yml and from a registry's answer, and stays a name

    # cosign checks everything else, so it comes from a pinned release (CI: sigstore/cosign-installer),
    # never from a container image that would have to be trusted to check itself
    if ! command -v cosign >/dev/null; then
        echo "cosign is needed to check the upstream images: install it first" >&2
        exit 1
    fi

    # Universal Blue's public key, kept in the repository (keys/): ublue-os/main and ublue-os/brew
    # publish the same one. Verify Container using cosign public key
    if ! cosign verify --key "${key}" "${registry}/${container}" >/dev/null; then
        echo "NOTICE: Verification failed. Please ensure your public key is correct."
        exit 1
    fi

# Secureboot Check
[group('Utility')]
secureboot $image="amethystora" $tag="latest" $flavor="main":
    #!/usr/bin/bash
    set -eou pipefail

    # Validate
    {{ just }} validate "${image}" "${tag}" "${flavor}"

    # Image Name
    image_name=$({{ just }} image_name ${image} ${tag} ${flavor})

    # Get the vmlinuz to check
    kernel_release=$(${PODMAN} inspect "${image_name}":"${tag}" | jq -r '.[].Config.Labels["ostree.linux"]')
    TMP=$(${PODMAN} create "${image_name}":"${tag}" bash)
    ${PODMAN} cp "$TMP":/usr/lib/modules/"${kernel_release}"/vmlinuz /tmp/vmlinuz
    ${PODMAN} rm "$TMP"

    # The public certificate, ublue-os/akmods' certs/public_key.der (its 2024 key), kept in the repository (keys/)
    # rather than fetched from a branch that can move. Its 2023 key was retired on 2026-11-11 (ublue-os/akmods#632):
    # kernels no longer carry that signature
    openssl x509 -in keys/ublue-os-kernel-sign.der -out /tmp/kernel-sign.crt

    # Make sure we have sbverify
    CMD="$(command -v sbverify)"
    if [[ -z "${CMD:-}" ]]; then
        temp_name="sbverify-${RANDOM}"
        ${PODMAN} run -dt \
            --entrypoint /bin/sh \
            --volume /tmp/vmlinuz:/tmp/vmlinuz:z \
            --volume /tmp/kernel-sign.crt:/tmp/kernel-sign.crt:z \
            --name ${temp_name} \
            {{ fedora_image }}
        ${PODMAN} exec ${temp_name} dnf -y install sbsigntools
        CMD="${PODMAN} exec ${temp_name} /usr/bin/sbverify"
    fi

    # Confirm that Signatures Are Good
    $CMD --list /tmp/vmlinuz
    returncode=0
    if ! $CMD --cert /tmp/kernel-sign.crt /tmp/vmlinuz; then
        echo "Secureboot Signature Failed...."
        returncode=1
    fi
    if [[ -n "${temp_name:-}" ]]; then
        ${PODMAN} rm -f "${temp_name}"
    fi
    exit "$returncode"

# Get Fedora Version of an image
[group('Utility')]
[private]
fedora_version image="amethystora" tag="latest" flavor="main" $kernel_pin="":
    #!/usr/bin/bash
    set -eou pipefail
    {{ just }} validate {{ image }} {{ tag }} {{ flavor }}
    if [[ ! -f /tmp/manifest.json ]]; then
        # Stable is on the Fedora release Universal Blue calls latest, which moves some days after a release
        upstream_tag="{{ tag }}"
        if [[ "{{ tag }}" =~ stable ]]; then
            upstream_tag="latest"
        fi
        skopeo inspect --retry-times 3 docker://ghcr.io/ublue-os/base-main:"${upstream_tag}" > /tmp/manifest.json
    fi
    fedora_version=$(jq -r '.Labels["org.opencontainers.image.version"]' < /tmp/manifest.json | grep -oP '^[0-9]+')
    if [[ -n "${kernel_pin:-}" ]]; then
        fedora_version=$(echo "${kernel_pin}" | grep -oP 'fc\K[0-9]+')
    fi
    echo "${fedora_version}"

# Image Name
[group('Utility')]
[private]
image_name image="amethystora" tag="latest" flavor="main":
    #!/usr/bin/bash
    set -eou pipefail
    {{ just }} validate {{ image }} {{ tag }} {{ flavor }}
    if [[ "{{ flavor }}" =~ main ]]; then
        image_name={{ image }}
    else
        image_name="{{ image }}-{{ flavor }}"
    fi
    echo "${image_name}"

# Generate Tags
[group('Utility')]
generate-build-tags image="amethystora" tag="latest" flavor="main" kernel_pin="" ghcr="0" $version="" github_event="" github_number="":
    #!/usr/bin/bash
    set -eou pipefail

    TODAY="$(date +%A)"
    WEEKLY="Tuesday"
    if [[ {{ ghcr }} == "0" ]]; then
        rm -f /tmp/manifest.json
    fi
    FEDORA_VERSION="$({{ just }} fedora_version '{{ image }}' '{{ tag }}' '{{ flavor }}' '{{ kernel_pin }}')"
    DEFAULT_TAG=$({{ just }} generate-default-tag {{ tag }} {{ ghcr }})
    IMAGE_NAME=$({{ just }} image_name {{ image }} {{ tag }} {{ flavor }})
    # Use Build Version from Rechunk
    if [[ -z "${version:-}" ]]; then
        version="{{ tag }}-${FEDORA_VERSION}.$(date +%Y%m%d)"
    fi
    version=${version#{{ tag }}-}

    # Arrays for Tags
    BUILD_TAGS=()
    COMMIT_TAGS=()

    # Commit Tags
    github_number="{{ github_number }}"
    SHA_SHORT="$(git rev-parse --short HEAD)"
    if [[ "{{ ghcr }}" == "1" ]]; then
        COMMIT_TAGS+=(pr-${github_number:-}-{{ tag }}-${version})
        COMMIT_TAGS+=(${SHA_SHORT}-{{ tag }}-${version})
    fi

    # Convenience Tags
    if [[ "{{ tag }}" =~ stable ]]; then
        BUILD_TAGS+=("stable-daily" "${version}" "stable-daily-${version}" "stable-daily-${version:3}")
    else
        BUILD_TAGS+=("{{ tag }}" "{{ tag }}-${version}" "{{ tag }}-${version:3}")
    fi

    # Weekly Stable / Rebuild Stable on workflow_dispatch
    github_event="{{ github_event }}"
    if [[ "{{ tag }}" =~ "stable" && "${WEEKLY}" == "${TODAY}" && "${github_event}" =~ schedule ]]; then
        BUILD_TAGS+=("stable" "stable-${version}" "stable-${version:3}" "gts" "gts-${version}" "gts-${version:3}")
    elif [[ "{{ tag }}" =~ "stable" && "${github_event}" =~ workflow_dispatch|workflow_call ]]; then
        BUILD_TAGS+=("stable" "stable-${version}" "stable-${version:3}" "gts" "gts-${version}" "gts-${version:3}")
    elif [[ "{{ tag }}" =~ "stable" && "{{ ghcr }}" == "0" ]]; then
        BUILD_TAGS+=("stable" "stable-${version}" "stable-${version:3}" "gts" "gts-${version}" "gts-${version:3}")
    elif [[ ! "{{ tag }}" =~ stable|beta ]]; then
        BUILD_TAGS+=("${FEDORA_VERSION}" "${FEDORA_VERSION}-${version}" "${FEDORA_VERSION}-${version:3}")
    fi

    if [[ "${github_event}" == "pull_request" ]]; then
        alias_tags=("${COMMIT_TAGS[@]}")
    else
        alias_tags=("${BUILD_TAGS[@]}")
    fi

    echo "${alias_tags[*]}"

# Generate Default Tag
[group('Utility')]
generate-default-tag tag="latest" ghcr="0":
    #!/usr/bin/bash
    set -eou pipefail

    # Default Tag
    if [[ "{{ tag }}" =~ stable && "{{ ghcr }}" == "1" ]]; then
        DEFAULT_TAG="stable-daily"
    elif [[ "{{ tag }}" =~ stable && "{{ ghcr }}" == "0" ]]; then
        DEFAULT_TAG="stable"
    else
        DEFAULT_TAG="{{ tag }}"
    fi

    echo "${DEFAULT_TAG}"

# Tag Images
[group('Utility')]
tag-images image_name="" default_tag="" tags="":
    #!/usr/bin/bash
    set -eou pipefail

    # Get Image, and untag
    IMAGE=$(${PODMAN} inspect localhost/{{ image_name }}:{{ default_tag }} | jq -r .[].Id)
    ${PODMAN} untag localhost/{{ image_name }}:{{ default_tag }}

    # Tag Image
    for tag in {{ tags }}; do
        ${PODMAN} tag $IMAGE {{ image_name }}:${tag}
    done


    # Show Images
    ${PODMAN} images

# Extract Container and generate SBOM
[group('Utility')]
gen-sbom $image="amethystora" $tag="latest" $flavor="main" $syft_cmd="syft":
    #!/usr/bin/bash
    set -eoux pipefail

    image_name=$({{ just }} image_name '{{ image }}' '{{ tag }}' '{{ flavor }}')

    OUT_DIR="sbom_out/${image_name}"
    mkdir -p "${OUT_DIR}"

    # We have to do it this stupid way because we are OOMing on github runners
    # https://github.com/anchore/syft/issues/3800
    ${PODMAN} container create --replace --name ${image_name} "${image_name}:${tag}"

    ROOTFS="${OUT_DIR}/rootfs"
    mkdir -p "${ROOTFS}"

    ${PODMAN} export ${image_name} | tar -C "${ROOTFS}" -xf -
    ${PODMAN} container rm ${image_name}

    SBOM="${OUT_DIR}/sbom.json"

    ${syft_cmd} --source-name "${image_name}:${tag}" "${OUT_DIR}" -o syft-json=${SBOM}
    du -sh "${SBOM}"

    rm -rf "${ROOTFS}"

# DNF CI package cache
[group('Utility')]
setup-cache $image="amethystora" $tag="latest" $ghcr="0" $github_event="0":
    #!/usr/bin/bash
    set -eou pipefail

    image_name=$({{ just }} image_name '{{ image }}')
    fedora_version=$({{ just }} fedora_version '{{ image }}' '{{ tag }}')

    ALLOW_CACHE_WRITE="false"

    BLESSED_IMAGE=amethystora-dx

    if [[ "${image_name}" == "${BLESSED_IMAGE}" ]] && \
       [[ "{{ ghcr }}" == "1" ]] && \
       [[ "${github_event}" == "workflow_dispatch" || "${github_event}" == "schedule" ]]; then
        ALLOW_CACHE_WRITE="true"
    fi

    CACHE_NAME="${BLESSED_IMAGE}-${fedora_version}"

    echo "${CACHE_NAME}" "${ALLOW_CACHE_WRITE}"

# Examples:
#   > just retag-nvidia-on-ghcr stable-daily stable-daily-41.20250126.3 0
#   > just retag-nvidia-on-ghcr latest latest-41.20250228.1 0
#
# working_tag: The tag of the most recent known good image (e.g., stable-daily-41.20250126.3)
# stream:      One of latest, stable-daily, or stable
# dry_run:     Only print the skopeo commands instead of running them
#
# First generate a PAT with package write access (https://github.com/settings/tokens)
# and set $GITHUB_USERNAME and $GITHUB_PAT environment variables

# Retag images on GHCR
[group('Admin')]
retag-nvidia-on-ghcr working_tag="" stream="" dry_run="1":
    #!/bin/bash
    set -euxo pipefail
    skopeo="echo === skopeo"
    if [[ "{{ dry_run }}" -ne 1 ]]; then
        # printenv, not echo: the trace would print echo's argument, the token
        printenv GITHUB_PAT | podman login -u "$GITHUB_USERNAME" --password-stdin ghcr.io
        skopeo="skopeo"
    fi
    for image in amethystora-nvidia-open amethystora-dx-nvidia-open amethystora-nvidia-lts amethystora-dx-nvidia-lts; do
      $skopeo copy docker://ghcr.io/{{ repo_organization }}/${image}:{{ working_tag }} docker://ghcr.io/{{ repo_organization }}/${image}:{{ stream }}
    done
