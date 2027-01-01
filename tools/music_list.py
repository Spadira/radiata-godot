"""music_list.py -- writes data/music.txt: every piece of the game's music, how long it is, where it repeats, and in which rooms the story scripts start it.
For making own music (docs/modding.md, "Music"). Needs the disc image (RADIATA_ISO) and the unpacked disc (RADIATA_DISC). The names of the rooms
come from the PC version of the original (radiata-recomp) if it lies beside this folder; without it they are numbers."""
import collections, glob, os, re, sys
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(HERE, 'game_files'))
ENGINE = os.path.join(HERE, '..', '..', 'radiata-recomp', 'engine')
import disc, music, sounds, storyscript
DISC, ISO = (os.environ.get(x) or sys.exit(x + ' is not set: start MUSIC.cmd, which reads local.cmd') for x in ('RADIATA_DISC', 'RADIATA_ISO'))

# names of the rooms from the engine's sources, empty without them
def names():
    try: s = open(os.path.join(ENGINE, 'ps2xRuntime', 'src', 'lib', 'player_places.inc'), encoding='utf8').read()
    except OSError: return []
    return re.findall(r'"((?:[^"\\]|\\.)*)"', s.split('kRoomNames[] = {', 1)[1].split('};', 1)[0])

def starts(folder):
    """numbers of the pieces that the scripts of an unpacked room start"""
    r = collections.Counter()
    for f in (os.path.join(d, f) for d, _, fs in os.walk(folder) for f in fs):
        with open(f, 'rb') as h: b = h.read(4); b = b + h.read() if b[:3] == b'EVD' or b.lower() == b'kods' else b''
        for at in storyscript.scripts(b) if b else ():
            for _, x, _, _ in storyscript.Script(b, at).lines:
                m = re.match(r'music(?:\S*) (\w+)', x)
                if m: v = int(m[1][:-1], 16) if m[1][-1] == 'h' else int(m[1]) if m[1].isdigit() else 0; r[v & 0xffff] += 1
    return r

# writes the list
def main():
    N = names(); where = collections.defaultdict(list); D = disc.Disc(ISO); folder = {int(f.rpartition('_lba')[2]): f for f in glob.glob(DISC + '/kods/*_lba*')}      # by the sector where the file begins
    for room in range(1000):
        f = folder.get(D.at[206 + room])
        for k in starts(f) if f and os.path.isdir(f) else (): where[k].append(room)
    out = ['The music of the game. Number = the name of your file: mods/<mod>/music/<number>.ogg. Times in minutes:seconds.', '']; t = lambda s: '%d:%05.2f' % (s // 60, s % 60)
    for k in range(1, 135):
        m = sounds.Music(D.read(D.at[k + music.FIRST_FILE], 0x200))
        if not m.fits(): continue
        loop = m.loop(); seen = []
        for r in where[k]:
            n = (N[r] if r < len(N) else '') or 'room %x' % r
            if n not in seen: seen.append(n)
        out.append('%3d  %8s  %-22s %s' % (k, t(m.samples() / sounds.RATE), 'again from ' + t(loop / sounds.RATE) if loop is not None else 'once', ', '.join(seen[:8]) + (' and %d more' % (len(seen) - 8) if len(seen) > 8 else '') or '(no room script: fights and scenes)'))
    os.makedirs(os.path.join(HERE, '..', 'data'), exist_ok=True); p = os.path.normpath(os.path.join(HERE, '..', 'data', 'music.txt')); open(p, 'w', encoding='utf8').write('\n'.join(out) + '\n'); print(len(out) - 2, 'pieces ->', p)
if __name__ == '__main__': main()
