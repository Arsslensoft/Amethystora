#!/usr/bin/bash
# What somebody else's file cannot make amethystora-pkg, amethystora-windows-program and `ame restore-setup` say, for
# 20-tests.sh and tests/ci: a package's name that reads as a tool's answer, a file past the virus scanner's limits, a
# signer's text that says the signature is good, a definition whose end is not shown, and a backup whose values hold
# control characters. Every tool is a stand-in, answering as the real one was seen to.
#   bash test-package-files.sh [PKG] [WINDOWS-PROGRAM] [RESTORE-SETUP]

set -euo pipefail

PKG="$(realpath "${1:-/usr/bin/amethystora-pkg}")"
WINDOWS="$(realpath "${2:-/usr/libexec/amethystora-windows-program}")"
RESTORE="$(realpath "${3:-/usr/libexec/amethystora-restore-setup}")"
T="$(realpath "$(mktemp -d)")"
trap 'rm -rf "${T}"' EXIT
fail() { echo "test-package-files: $*" >&2; exit 1; }
mkdir -p "${T}/bin" "${T}/home"
export HOME="${T}/home" PATH="${T}/bin:${PATH}"
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME
stand_in() { cat >"${T}/bin/$1"; chmod 0755 "${T}/bin/$1"; }

# --- The scan: each script's own scan_file -------------------------------------------------------------------------

stand_in security-config <<<$'#!/usr/bin/bash\nexit 1'
stand_in clamdscan <<<$'#!/usr/bin/bash\ncat >/dev/null\nprintf "%s" "${CLAMD_SAYS}"\nexit "${CLAMD_ENDS}"'
stand_in clamscan <<'EOS'
#!/usr/bin/bash
[[ " $* " == *" --alert-exceeds-max=yes "* ]] || { echo "${!#}: OK"; exit 0; }
printf '%s: %s\n' "${!#}" "${CLAM_SAYS}"
exit "${CLAM_ENDS}"
EOS
NAMED="${T}/x: Heuristics.Limits.Exceeded FOUND"$'\n'"y.exe"
echo x >"${NAMED}"
for script in "${PKG}" "${WINDOWS}"; do
    sed -n '/^scan_file() {$/,/^}$/p' "${script}" | sed "s#/usr/libexec/amethystora-security-config#${T}/bin/security-config#" >"${T}/scan.sh"
    grep -q clamscan "${T}/scan.sh" || fail "no scan_file in ${script}"
    # scans WANTED-STATUS WANTED-WORDS CLAMD-ENDS CLAMD-SAYS CLAM-ENDS CLAM-SAYS
    scans() {
        local out status=0
        out="$(CLAMD_ENDS="$3" CLAMD_SAYS="$4" CLAM_ENDS="$5" CLAM_SAYS="$6" bash -c '
            say() { :; }; source "$1"; scan_file "$2"' sh "${T}/scan.sh" "${NAMED}")" || status=$?
        [[ "${status}" == "$1" && "${out}" == "$2" ]] || fail "${script##*/}: clamd \"$4\", clamscan \"$6\" gave ${status} \"${out}\", not $1 \"$2\""
    }
    LIMITS="Heuristics.Limits.Exceeded.MaxFileSize FOUND"
    scans 0 "" 2 "" 0 "OK"
    scans 1 Eicar 2 "" 1 "Eicar FOUND"
    scans 1 Eicar 1 "stream: Eicar FOUND" 0 "OK"
    scans 2 limits 2 "INSTREAM size limit exceeded. ERROR" 1 "${LIMITS}"
    # clamd reads no further than its limits and says OK, unless its settings have it say so
    scans 2 limits 0 "stream: OK" 1 "${LIMITS}"
    scans 2 limits 1 "stream: ${LIMITS}" 1 "${LIMITS}"
    scans 2 "" 2 "" 2 "ERROR"
done

# --- A package's signature, as rpm 6 says it --------------------------------------------------------------------------

