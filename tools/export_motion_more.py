"""export_motion_more.py -- what moves in rooms beside their motion.json: things with Japanese names, and how many particles a source gives a second (track "rate").
motion_more.json    {room: [nodes as in motion.json of export_walk.py]}: those that a motion.json made by an older export_walk.py lacks or has differently; without tracks where it gave a node those of another one of the same name
Changes no file that is there. With every motion.json made anew it comes out empty. Needs RADIATA_DISC, as the other export tools; RADIATA_OUT = another folder to write into."""
import glob, json, os
from concurrent.futures import ProcessPoolExecutor
import export_walk as W
import told

DATA = W.HERE + '/data'
DISC = os.environ.get('RADIATA_DISC', '')


def room(called):
    """called = number in hex -> (the same, nodes its motion.json lacks or has differently)"""
    folder = next(iter(glob.glob('%s/kods/%04d_*' % (DISC, W.file_of(int(called, 16))))), '')
    graphics, moves = (next(iter(glob.glob(folder + x)), None) for x in ('/0002_*.bin', '/0003_*FAS_.bin'))
    there = '%s/rooms/%s/motion.json' % (DATA, called)
    if not folder or not graphics or not moves:
        return called, []
    b = open(graphics, 'rb').read()
    ns = next((W.R.nodes(b, o) for o, t, _ in W.R.chunks(b) if t == 'FSS'), [])
    for n in ns:
        n['name'] = W.name(n['name'].encode('latin1'))
    plan = W.moving(open(moves, 'rb').read(), ns)
    old = {n[0]: n for n in json.load(open(there, encoding='utf8'))['nodes']} if os.path.exists(there) else {}
    if not plan:
        return called, []
    new = {n[0]: n for n in json.loads(json.dumps(plan))['nodes']}
    return called, [n for k, n in new.items() if old.get(k) != n] + [[*n[:6], 1, []] for k, n in old.items() if k not in new]


if __name__ == '__main__':
    import told
    told.no_options()
    with ProcessPoolExecutor(told.WORKERS) as pool:
        out = {r: n for r, n in pool.map(room, sorted(os.listdir(DATA + '/rooms')), chunksize=8) if n}
    json.dump(out, open(os.environ.get('RADIATA_OUT', DATA) + '/motion_more.json', 'w', newline='\n'), separators=(',', ':'))
    print('%d rooms, %d nodes' % (len(out), sum(map(len, out.values()))))
