#!/usr/bin/python3 -I
"""build-dictionary.py DICT_DIR OUT: the file Look it up (R9-04, /usr/libexec/amethystora-dictionary) answers from, made from the `dict`
folder of WordNet 3.0 (Princeton University's lexical database of English; its licence ships in /usr/share/licenses/wordnet).

One file, read by memory map and binary search, never parsed whole:

    header   'AMDICT01', u32 words, u32 exceptions, u32 offset of the word table, u32 offset of the exception table
    words    u32 offset of each word's record, the words in the order of their bytes (lower case, a space for WordNet's underscore)
    word     u8 length, the word, u8 senses (at most 64), the senses' u32 offsets: noun, verb, adjective, adverb, each in WordNet's own
             order of how common the sense is
    sense    u8 kind (0 noun, 1 verb, 2 adjective, 3 adverb), u16 length and the meaning, u16 length and one example (maybe none),
             u8 words and each as u8 length and the word: every word of that sense of WordNet
    exceptions  u32 offsets, in the order of the inflected word's bytes; each: u8 length and the word, u8 kind, u8 length and its base
             (WordNet's *.exc files: `mice mouse`, `went go`)

Everything is little-endian and every length is checked by the reader. Run at image build (09-dictionary.sh make, in Amethystora-Layers' assets layer, with its own copy of this), not on the machine: this copy makes the small dictionary test-dictionary.sh reads, and the image's tests run it with the layer's. WordNet's licence is installed beside the
other licences, in /usr/share/licenses/wordnet.
"""
import os
import re
import struct
import sys

KINDS = [('noun', 0), ('verb', 1), ('adj', 2), ('adv', 3)]
MAX_SENSES = 64
MAX_TEXT = 400
MAX_EXAMPLE = 160
MAX_WORDS = 24
MARK = re.compile(r'\((?:a|p|ip)\)$')


def words_of(name):
    return MARK.sub('', name).replace('_', ' ').lower()


def clip(text, limit):
    data = text.encode('utf-8')
    if len(data) <= limit:
        return data
    cut = data[:limit].decode('utf-8', 'ignore').rsplit(' ', 1)[0].rstrip(' ,;:') + '…'
    return cut.encode('utf-8')


def parse_synsets(path, kind):
    """{offset: (kind, meaning, example, [words])} of one data file"""
    out = {}
    with open(path, encoding='utf-8') as file:
        for line in file:
            if line.startswith('  ') or '|' not in line:
                continue
            head, gloss = line.split('|', 1)
            fields = head.split()
            offset, count = fields[0], int(fields[3], 16)
            names = [fields[4 + 2 * i] for i in range(count)]
            parts = [p.strip() for p in gloss.strip().split('; ')]
            meaning = '; '.join(p for p in parts if not p.startswith('"'))
            example = next((p.strip('"') for p in parts if p.startswith('"')), '')
            words = []
            for name in names:
                word = MARK.sub('', name).replace('_', ' ')
                if word not in words:
                    words.append(word)
            out[offset] = (kind, meaning, example, words[:MAX_WORDS])
    return out


def build(dictdir, out_path):
    synsets = {}
    senses = {}  # word -> [(kind, offset)] in WordNet's order
    for name, kind in KINDS:
        data = parse_synsets(os.path.join(dictdir, f'data.{name}'), kind)
        synsets.update({(kind, offset): value for offset, value in data.items()})
        with open(os.path.join(dictdir, f'index.{name}'), encoding='utf-8') as file:
            for line in file:
                if line.startswith('  '):
                    continue
                fields = line.split()
                lemma, count, pointers = fields[0], int(fields[2]), int(fields[3])
                offsets = fields[6 + pointers:6 + pointers + count]
                senses.setdefault(words_of(lemma), []).extend((kind, offset) for offset in offsets)
    exceptions = set()
    for name, kind in KINDS:
        with open(os.path.join(dictdir, f'{name}.exc'), encoding='utf-8') as file:
            for line in file:
                fields = line.split()
                if len(fields) >= 2:
                    exceptions.add((words_of(fields[0]), kind, words_of(fields[1])))

    blob = bytearray()
    sense_at = {}
    for key in sorted(synsets):
        kind, meaning, example, names = synsets[key]
        sense_at[key] = len(blob)
        text, sample = clip(meaning, MAX_TEXT), clip(example, MAX_EXAMPLE)
        blob += struct.pack('<BH', kind, len(text)) + text + struct.pack('<H', len(sample)) + sample + bytes([len(names)])
        for word in names:
            data = word.encode('utf-8')[:255]
            blob += bytes([len(data)]) + data
    words = sorted((w.encode('utf-8'), v) for w, v in senses.items() if 0 < len(w.encode('utf-8')) < 256)
    exc = sorted((w.encode('utf-8'), k, b.encode('utf-8')) for w, k, b in exceptions
                 if 0 < len(w.encode('utf-8')) < 256 and 0 < len(b.encode('utf-8')) < 256)

    header_size = 8 + 16
    table_size = 4 * len(words)
    exc_table = 4 * len(exc)
    words_at = header_size
    exc_at = words_at + table_size
    records_at = exc_at + exc_table
    records = bytearray()
    word_offsets, exc_offsets = [], []
    pending = []
    for word, found in words:
        word_offsets.append(records_at + len(records))
        found = found[:MAX_SENSES]
        records += bytes([len(word)]) + word + bytes([len(found)])
        pending.append((len(records), found))
        records += b'\0\0\0\0' * len(found)
    for word, kind, base in exc:
        exc_offsets.append(records_at + len(records))
        records += bytes([len(word)]) + word + bytes([kind, len(base)]) + base
    blob_at = records_at + len(records)
    # The senses' offsets, now that the blob's place is known
    cursor = 0
    for (end, found), word_off in zip(pending, word_offsets):
        start = word_off - records_at + 1 + records[word_off - records_at] + 1
        for i, key in enumerate(found):
            struct.pack_into('<I', records, start + 4 * i, blob_at + sense_at[key])
    with open(out_path + '.new', 'wb') as file:
        file.write(b'AMDICT01' + struct.pack('<4I', len(words), len(exc), words_at, exc_at))
        file.write(struct.pack(f'<{len(words)}I', *word_offsets))
        file.write(struct.pack(f'<{len(exc)}I', *exc_offsets))
        file.write(records)
        file.write(blob)
    os.replace(out_path + '.new', out_path)
    return len(words), len(exc), len(synsets)


if __name__ == '__main__':
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    words, exc, synsets = build(sys.argv[1], sys.argv[2])
    print(f'{words} words, {synsets} senses, {exc} exceptions, {os.path.getsize(sys.argv[2])} bytes')