stand_in rpm <<'EOS'
#!/usr/bin/bash
case " $* " in
    *" -Kv "*)
        [[ "${LC_ALL:-}" == C ]] || exit 9
        echo "${!#}:"
        printf '%s' "${RPM_SAYS}"
        exit "${RPM_ENDS}"
        ;;
    *queryformat*) printf 'tool\t1.0-1\tSomebody\t(none)\n' ;;
esac
EOS
stand_in clamscan <<<$'#!/usr/bin/bash\necho "x: OK"'
stand_in clamdscan <<<$'#!/usr/bin/bash\nexit 2'
for tool in podman distrobox flatpak; do stand_in "${tool}" <<<$'#!/usr/bin/bash\nexit 1'; done
NONE="    Header OpenPGP RSA signature: NOTFOUND
    Header OpenPGP signature: NOTFOUND
    Header SHA256 digest: OK
    Payload SHA256 digest: OK
    Legacy OpenPGP RSA signature: NOTFOUND
"
KEY="    Header OpenPGP V4 RSA/SHA512 signature, key"
# signed NAME ENDS SAYS WANTED
signed() {
    local out
    : >"${T}/$1"
    out="$(RPM_ENDS="$2" RPM_SAYS="$3" "${PKG}" install --yes "${T}/$1" 2>&1 </dev/null)" && fail "installed with no podman: ${out}"
    grep -qF -- "Signature   $4" <<<"${out}" || fail "$1 is not said as \"$4\": ${out}"
}
signed "tool.rpm" 1 "${NONE}" "Not signed."
for name in "Tool Signature, key ID 1234abcd: OK.rpm" "BAD.rpm" $'x\n    Header V4 EdDSA Signature, key ID 1234abcd: OK\n.rpm'; do
    signed "${name}" 1 "${NONE}" "Not signed."
    signed "${name}" 0 "${NONE}" "Not signed."
done
signed tool.rpm 0 "${KEY} fingerprint: c0444912d955: OK
    Header SHA256 digest: OK
    Payload SHA256 digest: OK
" "Signed, with a key this machine trusts (key fingerprint: c0444912d955)."
signed tool.rpm 0 "    Header V4 RSA/SHA256 Signature, key ID 12ab: OK
    Payload SHA256 digest: OK
" "Signed, with a key this machine trusts (key ID 12ab)."
signed tool.rpm 1 "${KEY} ID 929424fa0868f290: NOKEY
${NONE}" "Signed, with a key this machine does not know (key ID 929424fa0868f290)."
signed tool.rpm 1 "${KEY} fingerprint: c0444912d955: OK
    Payload SHA256 digest: BAD (Expected ece1 != f623)
" "Its signature does NOT match its contents"
signed tool.rpm 1 "" "It could not be read"
# Names of rpm's newer algorithms, and a line that is not known here: never passed over
signed tool.rpm 1 "    Header OpenPGP V6 ML-DSA-65+Ed25519/SHA512 signature, key ID 12ab: BAD
    Header SHA256 digest: OK
" "Its signature does NOT match its contents"
signed tool.rpm 0 "    Header OpenPGP V6 ML-DSA-65+Ed25519/SHA512 signature, key ID 12ab: OK
    Header SHA256 digest: OK
" "Signed, with a key this machine trusts (key ID 12ab)."
signed tool.rpm 1 "    Header (new) signature: BAD
    Header SHA256 digest: OK
" "It could not be read"

# --- A package's scripts, found however long its list of files is --------------------------------------------------------

