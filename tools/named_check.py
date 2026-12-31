"""named_check.py [--disc FOLDER --iso IMAGE [--add]] -- is everything there that something names?
Goes through all scripts, doors and tables of data/ and lists the rooms, figures, movements, noises, voices, music, films and pictures that are named and missing, and rooms that are not on the disc.
A missing room is not seen in the game: a door does not open, a fight counts as won. Ends with "N WRONG".
--disc, --iso   also compares scripts, texts, lamps, particles and camera-facing parts of every room with the disc (FOLDER as unpack_disc.py makes it)
--add           writes scripts and texts of rooms that lack them, as new files; nothing that is there is touched"""
import argparse
import collections
import glob
import json
import os
import sys

import export_people as P
from rooms import FILES

DATA = P.HERE + '/data/'
BARE = (4136, 4179)                                         # nothing to see in them, and no particles either
found = collections.defaultdict(lambda: collections.defaultdict(set))      # sort of thing -> its name -> who names it
KNOWN = {                                                   # listed, not counted: so it is on the disc
    'rooms without scenery on the disc': 'homes of people: the door has a script of its own (knocking, talking) and nobody goes in',
    'leftovers, no such room on the disc': 'exported before the numbers of rooms were right',
    'figures without a body': 'they only carry particles or a lamp',
    'noises the set does not have': 'the set on the disc has holes there',
    'voices and sets the disc does not have': 'their lists on the disc end before or leave them out, and the game is silent there',
    'pictures of a scene of the makers': 'scene 811, which nothing in the game begins',
}


# a file of the data
def load(name):
    with open(DATA + name, encoding='utf8') as f:
        return json.load(f)


def commands(words):
    """every command of a script: (number, bits, its words)"""
    i, end = 3, words[2] if 3 < words[2] < len(words) else len(words)      # a table of labels may lie behind the commands
    while i < end:
        op = words[i] & 255
        n = words[i] >> 8 & 255 if op < 0xf0 else 0
        yield op, words[i] >> 16 & 255, words[i + 1:i + 1 + n]
        i += 1 + n


def scripts(o, name=''):
    """every list of words in a file of scripts, with the way to it"""
    if isinstance(o, dict):
        for k, x in o.items():
            if k != 'text':
                yield from scripts(x, name + ':' + k)
    elif isinstance(o, list) and len(o) > 3 and all(isinstance(x, int) for x in o):
        yield name, o


# (where it is from, its words) for every script of the data
def all_scripts():
    for f in sorted(glob.glob(DATA + 'scripts/*/*.json')):
        folder = os.path.basename(os.path.dirname(f))
        if folder in ('rooms', 'scenes', 'people', 'wild'):
            yield from scripts(load('scripts/%s/%s' % (folder, os.path.basename(f))), folder + ' ' + os.path.basename(f)[:-5])
    for name in ('plans', 'nights'):
        yield from scripts(load('scripts/%s.json' % name), name)


def file_of(who):
    """as PortPeople.file_of"""
    n = who & 0xffff
    return n + (1082 if n < 1000 else 386 if n < 2000 else -438 if n < 3000 else -1190 if n < 4000 else -2004)


# room -> who names it
def rooms_named():
    named = collections.defaultdict(set)
    for who, w in all_scripts():
        for op, bits, a in commands(w):
            n = 0
            if op == 0x40 and not bits & 128 and a:
                n, how = a[0] & 0xffff, 'goes there'
            elif op == 0x1c and bits & 1 and a:
                n, how = a[0] & 0x3ff, 'comes back there'
            elif op == 0x16 and a and a[0] & 0xffff not in (0, 0xffff, 1000):
                n, how = a[0] & 0xffff, 'fight'
            elif op == 0x4c and a and a[0] & 8:
                n, how = a[1 + (a[0] & 2) + (a[0] >> 2 & 1)] & 0xffff, 'room of the fights'
            elif op == 0xc1 and bits & 2 and not bits & 4 and len(a) > (bits & 1):
                n, how = a[bits & 1] & 0xffff, 'somebody is there'
            if 0 < n < 1000:
                named['%x' % n].add('%s (%s)' % (who, how))
    for r in os.listdir(DATA + 'rooms'):
        if os.path.exists(DATA + 'rooms/%s/walk.json' % r):
            for d in load('rooms/%s/walk.json' % r)['doors']:
                for x in d:
                    if isinstance(x, str) and x:
                        named[x].add('door of ' + r)
    for name in ('scripts/areas.json', 'lamps.json', 'motion_more.json'):
        for r in load(name):
            named[r].add(name)
    for r in load('facing.json')['rooms']:
        named[r].add('facing.json')
    for folder in ('scripts/rooms', 'scripts/room_texts', 'particles'):
        for f in os.listdir(DATA + folder):
            if not f.startswith('f_'):
                named[f[:-5]].add(folder)
    return named


