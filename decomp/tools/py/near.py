#!/usr/bin/env python3
"""Where the drafts that miss go wrong: the nearest reading of a sample of unmatched functions.

For each sampled function every reading the generator has is compiled, and the one
closest to retail is kept. The misses of retail's own length are then sorted into
families by which instructions differ (registers kept, numbers masked), biggest family
first: a family is a spelling the generator does not know yet, and one fix takes all
of it.

    python tools/py/near.py [N]                 sample N unmatched functions (default 300)
        --show K        print the K closest misses in full (default 30)
        --max-bytes B   only functions up to B bytes (default 500)
        --seed S        another sample
        --gen MODULE    draft with tools/py/MODULE.py (a side copy of autogen being worked on)
        --family TEXT   print only the misses whose family line contains TEXT

Left column is what the draft compiles to, right column is retail.
"""
import collections, concurrent.futures, difflib, importlib, os, random, re, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rs, r59dis


def option(name, default):
    if name in sys.argv:
        return sys.argv[sys.argv.index(name) + 1]
    return default


GEN = option('--gen', 'autogen')
autogen = importlib.import_module(GEN)
sys.modules['autogen'] = autogen          # permute compiles with the same generator
import permute

permute.TMP = os.path.join(rs.ROOT, 'build', '_near')


def nearest(f):
    """('exact',) or (kind, words that differ, address, text, its code, retail's code)."""
    a = f['addr']
    try:
        d = autogen.draft(a, rs.read(a, f['size']))
    except Exception:
        return ('undrafted',)
    ref = rs.read(a, f['size'])
    texts = list(dict.fromkeys([d.text] + [x[0] for x in d.alts]))[:500]
    try:
        res = permute.batch(f, d, texts) or []
    finally:
        permute.cleanup(f)
    best = None
    for t, c in res:
        if not c:
            continue
        if c == ref:
            return ('exact',)
        if len(c) == len(ref):
            cand = (1, sum(c[i:i + 4] != ref[i:i + 4] for i in range(0, len(c), 4)), t, c)
        else:
            cand = (2, abs(len(c) - len(ref)), t, c)
        if best is None or cand[:2] < best[:2]:
            best = cand
    if best is None:
        return ('no reading compiles',)
    return ('same length' if best[0] == 1 else 'other length', best[1], a, best[2], best[3], ref)


def differing(code, ref, addr):
    return [(x[2] + ' ' + x[3], y[2] + ' ' + y[3]) for x, y in zip(r59dis.dis(code, addr), r59dis.dis(ref, addr))
            if (x[2], x[3]) != (y[2], y[3])]


def family(lines):
    """The first two differing lines with their numbers masked: what names the kind of miss."""
    mask = lambda s: re.sub(r'-?0x[0-9a-f]+|-?\b\d+\b', '#', s)
    return ' ; '.join('%s | %s' % (mask(a), mask(b)) for a, b in lines[:2])


def first_change(code, ref, addr):
    """For a miss of another length: the first run of instructions one side has and the other lacks."""
    mask = lambda s: re.sub(r'-?0x[0-9a-f]+|-?\b\d+\b', '#', s)
    ours = [mask(x[2] + ' ' + x[3]) for x in r59dis.dis(code, addr)]
    theirs = [mask(x[2] + ' ' + x[3]) for x in r59dis.dis(ref, addr)]
    # (the frame is a consequence of the rest: skip what only differs in size or register saves)
    body = lambda ls: [l for l in ls if not re.match(r'(addiu \$sp|s[dq] \$(ra|s\d|fp)|l[dq] \$(ra|s\d|fp)|swc1 \$f2\d, #\(\$sp|lwc1 \$f2\d, #\(\$sp)', l)]
    ours, theirs = body(ours), body(theirs)
    for op, a0, a1, b0, b1 in difflib.SequenceMatcher(None, ours, theirs, autojunk=False).get_opcodes():
        if op != 'equal':
            return '%s | %s' % (' ; '.join(ours[a0:a1][:2]) or '-', ' ; '.join(theirs[b0:b1][:2]) or '-')
    return 'frame only'


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    for flag in ('--show', '--max-bytes', '--seed', '--gen', '--family'):
        if flag in sys.argv:
            args.remove(sys.argv[sys.argv.index(flag) + 1])
    n = int(args[0]) if args else 300
    show, top = int(option('--show', 30)), int(option('--max-bytes', 500))
    only = option('--family', None)
    taken = permute.defined()
    fs = [f for f in rs.functions() if rs.is_game(f['addr']) and f['addr'] not in taken and f['size'] <= top]
    random.Random(int(option('--seed', 7))).shuffle(fs)
    with concurrent.futures.ThreadPoolExecutor(int(os.environ.get('AUTOGEN_JOBS', '10'))) as pool:
        rows = list(pool.map(nearest, fs[:n]))
    print(dict(collections.Counter(r[0] for r in rows)))
    same = sorted((r for r in rows if r[0] == 'same length'), key=lambda r: r[1])
    fams = collections.defaultdict(list)
    for _, k, a, t, c, ref in same:
        fams[family(differing(c, ref, a))].append(a)
    print('\nfamilies (draft | retail), biggest first:')
    for key, addrs in sorted(fams.items(), key=lambda kv: -len(kv[1])):
        if len(addrs) > 1:
            print('%3d  %s\n       %s' % (len(addrs), key, ' '.join('%08x' % a for a in addrs[:8])))
    other = collections.defaultdict(list)
    for r in rows:
        if r[0] == 'other length':
            other[first_change(r[4], r[5], r[2])].append(r[2])
    print('\nmisses of another length, by the first place they part (draft | retail):')
    for key, addrs in sorted(other.items(), key=lambda kv: -len(kv[1])):
        if len(addrs) > 1:
            print('%3d  %s\n       %s' % (len(addrs), key, ' '.join('%08x' % a for a in addrs[:8])))
    print()
    for _, k, a, t, c, ref in [r for r in same if only is None or only in family(differing(r[4], r[5], r[2]))][:show]:
        print('---- %08x: %d words differ' % (a, k))
        print(t[-520:])
        for x, y in differing(c, ref, a):
            print('   %-34s | %s' % (x, y))


if __name__ == '__main__':
    main()
