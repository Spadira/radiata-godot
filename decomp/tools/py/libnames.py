"""Finds library functions in the game by comparing them with the libraries themselves.

    python tools/py/libnames.py LIBRARY.a [LIBRARY.a ...]        every function that lies in the game exactly once
    python tools/py/libnames.py --check LIBRARY.a ...            only where docs/functions.txt has another name or none

A static library (.a) is a bundle of object files with names. The linker copies a function as it is and only fills in the
addresses, so a function of the library lies in the game word for word, apart from the words the relocations name. That
gives the maker's own names, without guessing, for every library whose version is the right one.

Two dangers: a short function with several relocations matches by chance (set MIN higher or look at the place), and two
library functions with the same code can't be told apart (both names are printed). A kernel call counts from two words
on, because its number is one of them. The libraries belong to Sony and are not part of this project.
"""
import os
import re
import struct
import sys

import rs

MIN = 6             # fixed words a function needs, unless it is a kernel call
SYSCALL = 0x0000000c


def functions(path):
    """(name, [(word, is a relocation there)]) for every global function of a library"""
    d = open(path, 'rb').read()
    if d[:8] != b'!<arch>\n':
        raise SystemExit('%s: not a static library' % path)
    p = 8
    while p + 60 <= len(d):
        size = int(d[p + 48:p + 58])
        b = d[p + 60:p + 60 + size]
        p += 60 + size + (size & 1)
        if b[:4] != b'\x7fELF':
            continue                # list of symbols, list of long file names
        at, = struct.unpack_from('<I', b, 32)
        step, count, _ = struct.unpack_from('<HHH', b, 46)
        sec = [struct.unpack_from('<10I', b, at + i * step) for i in range(count)]
        reloc = {}
        for s in sec:
            if s[1] in (4, 9):      # with and without addend; the section they belong to stands at [7]
                for o in range(s[4], s[4] + s[5], 12 if s[1] == 4 else 8):
                    reloc.setdefault(s[7], set()).add(struct.unpack_from('<I', b, o)[0] & ~3)
        for s in sec:
            if s[1] != 2:
                continue
            text = sec[s[6]][4]
            found = set()
            for o in range(s[4], s[4] + s[5], 16):
                name, value, _, info, _, where = struct.unpack_from('<IIIBBH', b, o)
                if name and info >> 4 and 0 < where < count and sec[where][2] & 4:      # global, in a code section
                    found.add((where, value, b[text + name:b.index(b'\0', text + name)].decode('latin-1')))
            found = sorted(found)
            for where, value, name in found:
                # sizes are often missing: a function goes on to the next name or to the end of the section
                end = min([v for w, v, _ in found if w == where and v > value] or [sec[where][5]])
                words = [(struct.unpack_from('<I', b, sec[where][4] + o)[0], o in reloc.get(where, ()))
                         for o in range(value, end & ~3, 4)]
                while words and words[-1][0] == 0:
                    words.pop()     # filling up to the next address
                yield name, words


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    if not args:
        raise SystemExit(__doc__)
    # the ELF, the overlays and the images that take turns at the same addresses (those get the digit of their image)
    parts = [(base, 0, data) for base, data, _ in rs.images()]
    parts += [(base, which << 28, rs.swap_image(which, base)) for which, base in rs.SWAP if which]
    code = []
    for base, digit, data in parts:
        words = struct.unpack('<%dI' % (len(data) // 4), data[:len(data) & ~3])
        places = {}
        for i, w in enumerate(words):
            places.setdefault(w, []).append(i)
        code.append((base + digit, words, places))

    found = {}
    for path in args:
        lib = os.path.splitext(os.path.basename(path))[0]
        for name, words in functions(path):
            fixed = [i for i, (w, r) in enumerate(words) if not r]
            if len(fixed) < MIN and SYSCALL not in [w for w, _ in words]:
                continue
            hits = []
            for base, code_words, places in code:
                rare = min(fixed, key=lambda i: len(places.get(words[i][0], ())))
                hits += [base + 4 * (p - rare) for p in places.get(words[rare][0], ())
                         if p >= rare and p - rare + len(words) <= len(code_words)
                         and all(r or code_words[p - rare + i] == w for i, (w, r) in enumerate(words))]
            if len(hits) == 1:
                found.setdefault(hits[0], []).append((name, lib, len(words)))

    ours = {}
    for line in open(os.path.join(rs.ROOT, 'docs', 'functions.txt'), encoding='utf-8'):
        q = line.split(' | ')
        if len(q) > 3 and re.match('[0-9a-f]{8}$', q[0]):
            ours[int(q[0], 16)] = q[1]
    for a in sorted(found):
        have = ours.get(a, '-')
        if '--check' in sys.argv and have in [n for n, _, _ in found[a]]:
            continue
        print('%08x %-32s %s' % (a, have, ', '.join('%s (%s, %d words)' % x for x in found[a])))
    print('%d functions of these libraries lie in the game' % len(found))


if __name__ == '__main__':
    main()