# films, music, flat pictures, sets of noises and single voices of one command, into `found`
def things_of_scenes(who, op, bits, a, sets):
    there = lambda *way: os.path.exists(DATA + '/'.join(way))
    n = a[0] & 0xffff if a else 0
    if op == 0x7c and n and not there('films', '%d.ogv' % n):
        found['films']['%d' % n].add(who)
    if op == 0x70 and n and len(a) > 1 and not there('sound/music', '%d.ogg' % n):
        found['music']['%d' % n].add(who)
    if op == 0x60 and n and not there('flat', 'scene_%d_%d.png' % (a[0] >> 16 & 255, n)):
        found['pictures of a scene of the makers' if who.startswith('scenes 811:') else 'flat pictures']['%d %d' % (a[0] >> 16 & 255, n)].add(who)
    if op == 0x74 and bits & 31 != 31 and a and a[0]:
        name = '%s%d' % ({7: 'b', 9: 'c'}.get(bits & 31, 'a'), a[0])
        if name not in sets:
            found['voices and sets the disc does not have'][name].add(who)
    if op == 0x75 and len(a) > 2 and a[0] >> 16 & 31 in (29, 30):
        name = 'voices' if a[0] >> 16 & 31 == 29 else 'voices2'
        key = a[1]                                           # the key itself, or the number of a shout of somebody
        if bits >> 6 == 1:
            whose = a[3] & 0xffff if bits & 1 and len(a) > 3 else 0
            key = key * 10000 + whose if 0 < whose < 0x2600 else 0
        if key and not there('sound', name, '%d.ogg' % key):
            found['voices and sets the disc does not have']['%s %d' % (name, key)].add(who)


# figures, movements, noises and pictures that something names and that are not there, into `found`
def figures_and_sounds():
    figures, noises = load('scripts/figures.json'), load('sound/noises.json')
    moves = set(x[:-5] for x in os.listdir(DATA + 'moves')) | set(x[:-5] for x in os.listdir(DATA + 'battle/moves'))
    for who, w in all_scripts():
        for op, bits, a in commands(w):
            if op in (0x20, 0x17) and bits & 1 and len(a) > 1 and (op == 0x17 or bits >> 6 < 2):
                n = a[0] & 0xffff
                if n and n < 0x2600 and str(n) not in figures:      # above: roles, not persons
                    bare = os.path.exists(DATA + 'particles/f_%d.json' % file_of(n)) or n in BARE
                    found['figures without a body' if bare else 'figures']['%d' % n].add(who)
                if op == 0x20 and 0 < n < 0x2600:
                    k = 2 + (a[1] & 1) + (a[1] >> 1 & 1)
                    for place in range(8):
                        if a[1] >> 2 + place & 1 and k < len(a):
                            name = '%d_%d_%d' % (file_of(n), a[k] >> 10 & 63, a[k] & 0x3ff)
                            k += 1
                            if name not in moves and str(n) in figures:
                                found['movements'][name].add(who)
            if op == 0x75 and len(a) > 2 and a[0] >> 16 & 31 in (0, 8):
                room = who.split(' ')[1].split(':')[0] if who.startswith('rooms') else ''
                name = '0' if a[0] >> 16 & 31 == 0 else 'r' + room
                if name != 'r' and str(a[1]) not in noises['sets'].get(name, {}):
                    found['noises the set does not have']['%s %d' % (name, a[1])].add(who)
            things_of_scenes(who, op, bits, a, noises['sets'])
    for name, files in noises['sets'].items():
        for n, f in files.items():
            if f and not os.path.exists(DATA + 'sound/noises/%s.ogg' % f):
                found['noises']['%s %s: file' % (name, n)].add('noises.json')
    for who, all_ in figures.items():
        for f in all_.values():
            if not os.path.exists(DATA + 'persons/%s/person.gltf' % f):
                found['bodies']['%s of %s' % (f, who)].add('figures.json')
    have = set(os.listdir(DATA + 'textures'))
    for f in glob.glob(DATA + 'rooms/*/room.gltf') + glob.glob(DATA + 'persons/*/*.gltf'):
        with open(f, encoding='utf8') as g:
            for i in json.load(g).get('images', []):
                if os.path.basename(i['uri']) not in have:
                    found['pictures'][os.path.basename(i['uri'])].add(os.path.basename(os.path.dirname(f)))


