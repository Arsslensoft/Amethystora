#!/usr/bin/bash
# The menu's "Everything the system does" (R9-08) run as a person uses it, against a scripted gum and a stub ame, for 20-tests.sh and CI: the
# line a recipe with no arguments shows (its description first, never empty), Esc in the list, with and without a menu to go back to, runs
# nothing; Esc in the argument prompt runs nothing; a recipe of one argument gets what is typed as that one word, spaces, quotes and `;` and
# all; one of several refuses more words than it takes; a variadic one gets each word; nothing is ever run but `ame` with those words.
# The menu is run as a copy with its terminal test and its library line taken out (it needs a terminal and the theme library), reading its
# lines from the index run on a small folder of recipes of this test's own.
#
#   test-menu-run.sh [MENU] [MENU_INDEX]
set -euo pipefail

MENU="$(realpath "${1:-/usr/bin/amethystora-menu}")"
INDEX="$(realpath "${2:-/usr/libexec/amethystora-menu-index}")"
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
fail() {
    echo "test-menu-run: $*" >&2
    exit 1
}
mkdir -p "${T}/bin" "${T}/just"
cat >"${T}/just/00-entry.just" <<'JUST'
# Says what it does here: and then more
plain:
    @true

# Takes a name
one NAME:
    @true

# Takes two
two A B:
    @true

# Takes any
many +WORDS:
    @true

# Takes the default
opt VALUE="":
    @true
JUST
python3 - "${MENU}" "${INDEX}" "${T}/just" >"${T}/menu" <<'PY'
import sys
menu, index, folder = sys.argv[1:]
s = open(menu).read()
s = s.replace('source /usr/lib/amethystora/theme/lib.sh', 'have() { command -v "$1" >/dev/null; }; die() { echo "$*" >&2; exit 1; }')
s = s.replace('if [[ ! -t 0 ]]; then\n    exec xdg-terminal-exec "$0" "$@"\nfi', '')
s = s.replace('$(/usr/libexec/amethystora-menu-index)', f'$(python3 -I {index} {folder})')
sys.stdout.write(s)
PY
grep -q "python3 -I" "${T}/menu" || fail "the menu's index call was not found to replace"
# gum, as scripted: each call takes the next answer of ${T}/answers; filter shows its input to ${T}/shown and picks the first line holding
# the answer, ESC leaves as Esc does; input answers with the next line, ESC leaves
cat >"${T}/bin/gum" <<STUB
#!/usr/bin/bash
answer=""
if [[ "\$1" == filter || "\$1" == input ]]; then
    if [[ -s "${T}/answers" ]]; then
        answer="\$(head -n1 "${T}/answers")"
        sed -i 1d "${T}/answers"
    else
        # Nothing left to answer: the main menu's Quit, so that no run goes on for ever
        answer=Quit
    fi
fi
case "\$1" in
    filter)
        # The lines come on standard input, or as arguments after the options (the main menu's way)
        shift
        lines="\$(cat)"
        while [[ \$# -gt 0 ]]; do
            case "\$1" in --header | --height | --placeholder) shift 2 ;; -*) shift ;; *) lines+="\${lines:+\$'\\n'}\$1"; shift ;; esac
        done
        printf '%s\\n' "\${lines}" >>"${T}/shown"
        [[ "\${answer}" == ESC ]] && exit 130
        # gum answers nothing, and fails, when nothing matched
        printf '%s\\n' "\${lines}" | grep -F -m1 -- "\${answer}"
        ;;
    input) [[ "\${answer}" == ESC ]] && exit 130; printf '%s\n' "\${answer}" ;;
    style) shift; echo "\$*" ;;
