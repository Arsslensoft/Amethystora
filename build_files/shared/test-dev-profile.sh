#!/usr/bin/bash
# Where does the time go? (ame dev profile): the drawing from perf script's lines, and how perf is asked, against a stand-in
# for perf, for 01-tests-dx.sh. A symbol's name is never markup, the page reaches nothing outside itself, only its own script
# may run, the page is the account's own, and perf is given no debug-symbol server to ask.
#   bash test-dev-profile.sh [HELPER]

set -uo pipefail

HELPER="${1:-/usr/libexec/amethystora-dev-profile}"
ROOT="$(mktemp -d)"
trap 'rm -rf "${ROOT:?}"' EXIT
export HOME="${ROOT}/home" XDG_CACHE_HOME="${ROOT}/cache"
mkdir -p "${HOME}" "${ROOT}/bin"
unset WAYLAND_DISPLAY DISPLAY
failed=0
fail() {
    echo "test-dev-profile: $*" >&2
    failed=1
}

# Two samples of main>work and one of main>idle, a hostile symbol, and lines that are no frame at all
printf '%s\n' 'prog 30 ' $'\t    401000 work+0x10 (/tmp/prog)' $'\t    400100 main+0x1 (/tmp/prog)' '' \
    'prog 10 ' $'\t    402000 </title><script>alert(1)</script> (/tmp/prog)' $'\t    400100 main (/tmp/prog)' '' \
    'prog 60 ' $'\t    7f00 [unknown] (/usr/lib64/libc.so.6)' $'\t    400100 main (/tmp/prog)' '' \
    'garbage with no weight' $'\t    not a frame' >"${ROOT}/script.txt"
page="$("${HELPER}" --draw "${ROOT}/script.txt")" || fail "--draw failed"
[[ -f "${page}" ]] || fail "no page: ${page}"
[[ "$(stat -c %a "${page}")" == 600 && "$(stat -c %a "$(dirname "${page}")")" == 700 ]] || fail "the page is readable by others"
grep -q '<title>main (100.0%)</title>' "${page}" || fail "main is not the whole"
grep -q '<title>work (30.0%)</title>' "${page}" || fail "work is not 30%: $(grep -o '<title>[^<]*</title>' "${page}")"
grep -q '<title>\[libc.so.6\] (60.0%)</title>' "${page}" || fail "an unknown symbol is not named after its library"
grep -q '<script>alert' "${page}" && fail "a symbol's name became markup"
[[ "$(grep -c '<script>' "${page}")" == 1 ]] || fail "more than the page's own script"
grep -qE '(src|href)=|https?://[a-z]' <(sed 's|http://www.w3.org/2000/svg||g' "${page}") && fail "the page reaches outside itself"
python3 -I - "${page}" <<'PY' || fail "the script's hash is not the one the page allows"
import base64, hashlib, re, sys
text = open(sys.argv[1], encoding="utf-8").read()
script = re.search(r"<script>(.*?)</script>", text, re.S).group(1)
assert "sha256-" + base64.b64encode(hashlib.sha256(script.encode()).digest()).decode() in text
assert "default-src 'none'" in text
PY

: >"${ROOT}/empty"
"${HELPER}" --draw "${ROOT}/empty" 2>/dev/null && fail "no samples made a page"

# A stand-in perf: what it was asked, and whether a debug-symbol server was in its environment
cat >"${ROOT}/bin/perf" <<STANDIN
#!/usr/bin/bash
echo "perf \$*" >>"${ROOT}/calls"
if [[ "\$1" == record ]]; then
    while [[ "\$1" != -o ]]; do shift; done
    echo data >"\$2"
    while [[ "\$1" != -- ]]; do shift; done
    shift
    "\$@"
    exit
fi
echo "debuginfod=[\${DEBUGINFOD_URLS}]" >>"${ROOT}/calls"
cat "${ROOT}/script.txt"
STANDIN
chmod +x "${ROOT}/bin/perf"
export PATH="${ROOT}/bin:${PATH}" DEBUGINFOD_URLS="https://debuginfod.example/"
"${HELPER}" --no-open -- sh -c 'exit 3' >"${ROOT}/out" 2>&1
[[ $? == 3 ]] || fail "the program's own exit status is not passed on: $(cat "${ROOT}/out")"
grep -q '^perf record -N -g --user-callchains -o ' "${ROOT}/calls" || fail "perf was not asked for the program's own calls: $(cat "${ROOT}/calls")"
grep -qx 'debuginfod=\[\]' "${ROOT}/calls" || fail "perf script had a debug-symbol server to ask"
path="$(sed -n 's/^The flame graph is in //p' "${ROOT}/out")"
[[ -f "${path}" ]] || fail "no page from a recording: $(cat "${ROOT}/out")"
[[ ! -e "$(dirname "${path}")/perf.data" && ! -e "$(dirname "${path}")/script.txt" ]] || fail "the samples were kept unasked"
"${HELPER}" --no-open --keep -- true >"${ROOT}/out" 2>&1 || fail "--keep failed"
[[ -e "$(dirname "$(sed -n 's/^The flame graph is in //p' "${ROOT}/out")")/perf.data" ]] || fail "--keep kept nothing"

# The last ten only
for _ in $(seq 12); do "${HELPER}" --no-open -- true >/dev/null 2>&1; done
(($(find "${XDG_CACHE_HOME}/amethystora/profiles" -mindepth 1 -maxdepth 1 | wc -l) == 10)) || fail "more than ten profiles are kept"

for bad in "" "true" "--" "--keep"; do
    # shellcheck disable=SC2086  # the words apart is the point
    "${HELPER}" ${bad} >/dev/null 2>&1
    [[ $? == 64 ]] || fail "no usage error for [${bad}]"
done

exit "${failed}"
