#!/usr/bin/bash
# Look it up (R9-04): the dictionary builder (build-dictionary.py) and the reader (amethystora-dictionary) against a small WordNet-shaped
# folder of this test's own, for 20-tests.sh and CI: the senses of a word in WordNet's order, a plural, an irregular form and a verb's
# endings found by their base, a word the dictionary lacks, a phrase, what is no word (too long, a control character, nothing), a file
# that is a link, a pipe, truncated, or that claims more than it has, and the word never on a command line or in a file. With the
# image's real dictionary (a third argument), the words WordNet has are answered from it within a second.
#
#   test-dictionary.sh [BUILDER] [READER] [REAL_DICTIONARY]
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
BUILDER="${1:-${HERE}/build-dictionary.py}"
READER="${2:-/usr/libexec/amethystora-dictionary}"
REAL="${3:-}"
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
fail() {
    echo "test-dictionary: $*" >&2
    exit 1
}
D="${T}/dict"
mkdir -p "${D}"
cat >"${D}/data.noun" <<'DATA'
  1 This software and database is being provided to you
00000001 05 n 02 mouse 0 Mus 0 000 | any of numerous small rodents; "a field mouse ran across"
00000002 05 n 01 mouse 0 000 | a hand-operated electronic device that controls the coordinates of a cursor
00000003 13 n 01 ice_cream 0 000 | frozen dessert containing cream and sugar
00000004 13 n 02 run 0 running 0 000 | the act of running; "a run in the park"
DATA
cat >"${D}/data.verb" <<'DATA'
00000010 38 v 02 run 0 go 0 000 | move fast by using one's feet; "She ran down the road"
00000011 38 v 01 go 0 000 | change location; move, travel, or proceed
00000012 38 v 01 walk 0 000 | use one's feet to advance
DATA
cat >"${D}/data.adj" <<'DATA'
00000020 00 a 02 ephemeral 0 short-lived(a) 0 000 | lasting a very short time; "the ephemeral joys of childhood"
00000021 00 s 01 big(p) 0 000 | above average in size
DATA
cat >"${D}/data.adv" <<'DATA'
00000030 02 r 01 quickly 0 000 | with speed
DATA
cat >"${D}/index.noun" <<'DATA'
  1 This software and database is being provided to you
ice_cream n 1 0 1 0 00000003
mouse n 2 0 2 1 00000001 00000002
run n 1 0 1 0 00000004
running n 1 0 1 0 00000004
DATA
cat >"${D}/index.verb" <<'DATA'
go v 1 0 1 0 00000011
run v 1 0 1 0 00000010
walk v 1 0 1 0 00000012
DATA
cat >"${D}/index.adj" <<'DATA'
big a 1 0 1 0 00000021
ephemeral a 1 0 1 0 00000020
short-lived a 1 0 1 0 00000020
DATA
cat >"${D}/index.adv" <<'DATA'
quickly r 1 0 1 0 00000030
DATA
printf 'mice mouse\n' >"${D}/noun.exc"
printf 'went go\nran run\n' >"${D}/verb.exc"
printf 'bigger big\n' >"${D}/adj.exc"
: >"${D}/adv.exc"
python3 -I "${BUILDER}" "${D}" "${T}/en.bin" >"${T}/built" || fail "the builder: $(cat "${T}/built")"
[[ -s "${T}/en.bin" ]] || fail "no dictionary made"
ask() { printf '%s' "$1" | python3 -IS "${READER}" --file "${2:-${T}/en.bin}"; }
field() { jq -r "$2" <<<"$1"; }

out="$(ask ephemeral)"
[[ "$(field "${out}" .found)" == ephemeral && "$(field "${out}" '.senses[0].kind')" == adjective ]] || fail "ephemeral: ${out}"
[[ "$(field "${out}" '.senses[0].meaning')" == "lasting a very short time" && "$(field "${out}" '.senses[0].example')" == "the ephemeral joys of childhood" ]] || fail "meaning: ${out}"
[[ "$(field "${out}" '.senses[0].also | join(",")')" == "short-lived" ]] || fail "also: ${out}"
out="$(ask mouse)"
[[ "$(field "${out}" '.senses | map(.meaning[0:5]) | join("|")')" == "any o|a han" ]] || fail "senses in WordNet's order: ${out}"
[[ "$(field "${out}" '.senses[0].also | join(",")')" == "Mus" ]] || fail "a sense's other words, the word itself not among them: ${out}"
out="$(ask 'Mice,')"
[[ "$(field "${out}" .found)" == mouse && "$(field "${out}" .word)" == mice ]] || fail "an irregular plural: ${out}"
[[ "$(field "${out}" '.senses | length')" == 2 ]] || fail "mice's senses: ${out}"
[[ "$(field "$(ask mouses)" .found)" == mouse ]] || fail "a plural by rule"
[[ "$(field "$(ask went)" .found)" == go && "$(field "$(ask went)" '.senses[0].kind')" == verb ]] || fail "went"
[[ "$(field "$(ask walking)" .found)" == walk && "$(field "$(ask walked)" .found)" == walk && "$(field "$(ask walks)" .found)" == walk ]] || fail "a verb's endings"
[[ "$(field "$(ask bigger)" .found)" == big ]] || fail "an irregular comparative"
[[ "$(field "$(ask '"Ice   Cream"')" .found)" == "ice cream" ]] || fail "a phrase, its edges and spaces cleaned: $(ask '"Ice   Cream"')"
[[ "$(field "$(ask quickly)" '.senses[0].kind')" == adverb ]] || fail "an adverb"
# A form by rule is read as that kind only: "runs" as a noun plural is not the verb's senses, and "running" is a word of its own
out="$(ask running)"
[[ "$(field "${out}" .found)" == running && "$(field "${out}" '.senses[0].kind')" == noun ]] || fail "running as it is: ${out}"
# What is no word, or is not here
[[ "$(field "$(ask xyzzy)" .found)" == null && "$(field "$(ask xyzzy)" '.senses | length')" == 0 ]] || fail "an unknown word"
for text in "" "   " "..." "$(printf 'a%.0s' {1..300})" "$(printf 'a\001b')" "$(printf 'x%.0s' {1..41})"; do
    [[ "$(field "$(ask "${text}")" .found)" == null ]] || fail "took ${text:0:20}"