# the tables of each room made anew from the disc and compared; add: scripts and texts that are missing are written
def with_the_disc(disc, iso, add):
    import export_facing
    import export_lamps
    import export_particles
    import unpack_disc
    P.disc.sectors = lambda *_: unpack_disc.places(iso)      # from the image itself: the folder may hold only rooms
    d = P.Image(iso, disc)
    of = P.letters(d.read(P.LETTERS, 0, d.at[P.LETTERS][1] * P.SECTOR))
    facing, lamps = load('facing.json')['rooms'], load('lamps.json')
    plain = lambda x: json.loads(json.dumps(x)) if x else None
    count = 0
    for number, n in FILES.items():
        if n not in d.at or not number:
            continue
        name, new = '%x' % number, {}
        new['facing.json'] = plain(export_facing.room((number, disc))[1]), facing.get(name)
        new['lamps.json'] = plain(export_lamps.lamps((number, disc, ''))[1]), lamps.get(name)
        whole = P.opened(d.read(n, 0, d.at[n][1] * P.SECTOR))
        for folder, piece, read in (('rooms', 2, P.scripts), ('room_texts', 6, lambda b: P.text(b, of))):
            path = 'scripts/%s/%s.json' % (folder, name)
            try:
                x = read(P.opened(P.piece(whole, piece)))
            except Exception:                                # a room that is only a stub
                x = None
            here = load(path) if os.path.exists(DATA + path) else None
            if add and x and here is None:
                with open(DATA + path, 'x', encoding='utf8') as f:
                    json.dump(x, f, ensure_ascii=False, separators=(',', ':'))
                print('written:', path)
                here = plain(x)
            new[path] = plain(x), here
        for what, (disc_has, here) in new.items():
            count += 1
            if disc_has != (here or None):
                found['other than on the disc'][what].add(name)
    print(count, 'tables of rooms compared with the disc')


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf8')
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument('--disc', default='')
    a.add_argument('--iso', default='')
    a.add_argument('--add', action='store_true')
    a = a.parse_args()
    if a.disc and a.iso:
        with_the_disc(a.disc, a.iso, a.add)
    here = {r for r in os.listdir(DATA + 'rooms') if os.path.exists(DATA + 'rooms/%s/walk.json' % r)}
    named = rooms_named()
    print(len(here), 'rooms there,', len(named), 'named')
    empty = {'%x' % r for r in FILES} - here                 # on the disc, but without scenery or floor
    for r, who in named.items():
        if r not in here:
            sort = 'rooms without scenery on the disc' if r in empty else 'rooms that are not there'
            found[sort][r] = who
    for r in os.listdir(DATA + 'rooms'):
        if int(r, 16) not in FILES:
            found['leftovers, no such room on the disc'][r] = named.get(r, {'nobody'})
    figures_and_sounds()
    for sort, all_ in found.items():
        print('\n%s: %d%s' % (sort, len(all_), ' (%s)' % KNOWN[sort] if sort in KNOWN else ''))
        for name, who in sorted(all_.items(), key=lambda x: (-len(x[1]), x[0]))[:40]:
            print('  %-16s %d times: %s' % (name, len(who), ', '.join(sorted(who)[:4])))
    print('\n%d WRONG' % sum(len(x) for sort, x in found.items() if sort not in KNOWN))