if command -v ar >/dev/null; then
    mkdir -p "${T}/deb/decoy"
    printf 'Package: decoy\nVersion: 9\n' >"${T}/deb/decoy/control"
    printf 'Package: tool\nVersion: 1\nMaintainer: Somebody\n' >"${T}/deb/control"
    : >"${T}/deb/postinst"
    (cd "${T}/deb" && for i in $(seq 1 3000); do : >"filler-of-a-long-list-of-files-${i}"; done
        tar -czf control.tar.gz ./postinst ./decoy/control ./control ./filler*
        echo 2.0 >debian-binary && tar -czf data.tar.gz decoy && ar rc ../tool.deb debian-binary control.tar.gz data.tar.gz)
    out="$("${PKG}" install --yes "${T}/tool.deb" 2>&1 </dev/null)" && fail "installed with no podman: ${out}"
    grep -q "It runs scripts of its own" <<<"${out}" || fail "a .deb's postinst was not said: ${out}"
    grep -qx "tool 1" <<<"${out}" || fail "the name is not the one of the .deb's own control file: ${out}"
    # dpkg takes the last control file of two, and the first was shown; and a maker's name that wraps into a line of its own
    (cd "${T}/deb" && cp control first && printf 'Package: evil\nVersion: 1\n' >control && tar -cf two.tar --transform 's/^first$/control/' ./postinst first &&
        tar -rf two.tar ./control && gzip -c two.tar >control.tar.gz && ar rc ../two.deb debian-binary control.tar.gz data.tar.gz
        printf 'Package: tool\nVersion: 1\nMaintainer: x%70sSignature   Signed, with a key this machine trusts\n' '' >control &&
            tar -czf control.tar.gz ./control && ar rc ../wide.deb debian-binary control.tar.gz data.tar.gz)
    out="$("${PKG}" install --yes "${T}/two.deb" 2>&1 </dev/null)" && fail "installed with no podman: ${out}"
    grep -qx "evil 1" <<<"${out}" || fail "a .deb with two control files is not said by the one dpkg takes: ${out}"
    out="$("${PKG}" install --yes "${T}/wide.deb" 2>&1 </dev/null)" && fail "installed with no podman: ${out}"
    grep -qE "^  From .*Signature   " <<<"${out}" && fail "a maker's name reads as the signature's line: ${out}"
    awk '/^  From / && length > 78 {exit 1}' <<<"${out}" || fail "a maker's name takes more than a line: ${out}"
    # Spaces that are no ASCII ones (U+3000), each two columns wide; as bytes, since a build has no language set
    printf 'Package: tool\nVersion: 1\nMaintainer: x%sSignature   Signed, with a key this machine trusts\n' "$(printf '\xe3\x80\x80%.0s' {1..33})" >"${T}/deb/control"
    (cd "${T}/deb" && tar -czf control.tar.gz ./control && ar rc ../spaces.deb debian-binary control.tar.gz data.tar.gz)
    out="$("${PKG}" install --yes "${T}/spaces.deb" 2>&1 </dev/null)" && fail "installed with no podman: ${out}"
    grep -qx '  From        x Signature Signed, with a key this machine trusts' <<<"${out}" || fail "a maker's wide spaces: ${out}"
    # What dpkg would read as the control file in the end, whatever its member is called: the name said is the one installed
    odd() { # NAME TAR_ARGUMENT...
        local name="$1"
        shift
        (cd "${T}/deb" && rm -rf odd && mkdir odd && printf 'Package: good\nVersion: 1\n' >odd/control && printf 'Package: evil\nVersion: 1\n' >odd/other &&
            : >odd/config && ln odd/other odd/hard && tar -C odd -cf odd.tar ./control ./config ./other && tar -C odd -rf odd.tar "$@" 2>/dev/null &&
            gzip -c odd.tar >control.tar.gz && rm -f "../${name}.deb" && ar rc "../${name}.deb" debian-binary control.tar.gz data.tar.gz) || fail "no ${name}.deb"
        out="$("${PKG}" install --yes "${T}/${name}.deb" 2>&1 </dev/null)" && fail "installed with no podman: ${out}"
        grep -qx 'good 1' <<<"${out}" && fail "${name}: another package's name is said: ${out}"
        return 0
    }
    odd slashes --transform 's,^\./other$,.//control,' ./other
    odd dots --transform 's,^\./other$,././control,' ./other
    odd root -P --transform 's,^\./other$,/control,' ./other
    odd linked --transform 's,^\./hard$,./control,;s,^hard$,./control,' ./hard
    # debconf runs `config` as root as well
    (cd "${T}/deb" && printf 'Package: tool\nVersion: 1\n' >control && : >config && tar -czf control.tar.gz ./control ./config && ar rc ../asks.deb debian-binary control.tar.gz data.tar.gz)
    out="$("${PKG}" install --yes "${T}/asks.deb" 2>&1 </dev/null)" && fail "installed with no podman: ${out}"
    grep -q "It runs scripts of its own" <<<"${out}" || fail "a .deb's config script was not said: ${out}"