done
# A dictionary that is not one
ln -s "${T}/en.bin" "${T}/link.bin"
if ask mouse "${T}/link.bin" >/dev/null 2>&1; then fail "followed a link"; fi
mkfifo "${T}/pipe.bin"
if timeout 5 bash -c "printf mouse | python3 -IS '${READER}' --file '${T}/pipe.bin'" >/dev/null 2>&1; then fail "read a pipe"; fi
head -c 100 "${T}/en.bin" >"${T}/cut.bin"
if ask mouse "${T}/cut.bin" >/dev/null 2>&1; then fail "read a file that is cut short"; fi
printf 'not a dictionary at all, and long enough to pass the size test......' >"${T}/junk.bin"
if ask mouse "${T}/junk.bin" >/dev/null 2>&1; then fail "read junk"; fi
# A record that points past the end of the file is refused, not followed
python3 -I - "${T}/en.bin" "${T}/lies.bin" <<'PY'
import struct, sys
data = bytearray(open(sys.argv[1], 'rb').read())
words, exc, words_at = struct.unpack_from('<3I', data, 8)
for i in range(words):
    struct.pack_into('<I', data, words_at + 4 * i, len(data) + 1000)
open(sys.argv[2], 'wb').write(data)
PY
if ask mouse "${T}/lies.bin" >/dev/null 2>&1; then fail "followed an offset outside the file"; fi
# A table of exceptions that lists one word a hundred thousand times is read no further than a few entries (a damaged file costs milliseconds)
python3 -I - "${T}/en.bin" "${T}/many.bin" <<'PY'
import struct, sys
data = bytearray(open(sys.argv[1], 'rb').read())
words, exc, words_at, exc_at = struct.unpack_from('<4I', data, 8)
# One record for the key `a` -> `b`, which every entry of the table points at, in a table 100000 long
record = len(data)
data += bytes([1]) + b'a' + bytes([0, 1]) + b'b'
table = struct.pack('<I', record) * 100000
head = bytes(data[:8]) + struct.pack('<4I', words, 100000, words_at, len(data))
body = bytes(data[24:])
# The table of exceptions goes last, so that nothing else has to move
out = bytearray(head + bytes(data[24:len(data)]) + table)
struct.pack_into('<I', out, 20, len(data) - 0 + 0)
struct.pack_into('<I', out, 12, 100000)
open(sys.argv[2], 'wb').write(out)
PY
start="${EPOCHREALTIME/./}"
ask a "${T}/many.bin" >"${T}/many.out" 2>&1 || fail "a table of exceptions that lists one word 100000 times was refused: $(cat "${T}/many.out")"
end="${EPOCHREALTIME/./}"
[[ "$(field "$(cat "${T}/many.out")" .word)" == a ]] || fail "the answer for it: $(cat "${T}/many.out")"
((end - start < 1500000)) || fail "a table of 100000 exceptions took $(((end - start) / 1000)) ms"
[[ "$(ask mouse "${T}/missing.bin" 2>&1 || true)" != *mouse* ]] || fail "said the word of a failure"
if [[ -n "${REAL}" ]]; then
    start="${EPOCHREALTIME/./}"
    out="$(ask serendipity "${REAL}")"
    end="${EPOCHREALTIME/./}"
    [[ "$(field "${out}" '.senses[0].meaning')" == "good luck in making unexpected and fortunate discoveries" ]] || fail "the real dictionary: ${out}"
    ((end - start < 1000000)) || fail "the real dictionary took $(((end - start) / 1000)) ms"
    [[ "$(field "$(ask mice "${REAL}")" .found)" == mouse ]] || fail "the real dictionary: mice"
fi
echo "test-dictionary: ok"
