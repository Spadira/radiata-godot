"""pack_moves.py [DATA] -- the movements of data/moves once more in a form the port reads in a moment: data/moves_packed/NAME.moves (port/moves.gd).
Only what is newer than its packed file is done again. The port works without these files too, only slower: reading the text of one figure takes about 40 ms.

  'MOV1', number of names, movements, tracks, floats (32 bits each), length of the names in bytes
  the names of nodes as JSON, filled up to 8 bytes
  per movement a double: its length;  then 4 ints: number, first track, tracks, 0
  per track 9 ints: node, what (0 place 1 turn 2 size 3 face), form, before, after, first float, keys, numbers of a key without its time, number of the face
  floats: per track all times, then all keys one after the other"""
import glob, gzip, json, os, struct, sys
from array import array
from multiprocessing import Pool

import told

WHAT = ['place', 'turn', 'size', 'face']
FORMS = ['line', 'curve', 'short', 'double', 'uneven', 'arc']      # as PortTrack.FORMS


# packs one set; a word about it if it cannot be done
def pack(job):
    src, out = job
    raw = open(src, 'rb').read()
    names, moves, lengths, tracks, floats = {}, array('i'), array('d'), array('i'), array('f')
    seen = {}
    for number, m in json.loads(gzip.decompress(raw) if src.endswith('.gz') else raw).items():
        first = len(tracks) // 9
        for t in m['tracks']:
            keys = t[5]
            if t[1] not in WHAT:                         # nothing the port plays
                continue
            wide = len(keys[0]) - 1
            if t[2] not in FORMS or any(len(k) != wide + 1 for k in keys):
                return src + ': a form that is not known'
            values = array('f', [k[0] for k in keys] + [x for k in keys for x in k[1:]])
            at = seen.setdefault(values.tobytes(), len(floats))      # many parts stand alike in all movements
            if at == len(floats):
                floats.extend(values)
            tracks.extend([names.setdefault(t[0], len(names)), WHAT.index(t[1]), FORMS.index(t[2]), int(t[3]), int(t[4]), at, len(keys), wide, int(t[6]) if len(t) > 6 else 0])
        lengths.append(m['length'])
        moves.extend([int(number), first, len(tracks) // 9 - first, 0])
    text = json.dumps(list(names), ensure_ascii=False).encode()
    text += b' ' * (-len(text) % 8)
    head = b'MOV1' + struct.pack('<5i', len(names), len(lengths), len(tracks) // 9, len(floats), len(text))
    with open(out + '.new', 'wb') as f:
        f.write(head + text + lengths.tobytes() + moves.tobytes() + tracks.tobytes() + floats.tobytes())
    os.replace(out + '.new', out)
    return ''


# every set that is new or changed
def main():
    if any(x.startswith('-') for x in sys.argv[1:]):
        sys.exit('pack_moves.py takes only the folder data')
    data = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'data')
    to = os.path.join(data, 'moves_packed')
    os.makedirs(to, exist_ok=True)
    jobs = []
    for src in sorted(glob.glob(os.path.join(data, 'moves', '*.json*')), key=lambda s: not s.endswith('.gz')):      # the plain one wins, as in the port
        out = os.path.join(to, os.path.basename(src).split('.')[0] + '.moves')
        if src.endswith('.gz') and os.path.exists(src[:-3]):
            continue
        if not os.path.exists(out) or os.path.getmtime(out) < os.path.getmtime(src):
            jobs.append((src, out))
    with Pool(told.WORKERS) as pool:
        wrong = [w for w in pool.imap_unordered(pack, jobs, 8) if w]
    print('%d sets of movements packed, %d left as they are' % (len(jobs) - len(wrong), len(wrong)), *wrong[:5], sep='\n')


if __name__ == '__main__':
    main()
