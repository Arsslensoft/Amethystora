# Amethystora Copilot Instructions

This document provides essential information for coding agents working with the Amethystora repository to minimize exploration time and avoid common build failures.

## Repository Overview

**Amethystora** is a cloud-native desktop operating system, based on Universal Blue and maintained by Arsslen Idadi (@iarsslen). It is an OS built on Fedora Linux using container technologies with atomic updates.

- **Type**: Container-based Linux distribution build system
- **Base**: `ghcr.io/ublue-os/silverblue-main` (Fedora with the GNOME desktop and GDM) + Universal Blue infrastructure; GNOME Shell extensions are kept in `system_files/shared/usr/share/gnome-shell/extensions` and set up by `build_files/shared/build-gnome-extensions.sh`: `amethystora-transitions@arsslensoft.github.io` (see The transitions), `amethystora-logo-menu@arsslensoft.github.io` (see The logo menu), `amethystora-clipboard@arsslensoft.github.io` (a modified copy of Clipboard Indicator, see `NOTICE`) and `amethystora-ui@arsslensoft.github.io` (see Amethystora UI); none is a git submodule any more
- **Languages**: Bash scripts, JSON configuration, Python utilities
- **Build System**: Just (command runner), Podman/Docker containers, GitHub Actions
- **Target**: desktop OS with two variants (base + developer experience)

## Repository Structure

### Root Directory Files
- `Containerfile` - The image's own build, on its layers (stages: `brew`, `ctx`, `apps`, `assets`, `base`)
- `layers/` - The build's layers (see Build layers): `lib.sh`, which finds them, and the Containerfiles of the two built
  here, the apps and the agent's model. The kernel, the packages and the assets are built in
  [Amethystora-Layers](https://github.com/Arsslensoft/Amethystora-Layers)
- `Containerfile.sealed`, `Containerfile.sealed-uki` - The sealed variant of a built image, in two builds (`just seal`; see Sealed images)
- `secure-boot.crt` - The certificate of the Secure Boot key sealed images are signed with, once `just secure-boot-key` has made it
- `Justfile` - Build automation recipes (like a Makefile but more readable)
- `.pre-commit-config.yaml` - Pre-commit hooks for basic validation
- `image-versions.yml` - The pinned digests: the set of layers, and brew
- `cosign.pub` - Container signing public key
- `keys/` - Upstream's public keys, kept here rather than fetched from a branch that can move: Universal Blue's cosign key (`ublue-os-cosign.pub`, which `just verify-container` checks the base and brew images with), Amethystora-Layers' (`amethystora-layers-cosign.pub`) and the akmods certificate `just secureboot` checks the kernel against (the 2024 key; upstream retired the 2023 one on 2026-11-11)
- `SECURITY.md` - How to report a vulnerability (privately, through the repository's Security tab)
- `GOVERNANCE.md`, `SUPPORT.md` - Who decides what and how, and where to ask for help (Discussions for questions, the forms for bugs and ideas)

### Key Directories
- `system_files/` - Files copied into the image, overlaid on those of the upstream layers
  - `shared/` - Every image: configurations, fonts, themes, the manual, the `ame` commands
  - `dx/` - `amethystora-dx` only, copied in by `build_files/shared/build-dx.sh`
  - `sealed/` - the sealed images only, copied in by `build_files/sealed/00-sealed.sh`
- `apps/` - Not here: the Amethystora apps (Manual, Security, Updates, Notes, Logs, Backups, Control, Help) are
  [Amethystora-Apps](https://github.com/Arsslensoft/Amethystora-Apps)', and every path below that starts with `apps/` is
  there. One Rust program, a Cargo workspace built as the apps layer (see The Amethystora apps, Build layers); the same
  workspace builds `amethystora-sensor`, the glass's native paint (`apps/glass`, see What keeps the shell quick) and the AI
  agent's tools (`agent-tools`, see Agentic features); the Vault is
  `apps/vault*`, seven crates (see The Vault)
- `build_files/` - Build scripts organized as base/, dx/, shared/
  - `base/` - Base image build scripts (00-image-info.sh through 20-tests.sh)
  - `dx/` - Developer experience build scripts
  - `sealed/` - The sealing stage of `Containerfile.sealed`: prepare, build the UKI, test
  - `shared/` - Common build utilities and helper scripts
- `branding/` - Source of the artwork; `node branding/generate.mjs` draws it, and `node branding/icons.mjs` the icon packs (see The icon packs)
- `iso/` - `iso.toml`, the bootc-image-builder configuration of the installer ISO; `product/`, which `build-iso.yml` adds to the ISO as `images/product.img`: the installer's Amethystora look (a stylesheet and artwork drawn by `branding/generate.mjs`), crash reporting (libreport files that send crash reports to Amethystora's issue tracker instead of Fedora's Bugzilla) the Anaconda profile that keeps Fedora's installer settings although the installer's os-release says `generic`, and, from Fedora 45, whose installer is Anaconda's web interface, the hiding of the network, date and account pages whose modules `iso.toml` turns off, and an os-release the workflow writes that names the image as it names itself (keeping `ID`, `ID_LIKE` and `VERSION_ID`, which Anaconda picks its profile and kickstart version by); `installer-packages.py`, which lists what the installer is made of; and `live/`, the live system of the live ISO: a `Containerfile` built `FROM` the published image with `build.sh`, which adds Fedora's live boot, live session and Anaconda's web installer, a copy of the image for an offline install (`installer.ks`), a profile for the image's own os-release ID, and the boot menu Titanoboa reads (`iso.yaml`)
- `po/` - The gettext catalogs of the shell programs that are translated, the security report and the app permissions (text domain `amethystora`): `amethystora.pot`, which `node build_files/shared/check-translations.js --write --po po system_files/shared` writes from the scripts, and one `<language>.po` each, which `14-security.sh` compiles into `/usr/share/locale`
- `tests/vm/` - The VM lab: a privileged container with QEMU, KVM, Secure Boot firmware, a TPM and the build's
  tools. `run.sh` builds the last commit, installs it onto a disk, boots it and runs `suites/` in it; an MCP
  server (`server.mjs`) drives a VM by hand (`README.md`); `iso.sh` installs from either ISO. Its helper reaches the guest as a systemd credential
  at boot: never put any of it in the image. A new feature gets its check in `suites/` with it. "Run the
  tests" means the `run-tests` skill (`.claude/skills/run-tests`), and only when asked
- `tests/ci/` - `tests.txt`, every test of `build_files/shared` with its kind (unit, integration) and the command 20-tests.sh
  runs it with, which the Unit and Integration workflows run in the last published image with the change's `system_files`
  laid over it (`in-image.sh`, `run.sh`). A new test gets its line there, or `Every test runs` fails
- `.github/workflows/` - Comprehensive CI/CD pipelines

The desktop layer (the `ujust` recipes, the Homebrew Brewfiles, the setup services and hooks, the
GNOME defaults, udev rules) is kept in `system_files/shared`, already renamed, and is not pulled
from upstream. Only `ublue-os/brew`, for
Homebrew's own setup, is still copied in by the `ctx` stage of the `Containerfile`. Where to edit:
- `system_files/shared/usr/share/amethystora/just/` - the commands `/usr/bin/ame` runs, as just recipes in groups (`ame security scan now`). `00-entry.just` declares each group with `mod` (`agent`, `apps`, `desktop`, `security`, `system`, each in the file of its name), imports the top-level commands (`backup.just`, `changelog.just`, `control.just`, `report.just`, `update.just`), and runs `amethystora-pkg` as `ame pkg`. A command that switches something takes `on|off` (or the value it sets) as an argument, so that Control and scripts can say what they want; without one it may ask or flip, as before. `ujust` is the same command, and the flat names the recipes had under it are private aliases there: when a command is renamed or moved, alias its old name. `20-tests.sh` fails on an `ame` command that the image names and that does not exist, so in prose write `ame` in backticks or with punctuation after it
- `/usr/bin/ame` is a small bash wrapper around `just`, not `exec just`, for an account that is not root and has `dconf` and `/usr/libexec/amethystora-settings-history` (R8-17, Control's History): it takes `dconf dump /` before the command and, only when dconf's own database file was written meanwhile (a builtin `-nt` test against a marker in `$XDG_RUNTIME_DIR`, no second process), once more after; only when the two differ does it run the helper, which keeps the allow-listed changes. It must stay cheap (a dump, the command's child and a marker removal beyond `just`'s own; a dump alone when the history is off) and must never change what the command does: the command runs as an async child in the same process group with `<&0`, INT and QUIT as they were, TERM and HUP forwarded, and `ame` ends with the command's code (or by its signal). A nested `ame` (`AMETHYSTORA_HISTORY_RUN` is a running `/usr/bin/ame`'s PID, checked in `/proc`) is not wrapped again. Who asked comes in `AMETHYSTORA_BY` (`control`, `agent`, `setup-file`). `test-settings-history.sh` holds all of it.
- `system_files/shared/usr/share/flatpak/preinstall.d/` - the Flatpaks every machine comes with, which `flatpak-preinstall.service` installs on the first boot that has a network (the ISO carries none) and retries until it does (`amethystora-flatpak-preinstall`, which asks Flathub first, since offline `flatpak preinstall` says it has nothing to do, and records the lists as done once the apps are in), while the live pill's `apps` activity (`modules/pill/apps.js`) says how many of the lists' apps are in, that they wait for the internet, and once that they are ready (it follows the unit only while some are missing): `amethystora.preinstall` is the default list (no browser, Firefox is in the image; Amethystora Logs in place of GNOME Logs), and `system_files/dx` adds `amethystora-dx.preinstall`. Every group needs its `Branch` (`stable`, `3.22` for a GTK 3 theme), and taking an app off a list uninstalls it from the machines that got it from there
- `system_files/shared/usr/share/glib-2.0/schemas/zz0-amethystora-modifications.gschema.override` - the base GNOME defaults (the dash, the custom keybinding list); `build-gnome-extensions.sh` adds each extension it installs to its `enabled-extensions`, and `zz1-amethystora-modifications` overrides it

### Architecture
- **Two Build Targets**: `base` (regular users) and `dx` (developer experience)
- **Image Flavors**: main, nvidia-open, nvidia-lts (see Drivers)
- **Fedora Versions**: resolved per build by `just fedora_version` (see Version Detection); `04-packages.sh` has cases for 42 to 45
- **Stream Tags**: `stable`, `latest`, `beta`
- **Build Process**: Sequential shell scripts in build_files/ directory
- **Base Images**: Uses `ghcr.io/ublue-os/silverblue-main` as foundation from Universal Blue

## Build Instructions

### Prerequisites
**ALWAYS install these tools before attempting any builds:**

```bash
# Install Just command runner (REQUIRED for build commands, may not be available)
# If external access is limited, Just commands will not work
curl --proto '=https' --tlsv1.2 -sSf https://just.systems/install.sh | bash -s -- --to ~/.local/bin
export PATH="$HOME/.local/bin:$PATH"

# Verify container runtime (usually available)
podman --version || docker --version

# Install pre-commit for validation (usually works)
pip install pre-commit
```

**Note**: In restricted environments, Just command runner may not be installable. Most validation can still be done with pre-commit and manual JSON validation.

### Essential Commands

**Build validation (ALWAYS run before making changes):**
```bash
# 1. Validate syntax and formatting (2-3 minutes)
# Note: .devcontainer.json will fail JSON check due to comments - this is expected
pre-commit run --all-files

# 2. Check Just syntax (requires Just installation)
just check  # Only if Just command runner is available

# 3. Fix formatting issues automatically
just fix    # Only if Just command runner is available
```

**Build commands (use with extreme caution - these take 30+ minutes and require significant resources):**
```bash
# Build base image (30-60 minutes, requires 20GB+ disk space)
just build amethystora latest main

# Build developer variant (45-90 minutes, requires 25GB+ disk space)
just build amethystora-dx latest main

# Build with specific kernel pin
just build amethystora latest main "" "" "" "6.10.10-200.fc40.x86_64"
```

**Utility commands:**
```bash
# Clean build artifacts (if Just available)
just clean

# List all available recipes (if Just available)
just --list

# Validate image/tag/flavor combinations (if Just available)
just validate amethystora latest main
```

**Working without Just (when external access is restricted):**
```bash
# Manual validation instead of 'just check':
find . -name "*.just" -exec echo "Checking {}" \; -exec head -5 {} \;

# Manual cleanup instead of 'just clean':
rm -rf *_build* previous.manifest.json changelog.md output.env

# View Justfile recipes manually:
grep -n "^[a-zA-Z].*:" Justfile | head -20
```

### Critical Build Notes

1. **Container builds require massive resources** (20GB+ disk, 8GB+ RAM, 30+ minute runtime)
2. **Always run `just check` before making changes** - catches syntax errors early
3. **Pre-commit hooks are mandatory** - run `pre-commit run --all-files` to validate changes
4. **Never run full builds in CI unless specifically testing container changes**
5. **Use `just clean` to reset build state if encountering issues**

### Common Build Failures & Workarounds

**Pre-commit failures:**
```bash
# Known issue: .devcontainer.json contains comments (invalid for JSON checker)
# This failure is expected and can be ignored:
# ".devcontainer.json: Failed to json decode"

# Fix end-of-file and trailing whitespace automatically
pre-commit run --all-files
```

**Just syntax errors (if Just is available):**
```bash
# Auto-fix formatting
just fix

# Manual validation
just check
```

**Container build failures:**
- Ensure adequate disk space (25GB+ free)
- Clean previous builds: `just clean` (if available)
- Check container runtime: `podman system info` or `docker system info`
- Build failures often indicate resource constraints rather than code issues

## Validation Pipeline

### Pre-commit Hooks (REQUIRED)
The repository uses mandatory pre-commit validation:
- `check-json` - Validates JSON syntax
- `check-toml` - Validates TOML syntax
- `check-yaml` - Validates YAML syntax
- `end-of-file-fixer` - Ensures files end with newline
- `trailing-whitespace` - Removes trailing whitespace

**Always run:** `pre-commit run --all-files` before committing changes.

### GitHub Actions Workflows
- `build-image-latest-main.yml` - Builds latest images on main branch changes
- `build-image-stable.yml` - Builds stable release images
- `build-image-beta.yml` - Builds beta images
- `build-images.yml` - Runs the stable, latest and beta builds together (manual dispatch only)
- `reusable-build.yml` - Core build logic for all image variants, and on the stable stream the sealed images (see Sealed images)
- `generate-release.yml` - Generates release artifacts and changelogs
- `build-iso.yml` - Builds the installer ISO of a stable image, `<image>-non-uefi.iso` (the only one that starts computers without UEFI), with bootc-image-builder and uploads it, with its checksum signed by cosign, to Cloudflare R2 (a Release asset is limited to 2 GiB). Both of its ISOs are built from one digest of the published image, resolved and checked against `cosign.pub` once (the `image` job), so that the image cannot change between the check and either build. The builders run privileged and hold no secret: each hands its ISO, as an artifact, to the `publish` job on a runner of its own, which works out the checksum again, signs and uploads, and only on main. `Stable Images` runs it after scheduled and dispatched builds for each of the six images, each upload replacing the last under the same name, and the workflow fails on any other image. bootc-image-builder picks the installer's packages by os-release `ID` and has no definition for `amethystora`, so the workflow runs its container by hand and writes Fedora's definition out under that name, with `generic-logos` and `generic-release` added so that the installer carries neither `fedora-logos` nor `fedora-release`; do not switch back to its GitHub action, which cannot. Its solver reads the image's repositories from `/etc/yum.repos.d` alone, where Fedora 45 keeps none (osbuild/image-builder#2704): `iso/builder-repos.py` patches it, inside the pinned builder, to read what the image's dnf5 reads, `repos.override.d` included, so the installer still comes from Fedora's repositories only, and fails on any other build of the solver. `iso/installer-packages.py` then lists the installer's packages from the builder's manifest for the ISO to carry beside `LICENSE` and `NOTICE`, and fails the workflow before the upload if one of Fedora's two is among them. Both kickstarts (`iso/iso.toml`, `iso/live/installer.ks`) switch the installed machine with `--enforce-container-sigpolicy`, which only rewrites the origin and needs no network, and both ISO builds fail on a switch without it. The live ISO's `%post` runs outside the chroot (`--nochroot`): after the `bootc` kickstart command, Anaconda gives the deployment neither the physical root at `/sysroot`, which the switch needs, nor SELinux's file system, without which its closing relabel changes nothing, so the script binds both, switches and relabels `/etc` and `/var` itself (never `/usr`, whose files are the ostree repository's). Anaconda's bootc path also hands bootc only the kernel arguments it collected before the image was on the disk, so the same script adds what its ostree path would: `rhgb quiet` and `vconsole.keymap=` from the keymap Anaconda wrote, without which an encrypted disk asks for its passphrase in text, on a US keyboard. Their `%post` runs under `set -e`, since Anaconda goes by its last exit status only, and on an NVIDIA image with Secure Boot on queues the image's certificates for the MOK manager (password `amethystora`), since the kernel refuses NVIDIA's driver until its key is enrolled and the image's kernel arguments turn off the display driver that would stand in. The builder is pinned by digest to its last build that reads definitions from a folder; its successor compiles them in, so moving to it means rewriting that step. Its second job, `live-iso`, builds the live ISO of the image, `<image>.iso` (`amethystora.iso` is https://download.amethystora.org/amethystora.iso): it builds `iso/live` `FROM` the checked digest with `podman build --cap-add sys_admin` (`iso/live/build.sh` pulls the offline copy by the same digest), and has Titanoboa (`ublue-os/titanoboa`, Apache-2.0, pinned to a commit of its main branch from the first that takes only an image) squash it into a UEFI-only ISO, then lists the live system's packages, fails on Fedora's logo or release package, adds `LICENSE`, `NOTICE` and the list, and hands it to `publish` as the installer job does. The offline copy goes into `/usr/lib/containers/storage`, which Fedora 45's containers-common lists as root's additional image store and podman 6 then refuses to write into (ublue-os/titanoboa#151): `build.sh` replaces that drop-in for the pull only, and fails unless the live session sees the image there read-only
- `bump-base-images.yml` - Daily on main: resolves every tag in `image-versions.yml` to its digest, checks each against its maker's key (and that a set of layers, or the apps, is newer than the pinned one), writes the translators' lists from the apps' code, and proposes the changes in one pull request from `automation/base-images`. Its pull requests start their checks only with a `BASE_BUMP_TOKEN` secret (a token with Contents and Pull requests write on this repository); `20-tests.sh` warns when the base is more than 10 days older than the build. It approves only its own commit: the pull request is the one from this repository's branch (never a fork's branch of the same name), and the approval and the merge both name the commit the run pushed. `image-versions.yml` is data: the workflow, `security-rebuild.yml` and the Justfile hold every value to its shape before using it (a digest is `sha256:` and 64 hex digits, an image is under `ghcr.io/ublue-os/`), `verify-container` takes its arguments from the environment, and the file holds nothing but `name`, `image`, `tag` and `digest` lines. Keep it so: the file has no code owner, so whatever a reader does with a value is done for anyone who gets a line merged (`test-ci-chain.sh` holds all of this)
- `security-rebuild.yml` - Daily on main, read-only but for the dispatch: compares the published stable image's source packages (its SBOM) with Fedora's security updates in Bodhi, and starts `Stable Images` when one was pushed after the published image's base was built and before the pinned base was. The kernel is left to the weekly build. Images carry `org.amethystora.base-created` for it
- `checks.yml` - The quick checks the `main` ruleset requires of a pull request and a merge group: `Lint` (pre-commit and ShellCheck on the files the change touches, `just check`, `check-translations.js` and `check-manual.js` as `20-tests.sh` runs them, actionlint), `Title` (a Conventional Commits title, which squash-merging makes the commit's), `Dependencies` (`dependency-review-action`), `DCO` (every commit's `Signed-off-by:` its author's, `build_files/shared/check-dco.sh`; bots passed over) and `Security` (zizmor's workflow findings that the base does not have, `build_files/shared/zizmor-new.mjs`; gitleaks on the change's commits, `.gitleaks.toml`). Renaming a job means changing the ruleset with it. CodeQL scans the code and the workflows from `codeql.yml`, not the default setup (which is off: GitHub refuses a workflow's uploads while it is on), so that test code is left out: `.github/codeql/codeql-config.yml` ignores test folders and `.github/codeql/filter-tests.mjs` drops what is left in test code, Rust's `#[cfg(test)]` modules included, before the upload. CodeRabbit reviews each push (`.coderabbit.yaml`): it requests changes while a blocking finding or one of its pre-merge checks (licences and credits, tests with the change, security defaults) is open and approves once they are settled, and the ruleset has every review thread resolved
- `lab.yml` - The VM lab on GitHub's runners: the smoke suites (`shards.json`) for every pull request, every suite for one labelled `lab` (from its next push; the long ones are `lab-long.yml`'s then) or by hand, none for Markdown alone or a merge group. One job builds the image, installs it onto the lab's disks and signs in, and the suites run in up to twelve lanes at once, each on a runner of its own, from what it handed them as artifacts; the job named Lab merges their results (`tests/vm/README.md`, On GitHub). No secret, throwaway keys, nothing published
- `unit.yml` - Unit tests for every pull request and merge group: `Every test runs` (`tests/ci/run.sh --listed`: every
  `build_files/shared/test-*` is a line of `tests/ci/tests.txt`, so a new test is listed there with its kind and the
  command 20-tests.sh runs it with) and `JavaScript` (the `unit` lines under Node in the last published image with the
  change's `system_files` laid over it, `tests/ci/in-image.sh`); the crates' tests are Amethystora-Apps'; the job named Unit sums them up
- `integration.yml` - The `integration` lines of `tests/ci/tests.txt` (each helper against stand-ins, as 20-tests.sh runs
  it) the same way, over four runners; the job named Integration sums them up. A helper that needs a package or program
  the change adds waits for the image that has it, and is held by 20-tests.sh meanwhile
- `lab-long.yml` - Lab (long suites): `shards.json`'s `long` suites, a runner each, through `lab.yml`'s `workflow_call`
  (`set: long`), for a pull request labelled `lab` and by hand; Lab's own run of every suite leaves them out
- `lab-iso.yml` - Lab (ISOs), every pull request but Markdown alone: the image built in the lab, both ISOs made from it
  as `build-iso.yml` makes them (`iso/build-installer-iso.sh`, which that workflow runs too; `iso/live` with
  `LIVE_COPY_FROM`, the lab's archive, never set by a published build), the live ISO's forensic start, and each ISO
  installed and the installed machine started under Secure Boot (`tests/vm/iso.sh`); the job named ISOs sums them up
- Renovate (`.github/renovate.json5`) runs as Mend's hosted Renovate app, installed on the organization with this repository selected: its pull requests come from `renovate[bot]`, and `renovate-approve.yml` approves those with auto-merge on as the code owner, as `dependabot-auto-merge.yml` does Dependabot's, so they merge once the required checks pass, majors included; one with a commit that is not Renovate's, or whose last commit Renovate did not push (the repository's activity record, since a commit's own author and signature can be GitHub's squash of anything), waits for the code owner. The approving token is read in the `automation` environment, which admits `main` alone: keep `DEPENDABOT_APPROVE_TOKEN` there and as a Dependabot secret, never as a repository-wide Actions secret, which a workflow on any pushed branch can read. Both workflows ask the same question the same way (who pushed the head commit) and approve that commit by name (`commit_id`), so a push that lands after the check is not approved with it; `test-ci-chain.sh` runs each workflow's own step against a stand-in `gh`
- `validate-renovate.yml` - Validates the Renovate configuration on pull requests
- `check-windows-programs.yml` - Weekly, and on a change to the map: every Flatpak ID in `windows-programs.json` is still on Flathub (see Windows programs)
- `scorecard.yml` - OpenSSF Scorecard supply-chain checks (weekly)
- `clean.yml` - Cleanup old images and artifacts
- `moderator.yml` - Repository moderation tasks
- `stale.yml` - Daily: an issue with no activity for 90 days is labelled `stale`, and closed 30 days later; never a pull request, nor an issue that is security, pinned, confirmed, help wanted, a good first issue, assigned or in a milestone

**Workflow Architecture:**

- Stream-specific workflows (stable, latest, beta) call `reusable-build.yml`
- `reusable-build.yml` builds both base and dx variants for all flavors (main, nvidia-open, nvidia-lts)
- Fedora's version, the kernel and the base image are the pinned layers' (see Build layers)
- **The signing key is only where nothing is built** (2026-12-31): a build runs third-party packages' scripts, actions and tools, which
  update by themselves and could read a key on their machine. So `reusable-build.yml`'s build jobs push each image to a tag nothing
  follows (`unsigned-<stream>`) and hand its digest and tags over as a small artifact, and the `sign` job, a runner of its own, signs it with
  `build_files/shared/sign-images.sh`, checks it against `cosign.pub`, and only then moves the tags computers follow. A failure leaves
  them on the last signed image. The script takes a build's word for nothing but a digest: the image is one of ours and each tag one of
  the stream's own. `tools-image.yml` does the same, and Amethystora-Layers signs in its set's job, Amethystora-Apps in its layer's.
  A bad build can still put bad code in an image that is then signed; what it cannot do is take the key. `test-ci-chain.sh` holds all this
- Only main publishes: one `PUBLISH` condition in `reusable-build.yml` (main's schedule and dispatches, and the `beta` branch's own stream; the merge queue builds and publishes nothing) decides every push, signature, attestation and SBOM, and which builds get the real Secure Boot key (the module key is Amethystora-Layers'). Everything else builds with throwaway keys and publishes nothing. No build step gets `GITHUB_TOKEN`, and keys reach the build as files (`SECUREBOOT_KEY_FILE`), never on a command line. The keys and the R2 token are secrets of the `release` environment alone, which admits `main` and `beta` alone: never `gh-readonly-queue/main/*`, which anyone who can push may create (tested 2026-11-17) and which a ruleset cannot protect without stopping the merge queue itself: the image job names it for main's stable stream alone (the sealed images' Secure Boot key), the `sign` job under the same condition as `PUBLISH`, and the ISO's `publish` job always, so a branch that edits either workflow still gets no key. A new job that needs one names the environment too; never add a key as a repository secret
- cosign is installed from its pinned installer before the build, into `/usr/local/bin` for sudo, and `just verify-container` fails without it; just comes from a pinned release with its checksum (`.github/actions/install-just`)
- Every workflow sets `permissions: {}` or read-only access at the top and grants write access on the job that needs it, which OpenSSF Scorecard checks (`build-images.yml` is the exception: each job it runs needs the same write access). `reusable-build.yml` has no top-level
  `permissions`, since a called workflow may only lower its caller's token: each `build-image-*.yml` has two jobs, one for a run
  that publishes (`PUBLISH`'s condition, written out again there) with `packages`, `id-token` and `attestations` write, and a
  `-unpublished` one for every other run (pull requests, dispatches from other branches) with `contents: read` alone, so
  that a build that publishes nothing holds no token that could. Keep the two conditions each other's opposite

### Manual Validation Steps
1. `pre-commit run --all-files` - Runs validation hooks (2-3 minutes, .devcontainer.json failure is expected)
2. `just check` - Validates Just syntax (if Just is available, 30 seconds)
3. `just fix` - Auto-fixes formatting issues (if Just is available, 30 seconds)
4. Test builds only if making container-related changes (30+ minutes)

## Package Management

### Package Configuration
Packages are defined directly in build scripts, in **Amethystora-Layers** (every path in this section is that
repository's, the image's own scripts are here):
- `build_files/base/04-packages.sh` - Core package installations
  - `FEDORA_PACKAGES` array - Packages from official Fedora repos (installed in bulk)
  - `COPR_PACKAGES` array - Packages from COPR repos (installed individually with isolated enablement)
  - Fedora version-specific package sections using case statements (e.g., `42)`, `43)`)
- `build_files/dx/00-dx.sh` - Developer experience package additions. The editor is VSCodium, from its repository with the key pinned in `system_files/dx/etc/pki/rpm-gpg`: Microsoft's VS Code licence does not allow it to be shared inside a published image, so do not bring it back. `user-setup.hooks.d/10-vscodium.sh` installs only Open VSX extensions their makers published there, not copies its bot republished. Nothing joins an account to `docker`, `incus-admin` or `libvirt`, each root under another name: `ame system dx-group` offers the groups listed in `system_files/shared/usr/share/amethystora/developer-groups`, which Control and the security report read too

### Games, Android apps, drawing tablets and the CPU scheduler

Each is installed and off, and turned on per machine or per account by one command that says first what
it changes. `ame apps gaming` installs Steam, ProtonPlus and the MangoHud and gamescope Vulkan layers of
Steam's own runtime branch from Flathub, and grants X11 back to Steam alone, for the account
(`flatpak override --user`), and gives `/dev/uinput` back for Steam Input (`ame security virtual-input off`;
the image keeps it root's, Solaar's rule included, since a virtual keyboard types into any window, and
`ame apps opentabletdriver` does the same); Steam itself never goes into the image (its package is RPM Fusion's
non-free one). `gamemode` is in the image for games to reach through its portal. `ame apps android`
sets up Waydroid (Fedora's package, with its own SELinux policy; binder is built into Fedora's kernel):
it unmasks and enables `waydroid-container.service`, which ships masked, and downloads LineageOS without Google's
apps on the machine; never offer Google's. `ame system scheduler` picks a sched-ext scheduler through
`scx_loader.service` (shipped disabled, configured in `/etc/scx_loader/config.toml`) from CachyOS's
COPR `bieszczaders/kernel-cachyos-addons`, which Bazzite uses too: Fedora's own scx packages predate the
kernel interface. It checks `/sys/kernel/sched_ext` and falls back to the kernel's scheduler when the
kernel will not load one. `ame apps opentabletdriver` installs OpenTabletDriver from Flathub and copies
the udev rules of its release into `/etc`: the tag and the SHA-256 of the tarball are pinned in
`apps.just`, where Renovate's `github-release-attachments` manager bumps both, so nothing reaches `/etc`
from an unchecked download. Its daemon runs from the image's own user unit,
`amethystora-opentabletdriver.service`, which nothing enables for every account.

**Will it run?** (`ame apps will-it-run NAME`, `/usr/libexec/amethystora-will-it-run [--json] NAME | --stdin | --id ID`, the search's `game:`, the Windows programs
map's `game` field; `plans/done/PLAN-will-it-run.md`). The answer comes from a trimmed copy of Are We Anti-Cheat Yet?'s `games.json` at one pinned commit
(`usr/share/amethystora/anticheat-list.json`, made by `build_files/shared/trim-anticheat-list.mjs`; MIT, Copyright 2021 Starz0r and Curve, which the file holds and
which ships in `usr/share/licenses/areweanticheatyet` with the commit and SHA-256 sums in `SOURCE`, named in `NOTICE`; the repository's licence names no other for
the data). Only id, name, state, anti-cheats and the day of the last change are kept. Nothing is looked up on the network, so there is no `amethystora-sends` row;
`check-anticheat-list.yml` looks weekly for a newer commit and fails past 90 days or if the repository leaves the MIT License, and moving the copy is by hand. **It says
what the list says and never that a game will run**: the list's five states (supported, running, planned, broken, denied) each in a sentence that begins "The list says",
with the day the entry changed and the copy's date, and three `answer`s in `--json` (`runs`, `blocked`, `unknown`); the list knows the anti-cheat, not the game. An exact id
or name (case and punctuation set aside) answers; a name that only resembles an entry is "the closest entry in the list", never an answer, and carries no state; `--id`
answers an exact id alone and fails silently otherwise. Every string of the list goes through `amethystora-security-text` (the trimmer also drops control characters);
the search sends the typed name on standard input. `windows-programs.json`'s `game` (an id of the copy, held by `test-will-it-run.sh`) makes
`amethystora-windows-program` say the answer before it offers anything. The search key `game` (on, `ame desktop search game`) is read-only and costs nothing until
`game:` is typed. The Steam Deck's own rating is left out, and Steam's, Heroic's and Lutris's install buttons cannot be reached. Tests: `test-will-it-run.sh`,
`test-trim-anticheat-list.mjs`, suite 63.

**Check this download and the test browser** (developer image; manual `security-downloads.md`; `ame security verify`, `/usr/libexec/amethystora-verify`, Files' script from `system_files/dx`'s `25-files-menu-dev.sh`; `ame security test-browser`, `/usr/libexec/amethystora-test-browser`; `test-sec-verify.sh`, `test-sec-browser.sh`). A verdict says what was checked and what that proves, and never "safe". The invariants of verify: every file beside the download is bounded, read once without following a link and checked from a copy (never written into `~/.gnupg`); the file itself is read through one descriptor; a list with a signed block counts only what is inside it; a sidecar key is said to come from the same folder; a key-signed Sigstore bundle is checked with `--rekor-threshold=0` in a network namespace of its own, and everything that contacts a server (keys.openpgp.org, Sigstore's root keys, GitHub) needs a yes at a terminal first and has the row `verify-download` in `amethystora-sends`. Its exit codes (0 passed, 1 failed, 2 nothing known) are what `amethystora-fetch` and the security lab may rely on. The browser's authority goes only into its throwaway profile under `~/.cache/amethystora/test-browser/` with `certutil`, and N13 treats that folder as expected.

**The security lab** (developer image; manual `security-lab.md`; `ame lab box|room|vm|network|remove` in `just/lab.just`, `/usr/libexec/amethystora-lab`, one group with the signals lab's commands to come; `test-sec-lab.sh`, `tests/vm/suites/78-security-lab.sh` with `security-lab-room.sh`). Rootless podman as the account, never root or a group. The container is Kali Linux's official image pinned by digest in `pkg/templates/kali-linux.json` and `fetch/kali-linux.json` (the two digests must match; it has no signature, so the digest is the only anchor), said as "Kali Linux" in full, with no logo and the line "KALI LINUX ™ is a trademark of OffSec."; its core tools (`lab-core.list`, about 1.2 GB) are installed into an image built on the machine, never into ours, and every added package rebuilds from the pinned base, never from a container's files. Programs' file capabilities are removed in the build (`setcap -r`), or nmap would not start in a container without the network's administration. **The room's invariants**: two containers, each in its own network namespace (in one, a raw socket would pass the rules by): the tools container has `--network=none`, `--cap-drop=all` and no `NET_ADMIN`, and its only link is a veth to a gate whose nftables table is loaded before the cable exists and checked (`policy drop` on input, output and forward) on every `enter`; the dates come first in the forward chain (`meta time`), so an open connection stops at the end; the scope is kept in `~/.local/state/amethystora/lab` (0600), never read back from the room's folder, of which only `work/` is mounted and which the host never reads; a scope refuses loopback, link-local, multicast, the computer's own, ranges wider than /16 or /48, and names resolving to any of those; any failure removes both containers. `~/Engagements/NAME`, `~/Lab/samples` and the lab's state hold `.amethystora-no-backup`, which `amethystora-backup` leaves out (`--exclude-if-present`). No folder is ever excluded from the virus scans. The agent may only list boxes and rooms and read a room's status (`never.rs`).

**Lab devices** (`ame system lab-devices on|off|list`, `/usr/libexec/amethystora-lab-devices`, manual `devices.md#lab-devices`, Control's System page): debug probes (ST-LINK, J-Link, DAPLink, Black Magic, Raspberry Pi Debug Probe, Atmel debuggers, ESP32's USB JTAG), USB serial adapters (FTDI, CP210x, CH340, PL2303, Arduino Uno and Leonardo), logic analysers (Saleae, sigrok's fx2lafw) and security hardware (Flipper Zero by its maker's name, Proxmark3, ChameleonUltra, Bus Pirate 5, each with `ID_MM_DEVICE_IGNORE`; the kit `hardware-lab` has the apps for them) are root's until `on` copies `/usr/share/amethystora/lab-devices/70-amethystora-lab-devices.rules` into `/etc/udev/rules.d` byte for byte, after saying what it gives and asking in a terminal; `off` takes it away. Every rule is `TAG+="uaccess"` by vendor and product in one of three shapes (the USB node, a tty, a hidraw node of a vendor-only probe interface), with a `# source:` comment saying where the ID comes from (usb.ids, or the vendor's documentation where usb.ids has none), never a group, a mode, a class or a program; `build_files/shared/test-lab-devices.sh` (from `20-tests.sh`) holds the file to that, to the order (it sorts before `71-`/`72-` keyboard rules, so a keyboard's nodes are still taken back, and before `73-seat-late.rules`), and to what the system's own hwdb (`70-software-radio.hwdb`, `70-analyzers.hwdb`) does not already give: software-defined radios and the Hantek family need nothing here (only the LimeSDR USB is added). The watcher accepts the file in /etc only if it is `cmp`-equal to the shipped one (`LAB_DEVICES_RULES`); the report says `lab-devices` as information while it is on. It is a loosening: the agent may read `ame system lab-devices list` (the helper's own `list`, `status` and `what` too) and never turn it on or off (`never.rs`); Control's entry reads the helper's `status`. A serial adapter is a modem's too and a probe reads and writes the memory of its board, which the explanation says. A change to the rules adds the old file's SHA-256 to the helper's `EARLIER` and bumps `system-setup.hooks.d/35-lab-devices-rules.sh`, which replaces an earlier image's copy in `/etc` (`refresh`), so that an update is never reported as drift. `tests/vm/suites/78-lab-devices.sh` plugs a QEMU FTDI adapter (`usb_next '{"plug": ["serial"]}'`, `run.mjs`'s new `serial`) and checks the node's ACL before, with and after.

**The freeze guard** (`ame system freeze-guard on|off|status|now|resume`, `apps/freeze-guard`, `amethystora-freeze-guard.service`, a user unit on for every account; manual
`common-problems.md#the-computer-freezes`, Control's System page) pauses (`cgroup.freeze`) the account's program that takes the most memory once `session.slice` spent a
quarter of two seconds waiting for memory (PSI) with under a tenth left, and asks Resume or Force quit. It runs as the account and touches only its own control groups
(`cgroup.rs` `may_pause`): everything else (the system's, another account's, the account's own services and SSH logins) is read, so that no app is paused for it, and
only named. **Never a sandbox setting that needs a user namespace** in its unit: the groups are not the account's in one. What it pauses is on
`$XDG_RUNTIME_DIR/amethystora/freeze-guard` first, and resumed by `ExecStopPost` however it ends. Nothing is paused by itself for 10 s after a pause or a resume: pausing
gives no memory back. Ctrl+Alt+Shift+Esc is systemd-logind's `SecureAttentionKey`, which logind reads itself, so nothing of ours sees a key; it says a held key again and
again. The steps are `policy.rs` `step`: **the first press ends nothing, and at a locked screen no press does**; a force quit is of the paused program that keeps the memory.
Measured in 1.5 GB virtual machines with a stand-in desktop: MGLRU's `min_ttl_ms` was no steady help and once killed an app that was not the cause, so it is left alone.
`kernel.sysrq` is 176, never with 4 or 64: at a locked computer SysRq+R sends the next password to the console behind the desktop, and K, E and I end the lock's guards. What is paused is in `state overview` and `state health`
(the doctor's `paused`), and the agent may resume it but never press the key (`never.rs`). Tests: the crate's own, suite `38-freeze-guard.sh`.

### Drivers

`plans/done/PLAN-driver-compatibility.md`. The rest of Universal Blue's common kmods come from the
`akmods` tarball `03-install-kernel-akmods.sh` already downloads, built for the image's kernel and signed
with Universal Blue's key, which `ame security secure-boot` enrolls; `20-tests.sh` fails on a module under
`extra` (evdi aside) signed with a certificate the image does not ship.
- **NVIDIA.** `-nvidia-open` carries NVIDIA's open driver (Turing and newer, PCI device ID 0x1E00 and up),
  `-nvidia-lts` its closed driver of the 580 branch (`akmods-nvidia-lts`; Maxwell, Pascal and Volta, 0x1340
  to 0x1DFF), the last NVIDIA makes for them, so that flavor has an end date; nothing NVIDIA makes drives older
  cards. Both bounds live in `amethystora-gpu-check` alone (`offer` prints its choice, which the driver
  check and the live ISO's sealed installer ask). `image-info.json`'s `image-flavor` is the flavor that ends
  the image's name. `amethystora-rollback-helper` refuses an NVIDIA image while Secure Boot is on and
  `akmods-amethystora.der` is not enrolled, which would start to a black screen. The `-nvidia-lts` images have
  their ISOs like the others; their GPL user space comes from negativo17's `nvidia-580`, which `source-manifest.sh` knows.
- **Xbox controllers.** xpadneo (Bluetooth) and xone (Microsoft's wireless adapter; wired pads are the
  kernel's `xpad`). `xone-kmod-common` carries Microsoft's adapter firmware, which no licence lets the
  image pass on, under names the driver no longer asks for: the build deletes it and moves its `blacklist
  mt76x2u` (which takes Wi-Fi from MT7612U sticks) to `/usr/share/amethystora/xone`, and
  `source-manifest.sh` never fetches its source package (`NOT_FETCHED`). `ame apps xbox-adapter on`
  downloads Microsoft's four driver packages, checks them and their firmware against
  `/usr/share/amethystora/xone/firmware` (static since 2017, so Renovate does not follow them), installs
  `xone_dongle_<ID>.bin` into `/var/lib/amethystora/firmware` (tmpfiles, root's), copies the blacklist and
  appends `firmware_class.path` with `rpm-ostree kargs`, never in `kargs.d`; sealed images refuse it. The
  kernel reads that folder before the image's firmware, so the watcher's drift check takes no file there but
  the pinned ones and no other firmware path.
- **Left out:** Broadcom's `wl` (its licence makes whoever passes it on indemnify Broadcom, and its
  CVE-2019-9501 and 9502 can never be fixed) and openrazer (its daemon is Terra's). `20-tests.sh` fails on
  either package, or on a blacklist of the kernel's own Broadcom drivers.
- **The driver check** (`amethystora-driver-status`, `amethystora-driver-check.timer` as root) saves
  `/var/lib/amethystora/drivers/status.json` for `ame system drivers`, `ame report` and the doctor, and says each
  finding once (`said` beside it): a PCI device of a kind a person notices with no driver, firmware asked for
  by a device left without one, a refused module, NVIDIA's driver not loaded, a Broadcom Wi-Fi card, the
  adapter without its firmware, a DisplayLink dock (USB vendor `17e9`) whose evdi did not load. That one is also
  started when the dock arrives (`99-amethystora-displaylink.rules`, after the service that tries to load it), its
  state is the finding's id (`displaylink:needs-enrollment`, `enrollment-pending`, `lockdown`,
  `sealed-no-secure-boot`, `service`, `refused`), said again only when the state changes, and it offers enrolling
  only with Secure Boot on, since without it lockdown refuses every key but the kernel's (`test-driver-status.sh`).
  Because the driver check says a refused module, a refusal for its key or by lockdown (v4l2loopback on a new machine
  with Secure Boot on) does not fail `systemd-modules-load`, nor the composefs root Anaconda's fstab asks to remount
  `systemd-remount-fs`: both run through `/usr/libexec/amethystora-early-units` (their `50-amethystora-known-failures.conf`
  drop-ins), which still fails them on anything else and passes their words to their journals, where the driver check
  reads them (`test-early-units.sh`). A new installation starts with every unit started, which the Lab (ISOs) checks.
- **DisplayLinkManager is sandboxed** (`displaylink.service.d/20-amethystora-sandbox.conf`, the maintainer's choice of
  2026-11-17 over a switch): any USB device can claim vendor `17e9`, and the closed manager parses it as root. The
  sandbox was drawn from what the package and the program name and tried without a dock: keep `/tmp` shared (the
  suspend hook's FIFOs), the host's network namespace (libusb's netlink), `/sys` writable (evdi) and real-time
  scheduling, which `20-tests.sh` holds. Its `modprobe` condition runs outside it (`+`). Tried with one real dock, a
  ThinkPad Hybrid USB-C with USB-A Dock (2026-11-27): its screens light with the sandbox on.
- **No copy mode for DisplayLink docks** (the maintainer's choice of 2026-12-02):
  `MUTTER_DEBUG_MULTI_GPU_FORCE_COPY_MODE=primary-gpu-cpu`, shipped from 2026-11-27 to work around Mutter's issue 5100
  (Mutter 51.0 and 51.1 hand evdi 10-bit AR30 frames it refuses), was taken out because it made the processor copy
  every screen on a second graphics card (gnome-shell at ~60% CPU with two screens on a hybrid laptop's NVIDIA). On
  Mutter 51.1 a dock's screens stay dark; Mutter 51.2 carries the fix (9bc8cd84). Do not bring the variable back for
  every machine.
- **FireWire** is a switch of its own (`ame security firewire`), its modules in
  `usr/lib/modprobe.d/61-amethystora-firewire.conf`, apart from the blocked modules.
- **Lockdown** stays as the gaps plan left it (the maintainer's choice of 2026-10-07, over this plan's of
  2026-10-04): the argument on every image but the NVIDIA ones, and `ame security lockdown`.
- Kernel modules' source packages are `kmod-NAME`, built by Universal Blue from the akmod their makers publish
  as `NAME-kmod`: `source-manifest.sh` fetches that one and links the kmod's name to it.

### The browser

The browser is Firefox, Fedora's package, installed by `04-packages.sh` so that a machine has one
before it is online. Mozilla lets Firefox be redistributed only unaltered, so it ships exactly as
Fedora builds it: do not add a `policies.json`, an extension, a preference file or a home page for
it, in the image or from a setup hook (`20-tests.sh` fails on a policy file). That is why the image
has no browser policy and installs no extension. The one thing taken out, by the maintainer's choice
of 2026-10-04, is Fedora's start page: `04-packages.sh` deletes the two lines of Fedora's preferences
that open Firefox on start.fedoraproject.org and pin it on the new tab page, which leaves Firefox's
own home page. Never put amethystora.org or any other page there: Mozilla's distribution policy
names a changed home page among the changes that need its written consent. Brave, the browser before it, is not in the image
and not on the Flatpak lists: its terms license its package for personal use, not for
redistribution. Like every other browser, it is the user's to install from Bazaar.

Browser protection, the extension allowlist and the block on WebUSB, WebSerial, WebHID and Web
Bluetooth, is opt-in for the same reason: a policy the machine's owner turns on is theirs, not the
image's. `ame security browser` runs `/usr/libexec/amethystora-browser-policy`, which
writes `usr/share/amethystora/browser-policy/chromium.json` or `firefox.json`, with the IDs in
`/etc/amethystora/browser-extensions` added, to every place in its `TARGETS` table: Brave, Chrome,
Chromium, Edge and Firefox, as packages and as Flatpaks. To cover another browser, add its line
there. Keep the Firefox forks out: a system policy replaces the one they ship. The policies only
allow extensions and must never install one. The Security report reads the helper's `status`. Site
checking (`ame security browser osprey`, `OSPREY` in `security.conf`) adds Osprey's three IDs to the
allowlists while chosen, after its explanation: it sends every site's address to Osprey Project LLC, so it
is offered only, in no profile, never in the built-in list and never installed, and Osprey's own settings
are left to the user.
**Data collection off** (`ame security browser privacy`, the marker `/etc/amethystora/browser-privacy`, no key in `security.conf`) is a second,
independent part of the same helper (`plans/done/PLAN-browser-telemetry.md`): Firefox's `DisableTelemetry`, `DisableFirefoxStudies`, and no sponsored
shortcuts, stories or suggestions (`firefox-privacy.json`), and each Chromium-family maker's own reporting keys (`chromium-privacy.json`, its own
`11-amethystora-privacy.json` beside protection's file; Firefox's single `policies.json` is the two merged by one write function, which
`build_files/shared/test-browser-policy.sh` runs against a stand-in root). It is off by default and in no profile, it never installs an extension or touches
a home page, and it is the owner's command, never the image's: keep it so.

### The terminal and the prompt

The terminal is kitty (the maintainer's choice of 2026-10-24, over Ptyxis, which the image had used since the
Hyprland era's kitty went): Fedora's package, first in `xdg-terminal-exec`'s three lists (`/etc/xdg/xdg-terminals.list`,
`gnome-xdg-terminals.list`, `usr/share/xdg-terminal-exec/gnome-xdg-terminals.list`: 20-tests.sh holds all three), so
`Super+Return`, `amethystora-in-terminal`, the logo menu and every `Terminal=true` launcher open it; its launcher's
`X-TerminalArg*` keys say how. Ptyxis, the base image's, stays installed and second, for its container menu. There is one
launcher (the maintainer's choice of 2026-10-30): `17-cleanup.sh` gives kitty's the name, translations and icon of a Terminal
and makes Ptyxis's `NoDisplay`, never `Hidden`, which xdg-terminal-exec would drop, and hides `kitty-open.desktop`, which
listed a kitty icon under Open With. Files' Open in Console asks only for `org.gnome.Ptyxis` on the bus, so that name's service starts
`/usr/libexec/amethystora-terminal-here`, which opens the default terminal in the folder and exits, leaving the name to `ptyxis`.
- **Settings are the image's `/etc/xdg/kitty/kitty.conf`**, which kitty reads under the account's own
  `~/.config/kitty/kitty.conf` (a line of the account's wins; checked against kitty 0.47). Keep the title bar
  (`hide_window_decorations no`: the Hyprland era's config hid it and left GNOME windows without a close button), keep
  `update_check_interval 0` and `allow_remote_control no`. Ctrl+Shift+Return, T and N are the kitten
  `/usr/lib/amethystora/kitty/profile_window.py`: kitty's own actions on the window an overlay is over, except that a window
  kitty started on an agent profile (its `launch --env`, never a clone's) gives the next that profile, and a sandboxed program
  in front whose folder is not this side's leaves the new one in the shell's; never read a window's profile from what runs in
  it (`--copy-env` reads `/proc` environ, user vars are set by printing), which a sandboxed agent could forge.
- **Its window buttons are the shell's lights**: kitty draws its own title bar, which no GTK stylesheet reaches and no kitty
  option changes, so Amethystora UI's `windows/lights.js` clips kitty's buttons off its title bar's surface and draws the
  three lights there, as a child of the window's actor, in GNOME's button order. Firefox draws its buttons inside its own
  page and is left as Mozilla ships it (see The browser).
- **Its colours are the theme's**: `themed/kitty-theme.conf.tpl`, rendered into `~/.config/amethystora/current/theme`
  and included by the image's config from there; `apply_kitty` in `amethystora-theme` sends SIGUSR1 to the account's
  own open kitty windows so that they take a new theme at once. `test-theme-render.sh` has kitty and starship load
  every shipped theme's rendering. The Ptyxis palette is still rendered, for the second choice.
- **The prompt is Starship as a powerline**, `themed/starship.toml.tpl`: user@host, the folder and, in a git
  repository, the branch, each on a background of the theme's colours (`surface`, `accent`, `repo` in its palette,
  text in the theme's `background`), the arrows Nerd Fonts' U+E0B0, then the command on a line of its own after `▶`.
  The folder's `repo_root_format` carries the arrow into the branch and the branch's `( )` group ends the line, so
  an arrow never points at nothing; keep both when changing it. Write glyphs as `\uXXXX` escapes: the private-use
  ones do not survive an editor or a tool. `tests/vm/suites/97-terminal.sh` is its check.

### Agentic features

Every image, base and dx, ships `amethystora-agent`, the launcher behind `Super+Ctrl+Shift+A` and
the menu's "Ask an agent"; `ame agent` alone opens it too (the group's `[default]` recipe, so `agent.just` has no
`default-list`), and `ame agent ask|diagnose|list|status|search|read|state` pass to it, the first three on the never list. The agents it offers, Claude Code, Opencode, Codex, Antigravity CLI (`agy`),
Copilot CLI and Cursor CLI (`AGENTS` in the launcher, which `amethystora-agent list` prints for Control), are
deliberately not in the image: they release far more often than it does, so the launcher installs the
chosen one into the user's home with its maker's installer on first launch (or `ame agent install`),
where it updates on the user's terms. Antigravity CLI replaced Gemini CLI, which came from Homebrew: a
Gemini CLI already chosen and installed still opens, and the security readers still know it. Do not add them to `04-packages.sh`; `20-tests.sh` fails if
one appears in `/usr/bin`. The
skill in `system_files/shared/usr/share/amethystora/agents/skills/amethystora/SKILL.md` tells
agents how to change *a user's machine* safely: this repository is where it is written, not a place
it applies to. `amethystora-diagnose/SKILL.md` beside it is the read-only method behind
`amethystora-agent diagnose`. `user-setup.hooks.d/13-agentic.sh` links every skill there into
`~/.claude/skills`, which Claude Code reads, `~/.agents/skills`, which the others read, and
`~/.gemini/antigravity-cli/skills`, Antigravity CLI's own. Opencode reads
both and requires skill names to be unique across them, so the launcher starts it with
`OPENCODE_DISABLE_CLAUDE_CODE_SKILLS=1`. The features are **off by default** (the maintainer's choice of
2026-10-18): `ame agent toggle on` turns them on per user by writing `~/.config/amethystora/agentic`, and
the image ships no account with it. The update that made them so left every account off;
`user-setup.hooks.d/13-agentic-off.sh`, which runs before `13-agentic.sh` unlinks the skills it looks for,
takes away the old `no-agentic` marker and tells an account that had them on, once. Keep the skill
accurate when you change a command, path or recipe that it names. `references/features.md` is its map of the whole desktop: every
page of the manual, with the commands that go with it and which are the person's to run. A new page gets its row there, or the
build fails, and a new feature's command goes into its page's row. `test-agent-skills.sh` holds the map to `pages.json`, and every
`ame` command and helper a skill or a page names to the ones that exist, and its
"(theirs)" marks to what the tools refuse (`amethystora-agent-tools feature-map`, asked in the finished image: the map is not among the apps
layer's files, or each new row would build every app again). What the tools can answer by themselves (`state.rs`'s topics, a tool's description) is
updated with it. The main skill is a short core (under
7 KB, `20-tests.sh`) and `references/<topic>.md` files it names, read only when needed.

**Two levels, and the tools** (`plans/done/PLAN-agentic-os.md`). Level 1, "Agentic features", is the agent, its
skills and Amethystora's own read-only tools; level 2, "Let the agent make changes" (`ame agent tools on`,
the marker `~/.config/amethystora/agent-tools`, which needs level 1), adds the tools that change things.
The tools are one Rust program, `apps/agent-tools` (`/usr/libexec/amethystora-agent-tools`, no GTK): an MCP
server over stdio written by hand, which the agent starts and which lives only while it does, and the same
answers as a command (`amethystora-agent search|read|state|history`). Level 1 is `search` and `read` (the
index), `state` (thirteen topics, each a projection of the helper that already answers it, never state worked
out on its own), `logs` (every value given to journalctl as its own option) and `history`, pre-allowed in
the agents. Level 2 is `change` (a Control entry, through `apps/control-core`, the GTK-free crate Control
uses too), `software` (Flatpak, Homebrew, amepkg; never layering), `run` (a command handed to the user, in a
terminal or as root) and `undo`, each asked for every time; every change is recorded in
`~/.local/state/amethystora/agent-tools/actions.jsonl` with its way back. Text written by others reaches the
agent cleaned and marked as data. Off costs nothing: no daemon, timer or service.
- **The launcher gives each agent the tools at launch** and writes nothing into its settings: Claude Code
  `--mcp-config` and `--allowedTools`, Copilot CLI `--additional-mcp-config` and `--allow-tool`, Codex `-c
  mcp_servers.amethystora...` with each read tool's `approval_mode`, Opencode `OPENCODE_CONFIG_CONTENT`. Cursor
  CLI and Antigravity CLI take no such option, so while the features are on their settings hold exactly
  one entry (`~/.cursor/mcp.json`, `~/.gemini/config/mcp_config.json`, and the read tools' allow rules),
  which the security reader accepts and nothing more under that name. `amethystora-agent argv AGENT` prints
  a launch, and `20-tests.sh` holds every option to `agent-cli-flags`. Check a new option with the installed
  agent's `--help` first, as these were on 2026-10-19.
- **The never list** (`apps/agent-tools/src/never.rs`) is refused by the tools and again by the root helper:
  the duress feature, a security command that loosens protection or sends something away (only reads and
  turning protection on pass), deleting from a backup or a snapshot, erasing disks (pools, and since the documentation review of
  audit 2026-12-23 `erases_a_disk`: mkfs, wipefs, the partition tools unless they only list, `dd` onto a device, lvm, mdadm, nvme
  format, `bootc install`, with `ame system powerwash` and `reset-settings`; by each program's documentation, not whole), the AUR, sudoers, polkit,
  PAM, the agent's own lock and root mode, the update boot guard and the lost-computer line, the Notes data, the Vault, and shells or wrappers that would run commands out
  of sight (a shell or an interpreter given its commands as text is refused wherever in the line it stands, audit 2026-12-23:
  each of its own options is judged up to the first word that is none (its script, whose own options are the script's), a shell's
  by `-c` alone, a later word counting as a program by its bare name or in a `bin` folder, and never behind a program that only
  looks for the names it is given (`READERS`: `find`, `grep`, `journalctl`...);
  no list of wrappers is whole, and as root only an allow-list would be, which is the maintainer's D1 to decide). It judges `ame`'s old names (`00-entry.just`'s aliases, read from the image) as the recipes they run, a path in
  any spelling (relative from `/`, `//`, `/./`, `..`, after an `=`), and options of just it does not know as refused. The root
  helper also runs only programs under `/usr`, by the name they resolve to, judges each path word by where its links lead,
  and refuses programs that run a command in a container or on another machine. A list of words cannot see a link the
  account swaps after the check, nor what a file the agent wrote does: for root, the person's yes is the lock, and the list
  a rail. Root through an approval already given (`session`, `minutes`) is refused when the agent hands the tool server a pipe
  for its requests (Codex does), which any program of the account can open through `/proc/PID/fd/0` and write to; a socket
  cannot be opened so (`act::root_refusal`). `each` and `terminal` show the person every command and stay open to it. The tools that change things refuse while the agent runs with its own checks off (a flag from
  `agent-cli-flags` on the agent above the server, or a setting the security reader reports: besides a mode that never
  asks, an allow rule on one of the tools that change things in Claude Code's, Codex's, Opencode's, Copilot CLI's,
  Cursor CLI's or Antigravity CLI's own settings, which the reader says as Defense Impairment). They, and the root helper,
  also refuse a tool server that no agent started through the launcher stands above (`checks::launched_by_launcher`: an
  agent found above it by its name, and `AMETHYSTORA_AGENT_LAUNCHED=1` in the tool server's own environment, which the
  `env` of the MCP server entry `amethystora-agent` gives each agent carries: Claude's, Copilot's, Cursor's and
  Antigravity's entry, Opencode's `environment`, Codex's `mcp_servers.amethystora.env`; the agent's own environment is
  not read, which a non-dumpable agent keeps closed; the root helper reads the server's `/proc/PID/environ`): a program
  that starts `amethystora-agent-tools mcp` itself is refused. That is not a lock, since a program of the account can set
  a variable and take an agent's name; the person's own answer and polkit's password are. The refusal says apart "no
  agent above", "environment unreadable" and "not started through amethystora-agent". An Opencode configuration of the
  user's own (`OPENCODE_CONFIG_CONTENT` set) has no such entry, so gets level 1 only. The shell's `Agent.Ask` takes the
  `server` in `ask.json` only for a process that is this account's tool server (`/proc/PID/exe`, `mcp` its only word).
- **`/etc/amethystora/agent.conf`** is the administrator's: `ALLOW=act|know|off` (the most any account may
  turn on), `ALLOW_FOR=account:level` (one account's own), `ROOT=session|minutes|each|terminal`. Its one
  reader and writer is the tools program (`policy`, and `conf` as root, behind `ame agent lock` and `ame
  agent root`); a value it cannot read counts as the strictest. The watcher's drift check accepts it.
- **Root commands** run through `/usr/libexec/amethystora-agent-root`, which pkexec starts from the tool
  server with a socket pair on its stdin and stdout (a pipe could be opened by another process of the
  account through `/proc/PID/fd`), one polkit action per mode in `org.amethystora.agent.policy` (picked by
  `exec.argv1`), no rule letting anyone through. It reads agent.conf itself, runs only for the tool server of
  an account allowed to act, `env -i`, ten minutes at most, and says every command in a notification and the
  journal (`amethystora-agent-root`); a command its journal line would not hold whole (1200 characters as it is shown) or
  not show as it is (a line break, a tab, a control character or one that takes no room in a word) is refused, and the notification says how much
  more of a long one the journal has (audit 2026-12-23). In `session` it serves until the agent ends, the screen locks, an hour
  passes or agent.conf changes, the lock and the hour looked at again before each request, which is then refused and not run; the
  other modes look at the lock before their one request too, and a lock that `loginctl` does not say counts as locked. `amethystora-in-terminal --agent --report` is the hand-off to a terminal.
- **Control's AI agent page** shows the root mode and the lock, each an `ame agent` command in a terminal:
  the maintainer's exception of 2026-10-18 to Security keeping every security setting, since they govern
  the agent, not a security feature.

**Several accounts of one agent, and an agent held to its project** (`plans/done/PLAN-agent-accounts.md`, `plans/done/PLAN-agent-sandbox.md`;
`ame agent profile`, `ame agent sandbox`, `ame agent hook`; manual `agent-profiles.md`, `agent-sandbox.md`). Where each agent keeps
its folders, login, settings, program and a project's settings is one table, `/usr/share/amethystora/agent-paths` (its header says
each kind of line: `ro`, `copy`, `layer` (a place of its folder it must write that a later plain session runs or reads, such as
Claude Code's memory and shell snapshots), `keep` (the real place again inside a layer: this project's transcripts), `empty` (an
empty folder of the launch's own: `.claude/ide`, `.claude/sessions`), `{project}` in a path for Claude Code's name of the project's
folder, `hidden` with `*` within a name), which the launcher, `apps/agent-tools` (`agents.rs`, `sandbox.rs`, `agentcli.rs`,
`gitguard.rs`), the watcher's credential rules and `20-tests.sh` read; the logins and keys are one list,
`/usr/share/amethystora/credential-files`, which the watcher watches and a sandbox hides with the table's `hidden` lines. A new
secret file gets a `hidden` line, a `credential-files` pattern and a place in the Vault's `USUAL` lists (`apps/vault-service/src/protect.rs`,
`apps/vault/src/page/protect.rs`). A new agent, or a new place an agent writes, gets its lines there, checked on the installed agent first.
An agent's folder is writable whole but for those lines, so each place in it where the agent keeps programs that its next plain start
runs needs a `layer` or `program` line (audit 2026-12-23, A-4: Antigravity CLI's seen on a machine; Opencode's, Copilot CLI's and
Claude Code's older installer's from memory, marked unverified; a `program` line holds nothing while its place is not there, so a
place the agent makes itself, as Copilot CLI's `pkg`, is a `layer`); turning the folder around, read-only but for the places named as
written, is not decided (maintainer). A `write=` or `show=` permission is the real path that was allowed: one that has become a
link since is refused where the rule is read (`Permission::stored`), with the two commands that allow the path as it is now.
- **A profile belongs to a launch, never to a file**: worked out when the launch starts (`--profile`, the terminal's pin, the folder's
  in `~/.config/amethystora/agent-profiles.json`, else `default`, the home's) and kept in its environment (`CLAUDE_CONFIG_DIR`,
  `CODEX_HOME`, seen on Claude Code 2.1.311 and Codex 0.169.0) or its own mount namespace (bubblewrap, the profile's folders over
  the home's: Opencode, Cursor CLI, Antigravity CLI, where nothing setuid runs). Copilot CLI has none. Keep it so: a feature that
  wants "the active profile" takes it from a process. **Profiles fail closed** (maintainer, 2026-11-26): on any profile but `default`
  the agent's own key variables (its `env` lines: `ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN`, `CLAUDE_CODE_OAUTH_TOKEN`,
  `OPENAI_API_KEY`, `CODEX_API_KEY`) are taken from the launch and a line at its start names them (`agents::withheld_words`), since a
  key wins over the profile's login; a key is used on `default` only, and there is no key of a profile's own. A folder, or the pill's
  `ask`, mapped to a profile no longer there, and a map that cannot be read, start nothing, never `default`. The hook (`hook.sh`,
  `amethystora-agent-hook.fish`) sends every agent typed in it through `agent-run`, which works the profile and the sandbox out
  again at each start, so a rule given to the folder holds for the next command and `SANDBOX=always` covers typed commands too; it
  refreshes at every prompt (zsh `precmd`), and what `profile env` cannot work out is said once and shows `agent ?`. A terminal from
  `ame agent profile terminal` starts without the agents' key variables (all of them: systemd-run gives the user manager's
  environment), and kitty is started on the profile by its env option (`-o env=`), so every window it opens is too, never by
  its environment, which xdg-open and a single-instance terminal (Ptyxis) would pass on to plain programs (it starts kitty
  directly, so an account's own kitty.desktop `Exec=` options are not used there). Its shell switches in place with `agent-profile NAME`, which `hook.sh` and the fish hook define in a shell started pinned
  even with the hook off (only that function: no wrappers, no prompt refresh, and `off` refused); it evaluates `profile env
  --keys`, which also unsets the agents' key variables on any profile but `default`. kitty's keys still take the profile kitty
  started the window on. `never.rs` refuses `agent-profile NAME` to an agent. The launcher starts an agent where it was opened in a terminal (a diagnosis,
  a triage and a selection's question still from the home). **A protected login in several terminals** is `ame vault run --shared`
  (`run_shared` in `apps/vault-service/src/tools.rs`, the launcher's only; plain `run` is untouched and still serves one command): the process the
  person started asks and fetches, its child the keeper holds the lock, the place and a door (a socket of the runtime folder that hands a
  later command of the same account the keeper's user, mount and process namespaces), the namespace's first process stays until no
  session holds `ID.sessions`, a later command is asked for as every use is before it enters, and what all of them left is read and
  sealed once. The keeper outlives its terminal: where sealing would ask there, it says so in a notification and waits. Suite 74 holds it.
- **The sandbox is one recipe**, `sandbox::recipe`, printed by `ame agent sandbox show` and run by `agent-run` exactly so: bubblewrap
  from the whole machine read-only, the project (a worktree's repository too) and the agent's folder writable, the
  credentials, the other agents' and profiles' folders and `/var/home/.snapshots` hidden, the repository's hooks and settings, the
  agents' settings in the project and their own read-only, a private copy of each file the table's `copy` lines name, `/run`
  and `/tmp` its own, a PID namespace, and the seccomp filter `gen.c --agent` writes (`agent-sandbox.bpf`). It fails closed.
  **The build caches are never writable**: each is read-only under a throwaway layer on disk in the launch's folder (`--overlay-src C --overlay UPPER WORK C`, removed with it; never `--tmp-overlay`, which would put a build's downloads in memory),
  since a package or build script changed there runs at the next plain build with no diff; a launch that cannot make the layer is
  refused, never given the cache (maintainer, 2026-11-26). In the agent's folder, every script its settings run (status line, hooks,
  MCP servers, key helpers) and every file its instructions import (`@file`) is read-only with the `ro` lines; `layer` places are
  throwaway layers, `keep` places real, `empty` places empty; a link on a path that must be read-only refuses the launch
  (maintainer: keep refusing), and so does a link in the project or its repository's folder at, or on the way to, any path the
  recipe mounts there (`link_on`, audit 2026-12-23: bubblewrap mounts where a link on the way leads, over what is hidden), a
  repository's `worktrees` and `modules` among them, which are never read through a link. That look and the mount are two
  moments: a second sandbox running in the same project, or on the same agent's folder, can put a link there in between, so
  the mounts are looked at again from inside before the command starts (`planned` notes, with no link followed, what each
  source under a place the agent can write is, `run` passes that list on descriptor 8 and `amethystora-agent-tools mounted 8 --`,
  the first thing inside, holds each mount to it by `/proc/self/mountinfo` or starts nothing; `sandbox show` prints the recipe
  without it; third review: 0 of 300 raced launches wrote outside, 101 of 300 before). Left, and said in the manual: a layer is
  known by its names, a place mounted twice by the mount on top, and a file held read-only that something outside replaces by
  a rename is no longer held. **What a launch made empty to hold a place is taken back only when no other launch is alive**
  (`begin`, `prepare`, `take_back`, `sweep`: removing a folder drops every mount on it in every other sandbox): a launch holds a
  flock on its mark under `$XDG_RUNTIME_DIR/amethystora/agent-sandbox`, which no sandbox sees and which goes by itself when the
  launcher dies, a lock beside it is held only while one looks and makes or takes back, and a launch that ends while another
  lives leaves its list as `left-NAME` for the last one. Nothing in it asks what the launch runs under. In `.git`, `commondir`, `gitdir`, `config.worktree` and `info/attributes` are read-only too, and each
  worktree's and submodule's repository is bound in place; what a mount cannot stop (a new `.git` in a subfolder, a new `commondir`,
  a repository in `.git/modules`) is `gitguard.rs`'s: it marks git's settings, hooks and pointers before the launch (12 folders deep,
  bounded, never running git or following a link) and names every new or changed one when it ends, and removes nothing (maintainer:
  warn on all, never delete). **A repository folder outside the project is taken only on the far side's word, and only where that
  word gives nothing away** (`project_of`, `shared_of`, audit 2026-12-23 and its second review): the project's `.git` file and
  `commondir` are the agent's to write, so a `.git` folder shares nothing with another, a `.git` file that names a repository inside
  the project (the `.bare` layout) adds nothing writable, a worktree's folder is `REPOSITORY/worktrees/NAME` whose own `gitdir`
  names this project's `.git` and whose `REPOSITORY` is a repository itself (`HEAD`, `objects`, `refs`), and a submodule's names
  this project in its own `core.worktree` (in `config`, or in `config.worktree` where `config` turns `extensions.worktreeConfig`
  on). That word lies in the folder it speaks for, so an agent sandboxed earlier in a project that is or holds the folder could
  have written it, and it proves no more than that. The folder is therefore refused when it has a `.git` of its own (a project's
  top), when it holds this project by `core.worktree`, when it holds it as a worktree unless its `config` says `bare = true` and
  nothing is in it but what git makes, its worktrees and the table's project names (`stranger_in`, in `recipe`), and when it lies
  in another repository's work tree whose `.git` names neither it nor a folder that holds it; and where it is taken and is no `.git`'s (`Project::beside`: a bare repository, one kept apart) the project's settings
  lines are held in it too and gitguard walks it. A `.git` file that was there below such a folder is only said when it changed,
  not held. Git writes no such word for `--separate-git-dir`, so that layout is refused until the person runs once the
  `git --git-dir=GIT config core.worktree TOP` the refusal gives (only there: not for a bare repository or a worktree's folder,
  which the command would break). A repository folder that is in, or holds, an agent's own folder, the profiles or a hidden place is refused in
  every mode and on every profile; anything else refuses the launch,
  and `in_project` still counts it as a project so that `SANDBOX=always` never falls back to no sandbox. The environment loses every variable whose name says secret (`sandbox.rs`'s rules, with
  `MYSQL_PWD`, `DATABASE_URL`, `BW_SESSION`, `OP_SESSION_*`...) and every value with a password in an address (`secret_value`:
  `scheme://user:pass@`), but a `*_PROXY`'s and the agent's own key.
  Amethystora's tools start inside read-only (`AMETHYSTORA_READ_ONLY=1`); a sandbox's runner writes its session's file. The
  network is the machine's (the default, kept at the maintainer's word on 2026-11-26) unless the folder holds it to a list (`ame agent sandbox network FOLDER list`): then the sandbox has a
  network namespace with loopback alone, and the one way out is the plugins' proxy (`apps/net-proxy`, the crate both use) on a socket
  the runner holds, behind `amethystora-agent-tools net-shim` inside: HTTPS by name to `/usr/share/amethystora/agent-network-hosts`
  (each agent's maker, the registries, the code hosts) and the folder's `network=HOST`, nothing else, no count of bytes. Known and said
  in the manual: unix sockets in the home stay reachable, and `localhost` and X11's abstract socket while the network is the machine's. `SANDBOX=always` in `agent.conf` is the
  administrator's; the watcher says an agent run in a project outside a sandbox then, and records quietly one run with its checks
  off inside one. `build_files/shared/test-agent-sandbox.sh`, `test-agent-gitguard.sh` (the recipe's git mounts, and gitguard's
  warnings where the build has namespaces), `test-agent-profiles-hook.sh` (the dropped keys, a gone profile, the hook through
  `agent-run`) and `tests/vm/suites/77-agent-sandbox.sh` hold all of it.
- **The third mode is a container** (`use FOLDER container`, `apps/agent-tools/src/container.rs`, manual `agent-container.md`): rootless podman, from nothing, where the
  other two start from the machine. `sandbox.rs` still plans the launch, finds the project, and holds its hooks and settings (`hold_project`, one
  code for every mode, and `gitguard.rs` after it); `container::boxed` turns that into podman's options, printed by `sandbox show`, which never
  runs podman (the image's build runs it, and must leave no podman state). Keep these: no option taken from the account's `containers.conf`; `--log-driver=none`
  (the default driver would write the agent's screen to the journal); no secret in `--env`, not even by name, since podman writes the values to its
  database and the container's `config.json`: the Vault's secrets and the agent's own keys are files in the runtime folder that the first command reads
  (`with_secrets`); a place to
  mount on in the volume made by the runner without following a link (`make_point`), since podman makes it as root's and an agent can leave a
  link there; no `:z`, `:Z` or `label=disable`, which relabel a project or turn SELinux off for it. Its SELinux type is the image's own module
  (`amethystora-agent-box.cil`, installed and checked in `08-hardening.sh`), asked about before anything starts (`check_labels`). A list network is
  `--network none` with a forwarder of ours started in it through `nsenter` between `podman init` and `podman start`, so an image needs nothing
  of ours. The internet without the home network (`network FOLDER internet`) is nft rules put there the same way, by `podman unshare nsenter` (a plain
  `nsenter --user` may not write them), and `--ipv4-only`; no rules, no start. In that same moment the container's mounts are compared from outside
  with what was planned (`look_again`: no link on the way, the same folder, read-only where it must be), since podman opens the paths itself after
  this program looked. No volume without a name: podman's `--rm` leaves those behind, so a throwaway home has the container's name and the watcher
  removes it, and `--image-volume=ignore` keeps an image's own in the container. Killing `podman run` leaves the container up, so a watcher process (`container-watch`) holds a pipe and removes it. Each volume has a login of its
  own, unless the person gives the folder a profile (`profile FOLDER NAME`, `container_profile.rs`): then `sandbox::recipe` works out what of the profile is
  read-only or a copy, and its options are read back as mounts, an unknown option stopping the launch. What an agent keeps of every project is the table's `own`
  lines, its memory of this one the `memory` lines, shared only on the person's word; a new agent needs both kinds looked at (whether it renames its login into
  place decides which of the two ways it gets). A login the Vault protects is refused in the launcher (`given_login`). The default image is built on the person's computer from `/usr/share/amethystora/agent-box/Containerfile`, its tag
  that file's hash. The agent is told all this by the MCP `state` topic `agent-sandbox` and `references/sandbox.md` of its skill, which is mounted in every container.
  **Secrets** (`secret=[VARIABLE=]NAME`, `secrets.rs`) are for every mode: taken by the Vault's own command at each start, never kept in a rule, a log or
  `sandbox show`, and never given to `sandbox run`. `test-agent-sandbox.sh` holds the options, `tests/vm/suites/77-agent-container.sh` runs it under SELinux.
  **Closer than a list** (`guard.rs`, `opened.rs`, `caller.rs`): the runner's proxy is given a guard (`Proxy::guarded`), which is asked for every
  connection and told of every refusal. `network=HOST,read` and `token=[VARIABLE=]NAME[@HOST]` have the proxy open that site: it answers with a
  certificate of the launch's own authority, whose key never leaves the runner, and the container alone trusts it (`/run/amethystora-trust.pem`, by the
  variables in `TRUST_VARIABLES`). The person's machine is never told to trust it. Keep these in `opened.rs`: one reading of a request and no other (a head
  that could be read in two ways is refused, never put right); the real site's certificate checked by the system's authorities; a token put only in a
  header that signs in (`SIGNS_IN`, whole names, never a pattern), where the placeholder is the whole value, and only for the exact hosts the person named; `Accept-Encoding: identity` with it, so that
  an answer that sends it back is seen and cut; no upgrade to another protocol. A rule by program believes `caller.rs`, which looks from outside the container, and
  only at a program the agent's account could not have written: that is why the other two modes, whose forwarder is inside, name no program and start
  nothing with such a rule (`guard::needs`). The folder's rule is read again while the agent runs, so an allowance holds at once; a rule that cannot be read
  changes nothing. The question is `notify-send --wait`, at most 3 open and 12 a launch, with names cut to plain characters, since the agent chooses them.
  The same suite runs it against sites of the lab's own; `opened_tests.rs` holds the reading of requests: a new header or method goes there first.

**The closed run** (`/usr/libexec/amethystora-closed-run`, developer image; manual `untrusted-code.md`): a program nobody trusts, held.
It is the agent sandbox's Closed recipe (`apps/agent-tools/src/closed_run.rs`, a child module of `sandbox.rs`) with `--net
none|list|open|slow:PROFILE` (none unless said; open and slow are a namespace of `pasta`'s, never the machine's, so no abstract socket
and no resolver socket), `--pcap`, `--trace` (strace from outside the sandbox), `--then-offline`, `--held` (package caches of its own,
one set per project), `--empty` (a throwaway folder and nothing of the account: what reads or runs a stranger's file uses it) and
`--keys`. In pasta's namespace an nftables chain refuses every address the computer has, broadcast and multicast; the launcher feeds it
addresses got during the run over a fifo whose end also kills the run, so a killed launcher leaves nothing (pasta changes user, so a
parent-death signal does not reach through it). A network held to a list, the agent sandbox's included, has no resolver socket.
Its command starts behind `mounted`, as an agent's does. A trace says where each phase's setup begins by a line the run writes itself (`trace::PHASE`), and
the command is what `closed exec` becomes: never tell the setup by what a traced program starts. `~/Captures` and the watch-run records are hidden from every sandbox. Outputs are never where the command can write and never through a
link. Built on it: `ame dev run-closed`, `try`, `slow`, `install-guard`, `https`, `ame security capture`, `watch-run`, `inspect`,
`inspect-script`, `dissect`; `slow`, `https` and `capture` hold the home closed unless `--open-home`. Their shared code
(`/usr/lib/amethystora/dev/closedrun.py`) ends a helper on a closed terminal as on any other end, and their folders in `/var/tmp` and the
runtime folder are named `amethystora-NAME-PID-…` so the next run removes a killed one's. Nothing of it runs while no command does. A
`.git` that names a folder git did not make for this project stops a sandbox or a closed run (it would bring that folder in). `build_files/shared/test-closed-run.sh` tries to get out, `test-closed-helpers.sh` holds each command to what it hands
over, `tests/vm/suites/77-closed-run.sh` runs it under SELinux.

**The knowledge and the index.** `system_files/shared/usr/share/amethystora/agents/knowledge` is written for
agents: `architecture.md`, `by-design.md` (each default the image hardens, its symptom, how to confirm it and
its switch), `desktop.md`, `agent.md`, `playbooks/<symptom>.md` (Symptom, Look, Causes on Amethystora, Fix,
Verify, Undo; `amethystora-doctor` findings name them) and `aliases.tsv`. **Keep it accurate** like the manual
and the skill: `20-tests.sh` fails on a `/usr` path, unit or `ame` command it names that the image lacks, and
nothing in it may name the duress feature. `build_files/shared/build-agent-index.sh` writes the index when
the image is built: the manual, the skills, the knowledge and a reference generated from the image itself
(every `ame` command from just's dump, helper header, unit, security switch and Control entry), cut into
passages of about 300 tokens whose ids are the manual's links, ranked by BM25F and by meaning with
potion-base-8M (Model2Vec, MIT), whose tokenizer and safetensors reader are in the crate and are held to the
model's own output (`tests/model-reference.jsonl`). `apps/agent-tools/tests/golden.tsv` is asked of the
image's index by `20-tests.sh` (cargo's golden test skips in the apps layer, which has no manual, and asks them of the
source tree's own index when run in a checkout), at recall@3 of at least 0.9: add a question
when you add a page an agent should find. **A new command, switch or unit is documented in the same change**: in the
manual; in the agent's skills (`references/security.md`, `references/developer.md`) or knowledge (a playbook when people
will ask what it makes them ask; `commands.md` for the desktop's own); in the `state` tool where it has a state (a
projection of its helper, problems first, no network name, host, address or secret); in `never.rs` (what only reads
allowed, the rest refused by name and by the helper's path, which `recipe_helpers.rs` derives from the just
files); and in `golden.tsv`. `build_files/shared/check-documented.py` (from `20-tests.sh`) fails on a recipe no manual
page or no skill or knowledge page names, a security key and a `state` topic the agent's pages do not name.
`/usr/libexec/amethystora-doctor` (`ame system doctor`, `state
health`) is the read-only health check outside security, about ten seconds, no password.

Updates, Security and Logs offer **Ask the agent** where something failed, while the features are on
(`amethystora-agent status`): each runs `amethystora-agent diagnose` with what the program picked
itself, never words shown in its window. Updates passes the failed updater unit (one of its two), Security the
check's id looked up in the report it read (and passes that check's title and sentence), Logs a crash's
process number or the `.service` an entry came from, both checked for their shape.

**On the desktop** (`modules/agent.js`, `modules/quit.js`, `plans/beyond/spec-r4-agent.md`), only while the features are on:
`Super+Shift+A` hands the primary selection (read through Mutter, 16 KiB at most) to `amethystora-agent ask --quoted
[--question Q] -- TEXT`, which keeps 4000 characters and bars every line as data (NEL, U+2028 and U+2029 count as line
ends; `build_files/shared/test-agent-text.sh`). While level 2 is on, the live pill's `agent` activity lists what the tools
record (`actions.jsonl`, and the running tool servers each named in `$XDG_RUNTIME_DIR/amethystora/agent-sessions/PID`, which
`amethystora-agent-tools mcp` writes and takes away at its end and on SIGTERM, SIGHUP or SIGINT), each change with Undo
(`amethystora-agent undo ID`, the tools' own undo, which refuses a record whose way back is not the inverse of what it says
it did) and Stop (`amethystora-agent stop`: SIGTERM to the account's tool servers, not a hard stop). Force quit
(`Super+Ctrl+Shift+Escape`) ends an app only with Mutter's `window.kill()`, as GNOME does; GNOME's not-responding question
gains Ask the agent why (`diagnose --frozen PID`). The image's failure notices offer Ask the agent only to an account whose
features are on: `amethystora-notify-users --agent-unit UNIT` (the scan alert) raises the notice in that account's session
through `amethystora-agent-notice`, so that the root unit never waits; `--agent KEY=LABEL` (the driver check). Control's AI
agent page has both desktop switches (`ame agent selection`, `ame agent pill`). The never list refuses any spelling of the
agent's desktop keys, `ame agent pill [off]`, `ame desktop pill [off]` and `gnome-extensions` on Amethystora UI. Before it
matches, `never.rs` reads an `ame`, `ujust` or `just` command as the recipe's words: options and their values left out,
every `--` passed over, `a::b` as two words, an option that runs something other than a recipe (`--command`, `--set`,
`--evaluate`...) refused, and a group's own justfile named with `-f` or `--justfile` (`just -f .../agent.just pill off`)
matched both as given and with the group in front.

**The agent in the pill** (round 7, `plans/ui-ideas/r7/spec-agent.md`, `modules/agent/{ask,askmodel,doingmodel,routines,routinesmodel}.js`; keys of the
agent's schema, none in the setup file but `ask-here`). **What it reads** (`doing`, on): the tool server writes the fixed name of the read tool it runs (and
`state`'s topic from its list) into its own session file in `$XDG_RUNTIME_DIR/amethystora/agent-sessions/PID` (`history.rs` `working`/`worked`), never an
argument, and the pill says it with a tick. **Ask right there** (`ask-here`, `Super+/`: `Super+Shift+Space` is GNOME's next layout): `amethystora-agent
ask-here` takes `{question, quoted?, picture?}` on standard input (never a command line) and runs the agent without a terminal and without any tool but the five
that read: `HEADLESS` in the launcher names the agents whose options were read from their own `--help` (Claude Code, 2026-11-06; the others open in a terminal),
`AMETHYSTORA_READ_ONLY=1` makes the tool server drop the tools that change things (it can only lower the level), and its answer is shown as text, kept ten minutes,
never written. **Yes or no** (`ask-questions`, on): a hand-off (a `run`, a terminal `change`) is put to the person over the session bus,
`org.amethystora.Agent.Ask(id)` on GNOME Shell, which answers with their click; the question is `ask.json` in the hand-off's own folder, written by the tools, and
**no file stands for a yes**, so nothing an agent can write answers for the person. Allow ignores a press for 700 ms from when its button came to
its place (`placed`, `askmodel.js`), so answering one question never allows the next; ask before connect does the same (`reduce`). After an Allow the terminal opens with `--approved`; with no live pill, a command too long
to read in a card, or the key off, the terminal asks as it always did. A password for root is sudo's, and the root helper's modes are not touched. **Ask about this**
(`ask-about`, offered, off, and never in the setup file): a picture or text file dropped on the pill's Ask target or a copied picture with `Super+Shift+A`, shown with where it
goes before it goes, copied into `$XDG_RUNTIME_DIR/amethystora/ask` (0700) only on Send and taken away after, refused while the screen is shared. **Routines**
(`routines`, `apps/agent-tools/src/routines.rs`, `ame agent routines`): one JSON file with one trigger and up to eight actions, each an app's launcher id or `ame` words, never a
shell line, root, `ame security|vault|agent|plugin`, anything `never.rs` refuses or a literal secret; sealed under the Vault's `background` key (record `routines`, the one purpose served
with the vault closed) in `~/.local/share/amethystora/routines/routines.avs`; the agent writes and `check`s, only the person `add`s (in a terminal, no `--yes`), `resume`s,
`run`s and removes (`never.rs`). `ame` words are resolved with `ame --show` (a one-word alias stands for its recipe) before the refusals, at `check` and at every `fire`; an `open` action runs
with its output nowhere and never waits for the app. With no sealed file there is no folder, no watch and no call to any vault: the routines start only while the agentic features are on, look for
the file, and are told by `add`/`pause`/`resume`/`remove` over `org.amethystora.Agent.RoutinesChanged`; the shell connects only the sources the routines name. They run only while the Vault is open unless its
background key is on (a lock closes it: the routines are looked for again while its window is open; a run that meets it closed is missed and said once). A lock stops the extension, so nothing runs while
the screen is locked but a routine for the lock itself, which must say `while_locked`; the unlock event is fired once the routines are read. The hand-off's `Ask` carries the SHA-256 of `ask.json` and is accepted only
from a child of the tool server named in it; a question nobody answered (lock, features off, the hour) is `org.amethystora.Agent.Unanswered`, recorded `not run`, never a no.

### The Amethystora apps

The Manual, Security, Updates, Notes, Logs, Backups, Control and Help are one program, written in Rust with
GTK 4 and libadwaita: the Cargo workspace in `apps/` of Amethystora-Apps, one crate for each app beside `common` (the
crate `amethystora-ui`, which they share) and `launcher`, which picks the app by the name it was started
as. That repository builds it on Universal Blue's base with Fedora's Rust
(its `build_files/build-apps.sh`), publishes it once every crate's tests pass, and `13-apps.sh` hard-links it to
each app's own path, `/usr/lib/amethystora-<app>/amethystora-<app>`, which the `/usr/bin` launchers
start. They were Electron windows of some 300 MB each until October 2026, and look as those did: keep
the look when you change one.

- `common` holds what the windows share: the frame (sidebar and window controls), the palette, which
  follows `~/.config/amethystora/current` as the theme changes, the wordmark (drawn live in Quicksand,
  from `apps/common/assets/gem.svg` and `gem-stem.svg`, which `branding/generate.mjs` writes), the
  icons, Markdown (`markdown.rs`, raw HTML shown as text), translations and running programs
  (`process.rs`), always as an argument vector, never through a shell. Each app's stylesheet is beside
  its code; the desktop's own `gtk.css` is kept out of the windows.
- A label with links in its markup goes through `ui::link_accessibles` (`Rich` and `ui::markup` call it). If it does not, GTK 4.22
  registers the label twice with the accessibility bus, and the app aborts under a screen reader after a page change.
- The same program is the Phone (`apps/phone`, see The phone link) and the Shelf (`apps/shelf`, `/usr/bin/amethystora-shelf`,
  see Amethystora UI's `shelf`), which `13-apps.sh` installs like the rest. An app may read what its launch hands it on
  standard input (`App::command_line`), which the shelf's first drop uses: a drop never travels on a command line.
- A window's app id is `org.amethystora.<App>`, which its launcher's `StartupWMClass` names, so that GNOME
  finds the launcher's name and icon for it.
- **A window shows the machine as it is now** (the maintainer's rule of 2026-11-09): Security, Control, Backups and Updates
  follow the files and units their helpers read through `common/src/live.rs` (folder and file monitors, systemd's
  `UnitFilesChanged` and `Reloading` on both buses, a burst let settle 300 ms) and read again at once, quietly, whatever
  made the change; a read asked for during one runs once more after it, never dropped. A new helper's state file goes in
  that app's list. `20-tests.sh` holds the four to it.
- **...and keeps its place while it does** (the maintainer's rule of 2026-12-01): a page read again, on a timer, back at
  the front or after a setting changed, never scrolls back to the top, closes a menu or loses the keyboard's focus or what
  is typed. `common/src/keep.rs` does it: `keep::Drawn` skips drawing what was read again the same, `keep::keep` and
  `Kept::restore` hold the scroll through the new page's layout (set back at once, GTK clamps it to the shorter page it
  first lays out) and give the focus back to the widget at the same place, `keep::when_closed` waits for an open menu, and
  a list that fills in a few rows a frame draws at once the rows down to the place. A change made in the page updates it
  in place; only another page starts at its top. `tests/vm/suites/20-apps-keep-place.sh` checks it in Security.
- An app keeps how it was left in `~/.local/state/amethystora/<app>.json`.
  `user-setup.hooks.d/20-retire-electron-profiles.sh` takes away the Chromium profiles the Electron
  windows kept in `~/.config/amethystora-<app>`.
- `apps/Cargo.lock` pins every crate by checksum, which Renovate bumps there. The licences of the crates built into the program ship in
  `/usr/share/licenses/amethystora-apps/crates`, beside `CRATES`, their list, and `build-apps.sh` fails
  on a crate without a licence file of its own.
- The apps layer has Node as well, with its own libraries and whole ICU data, which runs `20-tests.sh`'s checks
  written in JavaScript (`check-manual.js`, `check-translations.js`) from where the layer is mounted, `/apps-stage`,
  and Notes' compatibility tests: the image carries no Node. The tests that compare the apps with `system_files`
  (Control's contrast, two of the Vault's) read them through `AMETHYSTORA_ROOT`: a test that reads another file needs a line
  in Amethystora-Apps' `layers/contract-files`, and a new one a line in its `layers/contract.tsv`, which is what makes every
  image build run it again (Build layers).
- The VM lab drives a window as a person would, through its accessibility tree
  (`tests/vm/suites/atspi.py`).

### The manual

The Amethystora Manual (`amethystora-manual`, `Super+F1`, "Manual" in the Amethystora menu) is the
user documentation, shipped in the image so that it always describes the image it is on. Its pages
are the Markdown files in `system_files/shared/usr/share/amethystora/manual`, listed and grouped in
`pages.json`; the hotkeys page is `keybindings.md` one level up, which `ame desktop keybindings` also
shows. **Keep the manual accurate** when you change a command, recipe, hotkey, path or default that
it describes, and add to it when you add something a user would look for there.

- **Small pages, small sections** (the maintainer's choice of 2026-11-07): a page covers one feature or a few close ones,
  in about 150 lines at most, and a section is a sentence or three, then a moving card where motion explains it, then the
  commands. Add a new page rather than growing one past that, list it in `pages.json` and run
  `check-translations.js --write`, which takes its title. The agent's index cuts by heading, so a small section is also a
  small passage. Never rename a heading other things link to: its id is the link.
- **Moving cards** are short looping clips beside the words, `![Caption](media/<id>.webm)`: each is
  `branding/cards/<id>.html` (plain shapes and CSS keyframes over `card.css`, no words but key caps, its `.art` setting
  `--loop` and `--poster`), which `node branding/cards.mjs [id...]` renders into `manual/media/<id>.webm` and `.png`; the
  outputs are committed. One per feature where motion helps, never one per section.
- Link between pages as files (`rolling-back.md`). `build_files/shared/check-manual.js`
  runs in `20-tests.sh` and fails the build on a page that is missing or a link that lands nowhere.
- `07-debrand.sh` rewrites every Universal Blue name in the image except on a line that
  also carries a copyright or licence phrase, or a comment that opens with a credit (`# Written by`,
  `# Modified by`, `# Source:`), so upstream is credited only that way (`about.md`).
- The window is `apps/manual`, one of the Amethystora apps. It only shows the manual's own pages, opens
  web links in the browser, and follows the theme's palette. The sidebar draws the same wordmark as
  Security.
- A page translated into another language is `manual/<language>/<page>.md` (the hotkeys page too, as
  `manual/<language>/keybindings.md`). Weblate writes them from the English, paragraph by paragraph, so
  edit the English only. A translated page's headings take the ids of the English page's headings in
  the same order, so `updates.md#firmware` lands in every language; `check-manual.js` checks the
  translations' links against the English headings and warns when a translation has a different number
  of headings. Until Weblate brings such a page back in line, a link to a section it cannot find opens the
  English page at that section, with a note over it and the way back. A page a language has not translated is
  still named in that language in the sidebar, from the Manual's catalogs (`check-translations.js`'s `DATA`), and
  reads left to right in Arabic.
- `whats-new.md` is the build's, not written by hand: `just build` runs `build_files/shared/release-commits.sh` on the host,
  which reads the published image's `org.amethystora.whats-new` label (from a digest `cosign verify` accepted against
  `cosign.pub`, never from a tag alone) and the `feat` subjects since its commit into
  `build_files/whats-new.json` (gitignored; nothing when offline, and the build goes on), and `build-whats-new.py` writes the
  page and the pill's `/usr/share/amethystora/whats-new.json`. It keeps a title only in plain words (no command, path,
  Markdown or upstream name; `test-whats-new.sh`), and the page is never translated (`20-tests.sh`).

### Translations

The Manual, Security, Updates, Logs, Notes, Control, Backups and Help follow the session's language, through
`apps/common/src/i18n.rs`. The English text in the code is the key: `t!("Update now")`,
`t!("Last updated {when}", when = ...)`, and plurals and variants in ICU MessageFormat
(`{count, plural, one {# file} other {# files}}`).

- The first argument of `t!`, `t_parts!` and `t_markup!` is always a string literal, a whole sentence or
  label: never fragments joined into a sentence. Text an app reads from data goes through
  `i18n::dynamic()` and is listed in `check-translations.js`'s `DATA`, which already lists the Manual's
  section names and every app's launcher.
- Each app's catalogs are `locale/<language>.json` in `system_files/shared/usr/lib/amethystora-<app>/resources/app`,
  where the Electron windows had them and Weblate writes them, keyed by the English. `locale/en.json`
  lists every message and is what Weblate translates from: after changing a message, run
  `node build_files/shared/check-translations.js --write --po po system_files/shared`, which reads the
  messages from `apps/` and rewrites it and `po/amethystora.pot`. `20-tests.sh` runs the same check
  without `--write`.
- Dates, numbers, sizes and lists go through `i18n` (`i18n::date()`, `i18n::days()`, `i18n::list()`,
  `i18n::number()`, `i18n::unit()`), never `format!`: ICU4X writes them as Chromium's Intl did, which
  `apps/common/tests/intl.rs` holds them to. Data that must read left to right in any language (paths,
  commands, ids) is set `gtk::TextDirection::Ltr`. GTK lays the rest out right to left for Arabic, and a
  stylesheet rule that names a side has its `:dir(rtl)` counterpart.
- The security report, the app permissions and Control's list translate with gettext (`gettext`,
  `eval_gettext` and `eval_ngettext`, values as shell variables), and the Security and Control apps show
  their words as they come. Never pass the report's or the helpers' text through `t!`.
- **The `ame` recipes** (`usr/share/amethystora/just/*.just`, each in `check-translations.js`'s `SHELL`
  list) say what they say through gettext too: `/usr/bin/ame` exports `TEXTDOMAIN=amethystora`, and a
  shebang recipe that prints or asks `source gettext.sh` after `set -euo pipefail`. A sentence is one
  message (a wrapped `echo` is merged), the values the user types (`on`, `off`, ids, `ERASE`), command
  names, `usage:` lines and anything a program parses stay as they are, and a `case` on what `gum choose`
  printed compares the translated labels (computed once into variables) as well as the ids.
- **Notifications are translated per account**, in `amethystora-notify-users`, not by the callers: the
  callers run as root, which has no session language. A caller marks a message with `N_ '...'` (and
  `N_n SUMMARY PLURAL '...' '...'` for a plural), exports the `${NAME}` values and passes the
  unexpanded text with `--msgid` (`--msgid-summary`, `--msgid-body`, `--plural` and `--count`, `--footer`
  for one more message after text that is not one); the helper takes each account's language from
  AccountsService (`Language=`, else `/etc/locale.conf`), runs `eval_gettext` under `LC_ALL=C.UTF-8
  LANGUAGE=...`, and only then cleans the text with `amethystora-security-text`. The label of every
  `--action` is translated the same way. What the security watcher found, the driver check's finding and
  the pools of disks' news are text of their own and stay English; only the sentences around them are
  messages. `check-translations.js` reads `N_`, `N_n` and `_('...')` (a GNOME Shell extension's own, the
  widgets', in domain `amethystora` through `"gettext-domain"` in its `metadata.json`).
- `translate-desktop.py` writes each launcher's translated `Name`, `GenericName`, `Comment` and
  `Keywords` from the app's catalogs at build time: edit the English in the `.desktop` file only.

### The Security app

Amethystora Security (`amethystora-security`, **Security** in the app grid) is the security report and
the virus scanner, in place of the report's terminal launcher and ClamUI. Its checks live in one
script, `system_files/shared/usr/libexec/amethystora-security-status`: `ame security status` prints
it and the app asks it for `--json`, so a check added or changed there reaches both. Never write a
check into the recipe or the app. The app runs only the commands that script names, in a terminal
(`amethystora-in-terminal`). What a scan finds is only reported unless `ON_DETECTION` in
`/etc/amethystora/security.conf` (default `report`) says quarantine or delete, and then only through
`/usr/libexec/amethystora-quarantine`, which scans each file again first and asks the kernel which folder it went into
(`readlink /proc/self/cwd`, as `amethystora-snapshot-exclude` does; bash's `pwd -P` can be fooled); never add `--move` or
`--remove` to a scan. `/usr/libexec/amethystora-security-config` is the one reader of that file. The allow list for a
file put back and trusted is written in the quarantine's store and moved into ClamAV's folder, and the old one read
without following a link, since that folder is `clamupdate`'s.
Starting the whole-machine scan without a password is all `50-amethystora-virus-scan.rules` allows.
clamd runs only while something scans: `clamd@scan.socket` starts it, in the foreground so that it keeps
the socket it is handed, and `amethystora-clamd-idle.timer` stops it when no scan and no real-time
scanning needs it. The socket's folder is Fedora's (0710 `clamscan:virusgroup`), so an account scans with
`clamscan`, as before.
Network protection, the app's **Network** page, is Suricata inline on the machine's own traffic
(`amethystora-ips.service`, `/usr/libexec/amethystora-ips`), off until `NETWORK` in that file says
`watch` or `block`; only `block` cuts anything off (in `watch`, `modify-watch.conf` also turns a `drop` or `reject` a rule
source ships into `alert`; `test-ips-modify.sh`). It fails open at every layer: the queue's `bypass`
in `amethystora-ips.nft`, and the fail-open, exception and stream settings
`build_files/shared/ips-config.py` writes into the configuration it derives from the package's. Keep it
that way: a failure must cost inspection, never the network.

Ask before apps connect (`CONNECT_ASK` off, watch or ask; `apps/outbound`, `amethystora-outbound.service`,
`modules/outbound.js`) holds these invariants. Only a connection's first packet is queued (`nft` table
`inet amethystora-outbound`, output at filter + 15: after the tunnel's drops, before network protection at + 20,
firewalld untouched), with `bypass` and fail-open, so established traffic costs nothing and a service that is
gone blocks nothing; a packet waiting when it dies is dropped by the kernel and sent again (TCP) or lost (one
datagram). An allowed flow is marked with conntrack label 127, never a conntrack mark, which is network
protection's. A program in a terminal (never one in a Flatpak sandbox, which is looked at first: an app can give itself a
terminal; a socket nobody holds is named by its control group, `Machine::owner`), a system account and loopback are never asked about; nothing waits with no
shell listening (signed out, locked, the pill off) or past 30 s. Only GNOME Shell of the account asked about may
answer (the kernel's peer credentials and `/proc/PID/exe`, which stops a mistake and a simple forgery, not a program of
the same account that loads itself into a shell), only root forgets a rule, and the agent may watch and
ask but never turn it off, answer or forget (`never.rs`). The card says a name may be imitated for every app: a Flatpak app cannot
pose as another, but an unsandboxed program of the same account can make a sandbox that says anything. No
desktop file of the account's is read. No host or address goes to the journal. The rules and the unit are tested
by `build_files/shared/test-outbound.sh`, the shell's model by `test-outbound-model.mjs`, the attribution and the
queue by `tests/vm/suites/45-ask-before-connect.sh`: without that suite's spike 20 passing, `ask` is not released.
What it keeps is private: records and rules in separate root-only folders, each file naming its account; CONNECT_ASK=off
deletes both (`amethystora-outbound tidy`, the unit's ExecStopPost), a deleted account's too, and systemd-tmpfiles ages
the records at 30 days while nothing runs. Host names come from the resolver, which does not say whose lookup was whose:
they are learned and shown only while one person's account has a session, else the address. A key is never an argument
of sudo or pkexec (they write it to the journal): it goes on standard input. The agent may not read the list. The loop
pings the unit's watchdog (WatchdogSec=10, SIGKILL, no core), so a hung or stopped service is ended and its table removed. Not an alarm()
armed only while handling: a process stopped while it sleeps has none armed and would hold every first packet.
Cost: a batch of queued packets (up to 512) shares one read of the socket table, one walk of an account's control
groups, at most 1 s of looking through those groups' processes and 200 ms through all of the account's; what is remembered of a socket or a folder is checked
against the kernel when used, and a program's facts never outlive their batch. Writes go to a second thread, so no
verdict waits for a disk. Off, the shell holds no watch and no settings signal: it looks for the socket at login and
unlock, and `ame security settings` calls `org.amethystora.UI.Connect.Look` after changing the switch.
`measure_a_burst` (ignored; who.rs) is the measurement.

**What a network is trusted with** (`lib/amethystora/netconf`, `ame security wifi|trust|checks|proxy|network check`):
the account's settings are read by `amethystora-security-reader.d/{net-proxy,net-trust,net-checks}` (keys `NET_PROXY`,
`NET_TRUST`, `NET_CHECKS`), the system's by `amethystora-net-config machine`, which the watcher runs as root. Keep these:
every file is opened without following a link at any step and a link is said; sizes and counts are bounded; nothing read
is run; no login in an address is printed, hashed into an id or stored (`redact()`); NSS stores are read as bytes into
memory with `_sqlite3`, never opened in place; the three modes together stay under 200 ms an account (no `json`, `hashlib`
or `sqlite3` import on a run that finds nothing; the modules are compiled at build). `amethystora-network-check` contacts
only the local network, fedoraproject.org and ghcr.io, only when a person starts it, and never says "safe". Its probe
(`amethystora-network-probe`, pkexec, `org.amethystora.netcheck.probe`) takes no argument and becomes nobody before it
sends or reads a byte. Saved networks' names are left out of the report run as root, so that none reaches the watcher's
history. `test-net-config.sh`, `test-net-check.py`.

**The locked session** (`plans/done/PLAN-locked-session.md`): the system disk cannot close while the
session is only locked, so two things come close. `ame security usb locked`, USB protection's third state
beside `off` and `on`, is GNOME's own lock-screen USB protection: gnome-settings-daemon's plugin, in every
session on the screen and at the login screen, blocks new devices while locked and lets plain keyboards and
mice through. The image adds configuration only: `usbguard-dbus.service`, masked in every other state
(D-Bus would start it, and the plugin's allow-all rule would undo `on`), the three calls the plugin makes
granted to the active session (`50-amethystora-usb-lockscreen.rules`), and its two dconf keys locked. The
report and the recipe call it `locked` whenever `usbguard.service` is enabled and the D-Bus service is not
masked. Under `on`, nobody needs the terminal to answer for a device: `/usr/libexec/amethystora-usb` (Python) is
the one way the desktop reaches USBGuard, whose socket stays root's (`IPCAllowedGroups=` empty), through pkexec and
`org.amethystora.usb.policy`, one action per first argument: `list` (every device plugged in and every rule with a
hash, as JSON; without a password for the active local session: anyone not in `wheel` gets only what is plugged in,
which /sys says too), and `allow ID HASH`,
`block ID HASH` and `forget HASH` with an administrator's password: `auth_admin_keep`, but `auth_admin` for `allow`, since a kept
one would be GNOME Shell's process's, which also starts the account's launchers (`test-usb.sh`). A change happens only in `on`, only if USBGuard's number still
names the device of that hash, never blocks a hub (code 78), and writes the rule with `-p`; names a device gives itself
are cleaned as `amethystora-sleep-report` cleans them. The shell's USB question (`modules/privacy/usb.js`, no key: it
follows the protection) hears udev's `usb_device` events through GUdev (imported dynamically, so a missing typelib
costs only this part), reads the mode as the shield does and, only under `on`, lists through the helper and gives each
blocked device it has not asked about one notification: what it says it is (a keyboard that is also something else is
called out), Keep blocked and Allow… (the password). What was asked about and the notices live at module scope, so that
an unlock asks once about what was plugged in while locked; pulling the device out takes its notice away. Security's
Settings, Devices card and sub-page list the same devices (root hubs left out) with Allow…, Block… or Forget…, and
watch `/etc/usbguard`. `build_files/shared/test-usb.sh` runs the helper against a stand-in `usbguard` and
`systemctl`. The private folder (`ame security private-folder`) is `~/Private`, a gocryptfs mount of
`~/.local/share/amethystora/private`, and `/usr/libexec/amethystora-private-folder` is the one place it is
handled, always as the account. It is never open without `amethystora-private-folder-watch.service`, which
open starts before mounting and which closes the folder on `ActiveChanged(true)`, on `PrepareForSleep(true)`
under a delay inhibitor, and however it ends (`ExecStopPost`): it fails closed. The password goes from
gocryptfs's prompt or zenity straight into gocryptfs, never into a variable, argument or file. Closing
stops gocryptfs's scope without waiting for programs, takes away the folder's thumbnails and recent
files and closes, over the session bus so that it needs no shell, each Files tab in the folder or on a search (Files
never reloads a folder that was unmounted, even as a `GMount`, and a tab's number is its place in the row, which the
order Files publishes follows only until a tab is moved); closed, `~/Private` is 0500 (fusermount3 mounts only where its owner can write, so it is 0700 for the
moment of mounting). `test-private-folder.sh` checks it against stand-ins, `tests/vm/suites/86-locked-session.sh`
on a machine. The folder is also out of the file index (`Private` in localsearch's `ignored-directories`, in zz1), which Fedora 45 otherwise fills from the whole home
with the mount's names and text.

The security watcher (`amethystora-security-watch`, on a 15-minute timer, or on each audit event when
`REALTIME_WATCH=on`) reads the audit log per key, the journal, `/etc` against `/usr/etc`, setuid files
outside `/usr` and listening ports, writes what only root can see to
`/var/lib/amethystora/security/status.json` for the report, and runs the report to notify when a watched
check turns bad. It also looks at what each account's session finds first: a command in `~/.local/bin`,
`~/bin` or Homebrew's prefix named like a system one, and a launcher in `~/.local/share/applications` that
no container export made. An autostart entry written as exactly `[Desktop Entry]` and `Hidden=true` (Control's
Starting with you, `/usr/libexec/amethystora-startup`) starts nothing and is recorded quietly (`hidden_autostart`);
anything more there is said. The app grid hides and renames apps with keys, never a launcher. The audit rules ship one file per key in `/usr/share/amethystora/audit`, which
`amethystora-audit-home-rules` writes into `/etc/audit/rules.d/60-amethystora.rules` at every boot, beside
the per-home rules (`persistence`, `user-programs`). Where the kernel takes it, the **file-watch sensor**
records those keys instead, without audit's per-system-call cost (`apps/sensor`, `amethystora-sensor`,
`plans/done/PLAN-audit-cost.md`): the generator probes it once a boot and, for every key it covers,
writes a `/run/amethystora/sensor/{plan,watch.list}` line from the same shipped rules rather than an audit
rule, so the kernel loads only `-a never,task`; the watcher then reads that key from the sensor's own log
(each log read once a run into a raw file every part then asks, `audit_extract`, one `source-LOG` checkpoint) and auditd's for the rest. A kernel the sensor cannot load on, or `ame security
audit-locked`, falls back to the audit rules unchanged. The generator writes the plan and the system's half of the watch list
before it reads any home (a run cut short must not leave a boot with no plan), bounds each home's secrets (300 matches or 5 s,
and the UID goes into `skipped`), and the plan and watch list are 0600 in a 0700 run directory. A folder is held open and its id
never freed, so the table (60,000) is shared out: a watched tree takes 4096 at start and an account's own mkdirs 4096 while it
runs; the sensor names what it could not register in `full` (`table`, `tree`, `uid N`), and the watcher says each once a boot
(`sensor_full`, `rules_status`) and puts `full` in `status.json`'s `sensor`. Nobody logs in before it is watching (`Type=notify`,
before `systemd-user-sessions.service`, 30 s at most), and its path walk and `put_program` are BPF global
functions, which the verifier checks once: inline, they made its load take 14 s. An `fexit` program's
arguments must be the running kernel's (its BTF), the result last. Since 6.19, `vfs_mkdir`, `vfs_rmdir`, `vfs_mknod` and
`vfs_symlink` take a `struct delegated_inode *` before their result. A program one argument short reads that pointer as
the result, which recorded every such write as failed, and the watcher keeps failures quiet. `tests/vm/suites/32-sensor-parity.sh`
makes and removes a folder and a symlink to hold this. A new audit key has to be
added to the watcher, to `amethystora-security-realtime`, to `amethystora-security-config` and to the sensor
(`src/bpf/sensor.h`'s keys and `src/keys.rs`); `20-tests.sh` fails otherwise, and checks
`amethystora-sensor --keys` against the watcher's. The app's **Containers** page is what
`amethystora-pkg containers list --json` says, run as the user.

**Every security feature is a switch, and off costs nothing** (the maintainer's rule of 2026-10-08). A
detection feature is a key in `security.conf`, defined in `amethystora-security-config` with its values,
words, group and how it applies (`--list --json`, the app's **Settings** page, `ame security settings`);
every unit that runs one reads its key in `ExecCondition=` (a drop-in for the packages' own: `clamd@`,
`clamav-freshclam`, `auditd`, `audit-rules`), and a key that is off writes no audit rule, so a line edited
by hand applies at the next boot. **What watches and scans is opt-in** (the maintainer's choice of 2026-12-02,
over shipping it on): `WATCHER`, `AUDIT_LOG`, `VIRUS_SCAN` and `SETTINGS_AUDIT` default to off, and with them the
file-watch sensor, the 15-minute watcher, its daily setuid sweep, auditd's rules, freshclam, clamd and the weekly scan,
and Lynis, because each costs CPU, memory, disk or login time. The profiles `light`, `balanced` and `thorough` turn
all four on; the Security app's Settings page and `ame security settings` turn each on alone. The hardening below
stays on. **How often and how fast what is on runs** (the maintainer's choice of 2026-12-02) are two keys with no
`off`, which no profile but `default` touches and which `--profile` does not count (`preference()`): `WATCH_EVERY`
(`15min`, the default, as the watcher always ran, `hourly`, `6h`, `daily`) and `VIRUS_SCAN_SPEED` (`normal`, the
default: `CPUWeight=100` with `Nice=19` and the idle disk class, where clamd was capped at `CPUQuota=50%`, which kept
an install of software and a Windows program's first start waiting on half a core; `background`, that cap with a weight of 20;
`fast`, weight 400, `Nice=0`, best-effort disk). No `ExecCondition=` can set a timer's interval or a cgroup weight,
so `/usr/lib/systemd/system-generators/amethystora-security-generator` writes them as drop-ins under
`/run/systemd/generator` at each boot and daemon-reload, and nothing for the defaults (`hourly`, `6h` and `daily` are
`OnCalendar=` with `Persistent=`, since a monotonic day does not count while a laptop sleeps, and the report's
"has not finished a run" waits two of those intervals and an hour, `watch_late()` in `amethystora-security-status`): a hand edit still applies at the
next boot, and nothing is left in `/etc`. Their `applies` step `reload` is a `systemctl daemon-reload`, which `ame
security settings`, `ame security profile` and the VM suites' `security_on` run. A value may hold digits. The same
day: `amethystora-clamd-idle.timer` runs only while clamd does (`WantedBy=`/`PartOf=clamd@scan.service`) and stops it
five minutes after the last scan, not up to half an hour; `amethystora-freshclam.timer` waits 15 minutes after boot,
not 90 s, and `clamav-freshclam-once` skips a timed run on a metered connection (`amethystora-metered metered`) while
there are signatures; the watcher's daily setuid sweep leaves out the homes' caches and dependency trees (`.cache`,
`node_modules`, `.git`, `.npm`, `.cargo/registry`, `.rustup`, Go's, Maven's and Gradle's caches, Podman's, Docker's
and Flatpak's storage), where a setuid bit never runs as anybody else, only looks at folders against those patterns,
and sweeps `/var/home` as a start point of its own when it is a separate mount (the installer's btrfs subvolume, which
`-xdev` had kept it out of entirely) unless that mount is `nosuid`; `net.core.bpf_jit_harden` is 1, not 2, since
unprivileged BPF is off and 2 only slowed root's programs, the sensors' (`ame security kernel strict` sets 2 again);
and the file-watch sensor sleeps until an event, a folder its worker opened (an eventfd) or the next heartbeat
(`HEARTBEAT_EVERY`, 5 s) rather than waking every 500 ms. `38-scan-cost.sh` checks them on the VM. What the image
enforces from the start (kernel settings, blocked
modules, FireWire, kernel arguments, firewall zone, fail2ban, lockout, the Flatpak override, virtual input, SSH
settings, signed updates) is switched by `/usr/libexec/amethystora-hardening`, one `ame security` command each, which keeps
what is off in `/etc/amethystora/hardening-off` and names the files it writes, which the watcher's drift
check accepts exactly. A feature switched off is `info` in the report with the command that turns it on,
never a warning; turned off any other way it still warns. A change made through a switch is noted
(`amethystora-security-config note`), and the watcher records it without notifying. `ame security
profile off|default|light|balanced|thorough` sets every detection key at once; no profile turns on, or
(but `off` and `default`) touches, a key whose `SENDS` is more than downloads, and each of those carries an
`EXPLAIN` that is shown and asked before it is turned on. `ame security allow report` accepts a check that
cannot be fixed on the machine, and `ame security allow KEY ENTRY` quietens a path or program a feature
keeps finding (`/usr/libexec/amethystora-security-allow`, which holds each feature's entry shape). Every
finding has an id, and a fact `allow=` when it can be allowed: **Allow…** on the Events page sends the id
only, and the program passes the entry the event holds. `test-security-switches.sh` checks all of it. A new
feature gets its switch with it, off by default, and a category: the app's Settings page shows the switches by
the `group` each helper gives them (`GROUP` in both), a category a page, whose ids and words are `categories()`
in `apps/security/src/page.rs`. Its **Under duress** page only starts `ame security duress` steps in a terminal
and reads nothing, so that it looks the same whether an account has a duress password or not.

**What the desktop shows of it** (`plans/beyond/spec-r4-privacy.md`). Amethystora UI's shield reads
`/var/lib/amethystora/security/report.json`, which the watcher writes `root:wheel 0640` for it, and the settings through
`amethystora-security-config`. It switches nothing: each line opens `amethystora-security settings/<category>`
(`backend::CATEGORIES`, the Settings page's eleven, never the Under duress page) or the overview, and its reader drops every
`duress-` check (`HIDDEN` in `privacy/readings.js`, which `20-tests.sh` holds). **Walk-away lock** (`WALK_AWAY`, group
`logins`, off; `ame security walk-away`) is a security switch the shell carries out (`privacy/away.js`): the screen locks
once every paired phone that was connected has been gone a minute and the computer left alone a minute. It never unlocks,
and the phone link stopping is not a phone leaving. No profile but `off` and `default` touches it (`away()` in the config
helper), it is never in the setup file, and the agent may turn it on and never off.

**Pull the key** (`PULL_KEY`, group `logins`, `off|lock|poweroff`, `ame security pull-key`, `/usr/libexec/amethystora-pull-key`, manual `pull-the-key.md`): the screen locks (`loginctl lock-sessions`) or the computer powers off (`systemctl poweroff -i`: in order, inhibitors ignored) when the one USB device the owner chose is pulled out. It is a security switch like walk-away lock: off as shipped and in no profile but `off` and `default` (`away()` in the config helper), its `EXPLAIN` is shown and asked before it is turned on, it is never in the setup file, and the agent may turn it on and never off or choose the device (`never.rs`; the helper's name is in its `PATHS`). The device is named by vendor, product and serial (hexadecimal vendor and product, the serial held to `usb_id`'s safe characters, devices with no serial and hubs are not offered; the explanation says to choose one no program can make leave the bus, a plain stick or security key, not a phone or a development board). The rule is the record: its `# device: ID` comment is what the service reads, `/var/lib/amethystora/pull-key/device` only remembers a choice while the key is off, `amethystora-security-config` calls `amethystora-pull-key apply` after `set` and `profile` for this key (off takes the rule away), and the report says on only when the rule is the chosen device's, and `unavailable` when the lock screen is off for the whole machine. **udev's remove event carries no sysfs attributes, and newer udev no `ID_*` properties**, so `/etc/udev/rules.d/90-amethystora-pull-key.rules` (one rule, written by `apply` only while the key is on and a device is chosen; the watcher accepts exactly that shape, with the rule's `PRODUCT` the comment's device, `pull_key_rule_as_written`) matches only the kernel's `ENV{PRODUCT}` of a `usb_device` and starts `amethystora-pull-key.service` with `RUN+=systemctl --no-block start` (`SYSTEMD_WANTS` is not applied on remove). The unit reads the key in `ExecCondition=`, waits one second, looks for the one device by its serial (another of its make does not count) and does nothing if it is back, if logind says `PreparingForSleep`, or if the journal's "left sleep" record is under ten seconds old (a journal it cannot read counts as no wake). Plugging the device back in unlocks nothing; the serial is no secret, so it is a tether, not a key, and the manual and the explanation say so. USB protection must allow the device (`device` says so). `build_files/shared/test-pull-key.sh` runs the helper against stand-ins; `tests/vm/suites/77-pull-key.sh` pulls a QEMU stick (lock, no unlock on return, a removal event for a stick that is still there does nothing, poweroff through `usb_next` plus `next_boot '{"powers_off": true}'`, which `run.mjs` now lets unplug first).

**Open safely, known vulnerabilities and the developer image's evidence tools** (`plans` dev-security: S3, S5, S6, S15, S16):

- **Open safely** (`/usr/libexec/amethystora-open-safely`, Files' entry and `ame apps open-safely`, every image): one `flatpak run --sandbox` with no network, IPC, X11, home or documents portal, on a read-only copy, with a throwaway `HOME`, so it keeps none of the app's data and overrides. It runs on a private D-Bus with no service folders whose only portal is the helper's own stand-in for `org.freedesktop.portal.Flatpak`, which spawns every request (GNOME's image loaders) with the same closed options and ignores the caller's flags and environment. **Never put the real Flatpak portal on that bus: a plain spawn there gets the app's usual permissions, host files included, which is an escape.** The virus scanner, when on, scans the copy first and a find is not opened.
- **Known vulnerabilities** (`ADVISORIES`, off; `amethystora-advisories`, a root timer skipped by `ExecCondition`): downloads Fedora's security updates from Bodhi (the request names the release and nothing else) and compares on the machine; the package list never leaves. Only Fedora-built packages are covered and the rest is counted, never called safe. The server's text is held to patterns. The image has no `python3-rpm`, so `vercmp` is rpm's order written out, held to rpm's in `test-advisories.sh`.
- **`ame dev audit`** (dx, `amethystora-dev-audit`): OSV's lists downloaded whole, OSV-Scanner fetched by pinned checksum, run in bubblewrap with no network, an empty `--config` (a project must not hide its own findings) and `--no-call-analysis` (Rust's would run build scripts).
- **`ame security record`** (dx): a hash chain whose last hash a Vault SSH key signs (`amethystora-vault-sign`); input is never logged (`script --log-out` only), a time-stamp server is off with none chosen and gets a hash only.
- **`ame security freeze`** (dx, root): environments and memory only when asked; files from homes are opened component by component with `O_NOFOLLOW`; the fetched memory program is copied into the root bundle and hashed there before it runs. What is cut (names of a start-up folder, drop-ins, the guard's proof) or not followed (a link) is said in `bundle.failed`, never passed over; `startup/enabled.jsonl` has the units each home turns on (`*.wants`, `*.requires`). Nothing in a bundle is sent, backed up or forwarded.
- **`ame security erase`** (dx, root, a terminal): refuses the system's drives and anything mounted, held, swapped or open, holds the device `O_EXCL` and re-checks name, model, serial, size, number and `diskseq` on it right before writing. Tests use stand-ins only, never a device. The agent is refused `erase`, `freeze` and their helpers (`never.rs`).
- **While you were away** (`WHILE_AWAY`, group `logins`, off, no profile; dx's `amethystora-while-away`, `privacy/returned.js`): nothing runs while locked, the journal is read once at unlock as the account; the start is measured by a timer's service (not in the boot path) skipped while off.

**What looks for new threats** is the watcher's too, each part a key in group `detection` (or `network`,
`scans`), off as the image ships: `PROCESSES` (/proc read in a few bounded passes, never a fork per
process), `SELINUX_DENIALS`, `SNAPSHOT_WATCH` (`btrfs send --no-data` between hourly snapshots), `EXEC_WATCH`,
`AGENT_CLIS`, `CREDENTIALS` and `DECOY` (audit keys of their own, whose rules, or the sensor's watch-list
lines, the home generator writes for paths that exist, and the watcher reads from raw records with
`audit_records`; an agent's login read in its container is left unsaid by the container's own volume. One read under the container's SELinux type
of a login the account's own `agent-sandbox.json` gives to a container, or where the audit rules stand in for the sensor, is recorded and not
said: the account can write that file and take that type, so this is a known limit), `BPF_PROGRAMS`, `CHAINS`,
`DNS_NAMES` (`amethystora-dns-names.service`, resolved's monitor), `BEHAVIOUR` (Falco, from falcosecurity's
pinned repository, run only by `amethystora-behaviour.service`; 0.45.0's probe does not load into Fedora 44's
kernel, so `20-tests.sh` fails below 0.45.1), the `YARA_*` sources (`amethystora-yara.service` as clamupdate, which splits and test-loads every
set, since one rule ClamAV cannot load can stop its whole database) and `NETWORK_FEEDS`/`NETWORK_HUNTING`
(`amethystora-ips due`). What only an account can see is read as that account by
`/usr/libexec/amethystora-security-reader` (`APP_PERMISSIONS`, `DEV_HOOKS`, `AGENT_CONFIG`), run with
`setpriv` and `timeout` for the accounts with a session in the last day, root keeping what it saw, and said to
that account alone (`amethystora-notify-users --user`). jq reads `~/.jq` before its program, so the reader and
`amethystora-app-permissions` run every `jq` with `HOME=/nonexistent`. The account's own programs can stop or kill that run, so it gets no
standard input, its output is a file of root's (never a pipe the account can open again through `/proc`), and one that fails, is timed out
or killed twice running is a finding of its own (the integrity check's account mode the same, `NAME:check-cut`; an own Flatpak folder that is a link, not a folder, or gone
once checked is `NAME:not-read`, and what was found before stands); an agent's settings file that is there and does not parse is said, never skipped, as is one with a comment that agents end at different places (a lone carriage return); `notify-users` hands its caller only the key of an offered button, on one line, since the answer comes
through a pipe the account can write to. A forged `allow` is made harmless where it is written: the watcher keeps `\ * ? [` in an
`allow=` entry escaped (`glob_safe`), and the helper reads such a pair as a plain character. `OSPREY`, `TRIAGE` and `REPUTATION` send something
away and are in no profile. What turns each agent's checks off is `/usr/share/amethystora/agent-cli-flags`,
which must name every agent `amethystora-agent` offers. A finding carries `at=` (the snapshot Backups opens,
`--at=POINT`) and `tell=` where they apply; one the allowlist quietened carries `allowed` and builds no chain.
`test-security-watch.sh`, `test-security-reader.sh` and `test-yara.sh` plant each kind of finding. A library
loaded by `LD_PRELOAD` from outside `/usr`, and a session whose user manager gives every program a variable of
`/usr/share/amethystora/code-variables` (`systemctl --user show-environment`, run as the account with `setpriv` on its
manager's own socket: `-M USER@.host` from a system service starts a unit for every question), are `PROCESSES`'
too; the same list is the app permissions' `code` reach. `INJECTION`, an audit key of its own, is every attach to,
or read or write of, another program's memory by a login: the sensor's `fexit/security_ptrace_access_check`, which
returns at once unless the mode attaches (every `/proc/PID/stat` read asks it too), records the result, the call and
the program reached, and an `OBJ_PID` record with both mount namespaces (`omnt`, `mnt`); `injection.rules` is the
audit fallback, which sees no `/proc/PID/mem`. A program's own business (the same program, a neighbour outside the
shared folders, one sandbox other than the host's) and `/usr/share/amethystora/debuggers` are recorded only.

**App integrity** (`APP_INTEGRITY`, `/usr/libexec/amethystora-integrity`, Python with the OSTree bindings and
SQLite; `plans/done/PLAN-app-integrity.md`) checks the system's ostree repository, each deployment's
`.ostree.cfs`, the kernels and initramfs images in `/boot`, and every Flatpak installation against what their
signed updates installed, daily and on `/var/lib/flatpak/.changed` (`amethystora-integrity.timer` and
`.path`). Updates verify what they write, so root's files are trusted the first time and kept by their stat
(`integrity/system.db`), and only a changed ctime is read; an account's own installation is checked by content,
read as that account with its rows, root's, handed to it on a descriptor and its changes printed back. A
deploy's tree is compared with its commit, and its signature by fingerprint (Flathub's or a system remote's
keyring's), since ostree trusts every keyring in the repository's folder; what Flatpak writes itself (its
launchers, whose `Exec=` has to be its own `flatpak run` of the app, the `export/bin` wrapper, the deploy data,
extra data) is kept as written, and every entry of an installation's `exports` has to lead into an active deploy.
Its findings (`integrity/findings.jsonl`, all of them each run) reach the watcher as a reader's would, and
`status.json`'s `integrity` the report's `app-integrity` check; none can be allowed. A finding about the
system's own files means reinstalling: nothing repairs those, and `ame security app-integrity repair` only
fetches an app again. `test-app-integrity.sh` plants each kind of change against stand-ins.

The same helper holds the stricter settings, each off until turned on and kept in
`/etc/amethystora/hardening-on`: `kernel strict` (io_uring, ptrace, address randomisation, IPsec), extra
kernel arguments (`EXTRA_ARGS`; `proc_mem.force_override=ptrace` was one and is now the image's own in
`kargs.d`, which `system-setup.hooks.d/28-proc-mem.sh` adds where rpm-ostree updates), `time` (chrony with NTS only), `firewall-away` (the `amethystora-away`
zone by default, the networks named home keeping theirs), `network-daemons`, `block-bluetooth`,
`block-webcam`, `block-automount` and `block-user-extensions` (locked dconf keys in `local.d`),
`block-xwayland` (`--no-x11` in GNOME Shell's user unit, whose `ExecStart` `20-tests.sh` compares),
`flathub-verified`, `flatpak-password`, `noexec-temp` (marked `/etc/fstab` lines), `no-coredumps`,
`package-cooldown` (npm, pnpm and uv through `environment.d` and `profile.d`), `anti-fingerprint` (below), `brew-attestations`,
`boot-password` (`grub2-setpassword`, which bootupd's static `01_users.cfg` reads), `locked-poweroff`
(`amethystora-locked-poweroff.timer`, enabled only while it is on, reads logind's `LockedHint`, which the account's own programs can clear, so it is no defence against code already running as the account: GNOME Shell's `GetActive` would be no stronger, since the account owns its session bus, and is true on a blanked unlocked screen) and, on dx,
`vscodium-extensions` (`/etc/vscodium/policy.json`, which VSCodium reads under that name). Each says what
it costs before it is turned on; the report's `stricter` check names the ones that are on, and the watcher
says when one is turned off any other way. `ame security lockdown strict` is lockdown's own third level.

**Anti-fingerprinting** (`ame security anti-fingerprint standard|strict`, off as shipped; manual page `anti-fingerprinting.md`) is one of those switches with a helper beside
it. `amethystora-hardening` owns the switch, its level and its files (tools' opt-out variables, strict's locked location, and a part of
`/etc/flatpak/overrides/global`, which `flatpak_global` composes for this switch and `app-sandbox` alike: never write that file anywhere
else); it records the level first, since what is written follows it. `amethystora-anti-fingerprint` holds what is not a file of its own:
the other switches it changes (`mac`, `ipv6-privacy`, `bluetooth-privacy`, `countme`, `firmware-metadata`, the browsers' level), one line a
value in `/var/lib/amethystora/anti-fingerprint-state` before the change, so that `off` puts back exactly those and only where they still read
what they were given; an image built with it on keeps the record in `/usr/share/amethystora/anti-fingerprint/state`. The browsers' level
is the third part of `amethystora-browser-policy` (`12-amethystora-fingerprint.json`; Firefox's `Preferences` of the parts are put together,
and one that two parts set fails the write). Firefox ignores a preference outside its engine's prefixes, and `EnableTrackingProtection`
without `Value: true` turns the protection off: `94-browser-fingerprint.sh` reads them back from a running one. **Trackers** are blocked by a
dummy link, `amethyst-af0`, that carries the blocked names as routing domains and `amethystora-dns-block` (Amethystora-Apps, `apps/dns-block`)
as its server, which answers that they do not exist: every other name, encrypted DNS included, goes where it went, and the link goes away
with the service however it ends, so names never wait on it. A name joins `blocklist.txt` only when its owner documents that it does nothing
but receive, with that page above it: never a site, an API that answers, a script or a flag service. `test-anti-fingerprint.sh`,
`test-dns-block.sh` and the VM suites `94-*` hold all of it.

**What the machine sends by itself** (`plans/done/PLAN-what-leaves.md`) is said by `/usr/libexec/amethystora-sends`
(`ame security sends`; its records are the report's `sends` group and the Security app's last card, information
whatever their state, so every reader of "state off" filters the group out as it does `optional`). Three of them
are `amethystora-hardening` switches, on until turned off, with a `SENDS` table of what each governs: `countme`
(masks rpm-ostree's weekly count of Fedora's machines, a timer Fedora's preset enables; sealed images never send it),
`connectivity-check` (a NetworkManager drop-in with `enabled=false`; the row reads what NetworkManager does, since
GNOME's own switch is kept apart from `/etc`) and `firmware-metadata` (masks `fwupd-refresh`); location is the
account's `ame security location`. Nothing is turned off for the owner, no profile touches them, and a new thing that
contacts the outside by itself goes in the helper with its switch. `tests/vm/suites/44-what-leaves.sh` watches
the network for a host the list does not name.

**Phone pairing is open only at home** (the maintainer's choice of 2026-10-08). The firewall has three
zones: `amethystora`, the default, which every network gets; `amethystora-home`, the same with firewalld's
`kdeconnect` service (the phone link's ports, see The phone link), for the saved connections named home (`ame security home-networks`, kept in
`/etc/amethystora/firewall-home`, applied as each connection's `connection.zone`); and `amethystora-away`,
the default instead while `firewall-away` is on. With the Amethystora zone off, the home networks go back to
the default zone and the list stays. fail2ban bans in all three through the image's own
`action.d/amethystora-zones.conf`, since fail2ban's `firewallcmd-rich-rules` bans in the default zone alone.
The phone link listens only on interfaces in `amethystora-home`.

Anaconda adds `ssh` to the default zone unless told not to: `firewall --use-system-defaults` in `iso/live/installer.ks`, which `build.sh` holds. `iso/iso.toml`'s installer has Anaconda's Network module off, so has no such step and would not take the command. `system-setup.hooks.d/31-installer-ssh.sh` takes it from machines installed before that, once, unless sshd is enabled.

**What an account plants is only ever read.** Text somebody else wrote (a file name, a program's name
or command line, a launcher's `Exec=`, a host name, a rule's message) goes through
`/usr/libexec/amethystora-security-text` before it reaches a notification, a history line or a terminal:
`amethystora-notify-users` puts every notification through it, the watcher every finding, the scans every
file name they log, and the agent's prompts quote such text between lines of dashes as data. The watcher
tells only administrators (`--admins`), since its findings name other accounts' files. In a home the
watcher reads only plain files, never through a link, under `timeout`, and its unit has a
`TimeoutStartSec`. A finding carries its time, level, the part that found it (`key`), its account and
ATT&CK tactic: the history is JSON lines in `/var/log/amethystora-security-events.jsonl`, and
`events.json` beside `status.json` (root:wheel 0640) is the Security app's **Events** page.
**Only what is serious and new is said** (2026-12-01). A finding is said once: its fingerprint (its facts: part, account,
level, `allow=`, `at=`, `sum=` the SHA-256 of what the file it is about holds now, and the sentence with each word that is
only a number made `#`) in the watcher's `said` keeps it quiet, marked `repeat`, for 30 days (a critical one, a day);
identity, privilege, modules and chains are never quiet as repeats. Normal findings are told to each audience at most
once an hour (`held-AUDIENCE`, sent with the next notification; a critical one goes at once). What starts nothing is
recorded by its own shape, never by a path an account can write to alone: a key in `~/.ssh` by its content, a removal
from a home, the Vault's SSH files exactly as it writes them (`vault_as_written`), a running program rebuilt where builds
write after it started (`rebuilt_where_builds_write`), files btrfs send moves under a temporary `o<inode>-<gen>-<n>` name
counted by the name they had. `persistence_routine` reads a sentence whole, anchored, and refuses one whose path could
hold another sentence. A helper that writes security settings as root notes it first (`amethystora-security-config
note`). Every finding is a step of a chain, recorded or said, but what the owner allowed and what is routine by its
shape (`ROUTINE=1`); a listener is no command server. The report runs hourly, or at once after a finding, a note or a
change in what its serious checks read (`report_pulse`), and `/etc` against the image again only when those folders, or
the folder above one that is missing, changed (`drift_unchanged`). Allowlist entries under `/home/` match `/var/home/`,
where the kernel names them. The account tools' writes are recorded only (both `/usr/bin` and `/usr/sbin` names), and
`read_identity` says what they made, for any UID: an account that can now log in by a shell or a password (critical with
UID 0), a changed password of root, of an account below 1000 or of wheel's (a hash of a hash, never the hash), and a new
member of `PRIVILEGED_GROUPS`.
**Trust content and provenance the account cannot forge, never a path, a folder's mode or a program of the account's**
(the maintainer's rule of 2026-12-01). A startup file in a home is judged by what it holds as of the event (its change
time no later than two seconds after, `unchanged_since`): a content it held before (`STARTUP_SEEN`, seeded silently from
each account's files once, `startup_seed`) is recorded, a new one is said, and a new line outside a comment that
downloads and runs, decodes, opens a connection, preloads, puts a temporary, download or app-data folder first in PATH,
starts something from one in the background, or takes sudo's, su's or passwd's place is critical (`STARTUP_CRITICAL`).
A startup file over 1 MiB is not read and is critical for it (an extension's own files aside), and `content_sum` of any
large file outside /usr changes with each writing. Root reads a file an account can change itself, with no process of the
account's to stop or kill: `plain_head` enters its folder, asks the kernel where that is (`/proc/self/cwd`, never bash's
`pwd -P`) and opens the name there, never through a link. A read that fails or is cut is no hash and never a repeat
(`unread`). Nothing an account can move after an event may choose what root reads or decide that a finding is quiet.
An audit path is judged where it really is (slashes squeezed, `/home/` as `/var/home/`, links and `/proc/self/root`
resolved), but a name that leads elsewhere is followed only into the home of the account the sentence names, or
within the system for a system's name (`system_name`); otherwise it is not read and is `unread`. What was found
through an account's link is `unread` too, so neither content held before nor a repeat quiets it, and a written file
that is gone by the run is `unread`. In a home, only a file of the home's account, or one every account may read, is
read; elsewhere outside /usr only one every account may read (`home_reader`), so /etc/shadow is never summed. A name
holds any words its account likes: a sentence with a second verb, or a rename with a second ` to /`, is ambiguous and
gives no path, program or account but its first word, and is `unread`, as a refused (`unsuccessfully`) one is; every
pattern over a sentence starts at its actor or requires it unambiguous. Content seen before is still said, `unread`,
when it may not be what was written: written more than once in the run, gone or changed since, a file older than the
event under a folder changed since (`put_in_place`), or a folder renamed into place. A path in the record is the
program's own words too (one given beside a folder it holds open is joined with a working folder it chose), so what an
account's own program wrote is read only in that account's home; a name with `\012` in it is ambiguous, since ausearch
writes a newline the same way; and a link's sentence, which names no file, is never a repeat. What is judged is still
found by its name: only the audit record's inode, or a hash taken at the write, would tie it to the write itself.
A write to a name this very run renamed away or deleted is a temporary (`TRANSIENT`, read from anchored sentences). A
build's own output counts as one only by its project's manifest in a snapshot older than the process or event
(`build_output`), never under /tmp, /var/tmp, /dev/shm, ~/.cache or ~/Downloads (`where_downloads_land`). Files gone
from a git work tree are git's only by their names in the tree of the commit the older snapshot's HEAD names, read from
the newer snapshot's repository by git as the account with no config, hooks or fsmonitor (`repo_held`, `git_read`), and
never in an hour that wrote half as many new files. A command in ~/.local/bin, a link too, is judged by its name. An
agent's hook is said once per definition (the reader's digest, and for a project-relative command its folder and what
its script holds, whatever path names it: that script is read only when it is the account's own or /usr's, through a
link only where it stays in the home). At most `HOOKS_MOST` of an account's agent entries, and `ENTRIES_MOST` of its
app permissions and of its developer hooks, are looked at a run; more is critical.
`allow.d/selinux-denials` names Fedora's harmless denials exactly. A key says at
most `AUDIT_CAP` findings that are said a run (quiet ones do not count), reads at most `AUDIT_READ_MOST` different
sentences while they stream, and counts the rest for each account. A sentence about a startup file itself
(`AUDIT_FIRST`) has a count of its own and is judged first, judging has four minutes (`AUDIT_SECONDS`) so that a run
ends inside the service's time, and what was left unread of persistence, privilege or modules is said as
critical. The baseline is what each startup file held at its
first seeding: content present then is not news, a line that downloads and runs is critical whenever it comes back
after being gone (`p:` present lines, apart from `c:` contents). git never reads a snapshot's repository: `git_tree`
runs on a repository of root's in `/run/amethystora-git` (0711, never given away, never in /tmp: empty config, HEAD read
by hand, `head_commit`), takes every object from the snapshot's objects alone (`GIT_OBJECT_DIRECTORY`, none borrowed
through alternates), checks the commit with cat-file, and holds a deleted file only when the commit's blob for it is git's hash of the very
content the older snapshot had under that name (`hash-object --no-filters`, as the account), is present, and what
`cat-file blob` hands out compares byte for byte with that file (git does not check a loose object against its id), runs as the account with no inherited
descriptor, no lazy fetch and no protocol, within `GIT_BUDGET` seconds a run and `GIT_REPOS_MOST` repositories. The
compared snapshot is a checkpoint (`snapshot.checkpoint`), committed with the others; a run that started and did not
finish (`run-started`, `run-finished`) is said critically by the next, and after two the snapshots they could not get
through are passed over. Counting moved folders (`SNAPSHOT_WORK`) and reading commands in PATH folders (`PATH_WORK`,
`HASHES_MOST`) have budgets of their own, and what is left is said. A name that asks for a password or a key is never
recorded silently, not in a toolchain's folder seen for the first time, not on the first run, and is looked for by name
first, outside every limit; the rest start from a place that moves each run, and a file unchanged since it was read
(device, inode, size, both times) is not read again. A session's PATH is read as its own NUL-delimited entry, only the
home's and Homebrew's folders kept, those before /usr/bin first; every one of them (512 at most, more said critically) is
read for the names that ask for a password or a key, the first 32 for every name; root needs CAP_SYS_PTRACE for another account's environment, which
the unit keeps (no CapabilityBoundingSet), and the test skips that part where a container has not got it.
A folder moved out of what counts (into a cache) counts as deleted, a repository taken away after it held files is
critical (`git-held-repos`), and files emptied or zeroed count as encrypted ones do. A build's output needs a week-old
manifest naming the program, with a Cargo.lock or a .git. `read_user_paths` reads every home folder in the PATH of the
account's running programs, toolchains' bins (`TOOLCHAIN_BINS`, recorded as they first stand) and Homebrew's.
`/proc/modules` is read with `cat`, never `while read ... </proc/modules`: bash seeks back after each line and the kernel
writes the list anew for each seek, so a module loaded meanwhile cut names (nf_nat as "f_nat", a false unknown module).
`test-security-watch.sh` plants such text and checks every place it reaches.

`ame security drill` (dx, `amethystora-drill`) and `ame security network drill` (`amethystora-network-drill`) set the
alarms off; `ame security coverage` (dx, `amethystora-coverage`) reads `usr/share/amethystora/attack/coverage.tsv`.
Keep these: a stand-in (`usr/share/amethystora/drill/`, one file each, shared with VM suite 35) does nothing harmful,
never reads or overwrites a file of the person's, and removes only what it made; nothing of Atomic Red Team is shipped
or fetched. A drill's finding is labelled only through `/run/amethystora/drill` (`amethystora-drill-mark`): root's,
at most 900 s, tied to the drill's process, each line an anchored whole sentence about something the drill alone holds
(a root-only path, its port, a file unchanged in content and ctime). Never loosen it to a token or a substring: tokens
are readable in /proc. The network drill's attacker lives in a namespace holding its end of a veth and loopback only,
checked before anything is sent (no bridge, NAT, route or forwarding), on 198.18.0.0/15, in a NetworkManager profile
kept in memory with no DNS and a last-ranked route; the guard labels what it finds there from
`/run/amethystora-net-guard/drill/IFNAME`. A new detection switch or watcher key gets a row in `coverage.tsv`
(`test-coverage.sh` fails without one, or without its name in NO_ALARM), with where it ends. What nothing covers is not
published: no row without a switch. ATT&CK is Enterprise 20
(Defense Evasion is Stealth and Defense Impairment); its copyright stays in the table and NOTICE. Tests:
`test-drill.sh`, `test-coverage.sh`, `test-network-drill.sh`, VM suites 35 and 46-network-hostile.

What each Flatpak can reach beyond its sandbox is `/usr/libexec/amethystora-app-permissions --json`,
run as the user, which the report's **App permissions** check, the app's **Apps** page and `ame
security apps` all read. It compares `flatpak info --show-permissions` (every override applied) with the
app's manifest and its own overrides, and gives each reach an id from its fixed list; the report flags
the ids that leave the sandbox, whoever granted them. The app takes back only the account's own
overrides for an app the list says has some (`flatpak override --user --reset`), and takes one app's
network away or gives it back the same way (`--unshare=network`, `--share=network`), only for an app the
list says has it or had it taken. The global override
the image ships, `/etc/flatpak/overrides/global`, only applies through the link
`amethystora-flatpak-overrides.conf` makes in `/var/lib/flatpak/overrides`: Flatpak reads no other place.
It takes X11, the input devices and the Flatpak service from every app, and leaves `--device=all` to the
apps that ask for it.

Encrypted DNS (`ame security dns`, `/usr/libexec/amethystora-dns`) and a different address on each
network (`ame security mac [off|away|on]`, `/usr/libexec/amethystora-mac`) are switched by the files their helpers write,
not by `security.conf`: a resolved drop-in with the resolver, `DNSOverTLS=yes` and `Domains=~.`, and
NetworkManager drop-ins copied from `/usr/share/amethystora/network`. The DNS one sets each network's own
servers to plain text, for its own names and the connectivity check, which would otherwise find every
network offline. Three things in the helper were settled from the programs' source, and `20-tests.sh`
holds them: systemd-resolved is reloaded, never restarted, since a reload keeps what NetworkManager and
Tailscale set on each network and a restart forgets it; networks connected already are changed with
`nmcli device modify`, since `nmcli device reapply` on an unchanged connection rebuilds nothing; and on a
network that wants a login first, the user unit `amethystora-dns-portal.service` (in the session, not a
NetworkManager dispatcher script) offers a ten-minute pause, which the person at the machine starts:
never pause it automatically, or any network could turn the encryption off.
A search domain a network hands out is a routing domain in resolved (the most labels wins, over the global `~.`), so a
network handing out `com` would take names back in plain text: NetworkManager has no setting that drops a lease's domains and
keeps its servers (`ignore-auto-dns` drops both, which the pause and the connectivity check need), so the root service
`amethystora-dns-domains.service` (enabled, running only while it is on, woken at once by systemd-resolved's own change signal for a link, and by `nmcli monitor` and NetworkManager's IP configuration signals with two later passes, no dispatcher script)
runs `amethystora-dns domains`, which on each connected NetworkManager wifi and ethernet device (never a VPN's or
Tailscale's) keeps only the domains under a name only a network has (`DOMAINS_KEPT`) and those the connection
lists itself in `ipv4/ipv6.dns-search` (a `~` it does not list came from the network, and goes); the unit allows `AF_NETLINK` (resolvectl reads links over it) and every call
passes `--`; `test-dns-domains.sh` holds it. Not tried against a real DHCP server.
**The pinned router, VPN routes first and the tunnel** (`ame security pin-router`, `vpn-routes`, `tunnel`, `wifi
protect`; all offered, off as shipped) are `/usr/libexec/amethystora-net-hold` and the guard's verbs in
`/usr/lib/amethystora/net-guard/verbs` (`pin`, `unpin`, `protect`, `vpn-routes`, `tunnel`), which share `lib.sh`
there. `amethystora-net-hold.service` runs only while a router is pinned or the tunnel is on, waits on `nmcli monitor`
and `ip monitor` (their lines are never parsed, only waited for), and puts the pin and the block in step;
`amethystora-tunnel-early.service`, enabled only while the tunnel is on, loads the block before NetworkManager. The
block is its own table, `inet amethystora-tunnel`, policy drop on output and forward, so that whatever fails leaves it
closed (a rule set that does not load is replaced by one with only address setup); the way out is the switch itself,
which needs no network. Its answers from notices that loosen anything go through `pkexec` in the person's session
(`org.amethystora.nethold.*`), since any program of the account can forge a notice's answer; the ten-minute login-page
pause alone needs no password, once a join and three times in six hours (`pause-again` asks an administrator). It lets
out resolved's ports and the cgroup that runs GNOME's login-page helper, to 80, 443 and the network's private addresses,
and ends by nftables' own element timeouts; a program of the account can enter that cgroup, so never widen it. Nothing of
an account's runs under the lock or is waited for without a timeout; and what an account may start without a password never takes
the lock itself, since pkexec leaves it the caller's terminal (Ctrl+Z stops root's programs), pipes and cgroup: `pause` has the system's
manager run `pause-begin`, in one unit of a fixed name so that a flood of them cannot queue for the lock, and what an administrator's account asks for runs there too (`apart`); and `pkexec` is `/usr/bin/pkexec` in a session.
Only WireGuard and Tailscale can be the tunnel, told by what an account cannot copy, never by a name or mark alone: the
device the chosen UUID is active on (by index), the mark with the tunnel's own port (which `amethystora-dns` may change, so it restarts the service after; it never runs `apply`, whose tunnel would go down with its caller), or tailscaled's cgroup. `test-net-tunnel.sh` holds these, against stand-ins and real nft rules in a namespace of its own; never give
those rules a `socket cgroupv2` match there, which would load a kernel module on the machine running the test.

**Lookalikes** (N8): the Vault's service alone compares (`vault-core/src/lookalike.rs`,
`vault-service/src/lookalike.rs`), answering root and its own account `{uid, kind}` and never a site; hidden vaults are
left out. It writes `/run/amethystora-vault/open` while a vault is open, which the guard's detector and the hold look
for before they connect, so that a lookup never starts it. `ame security lookalike hold` enables
`amethystora-lookalike-hold.service`, a resolved hook (`/run/systemd/resolve.hook/`) that refuses a strong match and
lets everything else pass, after 50 ms at most; only resolved and root may ask it, or it would tell anyone which sites
a person keeps. No name asked is written or logged: "Allow this name" keeps a salted hash.

The sidebar draws the boot splash's wordmark live, from `apps/common/assets/gem.svg` (written by
`branding/generate.mjs`) and Quicksand, with the generator's own sizes and glow.

### Logins

The image's authselect profile carries `with-pam-u2f` (`04-packages.sh`), `with-faillock` and
`with-fingerprint` (`08-hardening.sh`, the installer's own feature last), and no profile change may drop
them. realmd's stock login commands would (`authselect select sssd with-mkhomedir --force`), so
`/etc/realmd.conf` runs `/usr/libexec/amethystora-domain-logins` for all four: a join selects `sssd` or
`winbind` with the image's features and `with-mkhomedir`, and `realm leave` the image's own profile again,
with the image's `pam_winbind.conf`, which a winbind join edits and realmd does not put back.
The watcher takes that setup, and nothing else, as the image's (`amethystora-domain-logins check`): exactly
the features a join turns on, and every file in `/etc/authselect` as `authselect test` prints it, byte for
byte. Never rely on `authselect check`, which calls a file with a line added by hand valid. A
domain's accounts are not in `/etc/passwd` and are numbered far above 65534, so the per-account checks
find accounts by their folders in `/var/home` as well, and never filter on `uid < 65534`.

- **Parental Controls' allowed hours** are `pam_malcontent` in `login` and `sshd` only, by the
  maintainer's choice of 2026-10-05: GNOME Shell's own lock covers the desktop and keeps unsaved work,
  where the module would close the session. Keep it out of GDM's services, and keep its line before
  `account include`, where the `sssd` and `winbind` profiles' `sufficient pam_localuser.so` cannot end
  the stack ahead of it.
- **`ame security ssh-codes`** (off by default) makes a password login over SSH ask for a code from
  google-authenticator too. Its state is the two files `/usr/libexec/amethystora-ssh-codes` writes, an
  sshd drop-in and one line in `/etc/pam.d/sshd`, deliberately not a key in `security.conf`, which sshd
  cannot read. The watcher accepts exactly those two and nothing in between.
- **Four network switches of `amethystora-hardening`**, none with a daemon. `ame security short-names` (off:
  `/usr/lib/systemd/resolved.conf.d/50-amethystora-short-names.conf` sets `LLMNR=no`; on writes a file of that
  name in `/etc`, and it is in `LOOSER`). `ame security network-time ignore|use` (ignore: `PEERNTP=no` in the
  image's `/etc/sysconfig/network`, which Fedora's `20-chrony-dhcp` reads; the switch changes that one line and
  keeps a person's others). `ame security known-hosts` (on: `ssh_config.d/40-amethystora-known-hosts.conf` runs
  `amethystora-known-hosts` as `KnownHostsCommand`, which prints the keys of `/usr/share/amethystora/ssh/known_hosts`,
  each line with its `# source:`). ssh runs it up to three times a connection and ends the connection if it
  fails, so it **always exits 0**, takes at most 5 ms, and forks `ssh-keygen` only when a file of the account's
  may name the host; a key any file of the account's holds wins and is not warned about. A file of over 200 lines is
  left to `grep` and `ssh-keygen`, so that your own saved host costs one `grep` however long the file.
  `test-known-hosts.sh` holds each key to the published fingerprint: add a host only with its published keys.
  `check-code-host-keys.yml` compares them with the hosts' own pages weekly (`check-code-host-keys.sh`), never an image
  build; changing a key is by hand.
  `ame security known-hosts check HOST` is the only thing that contacts anybody, and is in `amethystora-sends`.
  `ame security adapter-hold` (on: `86-amethystora-adapter-hold.rules` gives a USB or removable adapter that
  appears while every local screen is locked `NM_UNMANAGED=1`; armed at the end of start-up by
  `amethystora-adapter-hold-arm.service`). The hold must never strand anybody: a text console or no screen at
  all holds nothing, a lock state that cannot be read holds nothing (and the report says so), the shell's
  `adapters` module releases a known adapter at unlock with `nmcli`, replugging while unlocked uses it, and
  turning the switch off releases all. `hold-release NAME` is the net guard's verb for it.
  One exception: an adapter in use when it went, back within 15 s (`BASH_MONOSECONDS`, so suspend does not count) on
  the same port with the same maker, model and address, is not held, or a driver reset would cut off SSH; do not
  widen it. NM_UNMANAGED is kept on later events only while the record in `held/` exists, and `release` triggers a
  change event to drop it.
  The list of adapters used (`/var/lib/amethystora/adapter-hold/known`, `ID DAY` a line) holds hardware addresses:
  0600 in a 0700 folder, dropped a year after last seen, deleted when the switch goes off. A computer on a Thunderbolt cable is kept by its
  own `unique_id` too, since the interface's address is made from this computer's port and is the same for every one.
- **Both rest on `amethystora-pam.cil`**, an SELinux module `08-hardening.sh` installs. Fedora's policy lets
  neither the console's `login` nor `sshd-session` ask accountsservice, so without it `pam_malcontent` fails
  open and a child logs in at any hour; and it labels google-authenticator's new secret file only under a
  name the module no longer uses, so every login with a code fails. Neither shows in a build:
  `tests/vm/suites/83-logins.sh` makes each login as a person would.
- **`ame security duress`** (off by default) sets up a duress password: one more password that unlocks at
  the login and lock screens, is refused at sudo, polkit and the text consoles like a wrong password, and runs
  the owner's action as root either way, once per boot. An action holding a control character other than newline and
  tab, or a mark that turns text round, is refused (`amethystora-duress readable`, checked again as it is kept), so that
  what the terminal shows before it is kept is what runs. The per-machine switch `with-duress-password` adds one
  `pam_exec.so ... /usr/libexec/amethystora-duress-pam` line after `pam_unix` (before faillock's authfail) in
  `system-auth` and `password-auth`, in the vendor `local`, `sssd` and `winbind` profiles, marked
  `{include if}` so that with it off authselect writes the same bytes as before (a false `{if}` leaves an empty
  line), and `amethystora-domain-logins` keeps it through a join or a leave. That helper reads only
  `/etc/amethystora/duress.d/passwords` (`UID` and a yescrypt hash, never the password), decides allow or deny
  from `PAM_SERVICE` (only `gdm-password`, the login and the lock screen, unlocks; everywhere else is refused
  like a wrong password), and sends `RunPassword(uid)`, without waiting, to `amethystora-duress-service`: under
  SELinux, GDM's and polkit's PAM may not start a unit, so the service runs from boot while the feature is on,
  and has `/usr/libexec/amethystora-duress run UID password` check the sum of `action-password` (an
  unrestricted root-level script, `env -i` but no time limit, with `DURESS_SOURCE` set) before anything runs.
  It is reported under its own check (`duress-password`). Fingerprint login itself is Fedora's own fprintd and
  pam_fprintd, unchanged: Amethystora once rebuilt fprintd for a duress finger and no longer does, and the
  service's `ExecStartPre` (`amethystora-duress retire-finger`) takes away what that finger left on a machine
  that had one (its authselect feature `with-duress-fingerprint`, its fingers and action). **Fedora's pam_fprintd
  does not check who sent fprintd's "the finger matched" signal** (audits 2026-11-16 L-1 and 2026-12-23 L-1: a
  signal sent straight to its connection arrives whoever sent it, and the system bus lets every account send
  signals), and the rebuild that went carried that check as a patch. So the bus refuses the message:
  `/usr/share/dbus-1/system.d/org.amethystora.FprintSignals.conf` lets only root, which fprintd runs as, send a
  signal of fprintd's two interfaces. Keep that file for as long as the image's pam_fprintd is one without the
  check (`20-tests.sh` holds its shape, `83-logins.sh` asks the running bus); `pam_amethystora_any.so` runs the
  same pam_fprintd and is covered by it. **Nothing may reveal
  whether an account has a duress password**: no key in `security.conf`, nothing in the journal
  (`LogLevelMax=emerg`), one file for every account, the report and `status.json` silent until something keeps
  an action from running, and the agent skills told never to touch or mention it.
- **An administrator's prompt takes the finger, a security key or the password at once.** `system-auth` asks for each
  in turn, so GNOME's polkit dialog took a password only after pam_fprintd and pam_u2f had each waited and given up.
  `/etc/pam.d/polkit-1` (in `system_files`, in place of Fedora's in `/usr/lib/pam.d`, which includes `system-auth`)
  runs `pam_amethystora_any.so` (`apps/pam-any`, built in the apps layer, which installs pam-devel, and put in
  `/usr/lib64/security` by `13-apps.sh`): each factor in a child of its own beside the password prompt. `system-auth`
  stays the one switch: the module reads its `pam_fprintd.so` and `pam_u2f.so` lines, arguments and all, and never runs a
  factor whose line is gone. It takes over only when `system-auth`'s auth lines are the image's own local setup, with or without the guest
  login and the duress password; anything else (a domain, two-factor keys, systemd-homed, `without-nullok`, a hand
  edit) makes its `check` line jump to `auth substack system-auth`, asked in turn as before. The lines it jumps over are
  that setup again, so faillock counts a wrong or cancelled password as before and a locked account is refused even a
  finger; a line the image adds to `system-auth` needs its place in `setup.rs` and in `polkit-1` (the crate's tests and
  `20-tests.sh` hold the three together). A child that succeeds sends the helper's thread SIGUSR1, handled without
  SA_RESTART, every 200 ms until it is killed, which breaks the helper's `fgets()` on its standard input (polkit 127's
  `polkitagenthelper-pam.c`); every child is killed and reaped and the signals put back before the module answers, and
  what was typed goes only to `PAM_AUTHTOK` and is wiped. A text agent (`pkttyagent`, pkexec's own) cannot stop its
  read of the terminal, so there a finger lets the command go on while the agent still waits for Enter. sudo, the
  consoles and SSH keep `system-auth` in turn. `84-duress.sh` checks that polkit asks for the (duress) password at
  once.
- **The login and lock screens ask for the password before the security key.** `password-auth` asks the key first, and
  GNOME Shell shows its password box at once (a typed answer waits until PAM asks) and fades a PAM info line at the first
  key typed: a person typed the password, pressed Enter and watched it spin while pam_u2f waited for a touch, the password
  never checked, with nothing saying so. `/etc/pam.d/gdm-password-auth-substack` (in `system_files`, in place of GDM's in
  `/usr/lib/pam.d`) runs `pam_amethystora_any.so check password-auth`, which takes over only when `password-auth` is the
  image's local setup (with or without the key, the duress password and the guest login's two lines; `setup.rs`,
  `Stack::PasswordAuth`), and otherwise jumps to `auth include password-auth` as before (an include, not a substack, whose
  success would fall into the deny after it). Taken over, it is the same lines with `pam_unix` first: a right password signs in
  at once, and only after an empty or wrong one does `security-key password-auth` run pam_u2f in-process with
  `password-auth`'s own arguments plus `cue_prompt=` "Touch your security key" from the `amethystora` catalog (`tr()` in
  the crate, which `check-translations.js` reads), shown after Enter where nothing fades it. pam_u2f cues only when a
  registered key is plugged in and gives up at once without one, so nothing is revealed before the password and nothing
  waits. A touch that signs in takes the refused password off `PAM_AUTHTOK`, so that GDM never hands it to the keyring.
  Either factor alone signs in, as before; both failing reach faillock's `authfail`, as before. sudo and the consoles still
  ask the key first, with `pam_u2f.conf`'s English `cue_prompt` (the file has no language); polkit's line above the
  password goes through the same catalog. `20-tests.sh` and the crate's tests hold the file to `password-auth`.

### The Updates app

System Updates (`amethystora-update`) replaces upstream's System Update launcher, which opened a
terminal on `ujust update`; `ame update` stays for the terminal. **Update now** starts
`uupd-manual.service`, the same updater the automatic updates run, which the person at the machine
may start without a password. The `uupd.rules` the uupd package ships (the ublue-os/packages build
installs it in `/etc/polkit-1/rules.d`, not `/usr/share`) allows every verb on both of uupd's units to
anyone, `stop` and `set-property` included, so `40-amethystora-uupd.rules`, read before it, allows only
`start`, and only locally; anything else takes an administrator's password. The window never runs `bootc`, `flatpak` or `brew`
itself, with one exception: on a machine started from an older deployment than its default one,
**Keep this version** runs `pkexec bootc rollback`, after an administrator's password
(`amethystora-update-alert.service` says so at login and opens the window). It follows uupd's JSON log
in the journal and reads the deployments from `rpm-ostree status`. If uupd changes the `Updating`,
`module_fail` or `Updates Completed Successfully` messages it logs, update `apps/update/src/backend.rs` to match.
**What is waiting** (`/usr/libexec/amethystora-update-check`, `amethystora-update-check.timer`, daily and after each start,
`ame update check [on|off]`) looks as root without installing anything: the image against the registry's by digest (skopeo, as
uupd's rpm-ostree driver does, since `rpm-ostree upgrade --check` does not say it reliably) and, on a machine with layered
packages, the layered entries (type 1) of that check's cached `rpm-diff`, every day whether the image changed or not. It writes
`/var/lib/amethystora/updates/available.json` (0644), which the window's **Waiting to be installed** shows only for the deployment
it names and with nothing staged, and its notice unit says it once while `uupd.timer` is off. uupd's two units are `After=` it so
that the two never hold rpm-ostree or bootc at once, and polkit lets the person at the machine start it (Check now). Its `driver`
(bootc, or rpm-ostree when bootc calls the booted or staged deployment `incompatible`, uupd's own test) is what `ame update` uses.
It is a row of `amethystora-sends`; a sealed machine does not look. `test-update-check.sh` and suite 73 check it.
**Restart now** finishes an update with a soft reboot (systemd's, the system's programs only) when it keeps the
kernel, its initramfs, its arguments and the SELinux policy as they are: `/usr/libexec/amethystora-soft-reboot`
says when (bootc's `softRebootCapable`, then no loaded driver in another version and nothing waiting on the
firmware; never on a sealed image), mounts the staged deployment at `/run/nextroot` (`ostree admin
prepare-soft-reboot`) and asks logind for the restart as the user, which logind then makes a soft reboot, with its
own polkit questions still asked. Before that it adds `x-initrd.attach` to the crypttab lines of the LUKS partitions
the system runs from, which Anaconda leaves out: without it their cryptsetup unit stops at shutdown and takes the
update's mounts under `/run/nextroot` with it, and the machine comes up in emergency mode (ostreedev/ostree#3503,
found in the lab). `prepare` and `reset` take a lock only root can open, and crypttab is replaced only by a file with as
many lines (`test-soft-reboot.sh`). `50-amethystora-soft-reboot.rules` lets anyone ask its status, and the person at
the machine prepare one, without a password. GNOME's restart dialog only restarts the computer, so the window asks
first itself, and leaves the restart to that dialog when an app inhibits logging out. `ame update restart` is the
same in a terminal. An update is only ever quick because `19-initramfs.sh` keeps out of the initramfs what changes
with every build (the build's version in os-release, the out-of-tree drivers modules-load.d names): keep it so
(`20-tests.sh` checks, and `tests/vm/suites/89-soft-reboot.sh` stages derived images and restarts through the
window). After an
update started there, it starts the account's `amethystora-pkg-upgrade.service` and shows it as the
**Containers** step, which reuses the step the window keeps for uupd's own distrobox module; a
container's failure shows there only, never as a failed system update. Its **Firmware** section asks
fwupd (`fwupdmgr get-updates --json`, no password) and installs in a terminal (`fwupdmgr update`), where
fwupd asks before a restart; `fwupd-refresh.timer`, which `17-cleanup.sh` enables because Fedora leaves
it to GNOME Software, fetches what LVFS has. `amethystora-update-alert` says at login, once for each
release, that firmware waits, and the security report's `firmware` check names it. The top bar draws the same wordmark as Security.

**After a restart** (`plans/ui-ideas/spec-restart.md`). Before an update's restart (`amethystora-soft-reboot restart`,
the window's full restart, the night restart) the open apps are kept by Amethystora UI's workspaces module through
`org.amethystora.UI.Resume.Save()` on the session bus, as app IDs and places only (`~/.local/state/amethystora/resume.json`,
read and deleted by the next GNOME Shell, offered in the pill only when the system's version changed); a lock while an
update is staged keeps them too (the extension's `beforeDisable` hook, while the tiling still runs), and the unlock
deletes them. **Restart while you're away** (`/usr/libexec/amethystora-night-restart`, `ame update night-restart` and
`ame update tonight`, off) is a transient timer of the account that restarts only with the screen locked, nothing
inhibiting the logout, on mains and within the hour, never waking the machine; it is never in the setup file, since a
shared file must not schedule another machine's restarts. **Saving data**: `uupd.service` (a drop-in), and the user units
`amethystora-pkg-upgrade.service` and `amethystora-backup.service`, ask `/usr/libexec/amethystora-metered wait WHAT` in
`ExecCondition=`: a run its timer started waits on a metered connection (NetworkManager's 1 or 3), at most a week by the
stamp of its first wait, and a backup to a local disk never; `uupd-manual.service` (Update now, the pill's Update anyway)
has no condition. Keep both: the waiting must never stop an update a person asked for, nor last longer than a week. **Get me through** (`amethystora-metered through on|off`) makes the account's timed backup and containers' upgrade wait on battery too: its mark holds
the shell's process number and counts only while that is still `gnome-shell`, it shares the week's stamp, and a person's own run and a backup to a local
disk never wait. The system update has no mark: root must not take a file an account writes as a reason to delay updates, and uupd's own 20% battery check does it.

**The processor's clocks put right before Linux** (`ame system clock-sync on|check|off`, `/usr/libexec/amethystora-clock-sync`,
`amethystora-clock-sync.service`, manual `common-problems.md`, doctor's `slow-clock`) is **off until its owner asks**. Where the firmware starts an AMD
processor's cores with TSCs that disagree, the kernel falls back to `hpet` for good, and Zen has no `TSC_ADJUST` to repair it with: so GRUB runs
`tscsync.efi` (Zanasin/tscsync, MIT) from a block of its own in `custom.cfg`, under the lock the boot guard and the disks share. The kernel's own check
still runs after it; never `tsc=reliable`. `03-build-clock-sync.sh` builds it from one commit and one gnu-efi release, each by sum, in a stage without a
key; `03-sign-evdi.sh` signs it with the module key, which machines have enrolled for evdi. Read `src/tscsync.c` before moving the commit: it runs with
nothing under it. The block runs it only after `save_env` has put its mark in `grubenv`, so a program that hangs is run once, and three starts without
Linux turn it off (`test-clock-sync.sh`). Shim measures the key that signed it into PCR 7, so a TPM disk unlock asks for the passphrase after
turning it on or off (seen in a virtual machine with Fedora's shim and GRUB), which the recipe says first. A sealed image is left alone. S3 undoes it on
some Legions, until the next restart. The agent may read how it stands, not switch it.

**An update that does not start goes back** (R7-52, `plans/ui-ideas/r7/spec-sturdy.md` 3; `ame update boot-guard on|off`,
`/usr/libexec/amethystora-boot-guard`, `amethystora-boot-guard.service` and `-good.service`) is **built and off** (`/var/lib/amethystora/boot-guard/on`
is absent), and stays off until the lab and a real machine have proved it: that is the maintainer's. It is never in the setup file, and sealed images
are left alone. **Its bar: a machine that started fine is never sent back, and no sequence of power cuts leaves one unable to start by itself**
(`test-boot-guard.sh` cuts the power after every step it takes, against a model of ostree's boot version and GRUB's script). GRUB's own counter
cannot be used: bootupd's static configuration drops `08_fallback_counting` and `10_reset_boot_success`, and greenboot is not in the image, so it
counts in `grubenv` from `custom.cfg`, the one hook, which `amethystora-raid` writes too (both under `/run/amethystora/boot-cfg.lock`). `set
default=1` would be UEFI Firmware Settings. A good start is the display manager up and a session on seat0, not a login. It arms at an update's
shutdown only after a good start, when the new default carries the guard, and when the two entries differ by more than ostree's numbering. At the
new system's good start `good` removes the entry before anything else; the rollback goes by where the default is, never by what a command said.
While it holds an update back (`update-ok`, an `ExecCondition` of `uupd.service` alone; Update now never asks) Flatpak and Homebrew updates wait
too, which the notice and the manual say. The agent's never list holds its switch, helper, state and `grubenv`. Between it and on: a lab run that
breaks an image on purpose, a real boot (`save_env` under Secure Boot, GRUB's `/loader.N` and kernel tests, `fsfreeze` on `/boot`), and the maintainer
weighing that anyone at the power button can hold a machine on the old system with automatic updates paused.

**The boot menu is hidden after a start that worked.** `amethystora-boot-success.service` runs `amethystora-boot-guard menu`, which sets
`boot_success=1` in `grubenv` once the desktop is up, and `amethystora-grub-theme`'s block in GRUB uses the flag up as it hides the menu: a start that
fails shows it. A restart that asks for the menu (`amethystora-boot-guard ask`, in place of Fedora's script, which cannot write a read-only `/boot`)
shows it once: through `menu_show_once`, since GRUB's `14_menu_show_once` has unset the timeout before the block reads it. It counts where the guard could (a plain ext4 `/boot`), whether the guard is on or not.

**The image's kernel arguments at the same restart** (`plans/done/PLAN-kargs-same-restart.md`, `/usr/libexec/amethystora-kargs`). rpm-ostree
ignores `kargs.d`, and a machine with layered packages is updated by rpm-ostree alone, so the helper gives the staged update bootc's arithmetic
(`bootc_kargs.rs`: what the old set has and the new lacks taken off by exact text, what the new adds added unless that text is there, an image
without `kargs.d` keeping all) on the staged deployment's own options, so the owner's stay. It writes with `deployment_set_kargs_in_place`, which
rewrites `/run/ostree/staged-deployment` only. The old set is the default deployment's, or this boot's record (`/run/amethystora/kargs.json`) when
the staged options still carry it (two stagings before one restart). Three triggers, one idempotent `sync`: `amethystora-kargs.path` on that file,
`ExecStopPost` in both uupd units and `ame update` (System Updates reads the deployments the moment uupd ends), and
`amethystora-kargs-finalize.service`, whose `ExecStop` runs just before `ostree-finalize-staged.service`'s, waits 30 s at most for the lock and
never fails. `rpm-ostree reload` does not reread `/run`: rpm-ostreed shows the old arguments until it next starts, and nothing waits on it.
`amethystora-soft-reboot` says `kernel` whenever the two images' sets differ. `system-setup.hooks.d/32-kargs-catch-up.sh` adds once, on a machine
rpm-ostree updates, what the running image's set has and the command line lacks by name, but for `hardening-off`'s and lockdown, whose off
leaves no record. Hooks 27 and 28 stay for the machines that ran them; write no new one. The agent's never list holds the helper and its files.

### The Logs app

Amethystora Logs (`amethystora-logs`, **Logs** in the app grid) replaces GNOME Logs, which
`amethystora.preinstall` leaves out and `system-setup.hooks.d/21-retire-gnome-logs.sh` uninstalls,
once, from a machine that already had it. It is read-only: it runs
`journalctl` as the user, and nothing else but a terminal, the Manual and the agent's diagnosis on what
the program picked, so administrators (`wheel`) see the whole machine and anyone else their own session.
`apps/logs/src/backend.rs` builds every `journalctl` argument from the window's choices: an app has to be
one it found with `journalctl --field`, a unit or program only ever reaches it as the value of `--unit`,
`--user-unit` or `--identifier`, and the search only as the value of `--grep`. Keep it that way, and
never pass a string typed in the window as an argument of its own. Its manual section is
`logs.md`. The sidebar draws the same wordmark as Security, and blinks the gem's stem
while it reads the journal.

### The Notes app

Amethystora Notes (`amethystora-notes`, **Notes** in the app grid) is the notes and to-do app, in
place of Joplin and Planify: notebooks, Markdown notes with tags, attachments, history and a trash,
and tasks in an inbox or projects with sections, dates, repeats, reminders, priorities, labels and
subtasks. It imports Joplin's JEX export and Planify's JSON backup. Nothing is synced and it opens no
connection: keep it that way, and keep Joplin and Planify off the Flatpak lists (`20-tests.sh`
checks). Everything is in `~/.local/share/amethystora-notes`. When encrypted (offered, and chosen by
default, on first run), the data and each attachment are sealed with AES-256-GCM under a random key,
which is itself sealed under a key derived from the passphrase with scrypt. An encrypted vault reads
only sealed files. Turning encryption on or off and a new key (**Change the key as well**, on by default
when the passphrase changes) write everything into `next/` first, then `vault.json`, and move into
place only what the vault's key then fits. The program holds the key only while unlocked, and opens an
attachment only to show or save it. A note's Markdown is rendered as the Manual's is
(`apps/common/src/markdown.rs`), with raw HTML shown as text. Keep both properties. The files are the
ones the Electron window wrote, in the same formats: `apps/notes/tests/compat.rs` opens what that
window wrote, and has its own code (`electron.js`, on the apps layer's Node) read what this one writes.
Its manual page is `notes.md`. Its lock screen lifts the gem's stem while the passphrase is checked.

A passkey (**Settings**, **Add a passkey**) opens the notes beside the passphrase, never in its place:
the same random key sealed once more, under the secret a FIDO2 security key computes with `hmac-secret`
for the credential and salt kept in `vault.json`. It asks the security key through `fido2-token`,
`fido2-cred` and `fido2-assert` (`fido2-tools`, in `04-packages.sh`), which take their parameters and
the PIN on stdin, and always with its PIN or a fingerprint (`pin=true` or `uv=true`): a touch alone
must never open the notes. The credential is made with `credProtect` level 3 (`fido2-cred -c 3`), and a
key without `credProtect` is refused: a key of the first FIDO2 generation may otherwise give the same
`hmac-secret` for a touch alone. Such a key will not say whether it holds a credential without the PIN,
so unlocking tries each passkey in turn. Nothing is stored on the security key, and a backup carries
no passkey.

### The Vault

Amethystora Vault (`amethystora-vault`, **Vault** in the app grid, `ame vault`; the design is `plans/done/PLAN-vault.md`, its brief
`plans/vault/IMPLEMENTERS.md`) keeps passwords, authenticator codes, backup codes, keys, certificates and protected files, away from the
programs of the account that owns them. **A secret is out of the account's reach, and a program of the account that asks needs the person's
approval**: those two halves are the whole design, and every rule below serves one of them. Its manual page is `vault.md`.

- **The crates** (all in `apps/`, one Cargo workspace): `vault-core` (no GTK, no socket: items, sealing, slots, the store, generators, the
  importers, `keys` and `pki/`, the protocol), `vault-service` (`/usr/libexec/amethystora-vault-service`; `amethystora-vault-cli`, which
  `vault.just` runs; `amethystora-vault-work`, the short-lived child that is the only one of them linking libcrypto; and
  `git-credential-amethystora` and `docker-credential-amethystora` in `/usr/bin`), `vault-client` (the wire format Round 7's features seal
  under: `seal`, `open`, `forget`; keep it exactly), `vault` (the window, app id `org.amethystora.Vault`),
  `vault-pkcs11` (a PKCS#11 module with no key in it, which lets `pdfsig` sign through the socket) and `vault-net` (the network service).
  The sentences polkit shows are `say` in `vault-service/src/outside.rs`.
- **The service** is a system service under its own user (`amethystora-vault`, `usr/lib/sysusers.d`), started by `amethystora-vault.socket` and
  `amethystora-vault-ssh.socket` (both enabled, every account may connect: `SO_PEERCRED` picks the account, never what a client says), and gone
  within a minute of the last vault closing. Its unit has `PrivateNetwork=yes`, `CapabilityBoundingSet=`, `MemoryDenyWriteExecute=yes`,
  `ProtectSystem=strict`, `ProtectHome=yes`, `SystemCallFilter=@system-service`, `LimitCORE=0` and `LogLevelMax=warning`, and its state is
  `/var/lib/amethystora/vault/<uid>` (0700, the service's) and `machine/`. **Why not a user unit:** an account can override its own units with a
  drop-in, start them under `LD_PRELOAD` and read their memory. `test-vault.sh` holds every line of the unit.
- **Approval is polkit**, `org.amethystora.vault.{open,use,export,admin}`, each owned by the service's user (which is what lets it ask for the process
  that connected and pass the sentence: `polkit.message` with `$(program)`, `$(item)`, `$(detail)`), `allow_any` and `allow_inactive` no,
  `auth_self` (`auth_admin` for `.admin`), **no `yes`, no `keep`, no rule that lets anyone through**. A forced ask records no yes, so the item
  asks again; the service never asks while the account's session is locked (the dialog would show over the lock screen) and cancels what is pending on
  lock, sleep and a client hanging up, on a lock that leaves the vault open too (`take_locked`, audit 2026-12-23). A question taken back or never put is a no to what waited on it (`Server::unanswered`: the SSH access page keeps such a request as refused), and a vault whose key was still being worked out at such a lock stays closed (`stops_so_far`). The name in a prompt is what the program calls itself (`comm` and `cmdline[0]`, a Flatpak's app id from its
  cgroup): it proves nothing and is never used to skip an approval, with one exception the person makes (the maintainer's choice of
  2026-11-30): **an SSH key's trusted programs** (below). Every `# N_` line of `vault.just` must equal a `say` sentence, which is how the
  prompts are translated (the service says them in English, polkit's gettext domain `amethystora` translates).
- **The rules that must hold.** The service never links libcrypto (8 MB resident, no parser in the process that holds every vault's key: keys, X.509 and
  PKCS#12 run in `amethystora-vault-work`, one job each, which confines itself first, `confine.rs`: Landlock lets it read only `/usr`, `/etc`, `/dev`, `/proc`
  and `/sys`, and a seccomp filter refuses sockets, running programs, ptrace, signals and every change of a file's mode, owner, attributes, times or length, so a parser bug there reaches neither the state nor systemd-creds, and a job whose confinement did not take hold ends in failure before it reads; keep a job
  needing neither), never has a network, never panics on a request (`panic = "abort"`), and holds secrets in
  `Zeroizing` types that wipe. Everything an outside party names (an id, a purpose, a path) is checked for its shape before it touches a path; writes
  are atomic; the same refusal for "no such item" as for "wrong key". A client's connection is dropped after 5 s idle, so every client reconnects for each
  call. Round 7's unattended `background` key is served to a lingering account, and nothing else is. No `rsa` crate anywhere (RUSTSEC-2023-0071;
  `test-vault.sh` fails on one in `CRATES`).
- **Several and hidden vaults.** The first vault is the only one with the account's CA, its certificates, sync and Round 7's `data-key`s. A hidden vault is in no
  list, log, error, report or `status.json`, opens by its password only (one scrypt salt for all of an account's vaults, so time says nothing), never fetches a
  logo, is never offered sync, is not in `amethystora-sends`, and `ame vault forget` says "including any you cannot see" whether there is one or not. It is
  **not the duress feature and is never tied to it**. Do not add a place where a hidden vault shows.
- **Certificates.** Each machine makes its **Amethystora OS Root CA** on first need (`OU=Machine` and eight hex digits of its key, never the host name or
  `/etc/machine-id`), RSA 4096, in `vault/machine/`, in no backup and never exported; it signs only what a table in the service says, through three CAs
  (an account's Code Signing CA, the machine's `Device Identity CA` and `Local Services CA`), **each with its own critical Name Constraints** (a constraint above a
  trust anchor is never read: tested in Firefox). It never joins `/etc/pki/ca-trust`. A PDF certificate and a code certificate are two certificates (poppler
  accepts neither `codeSigning` alone nor a CA limited to it). The key signs inside the service; `apps/vault-pkcs11` hands `pdfsig` a digest and gets a
  signature, and `ame vault pdf sign` always passes `-nssdir`. `ame vault root rotate` is the only revocation there is.
- **Using a secret without handing it over**: the SSH agent (`amethystora-vault-ssh.socket`, the same process; `ame vault ssh on` writes `environment.d`
  and a drop-in for `gcr-ssh-agent.socket`), tools' own helpers (`ame vault helpers`: they write a tool's settings only when asked and never over someone's own),
  `ame vault run` (a user, mount and PID namespace with a tmpfs over the file's folder; **inside it there is no `sudo` or `pkexec`, and other programs of the
  account can reach what it holds**, which the manual and `protect` say first) and protected files (kind `protected`, sealed, never mounted into the account;
  the plain original is unlinked, not wiped, and snapshots and backups keep it). `amethystora-agent` wraps an agent whose login is protected in `ame vault run`
  unless the agent's tools are at level 2 with a root mode, where it starts the agent without the login and says why. `apps/vault-service/src/tools.rs`'s list of
  variables that steer programs is the only thing that keeps a secret out of `LD_PRELOAD`: extend it, never shorten it.
- **SSH access and trusted programs** (2026-11-30): the agent's prompts name the chain of the program and what started it (`Peer::lineage`,
  up to four names of the same account, never `systemd`, joined by `peer::STARTED_BY`, ` ← `, which `clean` never lets into a name), as
  `Ask::program`. Every sign request is kept, in memory only, in the account's session (`ssh::Access`, at most `MOST_ACCESS`, gone when
  the vault closes, a removed vault's with it) for the window's **SSH access** page (`ssh-access`). **Allow program** there trusts a chain
  with one SSH key (`ssh-trust`, always asked, `say::TRUST_PROGRAM`; `ssh-untrust` takes it away and asks nothing); the key's view lists and
  removes them. Trust is kept in the vault's sealed `Meta::trust`, never in an item, so no `put` writes it and sync never carries it,
  and removing the key removes it. **It lets through a login from this computer and nothing else**: never a message (SSHSIG), never
  something that is not a login, never a forwarded connection, and only while the account's sessions are unlocked (`WhenUnlocked`). A forwarded connection's request waits on `WhenUnlocked` too, whatever the key's setting, so a key set to never ask signs nothing behind the lock screen for a connection that says it is forwarded (audit 2026-12-23, V-4). The mark is set by `bind` before any limit: a bind that is refused or cannot be read marks the connection all the same, unless it says "not forwarded". What sends no bind is still taken for this computer: OpenSSH before 8.9, other SSH clients, a socket forwarded with `ssh -R`. A
  trusted chain is the program and its parent, or the program alone when the parent is a shell (`ssh::STARTERS`). It is matched by
  name, which any program of the account can fake: the manual, the page and the key's view say so, and nothing but this and the next may
  skip an approval by name.
- **File access and trusted commands** (2026-12-30, asked for by the owner): the same for protected files (`apps/vault-service/src/plugs/files.rs`,
  `file-access`, `file-trust`, `file-untrust`, `say::TRUST_FILE`). Every `get` of one is kept, in memory only and apart from the agent's.
  `ame vault run` says its command's name (`command` in the request), which heads the chain in the place of the Vault's own programs. **Allow
  program** trusts a command with one file, by name, for `run` alone, and for sealing back what the command left in that file, at the same
  path and with its setting as it is: never a `get` or a `put` with no command, and never a shell or `env` (`ssh::starts_others`). It gives
  away more than an SSH trust does, the file and not a signature, and the page, the question and the manual say so. With **While open** one yes
  serves every program until the vault closes; **Ask every time** with a trusted command is the stricter of the two.
- **Sync** is with a Kemlock Server only (`plans/PLAN-vault-kemlock.md`), off until connected, only while the vault is open, and only through `amethystora-vault-net` (own
  user, the network, **no key, no state, no home**; a socket only the Vault's user opens). The connection and its links are items of the first vault (`SERVICE_ONLY`);
  the address is in `amethystora-sends` and never in `setup.json`, the manifest or an image's `policy/`. `ame vault sync connect ADDRESS` takes the address of a server
  whose `<address>/kem/v1/config` answers like a Kemlock Server, and a stored connection that is not a Kemlock one is dropped when the vault opens: that vault is a vault with no sync, and its
  items stay. The client is its author's own work, written from the server's documented byte formats and held to its CC0 test vectors, Apache-2.0, **nothing ported** (NOTICE says so): the formats
  and sign-in (OPAQUE, DPoP) and the engine (items under If-Match, the signed manifest, files) are `apps/vault-core/src/kemlock` and `.../kemlock/sync`, the service's half
  `apps/vault-service/src/sync_kemlock.rs`, the network calls `apps/vault-net`. **Each kind is one switch** (`kinds` in the connection item, `ame vault sync kind KIND off|on`, the Sync page;
  `sync-kind`, approved once, `Export` to send and `Use` to stop, the two sentences in `outside.rs` with their `# N_` lines): Off or On. **Every kind is on by default but keys,
  certificates and files** (`kinds::OFF_BY_DEFAULT`, off until chosen: the connect approval names the account, not a private key), each as Kemlock's own item that its app and web vault open,
  files up to 16 MiB. An item's own choice wins and choosing its kind's takes it away; a kind covers items set to Ask every time and those added later, but a kind never said for leaves an Ask
  item off; a non-exportable key never goes; the machine's `device-identity` certificate goes only by its own choice, never by the Certificates kind. What needs libcrypto (an OpenSSH key written,
  a key or certificate read back) is `sync/convert.rs` and runs in `amethystora-vault-work` (`sync-ssh`, `sync-key`, `sync-certs`), never in this service. Spaces, Sends, emergency access and
  live nudges are not done. `never.rs` needs nothing new (all `ame vault` is refused already); the Sync page and `amethystora-sends` read the connection.
- **Security reports** (2026-12-05, kemlock-core's `docs/security-reports.md` is the contract, held to its vectors) are `apps/vault-core/src/reports`:
  the engine (`report()`, a pure function: phase 2 with every kind and the score, and `report_phase(input, 1)` for the six phase 1 kinds, which the vector files that declare `"phase": 1` run with: exposed, compromisedSite, reused, weak, unsecured, noTwoStep, old, expired, expiring, historyReused, passkeyAvailable, missingFields), `links.rs` (`public_hostname` and the "Change on site" and "Open site" addresses, which are never asked for first; `new_compromised_sites`), `expiry.rs` (UTC dates), the port of zxcvbn 4.4.2
  (`strength/`, on UTF-16 code units; `assets/reports/strength_data.json` and the vectors, `phase1` and `phase2`, are copies of core's, whose SHA-256 `tests/reports_strength.rs`
  holds, and `assets/reports/README.md` says how to move the pin), the bundled breach, two-step and passkey lists, registrable domains (the system's Public
  Suffix List if `/usr/share/publicsuffix/public_suffix_list.dat` is there, a host stands for itself without it, as in core, and the 2FA Directory's keys go through the same function; breach rows keep their exact domain: no crate), the synced `settings` item
  (`settings.rs`, one of the first vault, **service-only and never listed**; whether this computer confirmed Pwned Passwords is a file of the service's
  state folder, `<uid>/report-local/<vault id>`, `{choice, stamp}` with the stamp the synced switch's `changedAt` at the answer, so that it counts only while that is still the switch's time; outside the vault so that sync and `vault-backup` never carry it) and a login's `healthIgnore`, `passwordChangedAt`, `accountId` and `codeWarning`, which sync keeps (written back only where the
  vault holds a value); a key's `expiresOn` (contract section 11, a `yyyy-mm-dd` string, kept in the key's value and written back; one of another shape stays in the server's copy) and
  the `healthIgnore` of keys and certificates go the same way, and a certificate is written with the UTC day of its `not_after` as its `expiresOn`. What expires is a key or a certificate
  (the contract's `sshKey` type: the Vault holds no card, identity or PGP key); an AES key, a certificate a renewal replaced and a machine CA have no expiry, and the Vault holds no passkey.
  **Known gap:** `passkeyAvailable` is never reported here (`map::report_input` leaves the passkey sites out): the Vault can't see the person's passkeys, which a Kemlock app or a browser holds, so it can't tell that none is kept, and every login on a listed site would be flagged. The score is unaffected (info, weight 0). The service works the report out (`plugs/reports.rs`, `report-run`), because only it has the passwords: **every run asks the
  person** (`say::REPORT_CHECK`), since which logins are weak, reused or leaked is not for a program to learn for nothing. Pwned Passwords is asked by
  k-anonymity with `Add-Padding` through `amethystora-vault-net` to `api.pwnedpasswords.com` only when the synced switch is on and this computer said
  yes, and never on a metered connection unless forced; the email lookup and its proof go to the Kemlock Server's `/kem/v1/reports/*` over the
  account's login (`engine::call_once`, never while a run is going). Only the first vault is reported, never a hidden one. The window's page is
  `page/security.rs` (the score, every kind, the old-password choice, the links). Not done: the refresh of the lists (`listRefresh`), so no notification of a new compromised site
  (`new_compromised_sites` is there for it), and the phase 3 reports.
- **Move from Vaultwarden** is the one place the old server's protocol is spoken: a one-time, one-way, **read-only** move (`ame vault sync move ADDRESS`, **Move from Vaultwarden** on the Sync page; the
  op `sync-move`). The person gives the old server's address, the account's email and master password (and a second step or new-device code if asked); the service signs in, reads the account's
  items, decrypts them here and **adds** them to the vault as ordinary items (a Login becomes a password item, its authenticator code an authenticator account); items the vault already holds are
  skipped, and cards, identities, notes, SSH keys and organization items are counted and left alone. Nothing is ever written to that server, nothing of the sign-in is kept, and the items then
  sync like any other if a Kemlock Server is connected. The code is `apps/vault-core/src/kemlock/sync/moving`.
- **There is no browser extension of its own** (the maintainer's choice of 2026-11-03). No native host, no recipe for one, no manifest and no ID of ours in the browser policy.
  `user-setup.hooks.d/29-retire-vault-browser.sh` takes away the manifest an earlier image wrote, only where it is exactly ours.
- **Clean rooms.** BackMyCodes' formats (`plans/vault-bmc/spec-formats.md`: BMC1 transfers, its export version 2, 2fa.directory's shape) are kept byte for byte and
  nothing of its code or test files is here; other password managers' clients, KeePassXC's and the like are never read. EFF's large word list is built in
  (`apps/vault-core/assets`, CC-BY 3.0 US, `usr/share/licenses/eff-wordlists`), and `usr/share/amethystora/vault/2fa-directory.json` is 2fa.directory trimmed at one
  commit by `build_files/shared/trim-2fa-directory.mjs` (MIT, `usr/share/licenses/2fa-directory/SOURCE` says which commit and the sums).
- **The agent never gets in**: `never.rs` refuses every spelling of `ame vault`, `amethystora-vault*`, `org.amethystora.vault`, the sockets and the folder, and no tool reads
  it. `agents/knowledge/vault.md` and the skill say what to tell a person: keep both accurate with the commands.
- **On the desktop**: the window follows Notes' rules (a `gtk::ListView`, every call async, a frame over 16 ms is a bug, one wakeup a second only while the Authenticator
  page shows a code; a command it opens in a terminal is read back the moment it ends, through `process::in_terminal_then` and the
  wrapper's `--done`, never by polling), copies as a secret (`x-kde-passwordManagerHint`, cleared after 30 s), hides a revealed secret after 30 s and on focus loss, sets
  `PR_SET_DUMPABLE` 0 (so its portal helper is the same program started again) and is in `share-guard-apps`. Its icon is the door of `branding/icons/glyphs.mjs`
  in all eight packs, with the tile `generate.mjs` draws (`amethystora-vault.svg`); the logos switch is a marker file (`~/.config/amethystora/vault-logos`) that
  `ame vault logos` writes. **What is the person's use is a list in the service (`Use`: opening a vault, a yes to a prompt, and, up to `ALLOWED_FOR` idle times after their last answer, an item they allowed while open or a new item); nothing else that asks nobody is use.** The programs all of these start are named by their place in `/usr/bin`, but for `git` and `kubectl`, which are given no secret (`vault-service/tests/programs.rs`). A logo (kind `logo`) is set and read with no question and is not use: it never moves the idle close (audit 2026-12-23, V-3), and the window asks the service when that is (`closes_in`). A vault's `rename` asks, with the old name and the new. `set-idle` is not use either with the minutes it already has, and fewer minutes never put the close off (`apply_idle`).
- **Backup and moving**: `ame vault backup` writes `~/.local/share/amethystora/vault-backup/vault-DATE.avb`, the sealed items and the key under the **recovery slot
  alone**, which needs no open vault; `amethystora-backup` runs it before each restic run, seven kept; `ame vault restore FILE` asks for the recovery key. There is one
  recovery key a vault, never split, and nobody (not Amethystora) can make another.
- **Tested** by cargo in the apps layer (`VAULT_VERIFIERS_REQUIRED=1`, with `openssl`, `osslsigncode`, `pdfsig`, `certutil`, `jarsigner`, `ssh` and `oathtool` as separate programs, so
  that no test passes by skipping; also on OpenSSL 4), by `build_files/shared/test-vault.sh` from `20-tests.sh` (the unit, the policy, the sockets, the recipes, the sentences,
  the crates, the data), and by `tests/vm/suites/74-vault.sh` on a booted image (real polkit, SELinux enforcing, a virtual fingerprint reader, the TPM, `ssh`, `pdfsig`;
  it runs no Kemlock Server, which cargo's sync tests hold against a fake one). **By hand, and not in CI**: BackMyCodes' own app reading what this writes, Acrobat,
  a real TPM and reader.

### The safe room

`ame security safe-room` (**Safe Room** in the app grid; its manual page is `safe-room.md`) opens a throwaway Firefox on a screen of its own, for a
file no other program of the person's may read: a password manager's plain export. **The boundary is an account** (`amethystora-safe-room`, 848), not a
sandbox: a program of the person's account can read a sandbox of that account, and not another account's processes or files.

- **The parts.** `amethystora-safe-room-service` (root, by its socket, gone within minutes of the last room) opens a room for the person at the seat, holds
  the screen, watches and ends it; `amethystora-safe-room@N.service` is the room on terminal N; `amethystora-safe-room-session` runs in it: a bus that starts
  nothing (`safe-room/bus.conf`), plain `mutter` with our plugin (`safe-room-service/display/room.c`, which puts the panel left and everything else beside it),
  the panel (`amethystora-safe-room --inside`), which starts Firefox with `safe-room/user.js`; `amethystora-safe-room-clear` wipes freed memory afterwards.
  The programs are Amethystora-Apps' `safe-room` and `safe-room-service`; the design and what was measured, `everybody/PLAN-safe-room.md` of the plans.
- **One way out.** `ExecStopPost=+… release` kills the account's slice, lets the terminals switch and shows the person's session, however the room ended, the
  service being killed included (`BindsTo=`). Never add a second one: while a room is open the keys that switch screens are dead (`VT_LOCKSWITCH`; without it
  a program of the person's took the screen back with `loginctl activate`).
- **`release` first frees the screen, then runs programs**: `cgroup.kill` and the terminals' lock need no other program and no time. Anything that could
  wait goes after them, and the unit gives the step 30 seconds.
- **A program may hold `/dev/uinput` from before the room** and make a keyboard at any time. The devices programs made are listed once, as a room is asked
  for: a whole keyboard or mouse among them is warned about and goes on typing if the person says so, and **every other one is silenced** (`inhibited` in
  sysfs) while the room is open. Never let one through because of the keys it says it has: a device without the ones we look for typed unseen until
  2026-12-31. What comes later is silenced within 50 ms and, if it can type or click, ends the room (`keyboards.rs`, `room::silence_new`).
- **The panel's `hello` waits** until the raw channels, security keys' included, are connected again, so nothing is typed before a program's hold on them
  ends. A USB node of a keyboard that the person could open, and a real keyboard that comes meanwhile, are told of in the panel.
- **PAM moves the session out of the unit**, so limits on memory and swap are on `user-848.slice`, set by the service before the room starts, and stopping the
  unit alone leaves processes.
- **Nothing is said on a command line or in the journal:** every account reads the first, administrators the second. Firefox's pages are in its profile.
  `LimitCORE=1`, not 0: with 0 the crash handler still ran and wrote the room's open files to the journal.
- **What a client may say** is a manager's id, keyboards, language, text size and contrast, each of a fixed shape (`wire.rs`): never an address, a path or a
  command. A file comes in as a read-only descriptor, and the room gets a sealed copy of it in memory (`bring.rs`): what is behind the descriptor may never
  answer, and a process that waits for that cannot be killed. Never read or close it on a thread that something waits for. The one thing that goes out is a `.7z` with its names encrypted, written by a child that runs as the
  person, since root never opens a path in a folder they own.
- **The Vault takes one operation from the room's account**, `offer-put`, and from nobody else; whom it is for is `/run/amethystora-safe-room/person`, which
  only root writes. A second file joins the first.
  Logins wait in the service's memory for ten minutes and are kept after one polkit question (`plugs/offer.rs`). The Vault never parses the file.
- **The picture and the word** are shown only by a real room: the service keeps them (0600, root's) and gives them to the room's account alone.
- **polkit refuses the account everything** (`00-amethystora-safe-room.rules`, before every other rule): being at the seat allowed it 169 actions. BlueZ asks
  polkit nothing, so the bus refuses it (`org.amethystora.SafeRoom.conf`).
- **The room reaches no address of this computer** but its resolvers (`IPAddressDeny=` on the slice). Abstract sockets are not covered: that needs a network
  namespace, which a room for untrusted links would have to have.
- **The number 848** is in the sysusers file and in the unit's memory filesystems, and `13-apps.sh` makes the account. It is far below where packages'
  accounts are handed out, so it moves none and Amethystora-Layers need not know of it.
- Tests: `test-safe-room.sh` (the files, line by line) and suite `95-safe-room.sh` (a hostile program of the person's while an export is saved, read and sent).

### The Control app

Amethystora Control (`amethystora-control [page [entry]]`, **Control** in the app grid, `Super+Ctrl+Shift+C`) is
the window for Amethystora's own settings outside security: the theme, wallpaper and transition, the
window layout, widgets, the terminal's greeting and tools, games, Android apps, drawing tablets, the AUR,
web apps, the add-ons, the AI agent, the image and stream, developer mode, an image of one's own, the CPU
scheduler, the firmware, freeing space, the pools of disks, starting over, and the setup file. What it shows is one script,
`system_files/shared/usr/libexec/amethystora-control-list`: `ame control` prints it and the window asks
it for `--json`, so a setting added or changed there reaches both. Never write a setting into the window.

- **Every change is an `ame` command.** The script writes each command in plain words, so that the check
  in `20-tests.sh` for commands that do not exist sees them, and a setting no `ame` command reaches gets
  a recipe first. A command marked `terminal: true` opens in `amethystora-in-terminal`; every command
  that asks something, explains a risk or needs a password is marked so. One run directly has no
  terminal and must never prompt.
- **The window runs only what the list gave.** An entry's id and one of the values the list gave pick
  the command the list has for it, which `apps/control/src/backend.rs` runs as an argument vector. The
  only things typed in the window, a slider's number, a new widget's name and a repository to trust, are
  checked there first; the repository against `amethystora-trust-image`'s own expression, which
  `20-tests.sh` compares. The key is picked in a file dialog.
- **The list answers `--json` in under a second** (suite 80's budget): its command substitutions are bash 5.3's
  `${ cmd; }`, which fork nothing (`20-tests.sh` requires bash 5.3), and a slow reader runs once, in the background,
  with `read_in_background`.
- **Security stays in Security,** by the maintainer's rule: nothing in the script or the window runs
  `ame security`. The sidebar opens Security, Updates (whose switch automatic updates keep) and Backups
  (whose controls the backup keeps). The one exception, by the maintainer's choice of 2026-10-18, is the AI
  agent's root mode and lock (`ame agent root`, `ame agent lock`), which govern the agent rather than a
  security feature (see Agentic features).
- **The list logic is `apps/control-core`**, a crate without GTK, which the agent's `change` tool uses too,
  so that both change a setting the same way; Control only says each refusal in its own words.
- **Pools of disks** are the System page's Disks group: a `disks` entry with one row for each pool from
  `amethystora-raid status --json`, each with the actions the list gives it, which `backend.rs` runs with
  `pool(action, id)`. Every one of them is an `ame system raid` command in a terminal (`20-tests.sh`).
- **Reset settings**, before Start over, is `ame system reset-settings` (`/usr/libexec/amethystora-reset-settings`):
  the account's dconf, less its language, keyboard and accessibility, and the machine's `/etc` against
  `/usr/etc`, each saved first for `undo`. It keeps what the machine knows (`KEEP`) and everything Security
  sets: its `SECURITY` list is the watcher's `DRIFT_PATHS`, which `test-reset-settings.sh` holds it to, and a
  unit a security switch enables or masks goes in its `KEEP_UNITS`.

Its manual page is `control.md`, and each card links to its own section. The sidebar draws the same
wordmark as Security, and the app grid's icon is the tile `generate.mjs` draws (`amethystora-control.svg`).

### The Backups app

Amethystora Backups (`amethystora-backups [FOLDER | status]`, **Backups** in the app grid, **Open With**
on a folder in Files) is the home folder as it was at any hour the hourly snapshots
(`amethystora-home-snapshot`) or the daily restic backup (`amethystora-backup`) kept, on one timeline, and
putting back what was lost. What it shows is one script, `/usr/libexec/amethystora-restore`, run as the
user: `status`, `points`, `ls`, `versions`, `put-back` and `open`, each with `--json`. `ame backup
snapshots` and `ame security ransomware restore` take their lists from `points` too, and the security
report's `backup-runs` check reads `status`. Never work out a point, a path or a state in the window.

- **The window passes back only what the helper said.** A point is one `points` gave, a path one `ls` listed
  (or a folder above it, the folder the window was opened on, or the file `--versions=FILE` names, Files' Earlier versions),
  and a way to put back one of
  `keep-both`, `replace` and `skip`; each is an argument of its own. The helper refuses a path that
  leaves the home or starts with `-`, and puts back only inside the home.
- **Back in time** (`past.rs`, a button on Browse, no key): the same list in front of earlier points as windows receding, read by `ls`
  when a walk settles, put back keeping both. Put back and Look stay off until the list of the point shown has been read, and a
  folder is asked about first; leaving the view stops a walk.
- **Earlier versions** (R7-33, Files' scripts menu at version 4, key `earlier-versions`): `amethystora-back-in-time --versions -- FILE` opens
  the versions view on the file; the local snapshots are listed first and the whole answer follows, since restic's `find` over every snapshot held
  the page for minutes. **Keep this one too** is `put-back --keep-both`: it never touches the file. A Look at a version from a backup keeps a read-only
  copy in `~/.cache/amethystora-restore/look`, which `usr/share/user-tmpfiles.d/amethystora-restore.conf` ages out after a day through the account's
  own `systemd-tmpfiles-clean.timer` (`20-tests.sh` holds both; the folders stay writable so that tmpfiles can remove it), and the hourly snapshots
  keep it up to 14 days longer: the manual says so.
- **Nothing deletes.** Neither the helper nor the window runs `restic forget`, `prune`, `rewrite` or
  `key`, restore's `--delete`, or `btrfs subvolume delete`; `20-tests.sh` greps for them. Putting back
  adds what is missing and keeps a file that changed beside the old one (`name (2026-10-04 14.00).ext`)
  unless the window was told otherwise. Looking runs restic with `--no-lock`, so it works against an
  append-only repository; `restic mount` is not used.
- **The backup's controls stay here,** by the maintainer's choice: **Set up** runs `ame backup setup` in
  a terminal, the daily run is `ame backup on|off`, and **Back up now** starts `amethystora-backup.service`
  and follows it in the journal. The snapshots are a security switch: the window shows them and opens
  Security to turn them on or off. How often they are taken, whether the space they hold is measured, and which
  folders they leave out are root's too, and the Status page changes them (the maintainer's request of
  2026-12-01) by running `ame security ransomware frequency VALUE|sizes on|off|exclude add|remove PATH` in a
  terminal (`process::in_terminal_then`, read again when it ends), where the recipe says what it costs and sudo
  asks: a value of `backend::FREQUENCIES`, a folder of the home from the dialog, or one the list just read; never
  anything else, and nothing without the password.
- **What each leaves out.** The backup's list is the account's (`ame backup exclude`,
  `/usr/libexec/amethystora-backup-exclude`, `~/.config/amethystora/backup-excludes`, copied from the image's on
  the first change), which the Status page changes directly. The snapshots' is root's
  (`ame security ransomware exclude`, `/usr/libexec/amethystora-snapshot-exclude`,
  `/etc/amethystora/snapshot-excludes`, changed in a terminal with a password from Security's **Ransomware
  protection** page or Backups' Status page). **A folder left out stays where it is, as it is** (the maintainer's
  rule of 2026-12-01): nothing is moved, copied or converted, and adding or removing changes only the list. A btrfs
  snapshot cannot skip a path, so `amethystora-home-snapshot` takes it writable in `.snapshots/.taking` (root's,
  0700), empties each listed folder there without following a link on the way, keeps a read-only snapshot of that
  one at its name (a read-only subvolume cannot be renamed) and deletes the writable one. **On another drive each snapshot is
  received in the folder's `.receiving` (root's, 0700, as `.taking` is here), and what is kept is a read-only snapshot of
  it** (`send_one`, audit 2026-12-23): `btrfs receive` writes a subvolume that accounts could change until its stream
  ends, and the folder itself is the view at `/var/home/.snapshots`, which stays readable throughout and never holds
  anything writable. What a run cut short left in `.receiving` is deleted by the next; a `.receiving` that is not root's
  own refuses the send. Earlier versions made the
  folder a subvolume by moving it into `/var/home/.amethystora-snapshot-exclude` while they copied it, and one
  stopped half way left it there: `recover` (`amethystora-snapshot-exclude-recover.service` at every start while
  that folder or the list is there, and `add`/`remove` first) renames each thing back into its owner's home, to the
  path the journal's record of the command names (only sudo's "user : TTY=" and pkexec's "Executing command" lines,
  `_EXE` filtered, never a refusal or anyone's `logger`) or beside it (`Name (recovered …)`, `Name (copy, recovered
  …)`), never over anything and never deleting; what root had not handed over becomes the owner's (`chown -P
  --from=0:0`, inside the stage), and a copy that was a subvolume becomes a plain folder. What cannot be put back
  stays, safe: `recover --at-boot` (the unit) succeeds and says it in the journal, and `list --json` says `stranded`,
  which Backups shows with **Put it back…**. Lines are read normalized (a slash at the end, `/home` for `/var/home`,
  each once; a control character in a name is refused, so no name makes two lines). Such a subvolume stays one, left out either way; `remove` makes it a plain
  folder as its owner (setpriv), never root: a reflink copy beside it, `mv --exchange`, and the subvolume removed
  only when it lists the same, else kept and said; a run stopped after the swap is finished by the next `remove`
  or `recover`. Each snapshot logs how many files leaving the folders out deleted and how long it took
  (`/var/lib/amethystora/snapshot-pruned`), which the recipe, `frequency` below every hour, and Backups say when it is
  long; a folder of more than 100 000 files is warned about before it is left out. The watcher counts nothing under a listed folder and reads the
  hour in which the list changed as files moved, not deleted. **How often and their size** are
  `/usr/libexec/amethystora-snapshot-settings` (`ame security ransomware frequency|sizes`): a drop-in for the timer
  (`50-amethystora-frequency.conf`, none for every hour), said as systemd has it (`TimersCalendar`, `custom` when
  another drop-in decides), whose interval (`every`, cheap) the report's staleness follows, and btrfs
  quota groups, off until asked for: each snapshot's exclusive bytes and those of group `1/100`, which every
  snapshot joins, read from `/sys/fs/btrfs/<uuid>/qgroups` by anyone, and said only once btrfs counts them as
  consistent (turning them on waits for btrfs's first count, `rescan -W`, before any snapshot joins the group), never
  with simple quotas; `sizes off` undoes only what `sizes on` did (`/var/lib/amethystora/snapshot-sizes`: enabled, group), members out of the group first. All three are on the agent's never list but reading.
  `test-snapshot-exclude.sh` holds the helpers and the snapshot to stand-ins, suite 70 all of it on a real disk.
- **Where the snapshots are kept** (`ame security ransomware location`, `amethystora-snapshot-settings location|missing`,
  `/etc/amethystora/snapshot-location`: `path=`, `uuid=` of its file system, `missing=fallback|skip`). Everything that
  reads the snapshots keeps reading `/var/home/.snapshots`: with a folder named, `amethystora-home-snapshot` bind-mounts
  it there (nosuid, nodev), at every snapshot and at start (`amethystora-snapshot-location.service`, `--place`, which
  takes and sends nothing), and reaches what is under the mount through a private, non-recursive bind of the homes. A
  folder on the home folders' disk is snapshotted into directly. btrfs cannot snapshot onto another disk, so on another
  drive each is taken in `/var/home/.snapshots-sending` and sent (`btrfs send -p` the one before | `receive`), and only
  the latest stays there as the next one's parent (a read-only subvolume cannot be moved between folders, so the
  parent never moves); one received half (not read-only) is deleted and sent again, one the drive cannot match whole.
  A link on the drive by a snapshot's name is neither thinned out, deleted nor sent through, since the drive is known by
  its file system's UUID, which another drive can carry, and a folder that is no longer root's and written by root alone
  all the way (`own_way`) counts as not there (`unsafe` in the state). One run at a time takes and sends (`/run/amethystora-home-snapshot.lock`):
  a second waits for it, `--place` does not.
  While the folder is away (another UUID at its path, gone, or a send failing), `fallback` keeps taking them in
  `.snapshots-sending`, shown at `.snapshots` and thinned out but for the oldest, and `skip` takes none;
  `/var/lib/amethystora/snapshot-location-state` says so, and the report's `snapshot-location` check with it. A folder
  is taken only where no account can reach it (the maintainer's request of 2026-12-16): root's all the way and written
  by root alone, no link on the way, outside the homes, btrfs, empty or only snapshots; on another drive mounted at
  every start (fstab without `user`/`users`/`owner`/`group`, or a mount unit in /etc), never under /media or /run/media,
  never `user_subvol_rm_allowed`, and given `60-amethystora-snapshot-drive.rules` (`UDISKS_SYSTEM`, `UDISKS_IGNORE`),
  which the watcher accepts only as written for that UUID. The snapshots of `/var/home/.snapshots` move into a folder
  named; those of a folder no longer named stay there, said. Sizes are not measured on another drive (`elsewhere`).
  The agent sandbox hides the folder named and `.snapshots-sending`; the never list keeps all of it the person's.
  `test-snapshot-location.sh` holds it to stand-ins.
- **The last good backup** is the stamp `amethystora-backup` writes to
  `~/.local/state/amethystora/backup-last-success`. A daily run with none for 7 days is stale, which the
  window and the report's `backup-runs` check say. The security watcher runs as root, sees no account's
  backup, and does not notify about it.
- Déjà Dup is off `amethystora.preinstall`, and `20-tests.sh` keeps it off. An account whose Déjà Dup
  backed it up on a schedule is told once, after it is gone (`user-setup.hooks.d/19-deja-dup.sh`). There is
  no retire hook: a machine that kept Déjà Dup keeps backing up with it.

**Restore from nothing, and the other computer** (R7-55, R7-35; `plans/ui-ideas/r7/spec-keep.md`). `ame backup recovery-key` (`amethystora-backup-recovery`, the only place
that runs `restic key add`) makes a second key shown once and kept nowhere; `ame backup restore-from` (`amethystora-start-from-backup`, offered by the first look's **Have a backup?**)
brings files (through `amethystora-restore put-back`, which reads settings from `AMETHYSTORA_BACKUP_ENV` there and stays read-only), setup and Vault back with that key alone,
for a backup of the same home path. `ame backup other-computer` pairs two home computers (`amethystora-backup-pair`: six digits with a commitment, certificates each way) so that the
daily run also goes, as its own unit (`amethystora-backup-other.timer`, `amethystora-backup --other`), to the other one, which runs `rclone serve restic --append-only` over TLS 1.3 for
the computers paired (`ame backup store`); its two ports are opened in the home zone by the security switch `ame security backup-store`, off. The password and client key are sealed in the
Vault under `background` (`amethystora-backup-secret`, `/usr/lib/amethystora/backup-secrets.sh`) and never in a file. `never.rs` refuses all of it.

Its manual section is `backups.md`. The sidebar draws the same wordmark as Security; the app grid's icon is the icon packs' (`amethystora-backups`), with the tile `generate.mjs` draws (`amethystora-backups.svg`) for other themes.

### The Help window

Amethystora Help (`amethystora-help [wrong|changed]`, two entries in the Amethystora menu, `plans/ui-ideas/r7/spec-help.md`) is two
pages over two helpers, run as the user. What it shows is theirs, kept in memory while the window is open and never written; it
runs only what they gave. Never work a finding, a fix or a change out in the window (`apps/help`). **The rule for this window: it
says only what it has established, and a fix must not make things worse; where it cannot know, it says less.** The Manual's icon
stays on its launcher until a glyph is picked on a board. R7-36, R7-32 and R7-28 have **no key**: they wrap nothing and cost nothing
closed (two menu entries, a launcher, and on Browse a button); R7-61 is `show-me`.

- **Something's wrong** (`/usr/libexec/amethystora-wrong`, `topics`, `look TOPIC`, `--json`) reads until pressed, says what it found
  in a sentence and names at most one thing to press: a fix that is always an `ame` command it shows (`ame system sound`, `network`,
  `printer`, `power-mode`, `clean`...), never `ame security`, or **Open Security** on a page, which changes nothing.
  `test-wrong.sh` holds each topic to that. A fix that can end what is running (`ame system network reconnect`, `sound restart`) opens
  in a terminal, says what it ends first, and is never offered when nothing is wrong. **No internet** decides from NetworkManager's own
  connectivity first; only when that does not say the internet works it sends the router one ping, and only once that check has failed
  and is on it looks up the name NetworkManager's check fetches (`ConnectivityCheckUri`, `--cache=no`), never `amethystora.org` and
  never while the check is off. A silent router, a route with no gateway and an IPv6-only network are not causes. "Busy" is measured
  over a second from `/proc`, not `ps`'s lifetime average. The window and the manual say the ping and the lookup.
- **What changed** (`/usr/libexec/amethystora-changes`, `list`, `undo ID`, `--json`) has no record of its own: it reads the trash, the
  snapshots through `amethystora-restore` (and each one's dconf file, for the settings in its `SETTINGS` table, none of them a security
  setting or able to hold a command), Flatpak's history (the machine's: "was removed", not "You removed", unless the account's own trash
  says so), `amethystora-uninstall removed`, the deployments, what a reset saved and, while the agent's features and its tools that
  change things are both on, its records, each time. `undo` reads the list again, for the one source of that id, and refuses an id not
  on it. Undo only adds back: nothing replaced (`mv -n -T`), a file only to an ordinary place inside the home: no hidden folder
  or file in the path and not under `~/bin` (an allow list, `restorable()`; a trash entry's `Path=` is text anyone could write), an app only through
  `amethystora-uninstall undo` (a plain `flatpak install` brings it back empty), an installed app has no Undo, and neither has an app
  the agent installed, whose way back removes. A setting or theme whose value an older point also held is not offered again after
  its Undo. The agent's undoings are records with `of` (`act.rs`) and are not listed. A security line only opens Security, and nothing
  naming the duress feature is listed (`test-changes.sh`). Ids carry file names as percent-encoded bytes. `never.rs` refuses
  `amethystora-changes undo` (a button of the person's, by an id they cannot read); `list` passes.

### Pools of disks

`ame system raid` (`/usr/libexec/amethystora-raid`, run as the user, asking sudo for each step that
needs root) makes btrfs RAID pools from spare disks with one command, `ame system raid create`, and
replaces, adds, opens and forgets them. Its plan, done and tested in the VM lab on 2026-10-20, is
`plans/done/PLAN-raid.md`.

- **btrfs's own RAID, nothing installed.** Every layout is offered, each with its cost said first: two
  and three copies, raid10, raid5 and raid6 with btrfs's own warning, and combined. Metadata is raid1 on
  two disks and raid1c3 from three, never parity.
- **Nothing erases a disk it should not.** A disk is offered only when nothing holds it (mounted, swap,
  LUKS, md, LVM, a member of a btrfs or of a pool that did not mount, zram, read-only), and erased only
  in a terminal after `ERASE` is typed, with the list read again just before: there is no `--yes`, and
  `test-raid.sh` checks the filter and that nothing runs without a terminal.
- **A pool** is a GPT partition per disk named `raid-POOL-N`, LUKS2 under it unless the user said no
  (key in `/etc/cryptsetup-keys.d/raid-POOL.key`, one recovery key in every disk's slot 1), lines in
  `/etc/crypttab` and `/etc/fstab` with `nofail`, and the fstab line marked `x-amethystora-raid`, which
  is how the status knows of a pool that did not mount. A pool that lost a disk is mounted degraded only
  by `ame system raid mount`, never by itself and never in fstab. The line's `x-systemd.device-bound=no` keeps a pool
  mounted when a disk goes only while systemd can pair libmount's utab line with the mount: systemd mounts by UUID, the
  kernel names whichever disk btrfs took, and unpaired systemd unmounts the pool when that disk goes (unencrypted pools;
  a LUKS mapping outlives its disk). `amethystora-raid-mounts.service`, and its `.path` on `/run/mount/utab`, write each
  pool's line again under the kernel's name (`amethystora-raid mounts`, `mount --fake`).
- **One source of state:** `amethystora-raid status --json`, which needs no root (sysfs, lsblk,
  findmnt, `btrfs filesystem show` on a mounted pool, and what the services write to
  `/var/lib/amethystora/raid`). Control's Disks group and the check read it; its sentences are each
  reader's own. Security's report has no RAID check, by the maintainer's choice.
- **Watched:** `amethystora-raid-check.timer` (hourly, as root) reads SMART into `disks.json` and
  notifies, with an **Open Control** button, what changed since `last.json`, which is written only once
  somebody was logged in to tell. `amethystora-raid-scrub.timer` scrubs monthly on mains power and
  resumes a scrub a suspend cut short. Both are enabled in every image and skip a machine with nothing to
  watch (`ExecCondition=... present`).
- **The system's own disk** (R7-53, `amethystora-disk-health` and its hourly timer as root, `ame system disk-warning on|off`) reads SMART (`smartctl -n
  standby`) and says once per change that the disk is starting to fail, with the days since the account's last backup. Its switch is the timer: the
  read is the machine's, so there is no key and no line in the setup file. A disk of a mounted pool is left to `amethystora-raid check`, so that no
  disk is two notices' subject; a disk first read with bad sectors has them as its baseline; its serial is kept as a checksum. **It has no
  `ProtectClock=`**: a unit with any device allow rule may be shut out of the disks it does not name, which would leave the warning silently dead, and
  that could not be tried without a machine. `amethystora-raid-check.service` still has it and its `smartctl` is run in the lab by hand, not under the unit: look.
- **The system's disks:** `ame system raid mirror` converts an installer-made multi-disk `single`
  system to raid1 (2a). `mirror DISK` copies a system on one disk, laid out as the installer does it,
  onto a new disk at least as large (2b): an ESP of its own and a firmware entry for its shim, `/boot`
  made the RAID1 `md-boot` (metadata 1.0, so each half reads as ext4 and bootupd finds both ESPs through
  it), the root's LUKS with the same passphrase (its `rd.luks.uuid` written into every boot entry, before
  `/boot` is copied: ostree's `--append-if-missing` skips a key already there) and btrfs raid1. It then
  restarts once with `BootNext` on the new disk; `amethystora-raid-mirror.service` finishes only after a
  start that came from it (`BootCurrent`), and before `boot.mount`, while nothing holds `/boot`: the first
  disk's `/boot` joins the array, its ESP is pointed at it, fstab follows, and `amethystora-raid-boot.service`
  labels the mounted mirror for SELinux. Never on a sealed image.
- **Starting with a disk dead:** 64-btrfs.rules keeps a btrfs with a member missing waiting forever, and
  systemd will not add the policy (#36886). On a system over several disks, `amethystora-raid-boot.service`
  writes the boot menu entry **Start with a disk missing** into `/boot/grub2/custom.cfg`, between
  `amethystora-raid` markers, at every start and again at shutdown after ostree finalized an update: the
  default deployment's entry with `rootflags=...,degraded` and `rd.luks.options=...,nofail`, and a 5 s menu.
  Its `ostree=` stays the `/ostree/boot.N` link ostree wrote, the only kind ostree-prepare-root follows.
  The dracut module `amethystora-degraded` (initramfs only) marks the btrfs ready when, and only when,
  `rootflags` asks for `degraded`, and then has dracut's initqueue wait no longer for every `rd.luks.uuid`
  (crypt's `90-crypt.sh`, which knows no `nofail`): nothing mounts around a disk that is only slow unless a
  person chose that entry. `replace system` puts a new disk in its place (ESP, `md-boot` half and LUKS when mirrored).
- **A disk that comes back** has the old copies of what was written while it was away, which btrfs
  counts as errors: the check and the boot write the disks they see missing to `missing.json`, the status
  calls such a disk `returned` rather than counting errors, and **Put the copies back** scrubs, soft-
  balances, re-adds its `md-boot` half and resets its counters.
- `ame security disk-unlock` and the report's disk-unlock tile take the system's LUKS partitions from
  `amethystora-raid root-luks`, never the first LUKS device on the machine, which may be a pool's. On
  an image that is not sealed it enrols the TPM only with a PIN: there the boot menu and initramfs are
  plain files, and a shell from the boot menu or a look-alike LUKS volume changes neither PCR 7 nor 14.
  On a sealed image it binds PCR 12 as well (see Sealed images), and the PIN stays: no PCR measures the disk
  the signed system starts from, so a look-alike disk with its own `/etc` would start it.
  systemd 262 hardens the PIN with Argon2id and takes up to half of the memory for one disk, and the initramfs
  opens the system's disks at once: on several disks the recipe shares that half out (`--tpm2-argon2id-memory`),
  or the unlock is killed for want of memory and the start ends in emergency mode (suite 55 holds the sum).
  The watcher reads the LUKS header into `status.json` (`disk_unlock`), and the report's
  `disk-unlock-pin` check names a key set up without one.

### The transitions

Amethystora Transitions (`amethystora-transitions@arsslensoft.github.io`, written for this image and
kept in `system_files/shared/usr/share/gnome-shell/extensions`, not a submodule) reveals a new theme
or wallpaper with an animation, as swww does on Hyprland. It freezes the screen in GNOME Shell's own
`screenTransition` actor, which makes the background manager swap the wallpaper at once instead of
fading it, and once nothing has changed for 300 ms a GLSL shader opens the picture onto the new
desktop: a `Clutter.Effect` on that actor draws the frozen picture itself through a `Cogl.Pipeline`
(`vfunc_paint_node`, the actor's content texture as layer 0), never `Shell.GLSLEffect`, which GNOME 51 no
longer has. `amethystora-theme` calls `Hold` and `Release` on `/org/amethystora/Transitions` (on
`org.gnome.Shell`) around a theme switch so that it is one transition; a change to a watched
background or interface key starts one by itself, and the Dark Style toggle reaches it through
`screenTransition.run()`. The screen is never held for more than five seconds, and nothing is held
while GNOME's animations are off or a screen is shared (a frozen picture is drawn over the share guard's covers; a share that
begins ends a freeze at once). Its schema is in `/usr/share/glib-2.0/schemas`, for `ame desktop
transition`. `stage.paint_to_content` took a colour-state argument in GNOME 50 (unchanged in 51): check
that call before adding a GNOME to its `shell-version`, which `20-tests.sh` requires to claim 50 and 51.

### Widgets

Widgets are plugins (see Plugins), since 2026-11-06: the extension that ran them as the account's own code, `amethystora-widgets@arsslensoft.github.io`
(`runner.js`, `protocol.js`, `check.js`), is gone, and nothing is read from `~/.config/amethystora/widgets` or run unsandboxed. A widget is a
plugin whose manifest contributes `bar` or `desktop`; the six of the gallery and `hello` are `/usr/share/amethystora/plugins/amethystora.*`
(the image's own, read-only, added with a click and no administrator, so none may ask for `network`, `files`, `window` or `change`: `20-tests.sh`
and `apps/plugin-host/tests/shipped.rs` hold it), and `plugin-examples/` holds the ones that reach a service for an agent or a person to start
from (`ame plugin new ID EXAMPLE`). `amethystora-widgets` and `ame desktop widgets` stay as other names for `ame plugin` (`/usr/bin/amethystora-widgets`).
The `amethystora-plugins` skill documents the format for agents and `plugins.md` for users. A card on the desktop is drawn by Amethystora UI's
`deskwidgets` module from what the `plugins` module hands it (`desktopPlugins()`), and only while `ame desktop desktop-widgets` is on.

### The logo menu

The Amethystora gem at the left of the top bar and its menu of the system's tools is
`amethystora-logo-menu@arsslensoft.github.io`, written for this image in `system_files` (Apache-2.0), in place
of the Logo Menu submodule, which claimed no GNOME past 50 and shipped sixty-five other makers' logos.
It has no settings: its entries are one table in `extension.js`, each an app by its launcher's ID
(`Shell.AppSystem`, hidden while not installed, never installed from the click) or an argument vector,
never a command line. A middle click toggles the overview. Its labels are gettext in domain `amethystora`
(`po/`), and `20-tests.sh` fails on an app it names that no machine has, on a label a catalog leaves
untranslated, and on a GNOME its `shell-version` does not claim. `tests/vm/suites/26-logo-menu.sh` opens
each entry.

### Amethystora UI

`amethystora-ui@arsslensoft.github.io` (Apache-2.0, in `system_files`) is the desktop's own extension, replacing the
third-party ones one module at a time (`plans/done/PLAN-amethystora-ui.md`). Each module is `modules/<module>.js`, started
on its own by `extension.js` so that one that throws leaves the rest running, with its layout in
`stylesheets/<module>.css`, its keys (if any) in its own schema `org.gnome.shell.extensions.amethystora-ui.<module>`,
and the colours that follow the theme in `/usr/share/amethystora/themed/shell-<module>.css.tpl`, rendered per theme
and loaded by the `theme` module. A module carries only what was on in the image: no preferences window, and a key
only where an `ame` command, Control, the theme or the setup file writes it. The tiling is the exception, by the
maintainer's choice of 2026-10-24: it is to be as customizable as PaperWM was (below).

**A bus object of the shell asks who calls.** An app in a sandbox that may talk to any name the shell's connection holds
(a tray icon's) reaches every object the four extensions export, so each exported method `X` is `XAsync` bound to
`hostOnly` (`modules/lib/caller.js`) with no plain `X` beside it, which GJS would call instead; `build_files/shared/test-bus-guards.mjs`
holds that and names the few that ask in a way of their own, and `test-bus-callers.sh` asks a real object over a bus.

**It is a clean-room rewrite, and must stay one.** The extensions it replaces are GPL. Their behaviour was written down
as specs by agents who read them (`plans/amethystora-ui/spec-*.md`), and the code is written from those specs and
GNOME's own API only. Never read, copy or paraphrase an upstream extension's code, CSS, shaders or strings into it,
and never paste a GNOME Shell function's body into it (wrap the original instead).
`plans/amethystora-ui/IMPLEMENTERS.md` is the brief, and `plans/amethystora-ui/similarity-check.mjs` compares the code
with the upstreams' (it prints numbers only). Each extension a module replaces is added to
`user-setup.hooks.d/22-retire-extensions.sh`, with its version raised: accounts drop it from their extension lists and
lose its settings (and a cache folder it left), unless they installed it themselves.

**The modules after `connect`** come from the desktop plan in `plans/beyond/`: the maintainer's picks in `PICKS.md`
(2026-10-28, and round 4's on 2026-10-29), a spec per group (`spec-*.md`, `spec-r4-*.md`) and the brief
(`IMPLEMENTERS.md`). The ideas came from a third-party theme the brief says never to open, and no string, key, file, class,
command or page names another maker's product (`20-tests.sh` greps the dock's and present's files for such names). The
brief's rules hold for every one: idle costs nothing (signals and monitors only, connected only while a key asks), every
choice is a key of the module's schema read live, and every key has an `ame desktop` recipe with positional arguments
only, a Control entry, a manual section and, for one a person sets, a line in the setup file's tables (`amethystora-setup`,
`test-setup.sh`). Round 4's VM suites are `*-r4-*.sh` (34, 36, 43, 52, 53, 54, 67).

`MODULES` in `extension.js` is the start order, and the stop order reversed: `theme`, `style`, then `comfort` before
every module that moves something, the glass after the dock and the panel's modules it draws behind, `focus` last.
`20-tests.sh` checks it with greps of the lines `    ['name', Class],` (four spaces, one line each: write a new one
exactly so), each holding only which of a few modules comes first, so a module goes anywhere its own checks allow. Round
4's sit between `bezel` and `focus` in the order `captions`, `access`, `touch`, `present`, `deskwidgets`, `shelf`,
`desks`, `agent`, `quit`, `privacy`, and `power` between `today` and `dock`. `firstlook` comes right after `hints`.
Rounds 5 and 6 add `backupdisk` after `connect`, `bars` after `quick`, `audio` and `brightness` after `power`, `appgrid`
after `dock`, `typing` and `keys` after `emoji`, `windows` and `motion` after `tiling`, and `tools`, `rest` and `living`
after `privacy`; round 7 adds `guide` after `tools` and `found` right before `focus`.

**What keeps the shell up.** A screen lock disables the extension and the unlock enables it again: what must outlive a
lock (Later's and Mute's notifications, pinned captures, walk-away lock's count) is kept at module scope, outside the
class. Every `Gio.Settings` a module makes is kept and `run_dispose()`d on the main thread when it stops: one left to the
collector deadlocked GNOME Shell for good (GJS sweeping it while dconf's worker dispatched a change), and
`build_files/shared/test-settings-disposed.mjs`, run by `20-tests.sh`, refuses one a file makes and never disposes.
GNOME turns an extension on and off asynchronously, so an enable can come before the last disable has finished:
`enable()` stops modules that are still running first, a second `disable()` must not throw, and a deferred callback
(a later, an idle, an async search) checks that what it touches still exists. A shell entry that takes the keyboard
(the emoji picker, the search box) takes the window's input method with it. On close, call
`giveBackTextInput()` (`modules/emoji/paste.js`), or the window types without IBus until it is focused again. Mutter takes one pong for every
ping with the same timestamp, so give each window you ping a timestamp of its own (the force-quit list).
`20-tests.sh` also runs `node --check` on every file of our extensions, since one syntax error stops every module. A layer
put in the window group is lowered by Mutter's restack: put it back on `restacked`. A whole-screen effect is a plain
`Clutter.Effect` that copies each screen as it paints, as the colour filter is: an `OffscreenEffect` keeps its texture
between paints and shows a stale one after a partial redraw (Focus's desaturate fallback still does). Never read a paint
context's redraw-clip region from GJS (`get_extents()`, `get_rectangle()`: the shell dies on signal 11); testing it for null
is safe. `Clutter.Event.add_filter` never sees a press on a Wayland window: Mutter's filter takes it first. A new
`themed/shell-<module>.css.tpl` reaches an existing account only when its theme is applied again: raise `11-theme.sh`'s
version (17 for round 4, 23 for rounds 5 and 6, 25 with round 7, 26 with its second wave, 27 for plugins in Today, 28 for the terminal's lights). GNOME 51 dropped `St.BoxLayout`'s `vertical`: write `orientation`.

**What keeps the shell quick** (`plans/PLAN-shell-performance.md`; measured with headless shells on the iGPU, whose DRM fdinfo
gives the shell's GPU time). St matches every widget it styles against every rule and pays for each file too, and keeps
every style it worked out until its theme changes: `theme/stylesheets.js` hands St the modules', the theme's and the
clipboard's and logo menu's sheets as one file in the runtime folder, in the order that keeps St's precedence (of two
equally specific rules it keeps the one from the file loaded first), and a lock leaves the theme as it is, so that an
unlock finds every style still known. So every rule of ours is tied to a class a module takes off when it stops (none may
reach the lock screen), and no extension of the image ships a `stylesheet.css`, which GNOME unloads and loads at every lock
(theirs are `styles.css`, which `extension.js` loads; `20-tests.sh` holds both). A class changed on a mapped widget restyles
it and everything under it at once: give a widget its classes before it is shown (`glass/popups.js` wraps
`PopupMenu.open`), and change several of them in one call (`theme/classes.js`). Starting a program forks the shell (some 14 ms frozen): `quickspawn.js` makes every
`Gio.Subprocess.new` use `posix_spawn` (`INHERIT_FDS`), but one that merges its errors into its output (`STDERR_MERGE`: GLib 2.90's
`posix_spawn` path leaves such a child's standard output unwritable), and a module that makes a `Gio.SubprocessLauncher` passes that flag
itself, never with `STDERR_MERGE`. The glass's paint runs in JS on every frame: keep it free of settings reads, St lookups and uniforms sent unchanged
(`shader.update`), and keep a pane's inside on `glass_interior()`, whose terms must stay what `glass_color()` draws there
(`insets()` in `glass/effect.js` says where; suite 13 compares the two within one level). The windows' glass
(`glass/windows.js`, which costs Mutter its culling of what lies beneath) rests while UPower says `OnBattery`
(`comfort.onBattery` → `glass.windowsResting`; the maintainer's choice of 2026-12-02): on by default, solid on battery,
with no setting of its own; the panel's, the dock's and the popups' glass stays. **The glass's paint is native**
(phase 3): `apps/glass` (Rust, `libamethystora_glass.so` in `/usr/lib64/amethystora`) is an `AmethystoraGlass.Pane` GObject
that GNOME Shell loads through its typelib (`AmethystoraGlass-1.gir.in`, written by hand and compiled by `build-apps.sh` against
`mutter-devel`'s GIRs), using only Clutter's and Cogl's public C functions, never a class structure of Mutter's. `effect.js`
gives it what changed (the `VALUES` row, whose layout is the crate's `V_` constants: change both together, the pictures, the
two lens templates) and calls `paint()` once a paint; a banner's fade and a bare bar stay in JS, and so does everything when
the typelib is missing or `AMETHYSTORA_GLASS_JS` is set in GNOME Shell's environment. It runs inside the shell under
`panic = "abort"`: nothing in it may unwrap, index unchecked or block. A GNOME release rebuilds it (`20-tests.sh` loads it with
GJS), and suite 13 compares its paint with JS's. `priority.js` asks rtkit for a nice of -10 on the shell's main thread (Mutter's KMS thread already has
-15): under load it halved the overview's stalls; `AMETHYSTORA_SHELL_PRIORITY=0` leaves it. sched-ext added little on top of
that, so no scheduler is on by default.

The modules, and what each replaced:

- `theme`: the theme's `shell-*.css`, loaded again on every theme switch (what `amethystora-theme` wrote into the
  extensions' own settings before).
- `style`, the desktop styles (the maintainer's choice of 2026-10-24, from the design canvas of Hyprland-inspired
  looks: every variant, each theme's suggestion as its default, the account free to change it): `islands`, `floating`,
  `hairline`, `capsule`, `terminal`, `segments` and `neon`, the shape of the top bar, menus, quick settings,
  notifications, dialogs and prompts, OSDs, the switcher, buttons, controls, the dock and the windows. Its one key
  (`...amethystora-ui.style` `style`) is written by `amethystora-theme` from `~/.config/amethystora/style` (`ame desktop
  style`, Control) or the theme's `style.theme`; the module only puts `amethystora-style-<style>` on the shell's top
  group and marks the bar's buttons by place. Every rule is in `themed/shell-styles.css.tpl`, the applications' half is the
  shape of every control in one template, `themed/style-base.gtk.css.tpl`, filled by `render_templates` with each style's radii
  (`STYLE_SHAPE` in `lib.sh`) and followed by the style's own lines and glow (`style-<style>.gtk.css.tpl`; floating has none
  and leaves the applications their own corners), which `20-gtk-apps.sh` appends to both stylesheets. The glass takes each pane's corners from the
  surface's own `border-radius` (`radius: null`), so the stylesheet alone shapes a style; only the windows' corners and
  how the bar is glazed (`pane`, `pills`, `solid`, `bare`) are in the module's `STYLES`, which `20-tests.sh` holds to the
  `STYLE_SHAPE`. Floating is the desktop as it was. Each theme also names a font (`font.theme`, `ame desktop font`) and a
  monospace font (`mono.theme`, `ame desktop mono-font`), Fedora's packages or `09-fonts.sh`'s pinned copies from Google
  Fonts. See Colours in applications.
- `tweaks`, Just Perfection: animations at 0.6 through the shell's slow-down factor (never `enable-animations`), no
  workspace popup, no Activities button.
- `workspaces`, Space Bar: the six labels after the logo; rename only in its menu (the six stay six); the keys
  `Super+Ctrl+Alt+Left/Right` swap a workspace with its neighbour.
- `meters`, TopHat: a reading every 5 s that redraws only what changed; the process walk only while a menu is open;
  only interfaces with a device behind them count. A meter hidden in the bars' `layout` key reads nothing (`ame desktop
  top-bar meter`, Control's three switches, which are that key and no key of their own), and with all three hidden and
  the busy chip off there is no timer.
- `tray`, AppIndicator: the shell is the StatusNotifierWatcher and host, from the public SNI and dbusmenu specs.
- `search` and `fuzzy`, Search Light and Fuzzy App Search: `Super+Space`'s box over GNOME's own search, and app search
  that forgives typos, with Parental Controls' filter kept and nothing on disk.
- `screenshot` and `bazaar`, Gradia's and Bazaar's integrations: the drawing tools over GNOME's screenshot bar and
  Extract Text's hand-off to Gradia (`--ocr-file`); Uninstall and Bazaar's page in GNOME's app menu.
- `tiling`, PaperWM: windows side by side on a strip that scrolls to the focused one (`modules/tiling/`, the strip's
  arithmetic apart in `layout.js`). `enabled` in `org.gnome.shell.extensions.amethystora-ui.tiling` is the classic layout
  when false (`ame desktop layout`; an update leaves it as it is). Every other setting the spec names (gaps, focus
  frame, steps, open positions, focus mode, animation time, drift speeds, map, edges, gestures, top-bar icons, window
  rules in `winprops`) is a key of the same schema under PaperWM's own key name and the image's value, read by
  `modules/tiling/config.js` and applied live, and the extension's `prefs.js` (`ame desktop tiling-settings`, Control's
  **Tiling settings**) is the window for them, written fresh from the spec's description of the pages. The 100 keys
  in `...tiling.keybindings` are the spec's, 54 bound as the image ships and the rest empty for whoever wants them,
  the live switcher among them (`live-alt-tab*`, GNOME's window switcher with the window chosen drawn where its strip
  would scroll it, over a fog). With two screens or more each shows a workspace of its own (`modules/tiling/screens.js`; `settings.js`
  turns `workspaces-only-on-primary` off meanwhile, beside `edge-tiling` and `attach-modal-dialogs`, and leaves
  `dynamic-workspaces` the account's: with it on, `screens.js` wraps GNOME's workspace tracker's check so that a
  workspace a screen shows counts as kept alive, which leaves one to spare beyond the screens'. The image's are fixed:
  GNOME Shell's own override sets dynamic ones under `[org.gnome.mutter:GNOME]`, which beats a plain section in a
  session, so the image's are in that section of zz1 too, and `20-tests.sh` reads them with
  `XDG_CURRENT_DESKTOP=GNOME`; `tests/vm/suites/29-screens.sh` runs on four screens): GNOME's active
  workspace is the screen with the keyboard's, the others are drawn as live clones of their windows in a layer over
  the background, the pointer moving to a screen makes its workspace GNOME's (the key `screen-follows-pointer`, on as shipped; off, the keyboard stays where it is, the clones' layer takes a click or a touch that makes that screen's workspace GNOME's with the window under it focused, and a window being moved still brings the screen it is carried to), GNOME's slide is skipped but for a
  workspace no screen showed, and a workspace keeps its screen by connector (the screen of GNOME's workspace unplugged,
  the most recent one still shown becomes GNOME's); a workspace has one strip, on the screen showing it (`engine.strip()`
  ignores the monitor there). With one screen none of it runs. `workspace-colors`, `workspace-backgrounds` and
  `default-background` give a workspace a frame colour and a picture of its own (`backgrounds.js`, St widgets over
  GNOME's background that take no clicks); the glass still blurs GNOME's own wallpaper.
  A glide carries the speed the strip already has into the next one (a cubic from the place and speed it starts with,
  timed from the frame last drawn), so that keys pressed in a row and fingers let go never stop and start the strip;
  keep that when touching `engine.js`'s `layout()`. It takes a GNOME shortcut's combination only where one of its own collides with it:
  in memory for the keys it can wrap, and, for the four it cannot (`focus-active-notification`, `shift-overview-up/down`,
  `rotate-video-lock-static`, `TAKE_OUT` in `tiling/keys.js`), by removing the combination in dconf; any other shell or
  media key keeps what it holds (often the person's own choice) and the tiling gives the combination up in memory. It
  writes down what it took in
  `~/.local/state/amethystora/tiling.json` (`taken`), which `amethystora-setup-manifest` reads to keep the account's own value
  and the module gives back when it is off. The file is written with a copy beside it (`tiling.json.bak`) that stands in
  when it is missing or unreadable, and records that do not fit are dropped on load, so a bad file never keeps the
  tiling from starting nor a shortcut from coming back. A strip follows its monitor's connector, and one whose screen
  goes away is merged into the primary's. `21-retire-paperwm.sh` hands an account over from PaperWM once.
- `dock` and `glass`, Dash to Dock and Blur my Shell: the dock is GNOME's own list of pinned apps in a row at the
  bottom (`modules/dock/`), on the main screen unless `screens` says every, as the top bar is unless `every-screen` is
  on (the maintainer's choice of 2026-11-02); the glass the glass is a shader (`modules/glass/lens.glsl`) and a
  stylesheet, with no setting either. Each screen's wallpaper is blurred once into a texture the surfaces share (the top
  bar, the dock, menus, notifications, unfocused windows, the overview), drawn behind a surface by a `Clutter.Effect`
  with its own shader and never by `Shell.GLSLEffect`, which GNOME 51 no longer has (`20-tests.sh` fails on it in any
  extension of the image; the transitions draw their reveal the same way). The glass shows the wallpaper, not the window behind it. A module that
  draws a surface of its own tells the glass through `glassSurfaces()` and `surfacesChanged()`. An effect on an actor
  switches Mutter's culling off for it, so an unfocused window whose whole pane lies under another unfocused glass window
  loses its effect (`glass/windows.js`, recomputed on stacking, focus and size changes, never per frame). The dock's,
  the tiling's and the glass's colours are `/usr/share/amethystora/themed/shell-{dock,tiling,glass}.css.tpl`, from the
  theme's palette like every other module's, with neutral stand-ins in the module's own stylesheet for a theme not yet
  applied (`11-theme.sh` applies it again at version 10, keeping the account's wallpaper); `20-tests.sh` renders each for
  every shipped theme.
  An app's icon is grey while Flatpak updates it (`dock/flatpak.js`, the key `updating`, on), for Bazaar, `flatpak update` and uupd
  alike, none of which says so: read through folder monitors from what a pull leaves on disk, the app's name in the download's
  mountpoint `/var/tmp/flatpak-cache-*/<id>-XXXXXX` for the system helper's path, and in the staging folder's commit for a
  pull straight into a repository, with a check every 5 s only while something is updating, since a dead pull says nothing. It is
  only grey: never `updating`'s refusal to start the app, which an app says of itself.
- `connect`, GSConnect's top bar part: one icon, with the battery, while a paired phone is connected, and a menu to send
  files, send a link, ping and open the texts; the clipboard bridge. It only watches for the program's bus name, so it
  costs nothing while the phone link is off (see The phone link). Caffeine, never switched on, was dropped.
- `power` (on): the battery's health, cycles and heaviest apps in its quick-settings menu (`battery-details`), and a chip
  naming an app that kept the processor at 70 % for two minutes (`busy-app`), at most once an hour, on the meters' own 5 s
  reading; a terminal is never offered Quit.
- **While you play** (`power/playing.js`, `power/playingdata.js`, key `while-playing` of the power schema, off; `ame desktop while-playing on|off`, Control's Apps
  page beside Games, the setup file's `power` table, `ame apps gaming` offers it once; manual `games.md#while-you-play`, hand tests `tests/real/checklist/62-while-playing.md`,
  suite 77 with `gamemodestandin.py`). While the key is on the part watches only GameMode's bus name (`Gio.bus_watch_name`, never started from here) and **reads**
  `ClientCount` on its signals (`GameRegistered`, `GameUnregistered`, `PropertiesChanged`); UPower's `OnBattery` and the profile's `ProfileReleased` are followed only
  while a game counts, and no timer runs. While the count is above zero: banners are held as Present holds them (`pill.setPlaying` -> `Hold.setPlaying`, reason `playing`,
  the Hold draws no mark of its own; calls, alarms and urgent banners pass); the power mode is held on `performance` through the profile daemon's own hold (tuned-ppd here),
  on mains only, never on the battery, and not again for a game once the person changed the mode by hand; and `/usr/libexec/amethystora-metered playing on` writes
  `$XDG_RUNTIME_DIR/amethystora/playing` (`PID EPOCH`), which makes the account's timed backup, the backup to the other computer and containers' upgrade wait (a backup to
  this machine's disk too) while that pid is still `gnome-shell` and the mark is under six hours old: the cap is counted from the mark's own time, so a game that never
  unregisters cannot stop them for good. The system update and the whole-machine scan are never held (root must not take a file an account writes as a reason to delay
  updates), and a run a person started never waits. A timer skipped meanwhile is remembered (`playing-waited`) only when the game alone held it (one a metered connection or Get me through holds keeps their stamp and week and is not remembered), and started when the game ends (`playing off ended`: the last
  game leaving, GameMode leaving the bus, Let them run, the key off) only if those timer-side waits (`wait_other`) would let it run then, since a skipped daily timer would not try again before its next day; the containers' upgrade started so is told (`playing-waited/started-containers`, removed by `done`) to make `amethystora-pkg`'s own network, battery, load and memory checks as its timer's run does. The helper's `on`/`off` runs are queued one at a time (`makeQueue`, module scope), so an `off` never overtakes the `on` before it. The key turned off during a game is an end like the game's (`Playing.keyOff()`, told by `power.js` just before it stops the part); a lock and the shell's end give
  everything back without starting that (`playing off`); the unlock reads the count again. The pill's `playing` activity is a MARK after `through` in `ORDER` (never the
  bubble; `test-pill-logic.mjs`); its card says only what is held and offers **Let them run**, which keeps everything given back until the count has been to zero once.
  `modules/power` may start one program (`amethystora-metered`, `20-tests.sh` holds it to one `Subprocess.new`). The name's owner is not checked: any program of the account
  can hold the account's own banners and backup for six hours, which is bounded and its own.
- `workspaces/putaway.js` and `pill/putaway.js` (R7-34, `put-away`, on; `plans/ui-ideas/r7/spec-keep.md`): **Put this workspace away** in the workspace
  menu asks in the pill (`putaway`, then the mark `putaway-kept`, a MARK), closes the windows the way their close button does and seals the list (a saved set's
  shape, at most eight: names and app IDs, never a title or file) in the Vault (`modules/vault.js`, purpose `put-away`) into `put-away.avs`. The Vault is asked only
  after a click; closed or not set up, it stays in memory (module scope) and the card says so. `power/charge.js` (R7-70, `charge-by-leaving`, off): the battery
  waits at UPower's charge limit overnight and is released 75 minutes before the leaving time learnt from the person's own unplugging (sealed `charge-pattern`, the time
  itself in memory only, so a restart charges fully); the keeper outlives a lock, a hold this part made is taken off when it ends, a limit the person set is never touched
  (`amethystora-charge-limit support` reads sysfs, UPower is the actuator). A new file there keeps `modules/vault.js` as the one way to the Vault from the shell and
  `amethystora-vault-keep` from a script.
- The pill's **Later and Mute** (`pill/later.js`, on; `later`, `later-times`): a snoozed notification stays in GNOME's
  list, marked seen, and comes back as GNOME's own; a mute holds an app's banners as quiet does. Everything held is in
  memory, GNOME's Do Not Disturb is never written, and calls, alarms and urgent banners always pass. **What's new**
  (`pill/whatsnew.js`, `whats-new`, see The manual) says an update once, from the version an account saw in
  `~/.local/state/amethystora/whats-new.json`; a new account or a rollback says nothing. **Getting set** (`today/getting.js`,
  `getting-set`) ticks a young account's first steps by what the machine says, never by a click.
- The notification list's round 8 and 9 parts (group notify, held by `test-notify-logic.mjs`): **who dismissed** (`pill/dismisshub.js`, `pill/dismissed.js`)
  wraps `Notification.prototype.destroy` only while a listener wants it, and a person's dismissal is the one that names `DISMISSED` itself (the message
  list's close, Delete, Clear): an activation, an action button, an expiry and a source going away end with the default reason or their own, so nothing
  is counted for them; with no listener GNOME's own method is back. **Just dismissed** (`pill/justdismissed.js`, `just-dismissed`, on): the last five a person
  closed, ten minutes, title/body/app in memory at module scope only (the lock keeps them, any other disable forgets them, never written or logged),
  under the list's scroll with Open (a GTK app's `app.` default action, else the app); one timeout while something is kept. `pill/listrow.js` is the one look of Later's,
  Muted's and its rows.
  **Quiet what you always ignore** (`pill/quietignored.js`, `quiet-ignored`, offered/off): a person's dismissals count in `tally('pill')` as `unopened-WEEK` per policy app id
  (never a title; earlier weeks forgotten), and at twenty in a week, once per app ever (`quiet-asked`), a notification of ours asks; **List only** sets GNOME's own
  per-app `show-banners` and `enable-sound-alerts` false and nothing else.
  **Notifications from the keyboard** (`pill/keyboard.js`, the keys schema's `notification-mode`, `Super+'`, bound by `keys.js` only while it names a key): a modal card made by the
  press (nothing exists while it is closed, no timer) on GNOME's newest notification; Enter activates, R presses the notification's own Reply button else activates it (GNOME 51
  has no inline reply, so typed words never pass through the shell), Delete and Shift+Delete dismiss as a person (they reach Just dismissed), Up/Down/Esc. On a layout where
  Super+' lands on another shortcut (fr, be, ara and ~50 more: `lib/keylayout.js`) `notification-mode-alt`, Super+K, is bound in its place (R9-01).
  **Saved, and where** (`pill/saved.js`, `saved-where`, on, a part of the live pill): `Gio.FileMonitor`s on `recently-used.xbel` and each Flatpak app's own, read async 600 ms after the last event; a bookmark added since the last read, of a
  file in the home outside hidden folders, born (else modified) within two minutes, is named in the pill with Show (`FileManager1.ShowItems`); only the newest `added` time is kept, never a name. No drag: the shell cannot source one.
- `captions` (off): live captions of what apps play, made on the machine by `/usr/libexec/amethystora-captions` (Fedora's
  `gst-vosk`; nothing in its pipeline writes or sends the sound, which `20-tests.sh` greps for). `ame desktop captions on`
  asks, then downloads Vosk's small English model once, pinned by SHA-256, into `~/.local/share/amethystora/captions`
  (`amethystora-sends` names it from then on). It listens only while an app's stream plays, never while the screen is locked,
  and a valve stops recognition after 2 s of silence; while words show, a full-screen window is composited. English is the
  first one fetched; `ame desktop captions language LANG` picks another, and dictation (R5-38, under Later below)
  hears through the same engine.
- `access` and `touch` (each part off): colour filters (`filter`, `filter-on`, `filter-strength`), the reading ruler
  (`Super+Ctrl+R`) and read aloud (`Super+Ctrl+S`); touch mode and the pen's ring of tools (`Super+Ctrl+P`, or the pen's
  button once `ame desktop touch pen-button on` set GNOME's stylus action). The board's `Super+Alt+R` and `Super+Alt+S` were
  taken (the tiling's, GNOME's screen reader), and `20-tests.sh` fails if anything else binds the three. The filter is one
  effect on `global.stage`, so that Zoom and every screen go through it, a 3x3 matrix in linear light (Machado, Oliveira and
  Fernandes, 2009) in one pass per screen; another module lays a matrix over it with `access.setExtraMatrix(id, matrix |
  null)`, which Focus's grey uses, so the two multiply rather than fight. An HDR screen, or one the GPU cannot copy, is left
  unfiltered and the person told once; screenshots keep the apps' colours. Read aloud gives each sentence to `spd-say` on
  its standard input, never its command line.
- `present` (offered, off) and the screenshot's **thumbnail** and **pins** (`capture-thumbnail`, `capture-pin`, on):
  presenting keeps the screen awake through gnome-session's idle inhibitor and holds banners through the pill's hold;
  Scribble is `Super+Alt+D`. Up to six captures pinned above the windows, in memory only, blurred while the screen is
  shared or recorded.
- `deskwidgets` (off): see Widgets.
- `shelf` and `desks` (off): the shelf (`ame desktop shelf off|edge|shake`) is the Shelf app's window, which the module
  places, keeps above and on every workspace, and recognizes only by the shelf's own program; the first drop is read by the
  shell and handed to `amethystora-shelf take` on standard input, within limits `20-tests.sh` holds to `model.rs`, items
  stay in memory, and dragging one out offers a copy. A desk (`ame desktop desks`) is a set of screens known by maker,
  model and serial (and Thunderbolt devices): the sound output, the dock's place, a Focus profile (through Focus's own
  `pick()`) and the power mode (power-profiles-daemon's `ActiveProfile`, left alone while a hold is on) come back there,
  with a card the first time and Undo after. `~/.config/amethystora/desks.json` (0600, with `.bak`) never reaches the setup
  file, which carries only the two switches.
- `agent` and `quit` (on): see Agentic features.
- `guide` (`show-me`, on; `ame desktop show-me`): the Manual's `[Show me](guide:ID)` calls `Start(id)` on `/org/amethystora/Guide`, and a
  ring and a card walk the steps of `modules/guide/guides.js`: a name in `guide/targets.js`, or a button of an app by its English
  message, which the app itself looks for on `/org/amethystora/Where` (`apps/common/src/where_is.rs`) in the session's language, from
  the window's corner: GTK's accessibility tree leaves every padding out of its positions, so it cannot say. Any program of the account
  can ask, so the app answers only a name in its own `locale/en.json`, only for a label on a button, and only the part in view.
  The shell asks again every few seconds while a step shows, draws nothing while the app has lost the focus, and brings the Manual (which
  minimizes itself when a guide starts) back whichever way the guide ends. It presses nothing, and a step it cannot find says its words
  and leads back to the page. `check-guides.mjs` holds every guide at build time as `check-manual.js` does links: add a guide with its
  link in the page.
- `privacy`, after the modules it reads (`connect`, `pill`, `quick`, `meters`): the **share guard** (`share-guard`, `blur`
  by default, or `card`) covers the windows of `share-guard-apps` (Notes, Security, Backups, Help, Vault, the password managers) and Files
  in the Private folder while the whole screen is shared, from Mutter's first handle, and uncovers only once Mutter's
  screen cast service says every stream is a window's; the **shield** (`shield`, a tile by default) is described under
  The Security app; **network by app** (`network-apps`, off) lists in the network meter's menu, only while it is open, the
  account's own connections by app, naming an address only from what systemd-resolved already knows (`NO_NETWORK`).
  Walk-away lock is a security switch (The Security app). Beside it, Files' scripts menu has **Copy without hidden data**
  (`24-files-menu.sh` version 2): `/usr/libexec/amethystora-clean-copy -- PATH...` has `mat2` clean a copy in a private
  folder and moves it beside the original as `NAME (clean).EXT` with `mv -n`; paths come from argv only, never
  `NAUTILUS_SCRIPT_*`, and a PDF is cleaned in mat2's light mode, which keeps its text (`mat2`, `perl-Image-ExifTool`).
- `emoji` (`Super+.`): `[org.freedesktop.ibus.panel.emoji]` `hotkey` is empty in `zz1-amethystora-modifications`,
  since IBus reads a text field's keys before Mutter's bindings and would take `Super+.` and `Super+;` for its own panel.
- `firstlook`: Pick a look (`amethystora-control welcome`) is started from a unit by `user-setup.hooks.d/25-first-look.sh`, so
  it has no activation token and opens behind, under the overview and GNOME's welcome dialog of a first login. The
  module activates it once the person is free: at once, or when GNOME's dialog closes. It never does over a window the
  person chose, an app launched from the overview, or the Tour. It is armed only where the hook opens the page (a home
  under a day old with no `first-look.json`), and it knows the page by the hook's command line, which `20-tests.sh` holds.

- `hello` (`greet`, on; `plans/ui-ideas/r7/spec-first.md`), after `firstlook`: a new account's first login says hello in each language Amethystora
  speaks, then goes on. A layer of the shell in `uiGroup`, never a window, so that it changes nothing the first look relies on: it holds the
  keyboard with `pushModal` as a modal dialog does (`SYSTEM_MODAL`), which firstlook's `_free()` already waits for, over GNOME's welcome dialog, and any key,
  click or touch gives it back at once. The dialogs already open under it (`modalDialogGroup`) are unseen until it ends: through the dim, GNOME's
  welcome stood behind the words and was taken for the thing to close. Who is greeted is the hook's own rule (a home under a day old, no `first-look.json`) with its plain mark `hello.json`.
  The words are pen strokes written in `branding/hello.mjs` (`node branding/hello.mjs`), each a picture of three measures, when the pen gets here, ink and
  glow, read by one small shader whose one uniform a frame sets; add a language there and in the module's `WORDS`, and `test-hello.mjs` holds them to `po/`.
  Reduced motion stands the words still together (loaded small, at 405x189: five pictures stay under the 2 MB a module may hold; each effect lets go of its picture
  with its word). The Soft set's chord is the `sounds` module's, as at every login. The layer is named `amethystoraHello`: the transitions' `_freeze` declines
  while it is up (a theme set under it shows at once, a frozen picture never covers it), it waits for the gem flight's sky (`amethystoraRevealCover`) before it opens, a
  dialog taking the key focus from under it ends it, and `Show()` does nothing while a modal other than the overview is up.
**Round 7's pill** (`plans/ui-ideas/r7/spec-pill.md`; `tests/real/checklist/60-r7-pill.md`; `build_files/shared/test-pill-logic.mjs`). Two at once: `activities.second` sits beside the first as a bubble, a child of the pill since `PanelMenu.Button` lays out only its first child; a call and a recording come first in `ORDER` and keep the place alone (Present too when it is first; something the system puts right after them, like a flat battery, is no `ALONE`) and `MARKS` are never the bubble. An activity may give `short`, `progress` (a ring round its place), `beside: false` and `showing(seen)`: a new activity adds one line to `ORDER` and needs none of them. Every plate motion is two edges from the pill's middle, so that one activity travels as it always did; `pill/spring.js` carries the speed across a change of mind. `pill/moving.js` keeps a suspend inhibitor through a lock in a keeper at module scope, since walking away is the point; every item ages out (`agedOut`) and the hold is given up after twelve hours, so nothing keeps the machine awake for good, and the inhibitor reaches logind as `block-weak`, which the user's own Suspend ignores. `pill/levels.js` (the key `music-bars`, off until a GPU shows it costs under 1% of a core) is `pw-record` on the player's own stream (never another's) in a scope, read from a 150 ms timer, only while the bars are mapped and the screen is not blanked nor the computer on its battery, with `node.dont-fallback` (`test-levels.sh`) and calling itself GNOME's level meter so that it is no microphone. `pill/code.js` copies with `St.Clipboard`, and `Symbol.for('amethystora.clipboard.secret')` names that text for Amethystora Clipboard and the phone link's sending, which refuse it: GJS cannot subclass `Meta.SelectionSource` (it stops the whole extension at import), and `Meta.SelectionSourceMemory` used from JS brought the shell down. The shell reads no text: the phone link's program finds the code (`apps/connect/src/codes.rs`) while `org.amethystora.Connect` `codes` is on and sends the signal `Code` with the digits alone. That key is never in the setup file and is on the never list in every spelling (`ame`, `gsettings`, `dconf`). A bar that moves with sound is set, never eased: an ease asks for every frame.

**Round 7's other groups** (`plans/ui-ideas/r7/spec-<group>.md`, the checks in `tests/real/checklist/60-r7-<group>.md`; where a spec and the
code differ, the code is right). What must outlive a screen lock is at module scope, as above. **Not built:** R7-04 (a command's progress in the
pill): Fedora 45's kitty (0.48) draws OSC 9;4 progress in its own window and tab bar only; the documented way out, `on_program_status_change`
(OSC 7501), is kitty 0.50 (see the later group, below). R7-47 (reading the screen in another language, with Bergamot) was kept out on
2026-11-02 for its 20-minute build stage and its missing Chinese, Japanese and Korean, and was built on 2026-11-06 with the stage moved off the
image: the translator is compiled on the person's machine when they ask (see the later group); Chinese, Japanese and Korean are still out.
- **Find** (`modules/search/`, `/usr/libexec/amethystora-file-find`). *Old words* (R7-49, `old-words`) matches a table of word lists, each one
  gettext message with alternatives split by `|`, to a thing here, and **no string names another maker's product**: of other systems' names only
  `task manager`, `control panel`, `recycle bin` and `print screen` stay, and `test-search-words.mjs` (which reads the four catalogs too) and
  `20-tests.sh` fail on more. It never installs a missing app. *Files by what you remember* (R7-60, `remembered`) sends what its rules read
  (kind, period, size, name) to the helper, a Python process on Tsparql, as JSON on **standard input, never an argument** (an audit log keeps
  command lines); the SPARQL has nothing typed in it. A word alone, more than 16 words, or a date read two ways is no question and the search
  goes on as usual; an installed app whose name starts with what was typed keeps Enter from both providers. **`~/Private` is out of the index**:
  Fedora 45 indexes the whole home, mount included, so `Private` is in localsearch's `ignored-directories` in zz1 (`20-tests.sh`), the query
  leaves it out and the answer refuses it again. No file name goes to a log: a failed open logs an error number only. R7-62 is round 4's
  `windows/hold.js`; only the Emoji row and the board's words were added. Under them the card has the shortcuts of the app in front
  (`windows/appkeys.js`, its data in `appkeysdata.js`, `test-app-shortcuts.mjs`): a JSON file an app in `/usr/share/amethystora/shortcuts`
  (one of the same name in `~/.config/amethystora/shortcuts` takes its place), whose labels `check-translations.js` puts in `po/`, and
  kitty's keys from its real `map` lines (the image's `kitty.conf`, the account's, their includes), read asynchronously when Super goes
  down and again only when a file's time changed, a regular file on a real file system only, in pieces up to a size, a lookup given up
  after 3 s (a pipe must never hold the shell). Ptyxis's rows follow its `org.gnome.Ptyxis.Shortcuts` (`"gsettings"`). A kitty key added
  to `kitty.conf` needs its action in `shortcuts/kitty.json` to show.
- **Files** (`tools/opener.js`, `tools/room.js`, `bazaar.js`). **`amethystora-flatpak-ask`** installs and removes through a libflatpak
  transaction because `flatpak install -y` and `--noninteractive` both have the system helper ask polkit with interaction off (seen on the bus):
  no password prompt can ever appear. `amethystora-open-anything`, `-uninstall` and `-free-space` use it, and so must any new helper that installs.
  *Anything opens* (R7-40, `open-anything`): `build.sh` runs `open-anything-types.py` after dx, which writes the kinds nothing here opens into
  `zz-amethystora-open-anything.desktop` and runs `update-desktop-database`. **The launcher's `zz-` is load-bearing**: that command sorts a kind's
  list by launcher name and GIO takes the first, so an app added later (a layered package, a derived image) must sort before it; Flatpak's exports
  come first anyway. Off is a hidden entry of the same name in `~/.local/share/applications`, and the card's object leaves the bus. A row says
  whether Flathub verified its maker before the click, and never calls an app free. *Uninstall means gone* (R7-41, `uninstall-takes-data`): the
  data goes to the trash (`Gio.File.trash` of `~/.var/app/ID` and nothing else; never `rmtree` or `--delete-data`, `20-tests.sh`), the app's
  permissions are reset, and `amethystora-uninstall undo` brings the data back (a plain install brings an app back empty; permissions are asked
  again). *Never out of room* (R7-58, `offer-room`) replaces GNOME's low-space notice, found by urgency, transience and its drive icon, only when
  `amethystora-free-space` says a disk is low and 200 MB can go. One click clears only what lies on a low disk: runtimes (the machine's only on a
  machine with one account: one account's `flatpak uninstall --unused` takes a runtime another's own app needs), Homebrew's cache, `podman image
  prune -f` (never `-a`, never volumes), closed Flatpak apps' caches, thumbnails, and trash older than the account's own `old-files-age`, never
  under 30 days and none with housekeeping off. The home part stays in the hourly snapshots for 14 days, so the result is what `statvfs` gained,
  never the estimate. *Earlier versions* (R7-33) is Backups' versions view (see there). R7-29 builds nothing: GNOME's previewer is on the Flatpak
  list and sees the home only, so a file on a USB stick does not preview; widening that is the maintainer's, and `20-tests.sh` keeps the app listed.
- **Sturdy** (`power/flat.js`, `desks/layouts.js`). *A flat battery loses nothing* (R7-54, `flat-battery`) fires only on a fall through 3% during
  this shell's run (a gauge that always reads 0 never closes a working laptop; a UPS is left alone), keeps the open apps and closes through logind.
  **Close now does not save an app's work and must never say it does**; **Not yet** has `flat-hold` (`Super+Shift+N`), bound only while the card
  shows. `flat` comes right after `call` and `recording` in `ORDER` (their controls are only in the pill; `20-tests.sh`, `test-pill-logic.mjs`).
  *Screens come back as you left them* (R7-46, `desk-windows`) keeps in `desks.json` `layouts` app IDs and numbers only, never a title (`20-tests.sh`
  greps `get_title`); `seen` is a counter of visits, not a time, so no habit is on disk; writes go through one queue guarded by the file's etag, and
  the key off by any route deletes the layouts. The update that does not start is R7-52, under The Updates app.
- **Screens** (`desks/sizes.js` with `desks/sizeslogic.js` and `desks/sizesdbus.js`; `quit/unsaved.js` with its logic and dbus files; round 8). *The right size on every
  screen* (R8-07, `desks screen-sizes`, on, a part of Desks like R7-46) offers a scale to a screen connected for the first time, on one card on that screen (Smaller, Keep,
  Larger), from its real size (`GetResources`, never `GetCurrentState`, which has none on GNOME 51: `width-mm`, `height-mm`, `connector-type`, the EDID's CEA block) and kind,
  and brings a kept scale back with the screen. **A dock sends bursts of `monitors-changed`**: the signal only restarts a 400 ms timer, an identical layout (each real
  screen's key and scale) is skipped, Mutter is asked only when a screen needs a card or its kept scale, and the one actor is the card. The only write to Mutter is
  `ApplyMonitorsConfig` as the *temporary* method (no GNOME countdown, nothing in monitors.xml), built from the state as it is with the other logical monitors moved by the
  change of this one's size and the whole checked as Mutter checks it (`planScales`; if it cannot be made valid nothing is sent), at most three in a minute counting the card's previews, and **none while GNOME's "keep these display settings?" is waiting** (any apply cancels its countdown and Revert with it: `sizesapply.js`'s gate, the shell's `confirm-display-change`; a change of a screen that stayed is learned only after a confirmation was asked, i.e. made for good; one without it, Mutter putting a layout back or a person's temporary `gdctl` change, is neither learned nor put back, and a kept scale comes back only when the screen appears), none that would end a monitor's lease;
  `20-tests.sh` greps that no other DisplayConfig method is called. A screen is its maker, model and serial, and its connector too where the serial says nothing (two LG monitors here
  share one, the laptop panel has none), kept as a 12-hex hash with its scale and the day, in `~/.local/state/amethystora/screens.json` (Plain, 0600, 64 screens, read through `lib/recentlist.js` with a 64 KiB
  limit); screens there at the start are learned as they are, never asked about, and a scale the person sets in Settings is the one kept. Off forgets the file.
  *Nothing unsaved at shutdown* (R8-21, `quit unsaved-shutdown`, on) extends GNOME's end-session dialog (`Main.endSessionDialog`, `opened`): below its list, each app that holds a
  logout inhibitor gets its reason in its own words, its windows as `Clutter.Clone`s and **Show**, which only ever **cancels** the dialog and activates the app's most recently
  used window (the next at each press, in memory); `GetToplevelXid` is gone in GNOME 51, so it is by app, never "this window". The inhibitors are read with four async
  read-only calls, each ended within 1.5 s and when the dialog closes; nothing is written or read from a file, nothing is held, and the dialog's own countdown and buttons are
  not touched, so a logout is never later because of it. It never answers the dialog (`20-tests.sh` greps `_confirm`, `emit_signal`).
- **Truth** (`tools/reach.js`, `pill/stick.js`, `power/slept.js`, `/usr/libexec/amethystora-sleep-report`): **say less where the machine cannot know**.
  *Is it me or the internet?* (R7-37, `network-reach`) runs only while a Wi-Fi or Wired menu is open: one ping to the router, and the name lookup is
  NetworkManager's own connectivity-check address, read from it and only while that check is on (`20-tests.sh` fails on a host written into
  `reach.js`); a router that drops pings is not blamed, and a connection that is not NetworkManager's primary is asked about the router alone.
  *A USB stick that tells the truth* (R7-38, `removable-writes`, `stick` in `ORDER` after `hello` and before `reading`, held by `test-pill-logic.mjs`):
  per-device dirty data is not readable without root, so **"All on" is said only when a `sync -f` moved no sector of the disk, the machine's dirty
  data has not risen across it, and `amethystora-what-uses` finds nothing holding it; never on a FUSE file system (ntfs-3g's `syncfs` does not
  flush the device), and a sync that hangs or an unreadable input says "Still writing"**. Percentages say "about" and never fall; one `sync` per
  disk, 60 s at most. Its `timeout_add_seconds` ticks (15 s, 30 s when calm, only with a writable removable disk mounted and someone at the
  computer) are the accepted exception to "no timers while idle". *What happened while it slept* (R7-39, `sleep-report`): the module subscribes to
  `PrepareForSleep` at module scope (a lock stops the extension) and reads the battery before and after; the helper runs only on a large loss.
  **It never names the key or mouse the person woke it with**: a wakeup source that fired at or within 10 s of the last wake is left out and no Stop
  is offered for it; with no readable journal it says nothing is known, never "nothing woke it"; USB hubs, controllers, the lid and the power button
  are never named, and the helper itself refuses to stop them. Stopping a device (pkexec, `org.amethystora.wake.policy`) writes
  `/etc/udev/rules.d/90-amethystora-wake.rules`, which the watcher accepts only in the helper's exact line shape; the way back (`ame system
  wake-device`, Control's System page lists each stopped device) never depends on the notice. What was said is salted checksums in `~/.local/state/amethystora/sleep-report.json`.
  The disk warning (R7-53) is under Pools of disks.
- **Devices** (`pill/printing.js`, `pill/through.js`, `quick/sounding.js`, `quick/tv.js`). *Playing now* (R7-57, `sounding-apps`) learns which
  streams are paused from `pactl`, not Gvc (it reports every sink input as invalid), and never listens to a stream's level, so there is no
  "loudest"; a portal's app id is a program's own say-so. *Printing that talks* (R7-59, `printing`; `printing`, then `printing-stuck` after `update`
  in `ORDER`): `com.redhat.PrinterSpooler` signals count only when the bus says root sent them (any account can send them), at most 16 jobs are
  followed, one `ipptool` asks for all of a printer's jobs, polling stops after 10 minutes unchanged, and `jobs-state.test` asks for no job name or
  owner (`20-tests.sh`), so a document's name never reaches the shell; a printer name starting with `-` is refused. `connecting-to-device` is normal,
  not "offline". *Get me through* (R7-45, `get-through`): it **gives everything back whatever happens**: the brightness before and after goes in
  `~/.local/state/amethystora/get-through.json` (plain), put back at the next start if the shell died, UPower's `OnBattery` and the power saver's
  `ProfileReleased` are followed through a lock, and the screen is not dimmed during a call, a recording, a share, or while a microphone or camera is
  in use. *Send to the TV* (R7-43, `send-to-tv`) is offered and off: it installs GNOME Network Displays from Flathub after a click (`tv.js` never
  names flatpak, `20-tests.sh`), and `ame desktop send-to-tv setup` says first what the app reaches (firewalld's configuration, readable without a
  password, NetworkManager, Avahi) and that nothing was seen working with a real TV. **The firewall zone Miracast wants (`P2P-WiFi-Display`) stays
  out of the image**: a new firewall path is Security's, the maintainer's; the tile never says "Sending your screen", which it cannot know.
- **People** (`windows/handover.js`, `windows/simple.js`, `screenshot/cover.js`, `found.js`, `today/year.js`, `/usr/libexec/amethystora-*`).
  *Hand it over* (R7-64, `hand-over`) **is a courtesy, not a lock, and says so**: Mutter's `filter-keybinding` sends keys to the app, Super+L
  (by letter, keycode or the real binding) is the ordinary lock, a lock that does not happen within 3 s gives the window back, and the dialog says that
  an app taking the keyboard can stop the lock key. *Hide what's private* (R7-67, `hide-private`) draws **solid black boxes burnt into the picture,
  never a blur** (`test-cover-private.sh` greps): the picture goes to `amethystora-cover-private` on standard input and to Tesseract through a pipe,
  no file; English only; a street address has no pattern and is not found, which the card says. *A desktop for your parents* (R7-65, `simple-desktop`,
  off) saves each value it sets first in `~/.local/state/amethystora/simple.json` (0600) and a state it cannot write sets nothing; its tiles are
  the default apps or the launchers `simple-tiles` names. *If it's lost* (R7-71, `ame system if-found`, module `found` right before `focus`) writes the line to dconf for the login banner and
  the lock screen: **no code of ours runs on the lock screen** (a plain label is left in `screenShieldGroup`), the label reads the key's default value
  and at most 120 characters, it is never in the setup file and is on the agent's never list, and it is not a security feature. *How do I look and
  sound?* (R7-44) is `amethystora-mirror`, a GTK process with its own scope, never the shell, that writes no frame and ends on close, lock, a share
  or 3 minutes; a camera blocked in Security stays blocked. *Your year* (R7-30, `your-year`) counts days from the birth of `/var` (not
  `/etc/machine-id`, which each deployment copies), claims no "updates that worked" (uupd logs success after any run) and no "threats stopped"
  (the watcher reports), and keeps only the number `your-year-seen`.

**Round 7's second wave, group later** (`plans/ui-ideas/r7/spec-later.md`, checks in `tests/real/checklist/60-r7-later.md`). All offered and off but
the first. *Sign a PDF* is Files' scripts entry over the Vault's `pdf sign`, behind a card saying a reader calls the signer unknown until it
trusts the machine's root (`amethystora-pdf-sign`, hook version 5). *Any language* (R7-47): **the translator is not in the image** (it would add
about twenty minutes to every build, and the image has no compiler): `amethystora-translate engine build` compiles it on the machine when it is
asked for, in a Fedora container of the machine's release pinned by digest, from `usr/share/amethystora/translate/build-engine.sh`, source pinned by
a SHA-256 over the tree; Chinese, Japanese and Korean stay out because their models exceed the 300 MB limit (only the maintainer raises a limit).
*Look good in every call* (`amethystora-camera`, a user unit enabled for nobody) is offered only where its own `bench` says 720p costs under 15% of a
core; the model is PP-HumanSeg (Apache-2.0); no shell module. *Your photos* (`amethystora-photos`, search key `photos`, prefix `photo:`) reads photos
through GdkPixbuf only, on mains power while idle, and keeps its index **sealed in the Vault** (purpose `photo-index`, shards under 1 MiB): a
closed vault means nothing is read or kept. *Another screen* and *Help from someone you trust* are one helper, `amethystora-share-screen`, on
GNOME's remote desktop: a new code every time (through grdctl's standard input), started for the session only and put back when it ends; the port is
the Security switch `remote-screen` (loosening, off, `amethystora-hardening`, the `amethystora-remote-screen` firewalld service in the `amethystora-home` zone
through `HOME_ZONE_SERVICES`), and the commands refuse while it is off or the firewall is not an Amethystora one; the agent may not turn either on or
touch grdctl, the remote-desktop settings or firewall-cmd (`never.rs`); across the internet it cannot work without a relay, and Amethystora runs none. Commands: `ame desktop translate|camera|second-screen|
help-me` and `ame desktop search photos`. Kitty 0.48's OSC 9;4 progress cannot be passed out (R7-04): see the spec.

**Rounds 5 and 6** (`plans/ui-ideas/`, the boards and a `spec-<group>.md` per group; VM suites 51 to 69, one per group).
Every rule above holds for each, and each part is off unless its spec says otherwise:
- **Look** (51): themes made, saved, shared and imported as files (`/usr/libexec/amethystora-theme-file`, `ame desktop
  theme save|import|share|look`, the `.amethystora-theme` and `.amethystora-look` types), refused by `palette.awk`'s
  contrast checks (`checks=1`, held by `control-core`'s `contrast.rs`); drawn wallpapers (`pattern.awk`, `ame desktop
  pattern`), whose Daylight XML is named by the checksum of its list, since GNOME never rereads a slideshow by path; light
  by day (`theme/daynight.js`, `ame desktop day-night`); Atkinson Hyperlegible Next and Mono (`09-fonts.sh`).
- **Bar** (56): the top bar's places, size, position (bottom) and hiding (`bars`, `/usr/libexec/amethystora-bar-layout`,
  `ame desktop top-bar`), a second clock (`ame desktop clock`), `ame desktop animation-speed` (the shell's factor, off as
  `St.Settings.inhibit_animations`), `text-size`, `window-motion` (`motion`) and the light desktop (`comfort`), offered once
  by a notification on a software renderer or under 7 GB of memory (`light-desktop.json`; the lab renders in software).
- **Windows** (57): the drop-down terminal (`Super+Alt+Return`), scratchpad, always on top (`Super+Alt+P`), see-through
  (`Super+Alt`+wheel), the focus frame, sizes and reopen closed (`Super+Alt+T`), one window-menu hook (`windows/menu.js`),
  `ame desktop windows` and `window-settings`.
- **Keys** (58): `/usr/libexec/amethystora-keybindings` (`ame desktop keybindings`, Control's shortcuts page), accents by
  holding a key (`typing`), plain paste (`Super+Alt+V`, `keys`) and shortcuts kept from an app per window.
  **Keys from where you came from** (R9-01, `ame desktop keyboard preset alt|super|off|sync`, Control's Keyboard page and the first look's **Keys** row): one xkb option
  (`ctrl:swap_lalt_lctl_lwin`, or `ctrl:swap_lwin_lctl` for a keyboard whose key beside the space bar is Super or ⌘) in `org.gnome.desktop.input-sources xkb-options`, nothing that reads keys:
  every binding is a keysym that Mutter resolves through the keymap, so the tiling's, GNOME's and the shell's keys follow with no code; kitty gets `copy_or_interrupt` and
  `paste_from_clipboard` on Ctrl+C and Ctrl+V in `~/.config/amethystora/kitty.conf` (written beside `command-done`'s line, taken out with the preset; `preset sync` after
  a setup file applied the option; Ptyxis has no such action, so it copies only on Ctrl+Shift+C). **Second keys** (`lib/keylayout.js`, bound by `lib/layoutkeys.js`): a key that
  Mutter resolves onto another shortcut on some layouts (Super+; is Super+. on French, Super+' is Super+4 there and Super+M on Arabic) has a key of its own in the keys
  schema (`NAME-alt`: `notification-mode-alt` Super+K, `leader-alt` Super+J) that is bound in its place while such a layout is in use and only while the first key is still the
  image's; one signal of the input sources' manager, one string comparison per layout change. `build_files/shared/key-collisions.py` resolves every shortcut on every layout and
  variant of xkeyboard-config with libxkbcommon as Mutter does, and `test-key-collisions.mjs` fails when a key of the round (its `MINE` list: add a key there when a round adds
  one) collides on a layout its second key does not list.
  **A letter for every app** (R9-07, `keys/letters.js` + `keys/letterlogic.js`, the keys schema's `leader` Super+; / `leader-alt` Super+J / `letters`, bound by `keys.js` through `lib/layoutkeys.js`,
  `ame desktop app-letters on|off|set|clear|reset|list`, a Control switch): a modal card made by the press (nothing exists while it is closed, no timer) lists the apps with a letter; the
  next key is read once, by its name or, for a layout with no Latin letters, by its place on a US keyboard (`letterlogic.keyLetter`), and `Shell.App.activate()` opens or glides to the
  app. Letters: the person's `letters` (`t=app.desktop`, validated, only ever looked up with `AppSystem.lookup_app`, never a command), then T/B/F for the terminal, the default browser and
  Files, then the pinned and running apps by the first free letter of their name. The Hold Super card has a row for the key as the layout has it (`keys.leaderAccelerator()`); the setup
  file carries `letters`, `leader` and `leader-alt`.
  **The whole system from one menu** (R9-08, `amethystora-menu commands`, the main menu's **Everything the system does**): `/usr/libexec/amethystora-menu-index` (Python, reads only the text of
  `/usr/share/amethystora/just/*.just`, 1 MiB at most each, runs nothing) makes one line per public recipe (`[private]` left out): group, `ame` command, whether it needs an argument, usage, and
  the first sentence of the comment above it; a recipe with no comment is refused by name, so the menu never shows a bare name (`test-menu-index.sh` runs it on the image's own files, checks
  the set against `just --dump` and each command with `just --show`). The menu runs `ame` with the chosen command's words and the typed arguments, never through `eval`: one argument gets what is typed as that one word, several get as many words as they take (more are refused: `ame` would read a further word as another recipe), a variadic one each word; Esc anywhere, or no match, runs nothing (`test-menu-run.sh` runs the menu against a scripted gum and a stub ame).
  The groups are `ame`'s own, not the board's Install/Look/Windows/Quiet/System/Setup (the recipes carry no such tag); typing finds anything.
  **Any app as a drop-down** (R9-10, the windows schema's `drop-down-app`, a list of one launcher, empty = the kitty terminal; `ame desktop windows drop-down-app LAUNCHER|terminal`, Control's Windows page,
  the setup file's launcher list kind): `windows/scratch.js` holds the app's window in the terminal's place (sticky, above, a share of the work area centred at the top, the same slide) on the same
  `Super+Alt+Return`; an open window of the app is taken, else `Shell.App.open_new_window` and the window is taken at its first drawing (`shown`: its application id is known then) within 10 s;
  changing the key gives the held window back as it was (above, on every workspace or not, its workspace, maximized or fullscreen, its place and size: recorded when an open window is taken; a launched window is only made ordinary again and the tiling takes it). An open window leaves maximized or fullscreen first. A launched window is stuck at `window-created` (its app known or not yet: the shell's `window:N` stand-in counts as not known) so that the tiling never inserts it, and let go of at its first drawing if it is not the app's. Only a launcher looked up in `Shell.AppSystem` is ever started.
  **Look it up** (R9-04, the keys schema's `look-up` Super+Alt+U, `ame desktop look-up on|off`, a Control switch, `keys/lookup.js` + `keys/lookuplogic.js`): the primary selection is read only on the press, through Mutter's own
  transfer with a size and a timeout (`agent/selection.js` `readSelection`: 16 KB at most, cancellable), checked (one to three words, 40 characters, no control or format character; a longer text is not scanned) and sent on the standard input of `/usr/libexec/amethystora-dictionary` (Python, `-IS`, ~20 ms with its start), a
  short asynchronous `Gio.Subprocess` that answers one line of JSON and is gone; the card (the notification mode's look, under the pointer, a modal grab, any key or a click closes it) holds the words in
  its labels only. The data is `/usr/share/amethystora/dictionary/wordnet-en.bin`, WordNet 3.0 made in the assets layer by `build_files/base/09-dictionary.sh make` (HTTPS only, SHA-256 checked before the tar, `build-dictionary.py`:
  14.7 MB, 147,306 words, 117,659 senses, 5,950 irregular forms), opened with `O_NOFOLLOW`, a plain file under 64 MiB, mapped and bisected with every offset checked against the file's size; English only;
  the licence ships in `/usr/share/licenses/wordnet`, in the NOTICE and in About. Nothing is written or logged (`20-tests.sh` greps the two files); a canary test searches the home, /tmp and the journal.
- **Tools** (59): the colour picker (`colour:` in search), `Super+Alt+M` (the microphone), What is using this?
  (`/usr/libexec/amethystora-what-uses`, Files' menu at version 4, the bus `/org/amethystora/Tools`), conversions in Files
  (`/usr/libexec/amethystora-convert`, GdkPixbuf's glycin), clipboard text actions and QR codes (`qrencode`), hidden while
  the screen is shared.
- **Apps** (61): the app grid's order, hidden apps, names and pictures as `appgrid` keys, never a launcher
  (`/usr/libexec/amethystora-app-look`, `ame desktop app` and `app-grid`); Starting with you
  (`/usr/libexec/amethystora-startup`, `ame apps startup`), whose off is the `[Desktop Entry]`+`Hidden=true` shape the watcher
  records quietly; tidy downloads (`amethystora-tidy-downloads`, its own trash for an exact undo); the backup disk notice
  (`backupdisk`); `28-templates.sh`.
- **Sound** (62): clear voice (PipeWire's webrtc echo-cancel, a passive source), presets (filter-chain, smart filter), pause
  when headphones come off, more sound sets, devices' batteries (`power/devices.js`), all `/usr/libexec/amethystora-sound`.
  External screens' brightness (`brightness`, `ame desktop screen-brightness`): `08-hardening.sh` takes ddcutil's own udev
  rule and modules-load file out, since an i2c bus of the display reaches other chips of the graphics card; turning it on
  copies the image's rule from `/usr/share/amethystora/ddc` into `/etc` after saying so, and the agent may never turn it on.
- **Phone** (64): see The phone link. **Restart** (65): see The Updates app.
- **Time** (66): calls in the pill (`pill/meeting.js`, `/usr/libexec/amethystora-meeting-link`, Evolution Data Server's
  calendars), remind me and times anywhere in search, kitty's notice when a long command ends (`ame desktop command-done`,
  `28-kitty-options.sh`) and the missing-command offer (`/usr/libexec/amethystora-missing-command`, off, from an index
  `build-missing-command-index.sh` writes at build).
- **Finish** (68): the digest's lists, the dock's arrivals count, dock size and glass strength, workspace names in the
  overview, the widget gallery (`amethystora-widgets add`), the resting screen (`rest`), living wallpapers (`living`) and
  Trim for screen recordings (`/usr/bin/amethystora-trim`, `apps/trim`; Fedora 45's `ffmpeg-free` has the encoders).
- **Later** (69): captions in ten languages (each model pinned in `amethystora-captions`' `MODELS`) and dictation
  (`ame desktop dictation`), bookmarks, notes and files by meaning in search (`amethystora-bookmarks`,
  `amethystora-file-meaning`, the agent tools' `files-index`), click with the keyboard (`amethystora-letters`, `access`),
  and guest login, a Security switch (`ame security guest-login`, `amethystora-hardening`'s `guest-login`, authselect's
  `with-guest-login` through `/usr/libexec/amethystora-guest`), at GDM only.

### The phone link

`amethystora-connect` (`/usr/libexec/amethystora-connect`, the crate `apps/connect`, a user service
`amethystora-connect.service` that nobody has enabled) speaks the KDE Connect protocol, so the KDE Connect app on an
Android phone pairs with it; it replaced GSConnect (GPL, a submodule and `nautilus-gsconnect` before), and keeps nothing
of its pairings (`user-setup.hooks.d/21-phone-link.sh` turns the service on for an account that had GSConnect on, and
`amethystora-phone-link-notice` says once to pair again). `plans/done/PLAN-amethystora-connect.md` has the decisions; the specs
in `plans/amethystora-connect/` are the protocol, the plugins and the desktop side as facts.

- **Clean room, and it must stay one.** GSConnect, KDE Connect and Valent are GPL. The program is written from the specs
  (`plans/amethystora-connect/spec-*.md`, by writers who read the upstream and wrote down the protocol and what a person
  sees, never code) and from GLib's, GIO's and the crates' own documentation. Never open, copy or paraphrase their code,
  strings or comments into it; wire names (packet types, field names, ports) are the protocol and are used as they are.
  `plans/amethystora-connect/IMPLEMENTERS.md` is the brief.
- **Three parts, one contract**: the program (glib and gio, no GTK, owns the session bus name `org.amethystora.Connect`),
  the app `amethystora-phone` (`apps/phone`, app id `org.amethystora.Phone`: the phones, pairing, the send dialog, texts
  and the reply dialog) and the `connect` module of Amethystora UI. The contract is `apps/connect/dbus/org.amethystora.Connect.xml`;
  the app and the module are its clients and work out nothing themselves. The program raises its own notifications
  (pairing with the verification key, a phone's notifications with Reply, a file received, a call), so that a fault in the
  shell never loses a pairing prompt.
- **Off costs nothing and it is home only.** `ame desktop phone on|off` enables or disables the user unit (Control's
  **Phone pairing**); the program listens only while it runs, announces itself only on interfaces in the `amethystora-home`
  zone (it asks firewalld, read-only, and counts "cannot ask" as not home), and firewalld's `kdeconnect` service (1714 to
  1764) is open in that zone alone. `allow.d/listeners` names its ports for the watcher. Nothing runs as root. The
  unit has no setting that needs a namespace (`ProtectSystem=`, `ReadWritePaths=`, `Private*=`, `CapabilityBoundingSet=`
  and the like; `20-tests.sh` refuses them): a user's manager makes one only as a user namespace of the program's own,
  from which `/proc/PID/exe` of GNOME Shell and the Phone app is unreadable, and the program then refuses both as strangers.
- **What it holds and shows.** Its certificate, key and the paired phones are in `~/.config/amethystora/connect` (0700, files
  0600); the only way a pairing is ever removed is Unpair. A pairing is never accepted without the person, with the phone's
  name and the key in front of them. Text from a phone is shown as text, never markup; a file goes to `~/Downloads/Phone/<name>`
  under a name that cannot leave it and never overwrites; texts live in memory only. Received links are shown, never opened.
- **The clipboard is two switches, both off** (`org.amethystora.Connect` `clipboard-send` and `clipboard-receive`, `ame
  desktop phone clipboard send|receive on|off`, two Control entries): a phone pasting into a password field is a risk the
  person takes on knowingly. Not in the first version: the phone's storage, remote input, run command, sending this
  computer's notifications, and `tel:`/`sms:` handlers.
- **Ring, music and the clicker** (`plans/ui-ideas/spec-phone.md`): ringing the phone (`Ring`, the menu, `ame desktop phone
  ring`) is always offered. `music` and `clicker` (`org.amethystora.Connect`, both off; `ame desktop phone music|clicker
  on|off`) change what the program lists (`identity::advertised`), so a switch closes each phone's connection and it comes
  back with the new lists. Music: the phone's players are the device property `Players`, shown by the pill through
  `connect/players.js`, and the program reads the session's MPRIS players only while a phone takes them (`players.rs`), no
  album art either way. The clicker lists only `kdeconnect.presenter`, never `kdeconnect.mousepad.request`, which would offer
  the phone's remote input; that packet is heard only as Next, Previous or Blank (`media::clicker_of`), only while a module
  connection said `Presenting(true)`, and becomes the signal `Clicker`, which Present presses as Page Down, Page Up or B.
- **Other computers pair only once chosen** (`org.amethystora.Connect` `computers`, off; `ame desktop phone computers
  on|off`, Control's **Pair with other computers**), for files and the clipboard: off, a device that says it is a computer
  is neither shown nor let in, and its transfers are cancelled (`apps/connect/tests/computers.rs`).
  `user-setup.hooks.d/26-phone-computers.sh` turns it on once for an account that had already paired one.
- **Interop** is tested against Fedora's `kdeconnectd` as the phone (`apps/connect/tests/`), and a real phone last; what a
  real phone does differently goes back into the specs.

### Plugins

`plans/done/PLAN-plugins.md` is the design, every decision in it final; **it is built and closed** (2026-11-07), and what stays open
is at its top. **A plugin's code never runs in the shell**: it runs in bubblewrap as a process of its own and prints
what to show, which the host reads, refuses or cleans, and the shell will draw from a fixed set of elements. `apps/plugin-host` is one
crate (no GTK; only the host's `service.rs` links GLib) with two programs: `amethystora-plugin-root` and `amethystora-plugin-host`.

- **The store is root's** (`/var/lib/amethystora/plugins`, tmpfiles): `store/<tree digest>/`, `accounts/<uid>/grants.json` and
  `history.jsonl`, `quarantine/<ticket>` (0700, cleared at boot and after an hour). `amethystora-plugin-root` is its one writer and
  starts only through pkexec, one polkit action per verb in `org.amethystora.plugins.policy`, picked by `exec.argv1` (a new verb is a
  new action, and `test-plugins.sh` counts twelve). The account is `PKEXEC_UID`, never an argument; each argument is held to
  `valid_perm_arg`'s short set of characters (so `$(command_line)` in the dialog is what runs); what is granted is checked against the
  manifest in the *frozen* files, never against what the caller says. `prepare` reads a bounded tar on stdin (`tree.rs`: files and
  folders only, no link, device, FIFO, `..`, absolute path or setuid bit; its own modes; `openat` with `O_NOFOLLOW|O_EXCL`), `inspect`
  prints what was frozen as tab-separated lines for a person to read, `commit ID DIGEST PERM...` moves the frozen tree into the store and
  rewrites `grants.json` atomically (a block and the old digest, kept as `previous`, survive an update), `grant` widens an installed
  plugin, `commit-shipped` grants exactly a manifest of `/usr/share/amethystora/plugins` (never `network`, `files`, `window` or
  `change`; for one added already it keeps what it was given, less what the manifest no longer names, and a shipped plugin is held to its folder
  and not to a digest, so an image update does not stop it), and `revoke`, `block`, `remove`, `unblock`, `rollback` change grants only (a rollback never gives more than the older
  version's manifest asked). `50-amethystora-plugins.rules` lets the active local session through for `prepare`, `inspect`, `revoke`,
  `block`, `remove` and `commit-shipped`, and names **nothing that gives more** (`commit`, `grant`, `unblock`, `rollback`): those are
  `auth_admin`, no `_keep`, no `yes`. Never `NOPASSWD`, never a `--yes` on `grant` or `add` (both ask in a terminal, a permission at
  a time, `need_terminal`).
- **One definition of everything** (`manifest.rs`, `output.rs`, `sandbox.rs`): a permission is a normal-form string
  (`network=api.github.com`, `files=~/Documents/ci:ro`, `state=clock`, `notify`...), the same text in the manifest check, the helper's
  arguments, the grants and the dialog. The manifest asks with `needs`: `network` entries with `host`, `why` and an optional byte
  `limit` (named hosts, wildcards `*.example.org`, never an address or `any`), `files` (a `~/` path with no dot-folder, no `..`, not
  `Private`, checked again by `files.rs` on the real path after links), `state`/`control`/`events`/`change` as `{names, why}`, and
  `notify|open|clipboard-write|pick|window` as `{why}`; no `why`, no permission. `amethystora.` ids are the system's, so only a
  shipped manifest parses with `parse_with(.., true)`. `network-local` parses and is granted but the proxy gives it nothing yet.
  What a plugin prints is one JSON object (or plain text): the widget format plus `progress`, `until`, `private` and a `card` of at most
  20 elements; icons are theme names, never a path; actions are ids of the manifest's `actions`; text loses control and bidi
  characters; output over 64 KiB or a card over 20 is refused, not truncated.
- **The sandbox is one function**, `sandbox::bwrap_args`, printed by `amethystora-plugin-host sandbox ID` and `ame plugin show` and run by
  `host::Runner::run` under `systemd-run --user --scope` in `amethystora-plugins.slice` (so that the user manager's OOM line names the plugins, not `app.slice`, and the host logs whose limit it was) with `MemoryMax=256M` and `MemorySwapMax=0` (swap is not memory to systemd, and zram let a plugin fill 1 GB), `OOMPolicy=continue` (a scope that fails with `oom-kill` makes GNOME's housekeeping say "Device memory is nearly full"), `CPUQuota=25%`, `TasksMax=64`, 30 s a run, 5 s between
  runs and never two at once, 8 MiB of state (also while a run writes: `RLIMIT_FSIZE` and a check every half second). The filter is written at build time by `apps/plugin-host/seccomp/gen.c` (libseccomp, which the apps stage
  installs) into `/usr/share/amethystora/plugins/seccomp.bpf` and passed on descriptor 9; a missing filter means nothing runs. The host
  loads a plugin only if its folder still has the approved digest (`Store::verify`). **A `files` place is opened once, link by link
  with `O_NOFOLLOW` (`files::open`), and bubblewrap binds that descriptor (`--bind-fd`/`--ro-bind-fd`, descriptors 11 and up, passed like
  the filter on 9)**, never the name a link could be put under while the sandbox starts. The filter also refuses `AF_VSOCK` and
  Bluetooth sockets. **A plugin that asks for `window` never has `network`, `network-local` or `open`** (the manifest is refused; its window's requests have a broker of their own, which no click ever reaches): a window
  is an ordinary Wayland client and is offered what was copied last while it has the focus, which consent says. A notice or a chooser
  carries the name "Plugin NAME". An account's folder in the store is `root:GROUP 0750` and its files `0640` (`Store::seal_account`),
  so that other accounts read nothing of its plugins or history; an update that raises a host's byte limit is "asks for more". The
  host reads grants.json again for every run and
  every proxy connection, so a revoke or block applies at once.
- **The network is a proxy** (`proxy.rs`, in `apps/net-proxy`, the crate an AI agent's sandbox uses too): the sandbox has only loopback, so a plugin with a `network=` permission gets a socket
  bound at `/proxy/proxy.sock` and `amethystora-plugin-host shim` (started inside the sandbox) forwards `HTTPS_PROXY`'s connections to
  it. It takes `CONNECT host:443` for granted, unblocked hosts, resolves the name itself and refuses if any address is private,
  loopback, link-local or reserved (`forbidden_ip`, IPv4-in-IPv6 judged by the IPv4 it carries) or is one of this machine's own or a neighbour's inside the prefix of one, a global one too (`own_addresses` reads `/usr/bin/ip -o address show`, kept for a second, and nothing is let through when it cannot be read; an address from DHCPv6 is a /128 and covers no neighbour). The proxy runs outside the sandbox with its caller's PATH, so every program it starts is named by its full path with an empty environment (`run`). What goes to a site (not to a `network-local` service) is TLS and names the `CONNECT` host in its ClientHello, a second one included, or nothing of it is passed on (`greeting.rs`). It counts bytes sent per allowed entry, so a wildcard's hosts share one allowance (default
  1 MiB an hour), blocks and cuts the connection past the limit, and a block set by the person cuts open connections within a
  quarter of a second. Every refusal is the same 403. At most 16 connections a plugin. A limit block is also tried through `pkexec amethystora-plugin-root block`, which the host's `NoNewPrivileges=yes` makes fail: it holds in the host's memory only and goes with the host (a block that stays is the person's).
- **The host** (`org.amethystora.Plugins`, `dbus/org.amethystora.Plugins.xml`, `amethystora-plugin-host.service`, enabled for nobody) runs
  while a plugin is on: `ame plugin on` writes `~/.local/state/amethystora/plugins/enabled`, enables the unit, and the service watches
  that folder and ends itself when the list is empty. Its unit has no namespace setting for the reason the phone link's has none
  (`/proc/PID/exe` of the callers), and callers are GNOME Shell, Control and Security by that file. `/etc/amethystora/plugins.conf`
  (`ALLOW=off|granted|all`, `BLOCK_NETWORK=yes`; unreadable or writable by others counts as the strictest) is read by the host.
- **The agent** never grants: `never.rs` refuses `ame plugin grant|unblock|add|update|rollback|dev`, `amethystora-plugins` with those
  words, `amethystora-plugin-root` and `org.amethystora.plugins` in any spelling; it may `revoke`, `block`, `on`, `off`, `check`,
  `list`, `show`.
- **Tests:** cargo (manifest, output, tar refusals, proxy address rules, the helper's flow), `build_files/shared/test-plugins.sh` (from
  `20-tests.sh`), and `tests/vm/suites/72-plugins.sh` with `tests/vm/fixtures/hostile` (a hostile plugin and a hostile account; the suite
  was written and has not been run). Phases 2 and 3 are built (2026-11-06, round 7's plugins group): see the next section. **Security's half of phase 4 is built**: `PLUGINS` (detection, off) has the watcher run `amethystora-plugin-host audit --json` as root
  (`audit.rs`: files against the approved digest, `grants.json` against the hash every history line carries, the store's owners and modes, an account
  folder's stray files, a process in a plugin's mount namespace outside `amethystora-plugins.slice`, and each commit made with approval off), said once each and
  never allowed; the report's `plugins` check counts it. `plugin-approval` (`amethystora-hardening`, on until off) writes
  `polkit-1/rules.d/49-amethystora-plugin-approval.rules`, yes for `commit` only, for wheel in the active local session; the root helper marks each commit
  made while that file exists `"approval": "none"` and tells the account; the agent may only turn it on, and no image may ship it off. `amethystora-sends` has
  a row for each plugin given a host, with what its proxy counted this hour (the host writes `sent.json` as a run ends). Security's Apps page lists the account's
  plugins (`list --json`) with Block its network and Take back what it was given (`pkexec amethystora-plugin-root block|revoke ID`, no password),
  only for a plugin the list just read. Phases 3 and 4's rest is built
  too: Today (`plugins/today.js`, under GNOME's events) and the logo menu (`plugins/menu.js`, a section added to the logo menu extension's menu);
  a notice's one button (`plugin notify T B ACTION LABEL`, `notify-send --wait`, the press a click); Control's form (a "Set …" action per declared setting,
  `ame plugin set` in a terminal); `ame plugin run ID [ACTION]` (the bus method `Run`, any program of the account's, **no click**: it opens, copies and
  changes nothing, and waits for the gap); `pick` (`plugin pick FILE`: the bytes over the broker socket after a zenity chooser the host shows, 8 MiB at
  most, never a path or a mount) and Files' `files-menu` (`ame plugin hand`, written into Files' Scripts menu by `ame plugin on|off` only while such a
  plugin is on; the bus method `Hand` asks the person in a zenity question of the host's own before anything is given); `events` (`listen()` in
  `service.rs`: NetworkManager's connectivity, UPower's battery, the screen's lock, the colour scheme, and `focused-app` from the shell's `Focused`
  call, made only while such a plugin is on; one run per burst after the gap, `plugin event`); `network-local` (the proxy's local branch: host and
  port exactly, every address private or link-local, and the route's interface in `amethystora-home` by firewalld, read-only); and `change`
  (`amethystora-agent-tools plugin-change`, control-core and `never.rs`, recorded with its way back, no terminal entry; the agent is refused that
  command). Phase 6 is built: a `key` place (`<Super>`, or `<Control><Alt>`,
  and one key; needs `key`) grabbed by `plugins/keys.js` only after every GSettings shortcut, GNOME's, the extension's schemas and the person's custom ones,
  is read and none matches (Mutter refuses only its own grabs, and gave `<Super>l` away), the press a click; a `panel` place (needs `window`): the action
  runs with the session's Wayland socket bound at `/run/wayland/wayland-0` and nothing else of the session, GTK in software, memory settings, up to
  `PANEL_LIMIT` (8 h) under the same scope, beside the plugin's runs, and **no click** for its whole life; a `tool` place, which the agent's level-2
  `plugin` tool lists and runs through the bus method `Ask` (no click, the answer marked as data); and data-only plugins, which are the theme files:
  `ame plugin add|open` hands `.amethystora-theme` and `.amethystora-look` to `ame desktop theme import|look`. Approval's last two: `ame plugin update --all` (sources
  of plugins added from an https address are the account's `plugins/sources.json`; each is fetched and frozen, and those asking for nothing more go to
  `commit-updates ID=DIGEST...`, its own action, one dialog, which refuses the whole batch if any asks for more and keeps each grant less what the new
  version no longer asks) and `ame plugin dev FOLDER` (`commit-dev ID=DIGEST`, the same checks for one plugin, and the policy's only `auth_admin_keep`, which the helper holds to the one plugin being made (`dev.json` in the account's folder: another id is refused for six minutes after the last `commit-dev`),
  which test-plugins.sh holds). Not built: wallpapers, icon packs and sound sets as plugins of data, and the consent card in Control (the board's).

### Plugins in the shell

`modules/plugins.js` (Amethystora UI, right after `pill`, key `show` of `org.gnome.shell.extensions.amethystora-ui.plugins`, `ame desktop plugins on|off`,
on) is the one client of the host: it watches the bus name `org.amethystora.Plugins` (nothing else while no plugin is on, and with the key off not even
that), believes only the connection whose `/proc/PID/exe` is `/usr/libexec/amethystora-plugin-host` and only its signals, and draws what `List` and
`Updated` hand it from the fixed set of elements, **clamped again** (`modules/plugins/clamp.js`, run under node by `build_files/shared/test-plugins-clamp.mjs`):
text only, a theme icon's name, 20 elements, no plate. The places are the manifest's `contributes`, each with the options the shell reads
(`manifest.rs` `surface_options`, nothing else): the pill's `extra` activity (`plugins/pill.js`, `ORDER` after `saving` and before `quiet`; one activity for
all, the latest change in the pill and the rest rows of its card, countdown counted by the shell while shown, `private` hidden while the screen is shared),
the bar (`bar.js`, status area `amethystora-plugin-ID`, layout id `plugin-ID` in `bars/arrange.js`), a tile (`tile.js`, `_amethystoraQuickId`, added with
`quickSettings.menu.addItem`), search (`search/plugins.js`: the plugin's last output for its prefix; what is typed never reaches a sandbox), a dock badge
(`dock/launcher.js` `setPlugin`, a number in `text` is the count) and the desktop (`deskwidgets.js`). `hidden: true` hides only the pill, the bar and the
desktop; a tile and a search answer stay. Every card ends with the plugin's name, what it may reach and Pause, drawn by the shell.

**The host** (`apps/plugin-host`) gained: surfaces in the manifest, `author` and `settings` (every one is sealed with `vault-client` under purpose
`plugin-<16 hex of sha256(id)>` and reaches the sandbox on descriptor 10, `secrets.rs`; a closed Vault makes the plugin wait, never pause), drafts
(`~/.local/share/amethystora/plugin-drafts/ID`: run with nothing granted, with `sample.json` shown when the run finds nothing to reach, `ame plugin draft|keep|
discard|make|change|fix|new|examples|try|settings|set|open`), the broker (`broker.rs`: a socket per plugin that may ask for anything, `/broker/broker.sock` and
the host's own binary as `plugin` inside the sandbox: `state clock|disk|media|do-not-disturb`, `control media|do-not-disturb` and `open`/`clipboard` only in a
run that a click started (an action), `notify` once a minute; a draft is answered from samples), and the rules that pause a plugin by itself (five failed runs in
a row, three that hit 30 seconds, two over their memory, more than 30 results a minute; the `Paused` signal says it once with its reason; the shell offers Ask the
agent to fix it while the features are on). `ame pill start|update|end` (`/usr/libexec/amethystora-pill`, group `pill`) is the account's own script live in the
pill with no sandbox: one file per pill in `$XDG_RUNTIME_DIR/amethystora/pill`, watched by `plugins/script.js` (plain files of a few bytes only, a waiter on the
script's process takes it away), and the agent may run it. Control lists everything as `rows` (`plugins`, `plugins-agent` "Made by the agent", `plugins-shipped`,
`plugins-show`); `ame plugin keep` and `open` are on `never.rs`. A debug build of the host honours `AMETHYSTORA_PLUGIN_TEST_IMAGE` (a folder with `shipped/`,
`store-root/`, `seccomp.bpf`, `plugins.conf`) so that it can be tried without an image; a release build has no such seam.

### The icon packs

`amethystora-glass`, `-glass-light`, `-neon`, `-neon-light`, `-duotone`, `-line`, `-clay` and `-muted`
(`system_files/shared/usr/share/icons`, Apache-2.0) are drawn in code by `node branding/icons.mjs` from the glyphs in `branding/icons/glyphs.mjs`, each icon in colours of its own
(the maintainer's choice of 2026-10-23, from the design canvas: Neon, Glass and Duotone; the other five are the choice of
2026-10-25, from the theming board: packs that read on every ground a theme can have, and one for each style; Pixel, drawn then, was dropped on 2026-10-27). Glass is
the default (`DEFAULT_ICON_THEME` in `lib.sh`, and `icon-theme` in `zz1-amethystora-modifications`, which `20-tests.sh`
compares), Glass for light follows a light theme, and each theme names the pack that suits its colours and style in its
`icons.theme` (Catppuccin Mocha and Gruvbox Duotone, Latte and Rosé Pine Dawn Clay, Everforest and Nord Muted, Matte Black
Line, Tokyo Night Neon). The "for light" packs deepen every colour of a ramp in OKLab lightness until it reads at 3:1 on a
light ground, Line and Clay hold theirs in a band that reads on the grounds of all ten themes (`band()` in `icons.mjs`:
measure a pack's ramps, never judge them by eye), and
`icon_theme()` in `lib.sh` writes the account's own `~/.config/amethystora/icons`
(`ame desktop icons`, Control's Appearance page) before the theme's `icons.theme`, passing over a name that is not installed
(candy-icons, which an update removed, so no account is left on a theme the image lacks). They cover Amethystora's apps, GNOME's, the system's, folders, file types (a language's by its letters, `label-PY`),
devices, dialogs and generic pictograms, and other makers' apps by what each does, as candy-icons covered them (the
maintainer's choice of 2026-10-24), but **never another maker's logo**: an app whose icon is its maker's mark (Firefox,
Thunderbird, Steam, VSCodium, LibreOffice...) keeps the icon it ships, bare, on no tile (the maintainer's choice of
2026-10-23, after a tile behind them was proposed), and the script refuses a name `LOGOS` matches. Keep an Amethystora
app's glyph its own: another maker's backup or notes app gets a glyph of its own. To add an icon, draw a glyph (two inks:
the body, and the details over it, never a hole cut into it; `line()` draws a straight line along an axis as a bar, since
a box with no width takes no gradient), add a line to `SET` with its ramp and the names it answers to, and run the script;
`20-tests.sh` holds the eight packs to the same number of icons, no symbolic icons and no links, and the icon of every `amethystora-*.desktop` launcher to a file in each; suite 27 asks GTK itself and counts only the pack's own file.

### Colours in applications

`/usr/lib/amethystora/theme/palette.awk` (called through `derive_palette` in `lib.sh`, from `render_templates`, so that every
template has its keys) works out of a theme's `colors.toml` the colours an interface needs: the surfaces (`window_bg`,
`view_bg`, `headerbar_bg`, `sidebar_bg`, `card_bg`, `popover_bg`, `dialog_bg`), the accent as a fill with a label on it
(`accent_bg`, `accent_fg`) and as text (`accent_text`), the same for a destructive button and the status colours
(`success|warning|error_text`, `_bg`, `_fg`), the line a control is drawn with (`outline`, 3:1), the dimmed label's strength
(`dim_opacity`, `dim_alpha`, 4.5:1) and six blocks for the segments style, each moved in OKLab lightness only, so the hue
stays the theme's. `test-theme-palette.sh` (run by `20-tests.sh`) measures every one of them, on every surface, by an
implementation of its own. A palette whose slots 2, 3 and 1 are not a green, a yellow and a red (Matte Black's, Rosé Pine
Dawn's) adds `success`, `warning` and `error` to its `colors.toml`. Where the values go:

- **libadwaita and GTK 4** (`themed/palette-gtk4.css.tpl`): libadwaita's colour variables on `:root`, written at the top of
  `~/.config/gtk-4.0/gtk.css` by `20-gtk-apps.sh` and wrapped in `@media (prefers-color-scheme: <the theme's>) and (not (prefers-contrast: more))`,
  which GTK 4.22 honours in a user stylesheet and switches live, so High Contrast keeps libadwaita's own colours, and an
  app drawn in the other scheme than the theme's (the Dark Style switch) keeps them too. It replaces the import of
  the Sweet GTK 4 stylesheet the two Amethystora themes had (Sweet stays their GTK 3 theme). GTK does not reload `gtk.css`
  while an app runs: open apps take a new theme or style at their next start (the notification says so), the shell, the
  Amethystora apps and kitty at once. **GTK 3** (`palette-gtk3.css.tpl`) takes adw-gtk3's named colours, which GTK 3 cannot
  put behind a query, so the hook leaves them out while `high-contrast` is on; `:root` and `var()` are GTK 4 only and
  GTK 3 rejects them, which is why the style files have none.
- **The shell**: `shell-glass.css.tpl` and the styles draw the accent as `accent_bg`/`accent_fg`, never `-st-accent-color`
  (GNOME's nearest of nine), so that apps and shell agree; the search box, Bazaar's Uninstall choices and the clipboard menu
  have templates of their own (`shell-search|bazaar|clipboard.css.tpl`, a `#uiGroup` more specific than the extensions' own
  stylesheets). The lock screen is the shell's, which runs no extension by design, and stays Amethystora's brand like the login.
- **The styles' shapes in the applications**: `style-base.gtk.css.tpl` (windows, dialogs, controls, a linked group rounded at
  its ends, split buttons, cards, the end rows of a list, popovers, tiles, switches, tooltips, toasts, troughs). A selector
  in it must beat the generic `button:not(.circular)…` rule (0,3,1) of the same file, which is why a split button's names
  `:not(.circular)`; GTK takes a value from the highest-priority provider whatever the selector, so only this file's own
  specificity matters. The hairline and terminal files draw controls with `outline`, and the terminal keeps a radio button
  round. To see a style's look, render a libadwaita app with the rendered stylesheet (the board of 2026-10-25 did, in a Fedora
  container with `adwaita-1-demo` under Xvfb); the build only checks that the files render whole.
- **The Amethystora apps** read neither GTK stylesheet of the desktop: `palette.rs` reads `theme/palette.toml` (the colours
  above, from `themed/palette.toml.tpl`), `current/style.name` and `theme/shapes.conf` (every style's radii, written by
  `render_templates`), and `shape.rs` scales every `border-radius` of their stylesheets by the style's card radius over the
  16 px of their own cards (`--radius`): a pill stays a pill except in the terminal style, and a square box drawn round (an
  avatar, a dot, a knob: a radius of half its side) stays a circle in every style.
- **Fonts**: `font.theme` for the interface and documents (a size up), `mono.theme` for `monospace-font-name`, kitty
  (`font_family` in the rendered `kitty-theme.conf`) and the terminal style's top bar. Fira Code and Geist Mono are Fedora's
  packages (Fira Code's carries no licence file, so `09-fonts.sh` pins its OFL.txt), DM Mono and Victor Mono are pinned copies.
- **The pointer**: `cursor.theme` names Halo (`amethystora-pointer-halo`, white) on a dark theme and Ink
  (`amethystora-pointer-ink`, dark) on a light one; Facet is the third set. `node branding/cursors.mjs` draws them and
  packs the Xcursor files itself (byte for byte what `xcursorgen` writes), one file per drawing, and writes each drawing
  as SVG in `cursors_scalable/<name>/` too, which is all GNOME Shell 51 reads for its own pointers (`st-cursor.c`; X11
  and GTK 3 still read the Xcursor files); every other name is a line of the set's `aliases`, which `10-icons.sh` makes
  into links in both (a layer would store copies in full). Flatpak binds
  the host's `/usr/share/icons` into every sandbox, so they follow there. `apply_gnome` writes `pointer_theme` (the
  account's `ame desktop pointer`, else the theme's) on every switch, over only a value an image wrote. Breeze stays
  installed and named by no theme. Shake to find and the larger pointer on dense screens are Amethystora UI's
  `pointer` module.
- **Other programs**: `10-vscodium.sh` merges `themed/vscodium.json.tpl` into VSCodium's settings over Default Dark or Light
  Modern (a `vscode.theme` still selects a theme of its own; a theme extension copied into the extensions folder is not read
  by current VSCodium without an entry of its own, which is why the colours are settings); `30-qt-colors.sh` writes
  `themed/kdeglobals.tpl`'s groups into `~/.config/kdeglobals` unless the file's colours are somebody else's (no
  `AmethystoraTheme` key). GtkSourceView schemes are not written: the Flatpak Text Editor cannot see the host's.

### Packages from other distributions

`amethystora-pkg` (`/usr/bin/amethystora-pkg`, a bash script; `amepkg` is the link `17-cleanup.sh`
makes, because the build's rsync skips links in `system_files`) makes distrobox containers from
templates and drives each with its own package manager. It reimplements Vanilla OS's Apx feature set
from a written description, clean-room: never read or copy Vanilla OS projects' source, help text or
artwork, and never ship their definitions or community templates. No command, menu, app or string
names Vanilla OS, Apx, VSO or Sideload; the manual says once, in `containers.md` (and once in each of its translations), that `import` reads
Apx's YAML files, and `20-tests.sh` fails on any other mention. `ame pkg` runs it too, under `ame`,
the command over Amethystora's own; `amy` is a Homebrew formula, so nothing may take that name.

- Built-in templates and managers are JSON in `system_files/shared/usr/share/amethystora/pkg` (the AUR's
  `paru` and `arch-aur` under `aur/`, shown only while `~/.config/amethystora/aur` exists, which `ame
  apps aur` writes); the user's own are in `~/.local/share/amethystora/pkg`. Every built-in template
  image is pinned by digest, the pins shipping in the signed image; Renovate follows each tag's digest
  (custom manager, depType `pkg-template`) and never moves a template to a new release, which is done
  by hand with its `description`. Images are pulled by digest before `distrobox create`, so neither the
  pin nor `policy.json` can be skipped. Leave the policy's catch-all as it is, and do not re-sign third-
  party images under `ghcr.io/arsslensoft`. `import` shows what a definition runs, whole (`check_shown` refuses a value too long
  or with characters that cannot be shown), and asks before keeping it (`--yes` skips the question): a pin chosen by a template's author proves nothing about the image. A
  template's packages are names, and the AUR packages a paru template names are left to `install`.
- `policy.json` checks `registry.opensuse.org/opensuse/leap` against openSUSE's two container keys
  (`keyPaths`, containers/image 5.33 and later), both from openSUSE's `openSUSE-build-key` package,
  whose RPM signature was checked against openSUSE's project key: `opensuse-container-key.pub`, the
  2048-bit key that signs openSUSE's published images today, converted to PEM from the package's
  OpenPGP file, and `opensuse-container-key-2023.pub`, its successor, as the package ships it. The rule
  covers Leap only, by the maintainer's choice: the rest of openSUSE's namespace holds build projects
  (infrastructure, tools, templates, Factory's staging) that sign with keys of their own. Every update
  is verified against the same file, so `20-tests.sh` has skopeo load it.
- Containers carry `amethystora.pkg.*` labels and real names `pkg-<name>`; distrobox's own
  `manager=distrobox` label stays, since distrobox, DistroShelf and Ptyxis find containers by it. Only
  labelled containers are listed or touched.
- `--json` field names are documented in `containers.md#in-scripts`: keep them stable.
- AUR packages are built only after their PKGBUILD has been shown on a terminal, `--yes` or not, and are
  never upgraded unattended; the AUR's own metadata is shown first.
- `amethystora-pkg-upgrade.timer` (user, enabled with `--global`) upgrades the containers daily and,
  when its timer starts it (`$TRIGGER_UNIT`), skips a run when uupd's hardware checks would fail, with
  the thresholds of `/etc/uupd/config.json`. uupd's own distrobox module stays off there.
- A `.deb` or `.rpm` opens in `amethystora-pkg-install.desktop`, the default for both types in
  `/etc/xdg/mimeapps.list`: a ClamAV scan, provenance, and Flathub or the container's repositories
  offered first. The file is copied under a fixed name, and a tool's answer about it (rpm, osslsigncode, ClamAV) is read
  from its exit status and its own result lines, never matched in text a name or a signer can fill; past ClamAV's limits is
  "could not tell", never clean (`test-package-files.sh`). The security report's two-week check on the containers is in
  `amethystora-security-status`, like every check.

Everything it installs is fetched on the user's machine from its source (DistroShelf from Flathub,
images from their registries, packages inside containers), so `NOTICE` and `SOURCES` do not change for
it.

### Windows programs

An `.exe`, `.msi`, `.lnk`, `.bat` or Microsoft Store package opens in `amethystora-windows-program.desktop`, the
default in `/etc/xdg/mimeapps.list` for every type shared-mime-info gives one (a modern `.exe` is
`application/vnd.microsoft.portable-executable`): `/usr/libexec/amethystora-windows-program`, in a terminal, scans it
as `amepkg install` does, names the signer from its Authenticode signature (`osslsigncode verify`) only when the
signature checks out, refuses a file changed after signing, and offers what
`/usr/share/amethystora/windows-programs.json` names for its file name before the Windows program: the app from
Flathub, a launcher in the image, an `ame` command (Steam's), alternatives, the web version as a web app. Last,
Bottles from Flathub, granted X11 for the account alone (`flatpak override --user`), the file handed over through
the document portal (`--file-forwarding`), and a first bottle made with `bottles-cli new`. `.dll`, `.sys`, `.efi`
and the like share the PE type and are said not to be programs.

- **The map is written here** (Apache-2.0), from public sources: never copy Zorin's `zorin-exec-guard` or its
  `app_db.json` (GPL-3.0). An entry's fields are `name`, `match` (a regular expression for the file name, matched
  without regard to case), `flatpak`, `launcher`, `ame`, `alternatives`, `web`, `wine: false` (known not to run)
  and `driver: true`. `20-tests.sh` holds it to those fields and compiles every pattern, and
  `check-windows-programs.yml` asks Flathub's API for every ID, weekly and when the map changes.
- Not taken: WinApps (AGPL, and files with no licence at all), WinBoat (the manual names it as something to
  install) and Wine in the image (Bottles brings its own runners).

### Moving in from Windows

`ame system move-in` (`/usr/libexec/amethystora-move-in`, Python, run as the user; `plans/done/PLAN-move-in.md`, manual page `move-in.md`) copies a Windows account's
Documents, Pictures, Music, Videos and Desktop into the same folders here, from the Windows partition of this computer (dual boot) or a disk plugged in. `find [--offer]`, `look PART`
and `copy PART ACCOUNT [--folders ID,ID] [--yes]` are its steps, each with `--json`; with no argument it walks a person through in a terminal. `amethystora-bring-over` is its sibling for another computer's plugged-in disk (any OS, files without the `(from Windows)` beside rule). **The disk is only read**: `candidates()` (lsblk) is the only list of what may be
opened (NTFS or BitLocker, not this system's own mount, not a pool, not a recovery or System Reserved partition), the one mount is `udisksctl mount -o ro,noexec,nosuid,nodev` (whichever
driver udisks picks, ntfs3 or ntfs-3g, none is named), a disk the desktop mounted read-write under `/run/media` is never touched by `find` and `look` (listed with the reason) and only `copy` and the
walk, after saying so and a yes (`--yes`), unmount it, mount it read-only and mount it again as it was at the end (busy: left as it is, nothing copied); any other
read-write mount is refused; a BitLocker volume the desktop unlocked already is used only if read-only and is not locked by us. With `--json` only JSON reaches stdout. A BitLocker volume is unlocked through udisks's `Encrypted.Unlock` with its `read-only` option (the flag of `cryptsetup open --type bitlk --readonly`: a pkexec helper would be a
new root surface for the same thing), refused unless `lsblk -o RO` says the unlocked device is read-only, and locked again at the end; the 48-digit recovery key is typed with no echo in
the terminal, is the argument of that one D-Bus call and is kept nowhere, so no option, file or variable takes it (the build test greps the code). `find --offer` reads the partition
table alone (nothing mounted, no password) and is what Control's list runs in the background: its `move-in` entry is available only then, and the first look (`welcome.rs`
`move_card`, built on the same `offer_card` as Have a backup?) offers it once per account (`~/.local/state/amethystora/move-in-offered`). Accounts are listed to an administrator
(`wheel`) only; anyone else sees the one named like their login or full name (a courtesy, not protection: GECOS can be changed by the account), and copying another account is said first and asked (`--yes` for scripts). **It adds and never replaces**:
a file is written as `.<16 random hex>.amethystora-partial` (O_EXCL|O_NOFOLLOW, never a name taken by someone else, swept as links), fsynced and `os.link`ed (which refuses an existing name; a destination folder that is a link out of the home, or a file where a folder is needed, is counted once as `outside` or `clash`, with its own sentence), a name already there keeps its file and the copy lands as `NAME (from
Windows).EXT` (`(from Windows 2)`...), unless it is that file (size and time); a ledger in `~/.local/state/amethystora/move-in/*.jsonl` (source, size, time) lets a stopped run carry on
and keeps an edited copy from being made again. Downloads, `AppData`, the registry, password stores and e-mail are never read; links, junctions and reparse points are never followed;
OneDrive's files that were never downloaded (the file's own attributes through `system.ntfs_attrib_be`, else in a `OneDrive*` folder a size with no blocks) are skipped and counted.
The pill shows progress through `ame pill` (`/usr/libexec/amethystora-pill`, the helper's own pid as owner, no file name). The agent may not run any of it (`never.rs`). A gigabyte is kept
free. `build_files/shared/test-move-in.sh` (stand-in disks, the unlock and the pill swapped in by loading the helper as a module) and `tests/vm/suites/79-move-in.sh` (an NTFS disk on SPARE-1,
the disk's SHA-256 unchanged) hold it. By hand: a BitLocker disk, a really hibernated disk, real OneDrive placeholders, polkit's password for an internal disk.

**From another computer, over the network (R9-02)**: `ame system move-in share [--standard-port]` (`/usr/libexec/amethystora-move-in-share`, Python, run as the account in a terminal; `move-in` execs it) opens a Samba share for as long as its window is open and no longer than four hours. Nothing runs until then. It starts, in this order: a **guard** (the same file with `--guard DIR`, in a session of its own, waiting on a pipe), the **firewall helper** (`pkexec amethystora-hardening hold-port move-in-share [standard]`, started as `/usr/bin/pkexec` and never looked up on the account's `PATH`, which `20-tests.sh` holds; polkit action `org.amethystora.hardening.hold-port`, `auth_admin`, never kept, since a kept authorisation would let any program of the session reopen the firewall: runtime-only rich rules for the one port 44599 and the subnets of the default route's interface, none wider than a /16, each with firewalld's own timeout, removed when its standard input closes or it is told to stop; `standard` adds 445 to 44599 and is refused when 445 is taken; it prints `open IFACE SUBNET...`), then a user-run `smbd -F -s CONF` bound to that interface only (`hosts allow` the same subnets, SMB 3 with encryption required, no guest, no links followed, one share `Move-in` of `~/Moved in`) and `avahi-publish -s HOST _smb._tcp 44599`. The code (20 characters from an alphabet without look-alikes, in five groups of four: a recording of the NTLM login can be attacked offline, so about 99 bits) is random, goes to `pdbedit -t` on standard input and is shown once; Samba keeps its hash in `$XDG_RUNTIME_DIR/amethystora/move-in-share` (0700, refused unless that is tmpfs or ramfs), which is deleted when the share closes. smbd's standard input is a pipe we hold and it has a parent-death signal; Samba's `samba-dcerpcd` and `rpcd_*` daemons `setsid` away and outlive it, so the guard, on its pipe's end however the helper ended, kills the processes whose arguments name the share's `smb.conf` and deletes the folder. The wait is one `selectors` call on Enter, a signal pipe, two pidfds and the time limit: nothing polls. After the close, what was dropped (the folders, or one home folder whole) moves into the account's folders by hard link and unlink (a name that is there stays, the new file lands as `NAME (from your old computer).EXT`, an identical file is dropped, links and unknown things stay), and fonts of `Library/Fonts` go to `~/.local/share/fonts/Moved in`. `allow.d/listeners` has `/usr/bin/smbd 44599`; Control's Moving group has the entry `move-in-share` and the first look a card, once (`move-in-share-offered`, only when no Windows disk is found). It also ends when the kernel says the interface's IPv4 address, link or route changed (a netlink socket in the same wait, looked at two seconds later and only a different address counts), when logind says the computer sleeps or wakes (`gdbus monitor` as a child), and by a CLOCK_BOOTTIME timer that counts the sleep. The firewall helper refuses a way out that is not Ethernet or Wi-Fi (a VPN, a tunnel, a bridge). The share's folder must be a real folder of the account's (never a link: a link to the home would share it all), and a file that is its own destination is never unlinked. `build_files/shared/test-move-in-share.sh` (+ `.py`, as root, stubs for smbd, pdbedit, pkexec, avahi, ip, ss and firewall-cmd) holds it. A real `smbd` with the helper's configuration was tried on a private loopback (`podman unshare unshare --net`): SMB 3 and the code let in, SMB 2, a wrong code and anonymous are refused, a link out of the share stops. By hand: a real Mac's Finder on the port (and `--standard-port`), a second network.

**Bring your dotfiles (R9-09)**: `ame setup dotfiles [FILE]` (`/usr/libexec/amethystora-dotfiles`, Python, as the account, in a terminal; `--json` shows without asking, `--yes` applies and keeps what is here on a clash) reads the person's own old tiling configuration, in two text formats read from their public descriptions (a `bindsym KEYS COMMAND` / `set $v x` / `{ }` one, and a `bind = MODS, KEY, ACTION` / `$v = x` / `section { }` one; no product is named in anything shown), follows `include`/`source` only inside the home (depth 3, 20 files, 1 MiB each), and maps focus, move, workspace, send-to-workspace, close, full screen, float and resize onto the tiling's and GNOME's keys (`TARGETS` in the file), gaps (`gaps_in` is doubled: it is per window) and the frame onto the tiling's keys within the schema's ranges, and the frame colour to the accent of the nearest hue. The image's own keys are read with `gsettings` (the six key schemas, the one-key schemas the setup file allows, the custom bindings); a key another action has is a clash, asked and never overwritten (a clash with a custom binding is only kept). **Commands are never written**: a key that starts a program and the start-up lines are shown, because a setup file may hold no command. Nothing is written until Apply; then `~/.config/amethystora/setup-from-old.json` (0600) is applied with `amethystora-setup apply --yes`, and `setup-before-old.json` holds the replaced values (`ame setup apply` of it puts them back). `build_files/shared/test-dotfiles.sh` (+ `.py`, the real schemas with GSettings in memory, fuzz and nesting cases) holds it.

**Set up with your phone (R9-14)**: `ame system phone-setup` (or Control's entry, or the first look's card, once; `apps/phone-setup`, the window `amethystora-phone-setup`, a hard link of the apps' one program) is a step of the image's first look and of Control, not of GNOME's initial setup (`vendor.conf` is unchanged). Page one reads the phone's **Wi-Fi share code** with the camera (`apps/qr`, the crate the Vault's camera reading moved into: `rqrr`, the `--portal-camera` helper that is the program again by its own name, a 5-fps greyscale stream; `qr::wifi::parse` is strict: 32-byte name, a password of the length its kind allows, WEP and enterprise refused, `Debug` never prints the password), asks "Join NAME?", and joins through NetworkManager's `AddAndActivateConnection` over D-Bus (the password in that one call, then in NM's own store; a profile that did not activate in 40 s is deleted). Page two serves a page on `ADDR:44598` (ADDR from `ip route get`, never all addresses) after `/usr/bin/pkexec amethystora-hardening hold-port phone-setup` (by its full path, never found through the account's PATH; same polkit action as R9-02; closes when the window's pipe does): four workers over one locked state, a 2-s deadline for a whole request and 1.5 s for its first byte, 8-KiB requests, a 128-bit token in the path (constant-time compare), a nonce'd content-security-policy, the answer taken once, twenty wrong requests end it, ten minutes at most. The phone's language tag becomes a locale this computer has (`localectl list-locales`), its zone one of `timedatectl list-timezones`; **Use these** calls AccountsService `SetLanguage` and timedated `SetTimezone`. No hotspot fallback and no keyboard layout (said in the spec). Unit tests are in `apps/qr` (the code's parser, fuzzed) and `apps/phone-setup` (the server over loopback, the language and zone mapping); a camera, a phone and Wi-Fi are by hand (`64-r9-movein.md`).

### For developers: services and the graphics card (ame dev)

`ame dev` (`dev.just`; a group of its own, like `pill`) is for developers and is on every image. **`ame dev service add NAME [AS] [--port N] [--at-login]`, `start|stop|remove AS`, `list [--json]`** make a
database or a mail catcher for a project in one line (`/usr/libexec/amethystora-dev-services`, Python, as the account, never root; the recipes are thin). The templates are
`/usr/share/amethystora/dev-services/<name>.json` (postgres, mariadb, valkey which answers to `redis`, mailpit): each image pinned by digest (the digest alone, the tag a field of its own; Renovate's `dev-image` manager moves
the digest only; a new major version is by hand), the port, the volume, the variables; no image whose licence limits offering it as a service is offered by name, and none is carried:
`start` pulls it on the person's machine, said first with its size. The service is a quadlet of the account's own in `~/.config/containers/systemd/amethystora-dev-AS.container`
(user unit, label `amethystora.dev.service=AS`), `PublishPort=127.0.0.1:...` only (a test holds every template to it), a named volume `amethystora-dev-AS`, and not started at login
unless `--at-login`. A password is made at `add` into `~/.config/amethystora/dev-services/AS.env` (0600, in a 0700 folder; `DEV_PASSWORD` is its record, the maintainer's choice of
2026-11-16 over the Vault) and never printed or put on a command line (Valkey's is in a configuration file of its own, mounted read-only). `remove` asks in a terminal before the
data volume goes (type `DELETE`); with no terminal, or any other answer, the volume and the env file stay and a service made again takes the password back. **`ame dev ports [--json]`**
lists the account's TCP listeners with the program, its project folder (inside the home) and, for a container, its name, labels and service, matched by the published port from
`podman ps`; another account's port shows as "another account, or the system". The watcher needs nothing for it: it does not look at loopback listeners at all (`listeners()` skips
127.*, ::1), so a service is never a finding, and the same container on every address is one as any program is (`test-security-watch.sh`). The agent may list and read the ports;
`never.rs` refuses `add|start|stop|remove`. `test-dev-services.sh` (stand-in podman, systemctl, ss), VM suite 77, the manual's `dev-services.md`, knowledge `dev.md`.

**`ame dev gpu [--pull] [--deep] [--json]`** (`/usr/libexec/amethystora-gpu-compute`, Python, as the account, read-only) answers whether CUDA, ROCm or the render node work in a container. It
goes from the machine to the container and stops, per maker (NVIDIA, AMD, Intel), at the first step that fails, with one sentence and the command that fixes it: the cards (PCI class 0x03 and
0x12); the driver, which asks what is already decided (`amethystora-gpu-check offer` for the wrong image, the driver check's saved findings for Secure Boot's key and lockdown) and never decides
again; the host (NVIDIA: `nvidia-smi` and the CDI description, `nvidia-ctk cdi list` or `/run/cdi`/`/etc/cdi`; AMD: `/dev/kfd` and the render node; Intel: the render node); a rootless podman
container with the devices passed (`--device nvidia.com/gpu=all --security-opt=label=disable`; `/dev/kfd` and `/dev/dri`) running the maker's information tool; and `--deep`, NVIDIA only, a PTX
kernel run through `libcuda` in the same small image (AMD and Intel say it is not built). The NVIDIA images write the CDI description at every start (Universal Blue's `nvidia-install.sh` enables
`nvidia-cdi-refresh.service` and its path; the image skips both while the driver is not loaded; `20-tests.sh` holds both enabled): a description missing with the driver loaded is a fault of the
image, which the sentence says. Fedora's own udev rule gives every account `/dev/kfd` and the render nodes (group `render`, mode 0666), so no group is ever offered. The images are pinned by digest (the digest alone, the tag a field of its own) in
`/usr/share/amethystora/gpu-compute/images.json` (Python 3.14 slim, 44 MB; ROCm's `dev-ubuntu-24.04`, 1.2 GB; Renovate's `dev-image` manager moves the digest only) and **nothing is fetched
without `--pull` or `--deep`**, which say the size first and ask in a terminal; the agent may run the plain command and `--json`, `never.rs` refuses the two flags. It changes nothing and installs
no driver. `test-gpu-compute.sh` (stand-ins for the card, `/dev`, the helpers, nvidia-smi, nvidia-ctk and podman), VM suite 78, the manual's Hardware page, playbook `gpu-compute`.

**Developer image only.** A recipe for a dx feature lives in the shared `dev.just` or `system.just` and starts `[[ -x /usr/libexec/HELPER ]] || exec /usr/libexec/amethystora-dx-only "ame ..."`, one line and exit 69 elsewhere; the helpers are in `system_files/dx`.
**`amethystora-fetch`** is the only way a feature gets a program the image lacks: a manifest in `/usr/share/amethystora/fetch/NAME.json` (no other names), asked once, then checked before anything of it can run (binary: pinned SHA-256/512, HTTPS only, no path from an archive; container: pinned digest under `policy.json`, the project's own `ghcr.io/arsslensoft/` only with its signature, an empty digest there taking the signed tag once and keeping that digest; flatpak: Flathub with its GPG checks). A new version or digest in a manifest replaces nothing without another yes. State in `~/.local/state/amethystora/fetched.json`; root (try-image) in `/var/lib/amethystora/fetch`. **The tools container** (`containers/tools/Containerfile`, built and signed by CI) runs through `amethystora-dev-tools run`: `--network=none`, read-only, no capability, `--log-driver=none`, on copies of the files (never a mount of the account's own, never `:Z` on them). **`amethystora-dev-vm`** starts QEMU as the account, no libvirt, its window SDL with libdecor's plain title bar and never GTK (GTK starts a program for each icon, which `spawn=deny` refuses, and then aborts QEMU): an overlay on a base never written, passt inside a network namespace of pasta's whose nftables refuses every address the computer has, a new one within two seconds (passt's own options leave a service on `0.0.0.0` reachable through any address but the one the guest copies; pasta's death signal does not survive its change of user, so the helper's stdin ending is what stops it), virtiofsd `--readonly` for a shared folder that is never the home or a hidden folder, everything ending with the window. A disk naming a backing or data file is refused and its format is never guessed. **`ame system try-image`** takes only what `policy.json` demands a signature for, and root's part takes only a `repo@sha256` it checks again. `ame dev record` (rr) says where it cannot work: AMD with lockdown, `ptrace_scope` 2. The agent may only list (`never.rs`). `test-fetch.sh`, `test-dev-vm.sh`, `test-try-image.sh`, VM suite `78-dev-vm.sh`, the manual's `dev-tools.md`.

**The developer image's commands** (dx only; `dev.just` is shared, each recipe answers through `amethystora-dx-only` where its helper is missing, and those that take paths or
read "here" are `[no-cd]`). Helpers are in `system_files/dx/usr/libexec` (Python `-I` or bash), as the account, never root; `amethystora-agent-tools`' `never_dev.rs` refuses the agent
every part that changes something. Tests are `test-dev-*.sh`, VM suite `78-dev-tools.sh`, checklist `46-dev-security.md`, the manual's `developer-tools.md`.

- **Projects** (`ame dev projects`, `/usr/lib/amethystora/dev/projects.py`): the nearest folder with `.git` under the home, never the home itself; `~/.config/amethystora/dev/projects`
  narrows it. Used by clean, the doctor and the crash card.
- **`ame dev clean`** deletes only what was ticked in a terminal: each folder is opened component by component with `O_NOFOLLOW` and checked again (same inode, its marker file, no
  mount, no repository inside, nothing git tracks) at that moment, and the deletion never crosses a device or follows a link. Its git call runs in folders nobody chose: `GIT_NO_LAZY_FETCH=1` and an empty `GIT_ALLOW_PROTOCOL`, or a repository's settings name a program to run.
- **`ame dev ci`** runs act or gitlab-ci-local in bubblewrap, and only through `Network::command` (`apps/dev-project/src/ci/network.rs`): a namespace of its own behind pasta, closed to this computer's loopback, addresses and abstract sockets, or nothing starts. The engine's filter (`docker.rs`) puts the repository's key behind every volume, container and network name (`scope`) and takes it off the answers.
- **`ame dev container up`** shows every key not in `HARMLESS` and refuses what it cannot show: a build context outside the project, a link out of it, `__proto__`, a variable in a file's name, two things to start from. Compose files are read by one program for the question and the run (`COMPOSE`, in `engine()`'s environment): `podman compose` and podman-compose make different things of the same files. The image's label is asked about for compose too; its `config` output, every profile's, is shown and is part of what the yes covers.
- **`ame dev profile`** runs `perf record --user-callchains` (works at `perf_event_paranoid` 2) with debuginfod off and draws the page itself, with a CSP that runs its own script only.
- **`ame dev secrets`** is git's config hook `hook.amethystora-secrets` (git 2.54), so repositories' own hooks still run; the scan is `amethystora-agent-tools secrets`
  (`secrets.rs`, streamed, bounded), never prints a value, and a failure of its own lets the commit through with a warning. What a repository sets must not hide content: the
  diff is `--text` with no textconv, external diff, order file, replace refs or `diff.*` setting of its own, a long line is read in overlapping pieces, and what is not read (over
  100 MiB, an archive, Git LFS) is named. `test-dev-secrets.sh` has a case for each; a new way found gets one.
- **`ame dev identity`** writes `~/.config/git/identities/NAME.inc` and a conditional include (`worktree:` since git 2.56); the key is the Vault agent's public half. The prompt's
  segment comes from `etc/profile.d/93-amethystora-git-identity.sh`, pure bash.
- **The developer doctor** is `amethystora-doctor --dev` (or `--only dev-*`), which sources `dev/doctor.sh`; every finding names `playbook/wont-work-here`.
- **The crash card** (pill key `crash-card`, off; `modules/pill/crash.js`): one `journalctl --follow` for process numbers only; `amethystora-dev-crash` never asks the journal for
  `COREDUMP_ENVIRON` or `COREDUMP_CMDLINE` (a test holds it).
- **Database states** (`ame dev service save|restore|states|drop|branch`, `amethystora-dev-states`): the service is stopped, the copy goes into a staging folder beside the data and
  `mv --exchange` swaps them only once whole; a volume without the state labels is never written or removed. Service names may not hold `--`.
- **The developer image's defaults** are `zz2-amethystora-dx.gschema.override` (`crash-card`, `dev-answers`), compiled by `compile-extension-schemas.sh`, which `build-dx.sh` runs
  again after copying its files.
- **Developer answers** (`modules/search/devanswers.js`, pure, `test-search-dev.mjs`): whatever was decoded out of a token or base64 is `secret`: copied under
  `Symbol.for('amethystora.clipboard.secret')`, never as a result's `clipboardText`.

### New machines

- **How long it takes to start** (`/usr/libexec/amethystora-start-times`, `ame system start-times`, Control's System page; R7-51). `amethystora-start-times.service`
  is `Type=exec` and waits for the start to finish with `systemctl is-system-running --wait`: no timer and no polling. It records `FinishTimestampMonotonic` less each
  disk's unlock (the journal's start and finish of `systemd-cryptsetup@*`), and nothing on a soft reboot, into `/var/lib/amethystora/start-times/seconds.tsv`: a date and
  seconds, never a time of day, and keep it to that. The file is `root:wheel 0640` in a 0750 folder (a calendar of a machine's use is the administrators' alone; an account outside
  wheel gets no card, and an unreadable file never says "nothing measured"), the first line and the rest of its week are kept when it is trimmed (1000 lines at most), a write that does not
  complete keeps the file as it was, and a stamp in `/run` keeps a restart of the unit from measuring a boot twice. The unlock is found by the journal's two message ids, an index
  lookup, never a unit pattern. It reports what it measured, also when it looks bad: "Still as fast as day one" only where the oldest home folder shows measuring began in the machine's first
  week (a machine updated into this says "as fast as when it began to be measured" and since when), "a little more slowly" past 10 % and 1 s, "more slowly" (the doctor's `slow-start`,
  so Something's wrong too) past a quarter and 3 s. What changed (the update it came with, what took longest, the disk's unlock and the splash left out) is worked out only when asked
  (`start-times why`, Control's button, the doctor when slower), never in `--fields`, which the Control list waits on, and never stored.
- `user-setup.hooks.d/17-welcome.sh` opens `amethystora-manual welcome` once per account, through
  `systemd-run --user`, because the setup service kills what it leaves behind. The Manual itself
  spawns nothing. Ninety seconds later, `/usr/libexec/amethystora-layout-offer` offers classic windows
  in a notification, which only `ame desktop layout classic` acts on. The classic layout is the tiling
  turned off in its own key, which an update leaves as it is.
- `amethystora-gpu-check.timer` offers the image whose driver drives the machine's NVIDIA card (PCI class
  `0x03`, vendor `0x10de`, by device ID, see Drivers), or the image without the driver on one with no card
  NVIDIA's driver drives, once per machine, through `amethystora-notify-users --action` and `ame system rebase IMAGE STREAM`. It
  never switches by itself; its state is `/var/lib/amethystora/gpu-check`.
- The hourly snapshots of the home folders are on from the first boot of a machine installed from an
  Amethystora ISO: both kickstarts leave `/var/lib/amethystora/new-installation`, which
  `system-setup.hooks.d/26-snapshots-new-installation.sh` acts on and removes. A machine updated into it
  keeps them as its owner left them.
- `amethystora-backup` stores `amethystora-setup-manifest`'s JSON beside each backup, as a restic
  snapshot tagged `amethystora-setup` (no secrets in it), and `ame restore-setup`
  (`/usr/libexec/amethystora-restore-setup`) makes the setup again from it, each step chosen first.
  Anything that can add a snapshot can write that manifest, an append-only repository's compromised
  client included, so nothing in it runs unread: it never runs the Brewfile it keeps (Ruby), installs
  Homebrew's names only, asks before each tap and each Flatpak remote the machine lacks, and checks every
  name as `ame setup` does. Its loops read on fd 3, so that what they run keeps the terminal to ask on.

### The forensic start of the live ISO

The live ISO's third menu entry, **Start without touching the disks** (`iso/live/iso.yaml`, `iso/live/forensic`, manual `forensic-start.md`), carries
`amethystora.forensic=1` and the arguments `amethystora-forensic args` prints (`systemd.swap=0` only stops swap found by GPT type: `fstab=0` is what stops
fstab's; `noswap` is livesys's own switch, which only turns on a swap file of the live medium; `systemd.zram=0`, `systemd.gpt_auto=0`, `noresume` (systemd resumes
from the HibernateLocation EFI variable too), `rd.*=0`, `nodmraid noiswmd`; `rd.dm=0` is DM RAID only). It is **the live ISO's alone**: `build.sh` installs
`amethystora-forensic` and its units, `20-tests.sh` fails if any is in the image. Titanoboa writes each entry as `menuentry '<name>'`, so there is no help text and no
quote in a name: the name says "software read-only, not a hardware write blocker", and the manual says the same. **The read-only flag (`blockdev --setro`) stops
write(2) on the node (EPERM) and read-write mounts only: the block layer's bio_check_ro() merely warns, so a driver that submits its own bios (swap, bcache, md and dm
targets opened read-write, swapon) is not stopped. That is why nothing of those is started and what a person starts is started read-only.**
`amethystora-forensic.service` (`ConditionKernelCommandLine=amethystora.forensic=1`) runs **before systemd-udevd** and writes `/run/udev/rules.d/01-amethystora-forensic.rules`
(`ENV{UDISKS_IGNORE}`, `ENV{ANACONDA}`, `RUN+=` `amethystora-forensic guard` on add and change, `forget` on a disk's removal), links `64-md-raid-assembly.rules`, `69-dm-lvm.rules`
and `69-bcache.rules` to /dev/null in the same folder (`overrides`: `build.sh` holds each to a file of the live system), sets LVM's event activation off and
`AUTO -all` for mdadm, masks the units that touch disks with `--runtime` (the `MASK` list: add a new disk-touching unit of the image there), writes the automount and
autorun keys, locked, in a dconf file, and records the loop and device-mapper devices that exist then (`own-devices`, major:minor, never a name). The guard leaves alone
the live medium's whole disk only when it is removable, USB or optical (a built-in disk with the live partition on it is read-only like the rest), memory, the recorded
devices, and a disk made writable on purpose (`amethystora-forensic writable`: needs `ID_SERIAL_SHORT`, known by it, forgotten when the disk leaves). `lvm-activate VG` is the
only way the manual gives to open LVM: `vgchange -ay --config 'activation { read_only_volume_list = [ "VG" ] }'`, refusing a group with a snapshot waiting to be merged and
putting back one whose active volume came up writable. `amethystora-forensic-session.service` runs after livesys (which makes the installer launchers at boot) and removes
them. "Disks read-only" is the live pill (a user service holding `/usr/libexec/amethystora-pill`), no extension code; it is "A disk is writable" when `verify` finds one (a
swap on a disk of the seized computer counts). `build.sh` runs `forensic/test.sh`, `udevadm verify` and `systemd-analyze verify`, and holds `iso.yaml` to the helper's arguments; the
`live-iso` job reads the ISO's own grub.cfg. `tests/vm/forensic-live.sh` (not in `run.sh`) starts the ISO's kernel with the entry's arguments on a disk of
ext4/XFS/btrfs/LVM (and a thin pool)/LUKS/swap/RAID1 and compares its checksum before and after.

### Your setup as a file

`ame setup save|diff|apply` (`/usr/libexec/amethystora-setup`, the `setup.just` group) keeps the
account's setup in `~/.config/amethystora/setup.json`: what `amethystora-setup-manifest` writes, less
the machine and everything that is an address or a script (the Flatpak remotes, the Brewfile, templates
and package managers of the account's own, the AUR's switch). A file can be shared, so it names things
only. Its settings are a fixed short list, and only where the account changed them from the image: the
layout, the dock's apps, keybindings by schema and key (the image's own custom keybindings by id, and
only their binding), and the tiling's settings in `tiling` (the script's `TILING_KEYS`, each checked against its
type and range; never `enabled`, the window rules, a picture's path or a workspace's name or folder; test-setup.sh holds the table to the
schema). Never add a GNOME key that can hold a command, or a field that
is an address. The script refuses a file with a key or a name it does not know, `save` included;
`apply` shows what it adds and sets and asks first (`--yes` skips that), and takes nothing away without
`--remove`, which always asks in a terminal. `build_files/shared/test-setup.sh`, run by `20-tests.sh`
against stand-ins for flatpak, brew and GNOME, checks all of this. The manual page is `setup.md`.

### Kits

`ame apps kit list|show KIT|add KIT|remove KIT` (`/usr/libexec/amethystora-kit`, `apps.just`; Control's Apps page, group Kits; the manual's `kits.md`) is the apps for a line of work, picked once and installed in one
go: electronics, CAD and 3D printing, music production, streaming, game development, data science, a security lab, security hardware. A kit is two files in `/usr/share/amethystora/kits`: `KIT.json`, a setup file of `version` and
`flatpaks.system` (Flathub apps) and nothing else, which `amethystora-setup`'s own check reads as it is, and `about/KIT.json`, its name, description and a name and a reason for each app, which `check-translations.js` puts in
the `.pot` (not in `DATA`: the helper translates them itself, and `list --json` gives each kit's `title` and `summary` in the session's language, which Control's list reads in the background). The helper drops a kit whose setup file holds more (Homebrew, a setting, a container), because the setup check would let it through. `add` shows the kit's
apps with their reasons, then is `amethystora-setup apply` on the file (the same list and question, no `--yes`, never `--remove`; `AMETHYSTORA_SETUP_KIT` only silences its line about the rest of the machine);
`remove` is not `apply --remove`, which would take away everything the kit does not name: it asks about each of the kit's installed apps, default no, and uninstalls through `amethystora-uninstall` (data to the trash).
Which apps each kit names is the maintainer's, 5 to 10 each, free software, every ID on Flathub and not end of life: `check-windows-programs.yml`'s `kits` job asks Flathub weekly and on a change to a kit, and
`test-kits.sh` (from `20-tests.sh`) holds the shape, the two files to the same apps, the words free of characters gettext's fast path cannot take, and a bad kit refused before anything runs. The agent may `list` and `show`;
`add` and `remove` ask, so the user runs them, as `ame setup apply`. Nothing is installed into the image, no package layered, no container template named (the setup file cannot name a built-in one), no Homebrew formula.
Suite 40-kits.sh. Not done: Control's Remove, kits naming a container template for tools only a distribution packages (the security lab's), a local remote in the suite.

### An image of your own

`arsslensoft/amethystora-image-template`, a repository of its own, builds an image `FROM` the stable image,
signed with its owner's cosign key. Its build runs two scripts shipped here, so keep their arguments as
they are: `/usr/libexec/amethystora-trust-image` (`ame system trust-image` on a machine, before it
switches) writes the owner's key, a `registries.d` file and a `sigstoreSigned` policy entry for the
image's repository, and refuses Amethystora's own repositories; `/usr/libexec/amethystora-image-check`
fails a build that loosened the signature policy, carries Fedora's logo or release package, or lost the
`ame` commands, and `20-tests.sh` runs it on every Amethystora image. The image's policy takes a
repository it does not name unsigned (Fedora's `insecureAcceptAnything` for `docker`), which is why the
trust comes first. `ame system rebase` must keep taking signed images only. The manual's section is
`own-image.md`.

The template's `build_files/files.sh` makes its `setup.json`, `branding/` and `policy/` part of the image with
three more scripts shipped here, so keep their arguments too (`plans/done/PLAN-image-editor.md`):
- `amethystora-setup bake FILE [--root DIR]` takes the file `ame setup save` writes as every machine's and
  account's defaults, through what the image already reads: `preinstall.d/image-setup.preinstall` (Flathub's
  apps only), `zz2-image-setup.gschema.override` (the dock, the extensions, keybindings, layout and tiling, the
  image's own extensions always kept on), compiled into each extension's own schemas as `build-gnome-extensions.sh`
  does, a dconf file for the image's custom keybindings, and `/usr/share/amethystora/image-setup/{theme,Brewfile}`,
  which `11-theme.sh` and `18-image-brewfile.sh` read for a new account. It fails on what the image lacks.
- `amethystora-brand DIR [--root ROOT]` sets the name (`PRETTY_NAME` "NAME, built on Amethystora", `VARIANT`;
  `ID=amethystora` stays, which bootc-image-builder and the installers go by), the wallpaper
  (`image-setup/backgrounds`, which `amethystora-theme` lists before every theme's own, and `zz3-image-branding`),
  the logo (About's and GDM's Fedora-named files), the login picture, through
  `/usr/libexec/amethystora-login-background`, which `12-login-screen.sh` uses for Amethystora's own, and the look
  (`image-setup/{style,icons,font,mono-font}`, which `theme/lib.sh` reads after the account's own choice and before
  the theme's). `amethystora-image-check` takes a Fedora-named logo only as Amethystora's picture or the owner's.
- `amethystora-image-policy DIR [--root ROOT]` takes `policy/`: `agent.conf`, `security` (a profile, then
  `KEY=VALUE` switches through `amethystora-security-config`), `hardening` (only its `BUILD_SAFE_ON` and
  `BUILD_SAFE_OFF` switches, through `amethystora-hardening set`, which a build can apply), `desktop.json` (its
  `DESKTOP_KEYS` table of GNOME settings into `zz4-image-policy`, each lockable through a dconf file and lock, and
  image extensions turned off), `updates` (`uupd.timer` on or off and a drop-in for when), and the company's
  network, none of which may hold a secret, since an image can be read by anyone who can pull it: `proxy` (GNOME's
  proxy, lockable, and `environment.d`; host and port, never a login), `dns` (`amethystora-dns on custom`, at
  build only), `flatpak-remotes/` (`/etc/flatpak/remotes.d`, https, the key checked against `NAME.fingerprint`;
  `--only flatpak-remotes` runs before `bake`, which then takes apps from them) and `vpn/` (NetworkManager
  keyfiles of an installed plugin or WireGuard, 0600, without a password, key, key file or `[vpn-secrets]`, and
  their CA certificates in `/etc/pki/amethystora-vpn`). The website's editor
  reads `DESKTOP_KEYS`, `BUILD_SAFE_*`, the hardening and security helpers' tables of words and `TILING_KEYS` out of
  the scripts (`npm run sync:image-editor`): keep their shapes, or change the reader with them.
`test-setup.sh`, `test-brand.sh` and `test-image-policy.sh` check all three against stand-ins in `20-tests.sh`. The template's `build-iso.yml` builds
an owner's two ISOs from this repository's `iso/` at a pinned commit: keep `@IMAGE@` in `iso.toml` the image's whole
repository, and the live ISO's sealed installer for `ghcr.io/arsslensoft` images only. The editor that writes the files
is `/build` on the website (`../amethystora-website`, `src/lib/image-editor.mjs`).

### Sealed images

`:stable-sealed` is each of the six stable images sealed (`Containerfile.sealed`, after Fedora's sealed
test images, https://github.com/travier/fedora-atomic-desktops-sealed, CC0-1.0): a UKI signed with
Amethystora's Secure Boot key carries the composefs digest of the whole tree in its kernel command
line, and the initramfs mounts the system only with fs-verity required. Experimental and for new
installations only: bootc cannot move an ostree deployment to the composefs backend or back, so the
ostree images stay the default.

- **Built in the stable build job**, right after `just build-ghcr`: `just seal` builds `FROM` the local
  image, before it is rechunked. `build_files/sealed/00-sealed.sh` takes out rpm-ostree (with
  `rpm -e --nodeps`: tuned requires it on a bootc system, and dnf would take tuned-ppd with it), bootupd
  and GRUB, installs systemd-boot, copies `system_files/sealed`, sets `image-tag` to `stable-sealed`,
  ships the certificate as `/usr/share/amethystora/secure-boot/amethystora-uki.der`, rebuilds the
  initramfs with dracut's `bootc` module and the image's own `amethystora-sealed`, and writes `SOURCES`
  again. chunkah rechunks the tree **before** the digest: nothing may change the tree after `bootc
  container ukify` (`10-uki.sh`) has read it, and the UKI under `/boot/EFI/Linux` is the only thing
  added afterwards. `10-uki.sh` builds the UKI unsigned; `15-sign-uki.sh` signs it and systemd-boot in
  the `signer` stage, a pinned Fedora image with only sbsigntools added, the one place the Secure Boot
  key is mounted. Pin Fedora's image from `registry.fedoraproject.org` (the Justfile's `fedora_image`
  too): quay.io stops serving a digest of `fedora:44` as soon as Fedora moves the tag, which it does
  daily, and that broke sealing in October 2026. `20-tests-sealed.sh` checks the signatures, the
  digest and the command line. The UKI's kernel arguments are the image's `kargs.d`,
  there is no other way to add one to it, and they never include a debug shell: `rd.shell=0
  rd.emergency=halt` stop a boot that fails in the initramfs, where dracut's emergency mode would,
  with root locked, go on into an unchecked `/sysroot` with the disk unlocked. At boot, systemd-stub
  (262) still appends to that command line, under Secure Boot too: the firmware's SMBIOS string
  `io.systemd.stub.kernel-cmdline-extra=` and the `.cmdline` of add-ons signed by any key shim trusts
  (Fedora's, and every certificate in MokList, the module keys included), each measured into PCR 12, and
  PCR 7 does not change. So the sealed disk unlock binds PCR 12, and `amethystora-sealed` refuses an image
  named there.
  **Two builds**: `Containerfile.sealed` prepares, rechunks into `sealed_build` and ends with the tools
  image; `Containerfile.sealed-uki` reads the tree back with `FROM oci:` and builds, signs and tests the
  UKI. buildah does not wait for a `FROM oci:`, and in one build that stage started before chunkah had
  written the tree (2026-11-06): keep them two.
- **Keys: shim and MOK** (the maintainer's choice of 2026-10-04, over replacing the firmware's PK, KEK
  and db). The private key is the `SECUREBOOT_KEY` secret, separate from the cosign key; its certificate
  is `secure-boot.crt`, which `just seal` checks the key against. Until both exist, and always for pull
  requests, `just seal` signs with a throwaway key and labels the image
  `org.amethystora.secure-boot-key=throwaway`, which CI never publishes. Never replace the certificate:
  every sealed machine trusts that one only.
- **Published** with gzip layers (the composefs backend cannot pull zstd:chunked yet, bootc-dev/bootc#2408),
  pushed twice and attested (signed and tagged by the `sign` job), then removed from the runner before the rechunk needs
  the disk. It has no SBOM of its own. A failure fails a merge group, but never keeps the stable image
  from publishing (`continue-on-error`). Stable Images does not run on pull requests (Latest Images builds the
  same six images there), so a change to sealing is tried with a dispatch of Stable Images on its branch.
- **Installed** only by `iso/live/amethystora-install-sealed`, in the live ISO, since Anaconda cannot
  install the composefs backend: a whole disk, a 2 GiB ESP, a discoverable root partition (LUKS2, always, btrfs,
  subvolume `root`), `bootc install to-filesystem --composefs-backend`, then shim placed in
  `EFI/amethystora` in front of systemd-boot (`grubx64.efi`), a firmware boot entry, and every
  `/usr/share/amethystora/secure-boot/*.der` of the image queued with `mokutil`.
- **In the image**, a sealed machine is told apart by `/usr/share/amethystora/sealed`. It has no
  rpm-ostree, so read deployments through `/usr/libexec/amethystora-deployments`, which prints
  `rpm-ostree status --json`'s shape on both kinds of image (on a sealed one from `bootc status`,
  through pkexec and `50-amethystora-deployments.rules`), and branch on the marker for anything that
  changes kernel arguments: they cannot change there. `amethystora-signed-updates.service` does not run
  on it. The manual's `streams.md#sealed-images` describes it for users.
- **`amethystora-sealed` is the seal's second check; keep it.** Up to 1.17.4, bootc's initramfs took
  fs-verity from the disk's own `composefs/meta.json` and mounted an image put under
  `composefs/images/refs/` unmeasured (GHSA-g77m-w5pv-gphg), and a failed root setup could still reach
  switch-root (GHSA-9889-q45r-84v7, reported by the maintainer); 1.17.5 fixes both, in an initramfs built
  with it. The module's `amethystora-sealed-verity.service`, which `initrd-root-fs.target` requires, runs
  after `bootc-root-setup.service` and halts unless every composefs mount has `verity=require`, the root's
  image is one the command line names and is stored as `composefs/images/<digest>`, and the command line
  names one image of each format, as the UKI's own does (what is appended at boot: see the UKI above).
  Never the emergency target: its locked root account lets the boot continue. An install made by a kernel
  without fs-verity is refused the same way.
  `20-tests-sealed.sh` runs the check on the UKI's own command line.
- **`systemd.import_credentials=no`** is in the sealed `kargs.d`: credentials from SMBIOS, a hypervisor
  or a TPM-encrypted file on the ESP could add a drop-in to any unit, the guard's included (shown in
  the VM with SMBIOS), and systemd's own units take root's password, SSH keys, udev rules and files
  from them. Plain ESP credentials are already ignored. Nothing in the image uses credentials.
- **Verified in a VM on 2026-10-10**, with the release key, QEMU and OVMF holding Microsoft's keys and
  the image's certificates in MokList: the firmware's fallback path starts shim, shim systemd-boot and
  the UKI; Secure Boot enabled, lockdown on, `composefs=` in `/proc/cmdline`, the root mount
  `verity=require`; a changed object reads as an I/O error; the same disk without our certificate stops
  at shim's Security Violation; the guard halts a disk whose image file lost fs-verity, also when an
  SMBIOS drop-in tries to switch it off (2026-10-11, with `systemd.import_credentials=no`); and `bootc
  switch` applies `policy.json` (an unsigned image under a `sigstoreSigned` rule is refused). Fedora's
  shim in the image carries both Microsoft's 2011 and 2023 signatures. **Not verified:** the MOK
  manager's enrolment screens, LUKS and the TPM, uupd updating a sealed machine, and real hardware.

### COPR Package Installation

COPR packages use the `copr_install_isolated()` helper function from `build_files/shared/copr-helpers.sh`:
```bash
# Install packages from COPR with isolated repo enablement
copr_install_isolated "ublue-os/staging" package1 package2

```

This function:
1. Enables the COPR repo
2. Immediately disables it
3. Installs packages with `--enablerepo` flag to prevent repo conflicts

### Making Package Changes
All of it in a checkout of Amethystora-Layers, whose pull request builds every layer. Once merged, its layers are
published, and `bump-base-images.yml` proposes them here, where the image's tests run on them. A change that needs both
repositories (a package, and the setting or test that goes with it) lands there first. To try both before either is merged,
see Build layers.
1. Edit the appropriate shell script in `build_files/base/` or `build_files/dx/`
2. Add packages to the appropriate array (`FEDORA_PACKAGES` or `COPR_PACKAGES`)
3. For version-specific packages, add them in the Fedora version case statement
4. Validate shell script syntax: `bash -n build_files/base/04-packages.sh`
5. Run pre-commit hooks: `pre-commit run --all-files`
6. Test with container build if making critical changes

### Package Security Model
**CRITICAL**: Packages are split into separate arrays to prevent COPR repos from injecting malicious versions of Fedora packages:
- Fedora packages are installed first in bulk, from Fedora's repositories by name (`--repo=fedora --repo=updates`, and `updates-testing` on beta): the akmods Copr and negativo17's `fedora-multimedia`, which outranks Fedora's, are still enabled at that point
- COPR packages are installed individually with isolated repo enablement
- Every third-party repository's signing key is pinned by fingerprint: `pin_repo_key` (`copr-helpers.sh`, with the Copr projects' fingerprints in its table) fetches the key a repository file names, refuses any other, keeps it in `/etc/pki/rpm-gpg` and points the file at that copy, so that dnf never takes a key from the server; `20-tests.sh` fails on a pinned repository that still names one. A new repository or Copr project gets its fingerprint there
- RPM Fusion's release packages come from volunteer mirrors, and dnf checks no signature on a package given as a file or URL: `rpmfusion_release_install` takes RPM Fusion's keys from Fedora's signed `distribution-gpg-keys` and installs the release packages only with a valid signature
- Downloads outside a package manager are pinned by SHA-256 in the script that fetches them (Starship, Sweet, the
  themes' fonts from Google Fonts at one commit in `09-fonts.sh`), the apps' crates by `Cargo.lock`'s checksums and the agent's embedding model by its revision and SHA-256, both in Amethystora-Apps (the model's licences in `usr/share/licenses/potion-base-8M`, named in `NOTICE`), and Flathub is added from the base image's own `flathub.flatpakrepo` after its key is checked

### Licences and trademarks

The repository is Apache-2.0, and the image is not: it redistributes other people's work on their
terms. `NOTICE` is where each of those is named, and `20-tests.sh` checks what follows.

- **A file under another licence says so.** Name it in `NOTICE` and ship its licence in
  `system_files/shared/usr/share/licenses/<project>/`. The zsh configuration is Prezto's and zimfw's
  (MIT); `50-usb-realtek-net.rules` is GPL-2.0 and says so in its first lines.
- **Credits stay as their authors wrote them.** The udev rules name who wrote each and where
  (`ublue-os/config/pull/...`); `debrand.py` leaves such comment lines alone, and so should an edit.
- **Licence texts stay in the image.** Do not delete a package's documentation without first moving
  its licence, copyright and NOTICE files, as `05-override-install.sh` does.
- **Nobody else's logo.** Not in the icon packs (`branding/icons.mjs`), not in the top bar, not from a setup
  hook. Fedora's guidelines ask a remix to carry neither
  `fedora-logos` nor `fedora-release`, and to describe itself without Fedora's name: say that
  Amethystora is built on Fedora, never that it is a Fedora desktop.
- **Source travels with what asks for it.** A package from RPM Fusion, negativo17, Terra or Copr under the
  GPL, LGPL, MPL, EPL or CDDL has its source package fetched into the image by `source-manifest.sh`.
  The kernel modules built outside any repository (xpadneo, xone) only warn there, so `20-tests.sh`
  requires their source packages.
- **A package's own gaps are ours to fill.** Falco's leaves out the licences of the libraries
  compiled into it: they ship in `usr/share/licenses/falco/bundled`, at the versions its release pins,
  and NOTICE names them. Its probe is passed on under MIT (`driver-MIT.txt`).
- **A file the ISOs change says so.** `iso/live/build.sh` marks each Anaconda file it edits, and NOTICE
  names the changes, as it does for GNOME Tour and Solaar.

## Configuration Files

### Key Configuration Locations
- `system_files/shared/` - System-wide configurations
- `build_files/base/` - Base image build scripts
- `build_files/dx/` - Developer experience build scripts
- `build_files/shared/` - Common build utilities
- `.github/workflows/` - CI/CD pipeline definitions

### Linting/Build Configurations
- `.pre-commit-config.yaml` - Pre-commit hook configuration
- `Justfile` - Build recipe definitions and validation
- `.github/renovate.json5` - Automated dependency updates
- `Containerfile` - Container build instructions

## Build System Deep Dive

### Justfile Structure
The `Justfile` is the central build orchestration tool with these key recipes:

**Validation Recipes:**
- `just check` - Validates Just syntax across all .just files
- `just fix` - Auto-formats Just files
- `just validate <image> <tag> <flavor>` - Validates image/tag/flavor combinations

**Build Recipes:**
- `just build <image> <tag> <flavor>` - Main build command (calls build.sh)
- `just build-ghcr <image> <tag> <flavor>` - Build for GHCR (GitHub Container Registry)
- `just rechunk <image> <tag> <flavor>` - Rechunk image for optimization
- `just seal <image> <tag> <flavor>` - The sealed variant of a built image, `localhost/<image>:<tag>-sealed`
- `just secure-boot-key` - Makes the sealed images' Secure Boot key and `secure-boot.crt`, once

**Image/Tag Definitions:**
```bash
images: amethystora, amethystora-dx
flavors: main, nvidia-open, nvidia-lts
tags: stable, latest, beta
```

**Version Detection:**
- `just fedora_version <image> <tag> <flavor>` - The Fedora release of the pinned layers (`layers_set` in `layers/lib.sh`)
- `stable` and `latest` are built on the same layers; `beta`, only ever built by hand, takes the newest beta set
- The release and a kernel to stay on are set in Amethystora-Layers' `versions.yml`

Do not assume the streams sit on different Fedora releases. They frequently
resolve to the same major version, so anything version-dependent must key off
the value this recipe returns rather than off the stream name.

### Build layers
A commit rebuilds the image alone: what it is built on is images of their own, which two other repositories publish.

**Built in [Amethystora-Layers](https://github.com/Arsslensoft/Amethystora-Layers)**, every day and on every change there,
and pulled here by digest: the packages layer of each flavor (Universal Blue's base, the kernel and its modules, the
packages), dx's on top of it, and the assets (fonts, the GTK theme, emoji lists, the dictionary).

- `image-versions.yml` pins one digest, the **set**: a small signed image whose `org.amethystora.layers` label names the
  digest of every layer, the base image, the kernel and the Fedora release, all of one build. `layers_set`
  (`layers/lib.sh`) checks its signature against `keys/amethystora-layers-cosign.pub`, with the annotation that says it was
  made for that set, holds every value to its shape, and the build takes everything from it. `stable` and `latest` share
  it; `beta` takes the newest beta set.
- `bump-base-images.yml` pins the new set daily, after it is built, and refuses one older than the pinned one. The pull
  request's checks are what decides whether new packages reach the image.
- The scripts that make the assets travel in their layer: `build.sh` runs their `install` halves from `/assets/build`, and
  `20-tests.sh` runs `recolor.py --check` and the dictionary's builder from there.
- Every package of that repository is public: pull requests, the bump and a local build read them with no login. A new
  package on GHCR starts private, so look at it (`skopeo inspect --no-creds`) after its first publish.
- `debrand.py` is in both repositories and must be the same file: the packages layers' stamp is its sum, and
  `07-debrand.sh` warns and reads every file again when they differ.
- The module signing key is that repository's alone. `test-ci-chain.sh` fails on anything here that asks for it.
- **To try a change of both repositories together**, before either is merged: build the layers there
  (`scripts/plan.sh > /tmp/plan.json`, `sudo scripts/build.sh /tmp/plan.json assets main`), then here
  `sudo AMETHYSTORA_LAYERS_PLAN=/tmp/plan.json just build amethystora latest main`.

**Built in [Amethystora-Apps](https://github.com/Arsslensoft/Amethystora-Apps)**, whenever the apps change there and every
Monday: `amethystora-layer-apps`, one layer for every image, which `image-versions.yml` pins by its own digest and
`layers_apps` checks against `keys/amethystora-apps-cosign.pub`. The build mounts it at `/apps-stage`:

| Folder | What it is |
|---|---|
| `out/` | the programs, the agent's model and the crates' licences, which `13-apps.sh` installs |
| `usr/` | Node with its own libraries, which `20-tests.sh` runs its JavaScript checks on |
| `apps/` | the sources the programs were built from, which the `ctx` stage puts at `/ctx/apps` for the image's tests |
| `contract/` | the crates' tests that compare the apps with `system_files`, which `20-tests.sh` runs against this commit's files |

- **`apps/` is not in this repository.** Outside an image build, `layers/apps-sources.sh` fetches it at the pinned layer's
  commit (the Lint, Unit and Integration workflows do, and `check-translations.js` needs it on your machine), and git ignores it. To
  work on both repositories at once, make it a link to a checkout: `ln -s ../Amethystora-Apps/apps apps`.
- **A change that needs both** (a justfile and the never list, the watcher's files and the Vault's): the image build here
  fails on `contract/` until both sides have it. Open the pull request here first, name its commit in Amethystora-Apps'
  `versions.yml` with the change to the apps, merge that, then pin the layer it publishes here. To try it before that, make
  the layer there (its README) and build with `sudo AMETHYSTORA_APPS_LAYER=localhost/amethystora-layer-apps:VERSION just build`.
- **The translators' lists stay here**, since they also hold the launchers' and the manual's words. `bump-base-images.yml`
  writes them from the new apps' code when it pins a layer, and Lint holds them to it.
- A layer that is published is one whose tests all passed: there, the tests and the programs build at the same time, and
  the layer is made of both.
- **In CI** (`reusable-build.yml`): where `PUBLISH` holds, each image job pulls every layer in `Fetch layers` (a login) before
  its build step, which has no token and no key (`AMETHYSTORA_LAYERS=fetch` pulls and stops). After an image builds, the
  older tags of the layers it used are untagged, so that a prune reclaims them.
- **Order.** `system_files` is copied over the packages now (`build.sh`), not under them: ours win over a package's
  file of the same path, and a package's file triggers never see ours, so `build.sh` and its scripts run what they
  need themselves (schemas, icon and font caches, the MIME and launcher databases). dx's packages install before
  17-cleanup, with only Fedora's repositories on (`disable_third_party_repos` in both repositories' `copr-helpers.sh`, which 17-cleanup
  runs too), and so are in the initramfs's view. The build tools (`glib2-devel`, `gettext`) are installed once in the
  packages layer, listed in `tools.list`, and taken out by `build.sh` less what another package needs. Debranding
  reads every file in the packages layers and, in the image (`debrand.py --newer`), only what came after them, as long as the
  layers were debranded by the same `debrand.py` (its sum is their stamp): otherwise it reads every file again.
- `build.sh` prints how long each step took, and one `::notice::` with all of them.
- **The Vault's users come first.** The kernel layer makes them from their sysusers files before `prepare.sh`, as
  they were when `system_files` came first: without them every package's system user and group number shifts, and a
  machine installed earlier keeps its own `/etc/group`, so a file such as dx's `dumpcap` would belong to another group
  there. A new sysusers file in `system_files` goes there too (Amethystora-Layers' `kernel.Containerfile`), or numbers move.

### Containerfile Multi-Stage Build
The `Containerfile` is the image's own build, once per commit, on the layers `layers/lib.sh` found:

1. **Stage `brew`** and **`ctx`** (FROM scratch): the build context (system_files with brew's files under it,
   build_files, branding fonts, `po/`, and the apps layer's `apps/` for `20-tests.sh`)
2. **Stages `apps` and `assets`**: the apps and assets layers (`APPS_IMAGE`, `ASSETS_IMAGE`), mounted at
   `/apps-stage` and `/assets`: `13-apps.sh` installs from `/apps-stage/out`, `20-tests.sh` runs its Node, and
   `build.sh` copies `/assets/out` in. Neither Rust, Node nor ImageMagick reaches the image
3. **Stage `base`** (FROM the packages layer, `PACKAGES_IMAGE`, packages-dx's for a dx image): one `RUN` of
   `build.sh`, which ends with the `/opt` link, then `bootc container lint`. No key is mounted: the kernel
   modules were signed in Amethystora-Layers
4. **dx**: not a stage of its own. `just build amethystora-dx` passes `IMAGE_FLAVOR=dx`, and
   `build.sh` runs `build-dx.sh` inside the `base` stage once the rest has finished

**Build Arguments:**
- `PACKAGES_IMAGE`, `APPS_IMAGE`, `ASSETS_IMAGE` - The layers the image builds on (see Build layers)
- `APPS_REVISION` - The commit of Amethystora-Apps the pinned apps were built from, off the layer's label, which SOURCES names
- `BASE_IMAGE_CREATED` - When the base image was built (seconds since the epoch), which `00-image-info.sh` writes into `image-info.json` as `base-created` for the report's image-age check
- `BASE_IMAGE_NAME` - Upstream base (silverblue/kinoite)
- `FEDORA_MAJOR_VERSION` - The pinned layers'
- `IMAGE_NAME` - Target image name (amethystora/amethystora-dx)
- `KERNEL` - The kernel release of the pinned layers
- `UBLUE_IMAGE_TAG` - Stream tag (stable/latest/beta)

### Base Image Pinning

`image-versions.yml` is the single source of truth for pinned upstream digests: the set of layers, which fixes the base
image, the kernel and the packages with it, and brew. A missing or malformed one fails the build rather than falling back
to a floating tag.

At a Fedora rollover, `versions.yml` in Amethystora-Layers moves first; once its set is published under the new release's
tag, the `layers` entry's tag and digest move here.

A pinned set never moves by itself, and every package comes with it. `bump-base-images.yml` proposes the new one daily,
`20-tests.sh` warns when the base is more than 10 days older than the build, and the report says how old the base of the
running image is.

`repo:tag@sha256:...` is valid for buildah `FROM` and for cosign, but `skopeo
inspect` and `podman manifest inspect` both reject it with "Docker references
with both a tag and digest are currently not supported". Do not "fix" a working
`FROM` on the basis of that error.

### Publishing and Image Signing

Every image is pushed twice. podman does not send layer annotations on the first
push unless the layers already exist in the registry, so the first push of a
rechunked image produces a different manifest digest than later pushes. Pushing
each tag once left every tag on its own digest while only one of them received
the cosign signature, the SBOM and the attestation. See
[containers/podman#27796](https://github.com/containers/podman/issues/27796)
and the equivalent workaround in `ublue-os/aurora`. Do not collapse the
duplicate push.

Publishing happens only from main (`PUBLISH` in `reusable-build.yml`, see
Workflow Architecture), so PR builds and dispatches from other branches validate
the image but never push. `Latest Images` publishes only on `workflow_dispatch`
from `main` (the `queue-latest` skill's, after a green lab run); there is no cron,
and neither a push to `main` nor the merge queue publishes: the queue's run builds
and tests with throwaway keys. Only `Stable Images` is scheduled (Tuesdays 01:00 UTC).

The `main` ruleset asks of everyone but the repository's administrators, who bypass it: a pull request, an
approval from a code owner, every review thread resolved, the checks `Lint`, `Title`, `Dependencies`, `DCO`,
`Security`, `Unit`, `Integration` and `Lab`, and the merge queue, which squashes. Commits made on
GitHub's website must carry a sign-off.

### Build Script Execution Order
The scripts run in this order, which is not the numerical one. The first three, and the `make` halves of `09-fonts.sh`,
`09-emoji.sh`, `09-dictionary.sh` and `11-gtk-theme.sh`, are Amethystora-Layers'. Its kernel layer runs `prepare.sh` and then
`03-install-kernel-akmods.sh`; its packages layer `04-packages.sh`, `build-missing-command-index.sh` and
`05-override-install.sh`; its packages-dx layer `00-dx.sh`. The image runs `build_files/shared/build.sh`, which copies
`system_files/shared` over the packages first and runs the rest. `prepare.sh` removes the base image's
`ublue-os-*` packages that `system_files` replaces, and swaps Fedora's logo and release packages for
Fedora's generic ones, as its trademark guidelines ask of a remix: `fedora-logos` for `generic-logos`,
and the `fedora-release` packages for `generic-release` in the package database only, their files
staying in place.
In Amethystora-Layers:
1. `03-install-kernel-akmods.sh` (then `03-sign-evdi.sh`, the only step with the module key) - Installs the kernel and the kmods beside it: v4l2loopback, xpadneo and xone from Universal Blue's `akmods` image, evdi built here, and on the NVIDIA images the driver of `akmods-nvidia-open` or `akmods-nvidia-lts` (see Drivers)
2. `04-packages.sh` - Installs Fedora and COPR packages
3. `05-override-install.sh` - Overrides base image packages. Among them the multimedia stack: the base image installs negativo17's FFmpeg, built with `--enable-nonfree` and labelled by FFmpeg itself "nonfree and unredistributable", and its `pipewire-libs-extra`, whose LC3plus plugin links `liblc3plus`, which has no licence to redistribute. Both are replaced with Fedora's `ffmpeg-free` and `fdk-aac-free`, RPM Fusion's `libavcodec-freeworld`, and RPM Fusion's aptX plugin. negativo17's repository is `fedora-multimedia` in the base image and outranks Fedora's, so `17-cleanup.sh` turns it off; do not install FFmpeg, codec or PipeWire packages from it. `20-tests.sh` fails on any FFmpeg library that reports itself unredistributable. The script also deletes `/usr/share/doc`, after moving the licence, copyright and NOTICE files that some 120 packages keep only there into `/usr/share/licenses`, and installs Starship from a pinned release checked against its published checksum (the pin is bumped by Renovate)
In the image (`build.sh`):
4. `00-image-info.sh` - Sets image metadata and os-release info, and takes Fedora's name out of the other release files (`/usr/lib/fedora-release`, the CPE, the software identification tags)
5. `06-branding.sh` - Puts the Amethystora artwork (generated by `node branding/generate.mjs`) where the boot menu, the boot splash and GDM look for it: the GRUB font, the Plymouth theme, and Fedora's own logo files, which GDM, the Settings About page and the fallback splash look up by fixed path
6. `build_files/shared/build-gnome-extensions.sh` - Sets up the GNOME Shell extensions written for this image: their licences, schemas and entries in `enabled-extensions` (nothing is built from a git submodule any more)
7. `09-fonts.sh` - The themes' interface fonts Fedora does not package, from Google Fonts' repository at one pinned commit, each file checked by SHA-256, into `/usr/share/fonts/amethystora` with their OFL texts in `/usr/share/licenses/google-fonts`, and Quicksand from `branding/fonts`; it fails when a theme's `font.theme` names a family that is not installed. The packaged ones are in `04-packages.sh`
8. `10-icons.sh` - Builds the icon caches of the Amethystora icon packs, which come with `system_files` (see The icon packs); nothing is downloaded. candy-icons, the pack the desktop shipped with until 2026-10-23, is gone, with its keep list, its aliases and the Security shield and Notes icon drawn from it (the Glass pack draws those two now, into `hicolor`). Nobody else's logo is drawn: an app of another maker keeps the icon it ships. `user-setup.hooks.d/16-retire-jetbrains-icons.sh` takes back the links an earlier image made to the IDE drawings
9. `11-gtk-theme.sh` - Installs the Amethystora GTK theme: EliverLara's Sweet, with every cool colour in it rotated onto the amethyst palette by `build_files/shared/recolor.py` (its stylesheets and drawings) and ImageMagick (the bitmaps named in the script, where the build fails on any still drawn in a cool colour: `recolor.py --check-bitmaps`). It ships under Amethystora's own name because the palette is no longer Sweet's. Only the `amethystora` and `amethystora-light` themes name it in their `gtk.theme`, for GTK 3; the rest stay on adw-gtk3. libadwaita ignores `gtk-theme` and a Flatpak cannot see `/usr/share/themes` at all, so the theme reaches them through `theme-set.hooks.d/20-gtk-apps.sh`: it mirrors the active theme into `~/.themes`, which `/etc/flatpak/overrides/global` grants every sandbox read-only, and writes the `~/.config/gtk-4.0/gtk.css` with the palette layer (see Colours in applications)
10. `12-login-screen.sh` - Patches the login screen background into GNOME Shell's own stylesheet. GNOME reads it from the `#lockDialogGroup` rule inside `gnome-shell-theme.gresource` and from nowhere else, so the bundle is unpacked, the rule appended and the bundle rebuilt. The picture is the default dark theme's wallpaper (Facets), drawn smaller by `branding/generate.mjs`. The boot splash before it is the mark and two names on plain black: a picture over the whole screen made every frame of it slow. It draws the mark in one stroke of light, at 50 frames a second or, on a machine too slow for that, at 20 with fewer effects: its script times the machine while the screen is still black. `Arsslensoft` stands at the foot of the screen only while the machine starts, not over a passphrase prompt, an update or a shutdown
11. `12-tour.sh` - Swaps the picture on GNOME Tour's first page, which Fedora builds with Fedora's logo on it, for Amethystora's, in the resource bundle the Tour reads its pictures from (`/usr/share/gnome-tour/resources.gresource`), unpacked and rebuilt as `12-login-screen.sh` does. The picture is the gem of the boot splash, glowing, drawn by `branding/generate.mjs` into `/usr/share/amethystora/tour/welcome.svg`
12. `13-apps.sh` - Installs the Amethystora apps (the Manual, `Super+F1`; Security; Updates; Notes; Logs; Backups; Control; Help): the one program of the apps layer (see The Amethystora apps), hard-linked to each app's own path in `/usr/lib/amethystora-<app>`, Quicksand for the wordmark from `branding/fonts`, which the `ctx` stage copies in, and the licences of the crates built into it. It also writes the apps' launchers in the languages the apps are translated into (`translate-desktop.py`). Each app's translations stay in `system_files/shared/usr/lib/amethystora-<app>/resources/app/locale`
13. `14-security.sh` - What Amethystora Security reports on, beside its window: derives network protection's Suricata configuration (`/usr/share/amethystora/ips/suricata.yaml`) from the one the suricata package ships, with `build_files/shared/ips-config.py`, so that it fits Suricata 7 and 8 alike, and compiles `po/*.po`, the report's and the app permissions' translations, into `/usr/share/locale/<language>/LC_MESSAGES/amethystora.mo` with `msgfmt --check`
14. `07-debrand.sh` - Renames every remaining Universal Blue file, command, service and reference to Amethystora (logic in `build_files/shared/debrand.py`; `20-tests.sh` fails the build if any is left). Licence files, copyright lines and the comments that credit an author keep upstream's names
15. `08-hardening.sh` - Signature-verified updates, firewall default zone, account lockout, Parental Controls' allowed hours at the text consoles and over SSH (see Logins), kernel lockdown, and the sudo PATH that `ublue-os/main` leaves open. The polkit and udev fixes are made in the files themselves (`org.amethystora.privileged.user.setup.policy`; `50-zsa.rules`, `60-arduino-mbed.rules`, `88-neutron_hifi_dac.rules` and `92-viia.rules`, which give their devices to the user at the seat with `uaccess` instead of to every account: a keyboard's hidraw device carries every key typed on it (`71-amethystora-keyboard-interfaces.rules` takes the grant back, for ZSA, Wooting and V-USB/Teensy keyboards, from every hidraw node whose report descriptor is not vendor-defined only, as `amethystora-hid-vendor-only` reads it, so that the keyboard interfaces, NKRO included, lose it and the configuration ones keep it; their USB device nodes, which usbfs would let an app read the keys from, are given only to the bootloaders in `50-zsa.rules`: Teensy's HalfKay, STM32's DFU and a ZSA device with a DFU interface; `72-amethystora-keyboards-not-shared.rules`, which has to sort after the game controller files, does the same for every vendor: a hidraw node whose descriptor declares a keyboard or keypad (or cannot be read), a keyboard's input nodes and the USB device node of a boot keyboard among HID interfaces only lose `uaccess`, security keys and joysticks excepted, and an owner's own rule for a keyboard goes in `72-zz-keyboard.rules`; `08-hardening.sh` takes OpenRGB's lines for every i2c bus and `/dev/port` out of `60-openrgb.rules`, failing the build if they changed, and `test-hid-keyboards.sh` holds all of it), and `20-tests.sh` fails on a rule the image adds that gives a hidraw device or a vendor's devices to everyone). Lockdown is skipped on the NVIDIA images, whose driver is an akmods build signed with the machine owner key: forcing lockdown on a machine with Secure Boot off would leave it without a graphics driver. With Secure Boot on, Fedora's kernel locks itself down whatever the arguments say (`20-tests.sh` checks its config), so the argument only matters without; `ame security lockdown` adds or takes it off per machine. It takes setuid root off what a desktop never runs (`chfn`, `chage`, `gpasswd`, `newgrp`, `ksu`, `mount.davfs`, `pam_timestamp_check` and, without the `lxc` package, `lxc-user-nic`) and the file capabilities off `suexec`, masks systemd's SSH-over-vsock generator in `/etc` (`ame security ssh-settings off` unmasks it) and sets BlueZ's privacy and 30-second visibility in its own `main.conf`, which reads no drop-ins (`ame security bluetooth-privacy`). The settings that are plain files live in `system_files/shared` (`usr/lib/sysctl.d`, `usr/lib/modprobe.d`, `usr/lib/bootc/kargs.d`, `etc/ssh/sshd_config.d`, `etc/security/faillock.conf`, `etc/flatpak/overrides/global`, `etc/audit/rules.d`)
16. `17-cleanup.sh` - Cleanup operations, and the systemd units the image enables, the per-user ones with `systemctl --global` (`amethystora-pkg-upgrade.timer`, `amethystora-update-alert.service`, `amethystora-dns-portal.service`; the last two and `amethystora-security-alert.service` carry `amethystora-user-setup.service`'s `ExecCondition`, so none of the three runs for the login screen's account; it hands `%u` to sh as an argument, never as part of its text). It also makes the `amepkg` link, since the build's rsync skips links in `system_files`. Two things here are deliberately *disabled*: `input-remapper.service`, which runs as root and reads every input device, and `usbguard.service`, which would block the keyboard on a machine where nobody had allowed it yet. Both are turned on per machine by an `ame security` command (`usb`, `input-remapper`). So is `scx_loader.service` (`ame system scheduler`). `waydroid-container.service` and `usbguard-dbus.service` are *masked*, not disabled, since D-Bus activation would start them: Waydroid's container manager as root for any account, and USBGuard, where GNOME's USB protection plugin would then allow every new device while the screen is unlocked. Only `ame apps android` unmasks the first and `ame security usb locked` the second. It enables `fwupd-refresh.timer`, which Fedora leaves to GNOME Software, the pools of disks' `amethystora-raid-check.timer`, `amethystora-raid-scrub.timer`, `amethystora-raid-boot.service` and `amethystora-raid-mirror.service`, and `clamd@scan.socket` with `amethystora-clamd-idle.timer` in place of clamd itself. Nothing enabled at boot may want `network-online.target` (`NetworkManager-wait-online` would hold `multi-user.target` back, and a timer's `Wants=` count even when its condition fails): it takes the line out of `uupd.timer`, whose service waits instead (`uupd.service.d/54-amethystora-network.conf`), and masks `dnf-makecache.timer`, which never runs on an ostree system and which Fedora's preset would enable again
17. `18-workarounds.sh` - Temporary fixes/workarounds
18. `19-initramfs.sh` - Regenerates initramfs, adding dracut's `tpm2-tss` module where dracut has it so that `ame security disk-unlock` can hand the disk key to the TPM, and without what changes with every build, so that two builds of the same packages make the same initramfs and an update between them can finish with a soft reboot (see The Updates app)
19. `build_files/shared/build-dx.sh` - dx only: copies `system_files/dx`, enables the units dx's packages (the packages-dx layer, `00-dx.sh`) need from it, and runs `01-tests-dx.sh`. Before it, `build.sh` takes the build tools out (`tools.list`)
20. `build_files/shared/open-anything-types.py` - Run by `build.sh` after dx, once every package and launcher is in place: writes the kinds of file nothing in the image opens into `zz-amethystora-open-anything.desktop` and has the launchers' index made again (see Round 7's other groups)
21. `build_files/shared/build-agent-index.sh` - The AI agent's index (`amethystora-agent-tools index --write`), once every name is final and every unit enabled or not, of the image as it then is, dx's files included (see Agentic features)
22. `build_files/shared/source-manifest.sh` - Writes `/usr/share/licenses/amethystora/SOURCES`: every package with its licence, source package and where that source is, which the GPL asks for and the written offer in `NOTICE` points to. Fedora keeps its own in Koji. RPM Fusion, negativo17 and Copr publish only their current builds, so the script fetches the source packages of theirs that are under a licence asking for the source into `/usr/src/amethystora`, and the build fails when one cannot be fetched; a Copr project the image starts installing from goes in its `COPR_PROJECTS`. NVIDIA's own repository, which the NVIDIA images take the container toolkit from, publishes no source packages at all, so its packages are listed with the address of their source instead (`NO_SOURCE_PACKAGES`); a GPL package from any other maker the script does not know still fails the build. `20-tests.sh` fails if a package is missing from the list or a source package from the image
23. `20-tests.sh` - Runs last, after the repositories are validated and the build cleaned up; fails the build on anything missing or left behind, including a GNOME Shell extension shipped without its licence

The sealed images then run `build_files/sealed/` from `Containerfile.sealed` and `Containerfile.sealed-uki`, on the finished image (see Sealed images).

## Development Guidelines

### Making Changes
1. **ALWAYS validate first:** `just check && pre-commit run --all-files`
2. **Make minimal modifications** - prefer configuration over code changes
3. **Test formatting:** `just fix` to auto-format
4. **Avoid full container builds** unless specifically testing container changes, or asked to run the tests
   (`tests/vm`, the `run-tests` skill)
5. **Focus on system_files/ changes** for most user-facing modifications

### File Editing Best Practices
- **JSON files**: Validate syntax with `pre-commit run check-json`
- **YAML files**: Validate syntax with `pre-commit run check-yaml`
- **Justfile**: Always run `just check` after modifications
- **Shell scripts**: Follow existing patterns in build_files/

### Common Modification Patterns
- **Adding packages**: In Amethystora-Layers, edit `build_files/base/04-packages.sh`, add to appropriate array
- **System configuration**: Modify files in `system_files/shared/`
- **Build logic**: Edit scripts in `build_files/base/` or `build_files/dx/`
- **CI/CD**: Modify workflows in `.github/workflows/`

## Trust These Instructions

**The information in this document has been validated against the current repository state.** Only search for additional information if:
- Instructions are incomplete for your specific task
- You encounter errors not covered in the workarounds section
- Repository structure has changed significantly

This repository is complex but well-structured. Following these instructions will significantly reduce build failures and exploration time.

## Dependency Updates (Renovate)

Renovate is configured in `.github/renovate.json5` and tracks its work on its
Dependency Dashboard issue.

Never hand-edit a `renovate/*` branch and never merge `main` into one. Renovate
will not update or replace a branch it no longer owns; the PR moves to "PR
Edited (Blocked)" on the dashboard and that dependency silently stops updating.
Nothing about the PR looks wrong from the outside, so this is only visible on
the dashboard. `rebaseWhen` is set to `behind-base-branch` so Renovate keeps its
own branches current and there is no reason to touch them by hand.

Closing a Renovate PR is not a fix either. It moves the entry to "PR Closed
(Blocked)" and Renovate stops recreating it. Only close one once the dependency
has actually been updated by other means, and say so in the closing comment.

Renovate PRs are authored by `app/renovate`.

## Other Rules that are Important to the Maintainers

- Ensure that [conventional commits](https://www.conventionalcommits.org/en/v1.0.0/#specification) are used and enforced for every commit and pull request title. A `feat` subject is shown to users as a line of What's new (see The manual): write it in plain words, or it is left out.
- Always be surgical with the least amount of code, the project strives to be easy to maintain.
- This project is published at arsslensoft/amethystora
- The desktop layer is maintained here, in `system_files/shared`; it is not pulled from upstream

## Attribution Requirements

AI agents must disclose what tool and model they are using in the "Assisted-by" commit footer:

```text
Assisted-by: [Model Name] via [Tool Name]
```

Example:

```text
Assisted-by: Claude 3.5 Sonnet via GitHub Copilot
```

A pull request's commits also carry `Signed-off-by:` for the Developer Certificate of Origin (the `DCO` check,
CONTRIBUTING.md). It is a person's own certification: an agent never adds it by itself. The person who submits the
change signs it off once they have read it (`git commit -s`, `git rebase --signoff`).
