"""export_particle_lamps.py [--disc FOLDER] [--iso FILE] --out FOLDER
Lamps on smoke, dust and leaves (Particles_SetLight 00201a70 and Lights_ForObject 001e55b0 of the original; docs/light.md and vu1-particles.md of radiata-decomp):
  OUT/particle_lamps.json   colours: room -> node of a lamp -> red, green, blue (1 = 128 in the picture); its place and strength stand in lamps.json
                            bits: room or f_FIGURE -> node of a source -> which lamps count for it (+5c of the piece); a source is left out if it is never lit, or takes no share of the lamps (+58)"""
import argparse, glob, json, os
from concurrent.futures import ProcessPoolExecutor
import disc
import export_particles as P
import roomfile as R
import told
from export_person import FIRST, LAST
from rooms import file_of


def bits(b):
    """node -> bits of the lamps, for the sources of one file that lamps can reach"""
    o = next((o for o, t, _ in R.chunks(b) if t == 'FSS'), None)
    out = {}
    for i, n in enumerate(R.nodes(b, o)) if o is not None else ():
        if n['kind'] == 10 and b[n['mesh']:n['mesh'] + 4] == b'LCTP':
            d = n['mesh'] + 16
            lit = R.S('<%s' % P.FIELDS['lit'][1], b, d + P.FIELDS['lit'][0])[0]
            if lit and R.S('<f', b, d + 0x58)[0] and R.S('<I', b, d + 0x5c)[0]:
                out[i] = R.S('<I', b, d + 0x5c)[0]
    return out


def room(job):
    """job = (number, folder of the disc) -> (number in hex, bits of its sources, colours of its lamps)"""
    number, folder = job
    here = glob.glob('%s/kods/%04d_*/0002_*.bin' % (folder, file_of(number)))
    if not here:
        return '%x' % number, {}, {}
    b = open(here[0], 'rb').read()
    ns = next((R.nodes(b, o) for o, t, _ in R.chunks(b) if t == 'FSS'), [])
    lamps = {i: [round(x, 4) for x in R.S('<3f', b, n['mesh'] + 24)] for i, n in enumerate(ns) if n['kind'] == 2 and b[n['mesh']:n['mesh'] + 4] == b'TGIL'}
    return '%x' % number, bits(b), lamps


def figure(job):
    """job = (file, its place in the image, the image) -> [(f_NUMBER or f_NUMBER_OUTFIT, bits of its sources)]"""
    number, place, iso = job
    try:
        return [('f_%d_%d' % (number, k) if k else 'f_%d' % number, bits(b)) for k, b in enumerate(disc.outfits(iso, place))]
    except Exception:                                         # what is no figure
        return []


if __name__ == '__main__':
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--iso', default=os.environ.get('RADIATA_ISO', ''))
    a.add_argument('--out', required=True)
    a = a.parse_args()
    places, colours, all_ = disc.sectors(a.disc), {}, {}
    with ProcessPoolExecutor(told.WORKERS) as pool:
        for k, who, lamps in told.spread(pool, room, [(n, a.disc) for n in range(1, 0x400)], chunksize=16):
            if who:
                all_[k] = who
            if lamps:
                colours[k] = lamps
        for l in told.spread(pool, figure, [(n, places[n], a.iso) for n in range(FIRST, LAST + 1) if n in places], chunksize=16):
            all_.update({k: who for k, who in l if who})
    with open(a.out + '/particle_lamps.json', 'w', encoding='utf8', newline='\n') as f:
        json.dump(dict(colours=colours, bits=all_), f, separators=(',', ':'))
    print('%d rooms with lamps, %d files with %d sources they can reach' % (len(colours), len(all_), sum(map(len, all_.values()))))
    told.tell()
