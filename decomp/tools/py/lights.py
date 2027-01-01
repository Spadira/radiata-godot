"""lights.py FILE...          the light pieces ("LIGT", written TGIL) of files of the disc, in words
lights.py -check FOLDER... reads every one below the folders and counts what does not fit
What the numbers do: docs/light.md. Read from Scene_Build (23a480, node kind 2) and Lights_ForObject (1e55b0)."""
import concurrent.futures, math, os, struct, sys

KINDS = ['sun', 'lamp', 'spot']
FADES = ['does not fade', 'fades', 'fades with the square']


def pieces(b):
    p = b.find(b'TGIL')
    while p >= 0:
        if len(b) - p >= 0x60 and struct.unpack_from('<I', b, p + 4)[0] == 0x50:
            yield p, b[p + 16:p + 0x60]
        p = b.find(b'TGIL', p + 4)


def read(d):
    f = lambda o, n=1: struct.unpack_from('<%df' % n, d, o) if n > 1 else struct.unpack_from('<f', d, o)[0]
    return dict(kind=d[0], from_place=d[1], fade_counts=d[2], first=d[3], looks_at=struct.unpack_from('<i', d, 4)[0], colour=f(8, 3), strength=f(0x14), full=f(0x18), edge=f(0x1c), half=f(0x20), cos_edge=f(0x24),
                slope=f(0x28), least=f(0x2c), reach=f(0x30), who=struct.unpack_from('<I', d, 0x34)[0], fade=d[0x38], shadow=d[0x39], ends=d[0x3a], corner=d[0x3b], shadow_strength=f(0x3c), not_figures=d[0x40], highlight=d[0x41], only_below=d[0x42])


def wrong(r):
    w = [k for k, m in (('kind', 2), ('fade', 2), ('from_place', 1), ('fade_counts', 1), ('first', 1), ('shadow', 1), ('ends', 1), ('corner', 1)) if r[k] > m]
    if r['kind'] == 2:                                                          # the file also holds what the game works out from the angles
        full, edge = (math.cos(math.radians(r[k] / 2)) ** 2 for k in ('full', 'edge'))
        w += ['cone'] * (abs(edge - r['cos_edge']) > .001 or full > edge and abs((full - edge) * r['slope'] - 1) > .01)
    return w


def words(r):
    o = '%s, colour %s, strength %g' % (KINDS[r['kind']], ' '.join('%.2f' % x for x in r['colour']), round(r['strength'], 4))
    if r['kind'] == 2:
        o += ', cone %g to %g degrees' % (round(r['full'], 1), round(r['edge'], 1))
    if r['kind']:
        o += ', %s%s' % (FADES[r['fade']], ' (half at %g)' % r['half'] if r['fade'] else '') + (', reaches %g' % r['reach'] if r['ends'] else '')
    if r['shadow']:
        o += ', shadow of %.0f%%' % (100 * min(1, r['strength'] * r['shadow_strength'])) + (' for all below it' if r['only_below'] else '')
    return o + ', for %x' % r['who'] + (', looks at node %d' % r['looks_at'] if r['looks_at'] else '') + (', always first' if r['first'] else '')


if __name__ == '__main__':
    a = sys.argv[1:]
    if not a:
        raise SystemExit(__doc__)
    if a[0] == '-check':
        names = [os.path.join(folder, f) for top in a[1:] for folder, _, files in os.walk(top) for f in files]
        with concurrent.futures.ThreadPoolExecutor(8) as pool:                  # nearly all of the time is waiting for the disk
            found = [(name, p, wrong(read(d))) for name, l in zip(names, pool.map(lambda n: list(pieces(open(n, 'rb').read())), names)) for p, d in l]
        bad = [x for x in found if x[2]]
        for name, p, w in bad:
            print('  %s %x: %s' % (name, p, ', '.join(w)))
        print('%d files, %d lights, %d with something that does not fit' % (len(names), len(found), len(bad)))
    else:
        for name in a:
            for p, d in pieces(open(name, 'rb').read()):
                print('%x  %s' % (p, words(read(d))))
