"""music_list.py -- writes data/music.txt: every piece of the game's music, how long it is, where it repeats, and in which rooms the story scripts start it.
For making own music (docs/modding.md, "Music"). Needs the unpacked disc (RADIATA_DISC) and radiata-decomp beside this folder (RADIATA_DECOMP)."""
import collections, glob, os, re, sys
HERE = os.path.dirname(os.path.abspath(__file__)); DECOMP = os.environ.get('RADIATA_DECOMP') or os.path.join(HERE, '..', '..', 'radiata-decomp')
ENGINE = os.path.join(HERE, '..', '..', 'radiata-recomp', 'engine'); sys.path[:0] = [os.path.join(DECOMP, 'tools', 'py'), ENGINE]
import rooms, sounds, storyscript
DISC = os.environ.get('RADIATA_DISC') or sys.exit('RADIATA_DISC is not set: start MUSIC.cmd, which reads local.cmd')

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
    N = names(); where = collections.defaultdict(list); folder = {int(os.path.basename(f)[:4]): f for f in glob.glob(DISC + '/kods/*')}
    for room, n in sorted(rooms.FILES.items()):
        for k in starts(folder[n]) if n in folder and os.path.isdir(folder[n]) else (): where[k].append(room)
    out = ['The music of the game. Number = the name of your file: mods/<mod>/music/<number>.ogg. Times in minutes:seconds.', '']; t = lambda s: '%d:%05.2f' % (s // 60, s % 60)
    for k in range(1, 135):
        f = next(iter(glob.glob('%s/*/%04d_*' % (DISC, 40 + k))), None)
        m = sounds.Music(open(f, 'rb').read(0x200)) if f and os.path.isfile(f) else None
        if not m or not m.fits(): continue
        loop = m.loop(); seen = []
        for r in where[k]:
            n = (N[r] if r < len(N) else '') or 'room %x' % r
            if n not in seen: seen.append(n)
        out.append('%3d  %8s  %-22s %s' % (k, t(m.samples() / sounds.RATE), 'again from ' + t(loop / sounds.RATE) if loop is not None else 'once', ', '.join(seen[:8]) + (' and %d more' % (len(seen) - 8) if len(seen) > 8 else '') or '(no room script: fights and scenes)'))
    os.makedirs(os.path.join(HERE, '..', 'data'), exist_ok=True); p = os.path.normpath(os.path.join(HERE, '..', 'data', 'music.txt')); open(p, 'w', encoding='utf8').write('\n'.join(out) + '\n'); print(len(out) - 2, 'pieces ->', p)
if __name__ == '__main__': main()
