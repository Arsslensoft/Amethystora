#!/usr/bin/bash
# What a developer feature needs and the image does not hold (/usr/libexec/amethystora-fetch, amethystora-image-signed, amethystora-dx-only
# and the tools container's amethystora-dev-tools), against stand-ins for curl, podman, skopeo and flatpak, for 20-tests.sh: nothing is
# fetched without a yes, nothing that does not match its checksum or digest is kept or run, a changed manifest replaces nothing by itself,
# a container of the project's own is taken only with a signature, and a tool runs with no network and nothing to write to.
#   bash test-fetch.sh [LIBEXEC [DEV_LIBEXEC [MANIFESTS...]]]

set -uo pipefail

LIBEXEC="${1:-/usr/libexec}"
DEV="${2:-/usr/libexec}"
SHIPPED=("${@:3}")
((${#SHIPPED[@]})) || SHIPPED=(/usr/share/amethystora/fetch)
ROOT="$(mktemp -d)"
trap 'rm -rf "${ROOT}"' EXIT
export HOME="${ROOT}/home" XDG_CACHE_HOME="${ROOT}/home/.cache"
export AMETHYSTORA_FETCH_TEST="${ROOT}/fetch" AMETHYSTORA_POLICY="${ROOT}/policy.json"
export SAYS="${ROOT}/says" CALLS="${ROOT}/calls"
mkdir -p "${HOME}" "${ROOT}/bin" "${SAYS}" "${AMETHYSTORA_FETCH_TEST}/manifests" "${AMETHYSTORA_FETCH_TEST}/bin"
: >"${CALLS}"
FETCH="${LIBEXEC}/amethystora-fetch"
SIGNED="${LIBEXEC}/amethystora-image-signed"
failed=0
fail() {
    echo "test-fetch: $*" >&2
    failed=1
}

# --- The answer of a developer command on another image ----------------------------------------------------------
out="$(bash "${LIBEXEC}/amethystora-dx-only" "ame dev vm")"
code=$?
[[ "${code}" == 69 && "$(wc -l <<<"${out}")" == 1 && "${out}" == *"ame dev vm"*"ame system rebase"* ]] || fail "dx-only: ${code} ${out}"
out="$(bash "${LIBEXEC}/amethystora-dx-only" $'x\e[31m$(id)')"
[[ "${out}" != *$'\e'* && "${out}" != *'$('* ]] || fail "dx-only printed what it was given"

# ...and `just` adds no line of its own about an error after it: every recipe that gives that answer says [no-exit-message]
python3 -I - "${LIBEXEC%/libexec}/share/amethystora/just" <<'PY' || fail "a recipe answers for the developer image without [no-exit-message]"
import pathlib, re, sys
files, bad = list(pathlib.Path(sys.argv[1]).glob("*.just")), []
for path in files:
    lines = path.read_text().split("\n")
    for number, line in enumerate(lines):
        if "amethystora-dx-only" not in line or line.lstrip().startswith("#"):
            continue
        while number and (not lines[number] or lines[number][0] in " \t"):
            number -= 1
        recipe, attributes = lines[number], ""
        while number and lines[number - 1].startswith("["):
            number -= 1
            attributes += lines[number]
        if "no-exit-message" not in attributes:
            bad.append(f"{path.name}: {recipe}")
print("\n".join(bad), end="")
sys.exit(not files or bool(bad))
PY

# --- The signature policy -----------------------------------------------------------------------------------------
cat >"${AMETHYSTORA_POLICY}" <<'EOF'
{"default": [{"type": "reject"}], "transports": {"docker": {
  "ghcr.io/arsslensoft": [{"type": "sigstoreSigned", "keyPath": "/k"}],
  "example.org/refused": [{"type": "reject"}],
  "": [{"type": "insecureAcceptAnything"}]}}}
EOF
"${SIGNED}" ghcr.io/arsslensoft/amethystora:beta || fail "the project's image is signed by the policy"
"${SIGNED}" docker.io/library/postgres:18 2>/dev/null && fail "an image the policy takes unsigned is not signed"
"${SIGNED}" example.org/refused/x:1 2>/dev/null && fail "an image the policy refuses is not signed"
"${SIGNED}" ghcr.io/arsslensoftX/y:1 2>/dev/null && fail "a namespace is not a prefix of its letters"
"${SIGNED}" 'bad ref' 2>/dev/null; [[ $? == 64 ]] || fail "what is not a reference is refused"
"${SIGNED}" -x 2>/dev/null; [[ $? == 64 ]] || fail "an option is no reference"

# --- Stand-ins ------------------------------------------------------------------------------------------------------
cat >"${ROOT}/bin/stand-in" <<'EOF'
#!/usr/bin/bash
name="$(basename "$0")"
echo "${name} $*" >>"${CALLS}"
case "${name} $*" in
    "podman image exists "*) grep -qxF -- "${!#}" "${SAYS}/images" 2>/dev/null; exit ;;
    "podman pull "*) [[ -e "${SAYS}/pull-fails" ]] && exit 125; echo "${!#}" >>"${SAYS}/images"; exit 0 ;;
    "podman rmi "*) sed -i "\|^${!#}\$|d" "${SAYS}/images"; exit 0 ;;
    "podman run "*)
        # What is in /in while the tool runs: the copies, and their mode
        for a in "$@"; do [[ "${a}" == *:/in:ro,Z ]] && { ls -l "${a%:/in:ro,Z}"; cat "${a%:/in:ro,Z}"/*; } >"${SAYS}/seen"; done
        exit 7 ;;
    "skopeo "*) printf '{"Digest": "sha256:%s"}\n' "$(printf 'b%.0s' {1..64})"; exit 0 ;;
    "flatpak info "*) [[ -e "${SAYS}/flatpak-here" ]]; exit ;;
    "flatpak remotes "*) cat "${SAYS}/remotes" 2>/dev/null; exit 0 ;;
    "flatpak install "*) touch "${SAYS}/flatpak-here"; exit 0 ;;
    "curl "*)
        while [[ $# -gt 0 ]]; do [[ "$1" == --output ]] && out="$2"; shift; done
        cp "${SAYS}/download" "${out}"; exit 0 ;;
esac
exit 0
EOF
chmod +x "${ROOT}/bin/stand-in"
for name in curl podman skopeo flatpak; do ln -s stand-in "${ROOT}/bin/${name}"; done
export PATH="${ROOT}/bin:${PATH}"

answer() { if [[ -n "${1:-}" ]]; then echo "$1" >"${AMETHYSTORA_FETCH_TEST}/answer"; else rm -f "${AMETHYSTORA_FETCH_TEST}/answer"; fi; }
manifest() { cat >"${AMETHYSTORA_FETCH_TEST}/manifests/$1.json"; }
called() { grep -c "^$1 " "${CALLS}"; }
sha() { sha256sum "$1" | cut -d' ' -f1; }

printf '#!/bin/sh\necho one\n' >"${SAYS}/download"
ONE="$(sha "${SAYS}/download")"
binary() { # binary NAME VERSION SHA256
    manifest "$1" <<EOF
{"name": "$1", "kind": "binary", "title": "A tool", "version": "$2", "url": "https://example.org/$1", "sha256": "$3", "file": "$1", "size": 1000, "licence": "MIT"}
EOF
}
# --- Every manifest the image ships is one the fetcher reads ---------------------------------------------------
for folder in "${SHIPPED[@]}"; do
    cp "${folder}"/*.json "${AMETHYSTORA_FETCH_TEST}/manifests/" || fail "no manifests in ${folder}"
done
count="$(ls "${AMETHYSTORA_FETCH_TEST}"/manifests/*.json | wc -l)"
"${FETCH}" list --json >"${ROOT}/list" 2>"${ROOT}/err" || fail "list of the shipped manifests"
[[ ! -s "${ROOT}/err" && "$(jq length "${ROOT}/list")" == "${count}" ]] || fail "a shipped manifest is refused: $(cat "${ROOT}/err")"
rm -f "${AMETHYSTORA_FETCH_TEST}"/manifests/*.json
: >"${CALLS}"
binary tool 1.0 "${ONE}"

# --- Nothing without a yes -----------------------------------------------------------------------------------------
"${FETCH}" binary tool </dev/null 2>"${ROOT}/err"
[[ $? == 3 ]] || fail "with nobody to ask, the answer is no"
[[ "$(called curl)" == 0 ]] || fail "nothing is downloaded before a yes"
grep -q "example.org" "${ROOT}/err" || fail "where it comes from is said"
answer n
"${FETCH}" binary tool 2>/dev/null; [[ $? == 3 && "$(called curl)" == 0 ]] || fail "a no is a no"
"${FETCH}" --path tool >/dev/null && fail "what is not here has no path"

answer y
"${FETCH}" binary tool 2>/dev/null || fail "a yes fetches it"
grep -q -- "-q --fail --location --proto =https --proto-redir =https" "${CALLS}" || fail "curl follows https only and reads no curlrc"
at="$("${FETCH}" --path tool)" || fail "no path after the fetch"
[[ "$(stat -c %a "${at}")" == 700 && "$("${at}")" == one ]] || fail "the program is not where it is said, or not runnable"
[[ "$(stat -c %a "${AMETHYSTORA_FETCH_TEST}/state/fetched.json")" == 600 ]] || fail "the record is the account's only"
jq -e '.tool.version == "1.0"' "${AMETHYSTORA_FETCH_TEST}/state/fetched.json" >/dev/null || fail "what was fetched is recorded"

# Ready from then on, without asking or downloading
answer
: >"${CALLS}"
"${FETCH}" binary tool </dev/null 2>/dev/null || fail "what is here is ready"
[[ "$(called curl)" == 0 ]] || fail "it is not downloaded twice"

# --- A changed manifest replaces nothing by itself -----------------------------------------------------------------
printf '#!/bin/sh\necho two\n' >"${SAYS}/download"
binary tool 2.0 "$(sha "${SAYS}/download")"
"${FETCH}" binary tool </dev/null 2>"${ROOT}/err"
[[ $? == 3 && "$(called curl)" == 0 && "$("${at}")" == one ]] || fail "a new version was fetched without asking"
grep -q "2.0" "${ROOT}/err" || fail "the new version is named"
"${FETCH}" --path tool >/dev/null && fail "the old file is not the one the image names now"
answer y
"${FETCH}" binary tool 2>/dev/null || fail "the new version on a yes"
new="$("${FETCH}" --path tool)"
[[ "${new}" != "${at}" && "$("${new}")" == two && ! -e "${at}" ]] || fail "the new file beside the old, then the old one gone"

# --- A file that does not match is never kept ----------------------------------------------------------------------
echo "something else" >"${SAYS}/download"
binary other 1.0 "${ONE}"
"${FETCH}" binary other 2>/dev/null; [[ $? == 1 ]] || fail "a checksum that does not match fails"
[[ -z "$(find "${AMETHYSTORA_FETCH_TEST}/data/other" -type f)" ]] || fail "what did not match was kept"
jq -e '.other' "${AMETHYSTORA_FETCH_TEST}/state/fetched.json" >/dev/null && fail "a failed fetch was recorded"
echo corrupted >>"${new}"
"${FETCH}" --path tool >/dev/null && fail "a changed file is not the program"

# --- A truncated record asks again and crashes nothing -------------------------------------------------------------
printf '{"tool": {' >"${AMETHYSTORA_FETCH_TEST}/state/fetched.json"
answer
"${FETCH}" binary tool </dev/null 2>/dev/null; [[ $? == 3 ]] || fail "a truncated record must only ask again"
"${FETCH}" list >/dev/null || fail "list with a truncated record"

# --- Manifests it refuses ------------------------------------------------------------------------------------------
answer y
: >"${CALLS}"
refuse() { # refuse NAME KIND WHAT: the manifest on stdin
    manifest "$1"
    "${FETCH}" "$2" "$1" 2>/dev/null
    [[ $? == 1 ]] || fail "$3 is taken"
}
refuse bad binary "plain http" <<<'{"name":"bad","kind":"binary","title":"x","version":"1","url":"http://example.org/x","sha256":"'"${ONE}"'","file":"x","size":1,"licence":"x"}'
refuse bad binary "a path as a file name" <<<'{"name":"bad","kind":"binary","title":"x","version":"1","url":"https://example.org/x","sha256":"'"${ONE}"'","file":"../x","size":1,"licence":"x"}'
refuse bad binary "a climbing member" <<<'{"name":"bad","kind":"binary","title":"x","version":"1","url":"https://example.org/x","sha256":"'"${ONE}"'","file":"x","member":"a/../../x","size":1,"licence":"x"}'
refuse bad binary "no checksum" <<<'{"name":"bad","kind":"binary","title":"x","version":"1","url":"https://example.org/x","file":"x","size":1,"licence":"x"}'
refuse bad binary "a name that is another" <<<'{"name":"tool","kind":"binary","title":"x","version":"1","url":"https://example.org/x","sha256":"'"${ONE}"'","file":"x","size":1,"licence":"x"}'
refuse bad brew "a formula of a tap" <<<'{"name":"bad","kind":"brew","title":"x","version":"1","formula":"someone/tap/x","size":1,"licence":"x"}'
refuse bad container "an unpinned image of another maker" <<<'{"name":"bad","kind":"container","title":"x","version":"1","source":"docker.io/library/x","tag":"1","digest":"","size":1,"licence":"x"}'
refuse bad flatpak "another remote than Flathub" <<<'{"name":"bad","kind":"flatpak","title":"x","version":"1","app":"org.example.App","remote":"elsewhere","size":1,"licence":"x"}'
refuse bad binary "a truncated manifest" <<<'{"name":"bad","kind":"bin'
"${FETCH}" binary ../tool 2>/dev/null; [[ $? == 1 ]] || fail "a name that climbs is taken"
"${FETCH}" brew tool 2>/dev/null; [[ $? == 1 ]] || fail "a manifest of another kind is taken"
"${FETCH}" nonsense 2>/dev/null; [[ $? == 64 ]] || fail "usage"
[[ "$(called curl)$(called podman)" == 00 ]] || fail "a refused manifest reached the network"

# --- Containers ----------------------------------------------------------------------------------------------------
D="sha256:$(printf 'a%.0s' {1..64})"
manifest other-image <<EOF
{"name":"other-image","kind":"container","title":"x","version":"1","source":"quay.io/x/y","digest":"${D}","size":1,"licence":"x"}
EOF
"${FETCH}" container other-image 2>/dev/null || fail "a pinned image is pulled"
grep -q "^podman pull .*--tls-verify=true .*quay.io/x/y@${D}$" "${CALLS}" || fail "pulled by its pinned digest, over verified TLS"
[[ "$("${FETCH}" --path other-image)" == "quay.io/x/y@${D}" ]] || fail "the reference of a pinned image"

manifest tools <<'EOF'
{"name":"tools","kind":"container","title":"The tools","version":"45","source":"ghcr.io/arsslensoft/amethystora-tools","tag":"45","digest":"","size":1,"licence":"x"}
EOF
# A policy that takes the project's own images unsigned: nothing is pulled
cp "${AMETHYSTORA_POLICY}" "${ROOT}/policy.kept"
echo '{"default":[{"type":"insecureAcceptAnything"}]}' >"${AMETHYSTORA_POLICY}"
: >"${CALLS}"
"${FETCH}" container tools 2>/dev/null; [[ $? == 1 && "$(called podman)" == 0 ]] || fail "the project's own image was pulled with no signature check"
cp "${ROOT}/policy.kept" "${AMETHYSTORA_POLICY}"
"${FETCH}" container tools 2>/dev/null || fail "the signed tools container is fetched"
T="ghcr.io/arsslensoft/amethystora-tools@sha256:$(printf 'b%.0s' {1..64})"
grep -q "^podman pull .*${T}$" "${CALLS}" || fail "the tag is resolved and pulled by digest"
[[ "$("${FETCH}" --path tools)" == "${T}" ]] || fail "the recorded digest is what is used"
: >"${CALLS}"
answer
"${FETCH}" container tools </dev/null 2>/dev/null || fail "ready without asking"
[[ "$(called skopeo)" == 0 ]] || fail "a recorded digest is never moved by asking the registry again"

# A pull that does not verify leaves no record
answer y
touch "${SAYS}/pull-fails"
manifest broken <<EOF
{"name":"broken","kind":"container","title":"x","version":"1","source":"quay.io/x/z","digest":"${D}","size":1,"licence":"x"}
EOF
"${FETCH}" container broken 2>/dev/null; [[ $? == 1 ]] || fail "a failed pull fails"
"${FETCH}" --path broken >/dev/null && fail "a failed pull has no path"
rm -f "${SAYS}/pull-fails"

# --- Flatpak: from Flathub, with its signatures checked -----------------------------------------------------------
manifest app <<'EOF'
{"name":"app","kind":"flatpak","title":"An app","version":"stable","app":"org.example.App","remote":"flathub","size":1,"licence":"x"}
EOF
printf 'flathub\thttps://dl.flathub.org/repo/\tno-gpg-verify\n' >"${SAYS}/remotes"
"${FETCH}" flatpak app 2>/dev/null; [[ $? == 1 ]] || fail "a Flathub whose signatures are not checked is used"
printf 'flathub\thttps://dl.flathub.org/repo/\tsystem\n' >"${SAYS}/remotes"
"${FETCH}" flatpak app 2>/dev/null || fail "an app of Flathub is installed"
grep -qx "flatpak install --system --noninteractive flathub org.example.App" "${CALLS}" || fail "installed from flathub alone"

# --- Removing -----------------------------------------------------------------------------------------------------
"${FETCH}" remove other-image >/dev/null || fail "remove an image"
grep -qx "podman rmi quay.io/x/y@${D}" "${CALLS}" || fail "the image is removed"
"${FETCH}" --path other-image >/dev/null && fail "removed is gone"
"${FETCH}" remove other-image >/dev/null || fail "removing twice is not an error"

# --- The tools container -------------------------------------------------------------------------------------------
if [[ -x "${DEV}/amethystora-dev-tools" ]]; then
    mkdir -p "${ROOT}/libexec"
    cat >"${ROOT}/libexec/amethystora-fetch" <<EOF
#!/usr/bin/bash
[[ "\$1" == --path ]] && echo "${T}"
exit 0
EOF
    chmod +x "${ROOT}/libexec/amethystora-fetch"
    export AMETHYSTORA_LIBEXEC="${ROOT}/libexec"
    TOOLS="${DEV}/amethystora-dev-tools"
    printf 'echo $1\n' >"${ROOT}/script.sh"
    : >"${CALLS}"
    "${TOOLS}" run --ro "${ROOT}/script.sh" -- shellcheck "${ROOT}/script.sh" >/dev/null 2>&1
    [[ $? == 7 ]] || fail "the tool's own exit comes back"
    line="$(grep "^podman run" "${CALLS}")"
    for flag in --network=none --read-only --cap-drop=all --security-opt=no-new-privileges --log-driver=none --pull=never --http-proxy=false; do
        [[ "${line}" == *" ${flag} "* ]] || fail "the tools container runs without ${flag}"
    done
    [[ "${line}" == *"${T} shellcheck /in/script.sh" ]] || fail "the tool sees the file at /in: ${line}"
    [[ "${line}" != *":Z ${ROOT}/script.sh"* && "${line}" != *"${ROOT}/script.sh:"* ]] || fail "the original file was mounted"
    grep -q "echo \$1" "${SAYS}/seen" || fail "the copy holds the file"
    [[ -z "$(ls "${XDG_CACHE_HOME}/amethystora/tools")" ]] || fail "the copies stay behind"
    ln -s /etc/passwd "${ROOT}/link"
    : >"${CALLS}"
    "${TOOLS}" run --ro "${ROOT}/link" -- yara /in/link >/dev/null 2>&1 && fail "a link is followed"
    "${TOOLS}" run -- bash -c id >/dev/null 2>&1; [[ $? == 64 ]] || fail "a program the container is not for is run"
    "${TOOLS}" run --ro "${ROOT}/script.sh" --ro "${ROOT}/script.sh" -- shellcheck x >/dev/null 2>&1 && fail "two files of one name"
    [[ "$(grep -c '^podman run' "${CALLS}")" == 0 ]] || fail "a refused run started a container"
    printf '#!/usr/bin/bash\nexit 3\n' >"${ROOT}/libexec/amethystora-fetch"
    "${TOOLS}" run -- shellcheck x >/dev/null 2>&1; [[ $? == 3 ]] || fail "a declined download ends the run with 3"
    unset AMETHYSTORA_LIBEXEC
fi

exit "${failed}"
