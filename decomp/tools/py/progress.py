"""Compile every source under src/ and report how much of the game is matched.

    python tools/py/progress.py [--write]     --write refreshes PROGRESS.md

Counts only EXACT functions (see match.py). Sony's libraries and the MSL runtime in the ELF are left out of the
totals (rs.ELF_GAME): they are not going to be decompiled.
"""
import glob, os, sys
from concurrent.futures import ThreadPoolExecutor

sys.path.insert(0, os.path.dirname(__file__))
import rs, match

def main():
    funcs = [f for f in rs.functions() if rs.is_game(f['addr'])]
    size = {f['addr']: f for f in funcs}
    done, problems = {}, []
    srcs = sorted(glob.glob(os.path.join(rs.ROOT, 'src', '**', '*.c*'), recursive=True))
    def build(src):
        rel = os.path.relpath(src, rs.ROOT).replace('\\', '/')
        obj, _ = match.compile_source(src, obj=os.path.join(rs.ROOT, 'build', rel.replace('/', '_') + '.o'))
        return rel, obj

    with ThreadPoolExecutor(4) as pool:
        built = list(pool.map(build, srcs))
    for rel, obj in built:
        if obj is None:
            problems.append('%s does not compile' % rel)
            continue
        for name, addr, status, _, _ in match.check(obj):
            if status == 'EXACT' and addr in size:
                if addr in done:
                    problems.append('f_%08x is defined in both %s and %s' % (addr, done[addr], rel))
                done[addr] = rel
            elif status != 'EXACT':
                problems.append('%s: f_%08x is %s' % (rel, addr, status))
    lines = ['| region | functions | matched | % | bytes | matched | % |', '|---|---|---|---|---|---|---|']
    tot = [0, 0, 0, 0]
    for region in [r[0] for r in rs.REGIONS]:
        fs = [f for f in funcs if f['region'] == region]
        m = [f for f in fs if f['addr'] in done]
        row = [len(fs), len(m), sum(f['size'] for f in fs), sum(f['size'] for f in m)]
        tot = [a + b for a, b in zip(tot, row)]
        lines.append('| %s | %d | %d | %.1f | %d | %d | %.1f |' % (
            region, row[0], row[1], 100 * row[1] / max(row[0], 1), row[2], row[3], 100 * row[3] / max(row[2], 1)))
    lines.append('| **all** | %d | %d | %.1f | %d | %d | %.1f |' % (
        tot[0], tot[1], 100 * tot[1] / tot[0], tot[2], tot[3], 100 * tot[3] / tot[2]))
    text = '\n'.join(lines)
    with open(os.path.join(rs.ROOT, 'build', '_open.txt'), 'w') as o:
        o.writelines('%08x %d %s\n' % (f['addr'], f['size'] // 4, f['region']) for f in funcs if f['addr'] not in done)
    print(text)
    for p in problems:
        print('!', p)
    if '--write' in sys.argv:
        with open(os.path.join(rs.ROOT, 'PROGRESS.md'), 'w') as o:
            o.write('# Progress\n\nWritten by `python tools/py/progress.py --write`. Exact matches only.\n\n' + text + '\n')
            if problems:
                o.write('\nNot exact:\n\n' + '\n'.join('- ' + p for p in problems) + '\n')
    sys.exit(1 if problems else 0)

if __name__ == '__main__':
    main()
