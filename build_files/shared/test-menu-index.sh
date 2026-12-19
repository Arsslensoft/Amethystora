#!/usr/bin/bash
# The menu's "Everything the system does" (R9-08): amethystora-menu-index makes its lines from the recipes of `ame`, for 20-tests.sh.
# Every public recipe of the image has a line, no private one does, each has a description of at most a sentence and a command
# `just` knows (`--show`), a recipe with no comment above it is refused, and nothing in a recipe's file is run.
#
#   test-menu-index.sh [MENU_INDEX] [JUSTDIR]
set -euo pipefail

INDEX="$(realpath "${1:-/usr/libexec/amethystora-menu-index}")"
DIR="${2:-/usr/share/amethystora/just}"
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
fail() {
    echo "test-menu-index: $*" >&2
    exit 1
}

# --- The image's own recipes -------------------------------------------------------------------------------------------------
python3 -I "${INDEX}" "${DIR}" >"${T}/lines" 2>"${T}/err" || fail "a recipe has no description: $(cat "${T}/err")"
[[ -s "${T}/lines" ]] || fail "no lines"
awk -F'\t' 'NF != 7 || $2 !~ /^ame( [a-z0-9-]+)+$/ || $3 !~ /^[01]$/ || $4 !~ /^[0-9]+$/ || $5 !~ /^[01]$/ || $6 == "" || $7 == "" || length($7) > 110 || $0 ~ /[\001-\010\013-\037\177]/ { print "bad line: " $0; bad = 1 } END { exit bad }' \
    "${T}/lines" || fail "a line is not well made"
[[ "$(cut -f2 "${T}/lines" | LC_ALL=C sort | uniq -d | wc -l)" == 0 ]] || fail "a command twice"
# The same recipes as just lists them (the public ones, with the names they have), one for one
just --justfile "${DIR}/00-entry.just" --dump --dump-format json | python3 -I -c '
import json, sys
def walk(module, prefix):
    for name, recipe in module["recipes"].items():
        if not any(a == "private" or (isinstance(a, dict) and "private" in a) for a in recipe.get("attributes", [])) and not recipe.get("private"):
            yield " ".join(["ame"] + prefix + [name])
    for name, sub in module["modules"].items():
        yield from walk(sub, prefix + [name])
print("\n".join(sorted(walk(json.load(sys.stdin), []))))' >"${T}/just"
cut -f2 "${T}/lines" | LC_ALL=C sort >"${T}/ours"
LC_ALL=C sort -o "${T}/just" "${T}/just"
diff "${T}/just" "${T}/ours" >"${T}/diff" || fail "the menu and just differ on the recipes: $(head -n 10 "${T}/diff")"
# (Every line's command exists: the set above is the set of just's own recipes, name for name.)

# --- What it does with a file of its own ---------------------------------------------------------------------------------------
mkdir -p "${T}/fx"
cat >"${T}/fx/00-entry.just" <<'JUST'
mod things

# Says hello: and then some more words that are not the sentence
hello NAME="":
    @echo hi

# Not for the menu
[private]
secret:
    @touch PWN

# Cleaning up. After it, the rest of the line.
[positional-arguments]
[no-cd]
clean *ARGS:
    @true

# Needs a word
need WORD:
    @true

# Needs several
many +WORDS:
    @true

# No arguments at all
plain:
    @true

# Hidden by its name, as just hides it
_helper:
    @true

# The comment, which loses
[doc("The doc attribute wins")]
docced:
    @true
JUST
printf '\n# Escape \033[31m and tab\there\nescapey:\n    @true\n' >>"${T}/fx/00-entry.just"
cat >"${T}/fx/things.just" <<'JUST'
# A thing: with its own colon
thing ONE="" TWO="x y":
    #!/usr/bin/bash
    # a comment inside a body
    x: not a recipe
    echo $(touch PWN)
JUST
(cd "${T}" && python3 -I "${INDEX}" "${T}/fx") >"${T}/made" || fail "the fixture was refused"
[[ ! -e "${T}/PWN" ]] || fail "something was run"
grep -qE "secret|_helper" "${T}/made" && fail "a private recipe is listed"
expect() { grep -qxF -- "$1" "${T}/made" || fail "missing: $1 in: $(cat "${T}/made")"; }
expect $'ame\tame clean\t0\t1\t1\tARGS...\tCleaning up'
expect $'ame\tame hello\t0\t1\t0\t[NAME]\tSays hello: and then some more words that are not the sentence'
expect $'ame\tame many\t1\t1\t1\tWORDS...\tNeeds several'
expect $'ame\tame need\t1\t1\t0\tWORD\tNeeds a word'
expect $'ame\tame plain\t0\t0\t0\t-\tNo arguments at all'
expect $'ame\tame docced\t0\t0\t0\t-\tThe doc attribute wins'
expect $'ame\tame escapey\t0\t0\t0\t-\tEscape  [31m and tab here'
expect $'things\tame things thing\t0\t2\t0\t[ONE] [TWO]\tA thing: with its own colon'
[[ "$(wc -l <"${T}/made")" == 8 ]] || fail "other lines: $(cat "${T}/made")"
# A recipe with no comment above it is refused, and named
printf 'bare:\n    @true\n\n# Has one\nfine:\n    @true\n' >"${T}/fx/00-entry.just"
rm -f "${T}/fx/things.just"
if python3 -I "${INDEX}" "${T}/fx" >"${T}/out" 2>"${T}/err"; then fail "a recipe with no description was let through"; fi
grep -qx "no description: ame bare" "${T}/err" || fail "the bare recipe is not named: $(cat "${T}/err")"
# A blank line between the comment and the recipe is no comment above it
printf '# Not above\n\nloose:\n    @true\n' >"${T}/fx/00-entry.just"
python3 -I "${INDEX}" "${T}/fx" >/dev/null 2>&1 && fail "a comment with a gap counts"
# A file that is too big is refused
head -c 1100000 /dev/zero | tr '\0' '#' >"${T}/fx/00-entry.just"
python3 -I "${INDEX}" "${T}/fx" >/dev/null 2>&1 && fail "a file over 1 MiB was read"
echo "test-menu-index: ok"