esac
STUB
for tool in ame setsid amethystora-agent amethystora-control amethystora-manual; do
    printf '#!/usr/bin/bash\nprintf "%s" >>"%s/ran"\nfor a in "$@"; do printf " [%%s]" "$a" >>"%s/ran"; done\necho >>"%s/ran"\n[[ "%s" == amethystora-agent ]] && exit 1 || true\n' "${tool}" "${T}" "${T}" "${T}" "${tool}" >"${T}/bin/${tool}"
done
chmod +x "${T}/bin/"*
run() {
    printf '%s\n' "$@" >"${T}/answers"
    : >"${T}/ran"
    : >"${T}/shown"
    PATH="${T}/bin:${PATH}" bash "${T}/menu" </dev/null >"${T}/out" 2>&1 || true
}

# What a recipe with no arguments shows: its description first, then the command; never the other way round
run "Everything the system does" "ame plain" ""
grep -qxF "Says what it does here  ·  ame plain" "${T}/shown" || fail "the line of a recipe with no arguments: $(cat "${T}/shown")"
grep -qxF "Takes a name  ·  ame one NAME" "${T}/shown" || fail "the line of one with an argument: $(cat "${T}/shown")"
grep -q '^ame \[plain\]$' "${T}/ran" || fail "plain was not run as ame plain: $(cat "${T}/ran")"
# Esc in the list, then the main menu's Control (which returns): nothing of ame runs
run "Everything the system does" ESC "Control"
grep -q '^ame ' "${T}/ran" && fail "Esc in the list ran something: $(cat "${T}/ran")"
grep -q '^setsid \[-f\] \[amethystora-control\]' "${T}/ran" || fail "the main menu was not reached after Esc: $(cat "${T}/ran") $(cat "${T}/out")"
# A choice that matches nothing runs nothing
run "Everything the system does" "no such line"
grep -q '^ame ' "${T}/ran" && fail "a choice that matched nothing ran: $(cat "${T}/ran")"
# One argument: Esc in the prompt runs nothing; what is typed is one word
run "Everything the system does" "ame one NAME" ESC "Control"
grep -q '^ame ' "${T}/ran" && fail "Esc in the prompt ran something: $(cat "${T}/ran")"
run "Everything the system does" "ame one NAME" "" "Control"
grep -q '^ame ' "${T}/ran" && fail "an empty answer ran something: $(cat "${T}/ran")"
run "Everything the system does" "ame one NAME" 'My Laptop; touch pwn $(id) *'
grep -qxF 'ame [one] [My Laptop; touch pwn $(id) *]' "${T}/ran" || fail "one word, as typed: $(cat "${T}/ran")"
[[ ! -e pwn ]] || fail "something was run by what was typed"
# Two arguments: as many words as it takes; more are refused and nothing runs
run "Everything the system does" "ame two A B" "left right"
grep -qxF 'ame [two] [left] [right]' "${T}/ran" || fail "two words: $(cat "${T}/ran")"
run "Everything the system does" "ame two A B" "left right extra"
grep -q '^ame ' "${T}/ran" && fail "a third word was taken: $(cat "${T}/ran")"
grep -q "takes 2 words" "${T}/out" || fail "the refusal was not said: $(cat "${T}/out")"
# Any number: each word
run "Everything the system does" "ame many WORDS" "a b  c"
grep -qxF 'ame [many] [a] [b] [c]' "${T}/ran" || fail "each word: $(cat "${T}/ran")"
# Entered by its name, as the key's own one-shot: Esc leaves the menu and runs nothing
run_direct() {
    printf '%s\n' "$@" >"${T}/answers"
    : >"${T}/ran"
    PATH="${T}/bin:${PATH}" bash "${T}/menu" commands </dev/null >"${T}/out" 2>&1 || true
}
run_direct ESC
[[ ! -s "${T}/ran" ]] || fail "Esc in the direct menu ran something: $(cat "${T}/ran")"
run_direct "ame plain"
grep -q '^ame \[plain\]$' "${T}/ran" || fail "the direct menu did not run the choice: $(cat "${T}/ran")"
echo "test-menu-run: ok"