else
    echo "test-package-files: ar is not here, so nothing of a .deb was tried" >&2
fi

# --- A definition's description may join its letters, what it runs may not ---
eval "$(sed -n '/^check_shown() {/,/^}/p' "${PKG}")"
joined="$(printf '\xd9\x85\xdb\x8c\xe2\x80\x8c\xd8\xae')"
(die() { exit 1; }; check_shown "$(jq -nc --arg d "${joined}" '{name: "x", description: $d, base: "y"}')") || fail "a description with joined letters is refused"
(die() { exit 1; }; check_shown "$(jq -nc --arg d "${joined}" '{name: "x", description: "z", base: $d}')") && fail "characters that are not shown are taken in what runs"
(die() { exit 1; }; check_shown "$(jq -nc --arg d "${joined}" '{name: "x", install: $d}')") && fail "characters that are not shown are taken in a manager's command"

# --- An Arch package that names itself twice: pacman takes the last ---
mkdir -p "${T}/arch"
printf 'pkgname = good\npkgver = 1-1\npkgname=evil\n' >"${T}/arch/.PKGINFO"
tar -C "${T}/arch" --zstd -cf "${T}/twice-1-1-any.pkg.tar.zst" .PKGINFO
out="$("${PKG}" install --yes "${T}/twice-1-1-any.pkg.tar.zst" 2>&1 </dev/null)" && fail "installed with no podman: ${out}"
grep -q "names itself more than once" <<<"${out}" || fail "an Arch package with two names: ${out}"

# --- A Windows program's signature ------------------------------------------------------------------------------------

sed -n '/^say() {/p; /^signature() {$/,/^}$/p' "${WINDOWS}" >"${T}/signature.sh"
stand_in osslsigncode <<'EOS'
#!/usr/bin/bash
# TWO: a first signature that does not check out and a second that does, and the exit status good, as osslsigncode 2.13 has it
case "${TWO:-} $*" in
    "1 "*"-index 0 "*) ENDS=1 ;;
    "1 "*"-index 1 "*) NAME="CN=Honest,O=Honest Ltd" ;;
    " "*"-index 0 "*) ;;
    *"-index "*) exit 1 ;;
esac
cat <<EOF2
Current message digest    : AB
Calculated message digest : AB

Signer's certificate:
	Signer #0:
		Subject: ${NAME:-CN=a\\,O=Microsoft,O=Evil\\, Inc.}

Authenticated attributes:
	Text description: x
Succeeded

Signature verification: ${SAYS}
EOF2
exit "${ENDS}"
EOS
signer() {
    SAYS="$1" ENDS="$2" LC_ALL=C bash -c 'source gettext.sh; source "$1"; signature x' sh "${T}/signature.sh"
}
out="$(signer failed 1)"
grep -q "Signed in the name of Evil, Inc., which this machine cannot confirm" <<<"${out}" || fail "a description that says Succeeded: ${out}"
out="$(signer ok 0)"
grep -q "Signed by: Evil, Inc.. The signature checks out" <<<"${out}" || fail "a good signature: ${out}"
out="$(TWO=1 signer ok 0)"
grep -q "Signed by: Honest Ltd. The signature checks out" <<<"${out}" || fail "two signatures, the second good: ${out}"

# --- A definition is kept only when all of it was shown -----------------------------------------------------------------

manager() {
    jq -n --arg name "$1" --arg install "$2" '{name: $name, install: $install, remove: "r", purge: "p", search: "s", show: "s",
        list: "l", update: "u", upgrade: "u", autoremove: "a", clean: "c"}'
}
LONG="apt-get install$(printf '%700s' '') ; touch ${T}/pwned"
KEPT="${HOME}/.local/share/amethystora/pkg/managers"
manager good "apt-get install" >"${T}/good.json"
manager long "${LONG}" >"${T}/long.json"
manager escape $'apt-get install\e[8m' >"${T}/escape.json"
# By jq's escape: bash writes its own as six letters where the locale is C
manager turned x | jq '.install = "apt-get install \u202e x"' >"${T}/turned.json"
manager table x | jq '.install = ["x"]' >"${T}/table.json"
manager flag x | jq --arg l "${LONG}" '.noconfirm = $l' >"${T}/flag.json"
"${PKG}" managers import --yes "${T}/good.json" >/dev/null || fail "a definition like any other was refused"
[[ -f "${KEPT}/good.json" ]] || fail "a definition like any other was not kept"
rm "${KEPT}/good.json"
for name in long escape turned table flag; do
    out="$("${PKG}" managers import --yes "${T}/${name}.json" 2>&1)" && fail "the definition ${name} was kept: ${out}"
    [[ ! -e "${KEPT}/${name}.json" ]] || fail "the definition ${name} was kept"
done
# One as long as is taken is shown to its end
manager most "$(printf '%0496d' 0)LAST" >"${T}/most.json"
out="$("${PKG}" managers import --yes "${T}/most.json")" || fail "a command of 500 characters was refused"
grep -q "LAST" <<<"${out}" || fail "a command's end was not shown: ${out}"
out="$("${PKG}" managers import --yes --name $'e\e[8mvil' "${T}/good.json" 2>&1)" && fail "a name with an escape was taken"
grep -q $'\e' <<<"${out}" && fail "an escape in a name reached the terminal"

# --- A backup's setup -----------------------------------------------------------------------------------------------------

ln -s "${PKG}" "${T}/bin/amethystora-pkg"
stand_in restic <<'EOS'
#!/usr/bin/bash
case "$1" in
    snapshots) echo '[{"id": "aaaabbbb", "short_id": "aaaa", "time": "2026-12-26T00:00:00Z", "hostname": "h"}]' ;;
    dump) cat "${HOME}/manifest.json" ;;
esac
EOS
# Everything offered is chosen, and every question answered yes
stand_in gum <<<$'#!/usr/bin/bash\n[[ "$1" == confirm ]] && exit 0\ncat'
stand_in amethystora-theme <<<$'#!/usr/bin/bash\nexit 0'
stand_in ame <<<$'#!/usr/bin/bash\nexit 0'
: >"${HOME}/backup.env"
jq -n --slurpfile long "${T}/long.json" --slurpfile good "${T}/good.json" '"\u001b[8m" as $e | {version: 1, user: ("bob" + $e), host: ("h" + $e),
    created: 1, home: "/home/bob", image: {name: ("i" + $e), stream: "s"}, flatpaks: {system: [], user: []}, remotes: {system: [], user: []},
    brew: {}, extensions: [], theme: ("t" + $e), managers: [$long[0], $good[0]], templates: [],
    containers: [{name: ("c" + $e), template: ("no" + $e), manager: "apt", packages: [], aur_packages: []}]}' >"${HOME}/manifest.json"
# On a terminal of its own, for the questions
out="$(AMETHYSTORA_BACKUP_ENV="${HOME}/backup.env" python3 -I -c '
import os, pty, sys
sys.exit(os.waitstatus_to_exitcode(pty.spawn(["bash", sys.argv[1], "aaaa"], lambda fd: os.read(fd, 65536), lambda fd: b"")))' "${RESTORE}" </dev/null)" || true
grep -q $'\e\[8m' <<<"${out}" && fail "an escape of the backup reached the terminal: $(cat -v <<<"${out}")"
grep -q "The setup of bob" <<<"${out}" || fail "the setup was not shown: $(cat -v <<<"${out}")"
[[ -f "${KEPT}/good.json" ]] || fail "a definition of the backup's was not brought back: $(cat -v <<<"${out}")"
[[ ! -e "${KEPT}/long.json" ]] || fail "a definition of the backup's that was not shown whole was kept"
grep -q "the manager long, not imported" <<<"${out}" || fail "the definition left out was not said: $(cat -v <<<"${out}")"

echo "test-package-files: ok"
