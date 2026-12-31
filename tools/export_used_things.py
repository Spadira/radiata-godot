"""export_used_things.py -- things used in a fight as data: data/battle/used_things.json
attacks  number of the thing -> the attack its helper or the thrown thing makes (ItemAttacks_Load; whom it may hit, and the hits with the thing's own effect, ItemAttack_ReadDisc)
figures  the helper figures that bring what a thing does, as in missiles.json: 4099 the light that flies to somebody, 4043 the light of a healing, 4020 powder, 4136 the
         invisible shape of the Flee Ball, 4014 the ball of the Flee Ball in the hand, 14099 the light that fills the picture then: 4099 in its second dress
data/battle/mark_tones.json: file of a figure -> movement -> colour its script gives the whole figure (command 32), red green blue; the light of a healing is one
         picture that is green, golden or red by it
and data/battle/mark_F.json for the file F of each figure (how its parts are coloured) with the movements data/moves/F_5_1.json.
What the scripts 8 and 9 of person 1 do with them is in godot/port/thing_show.gd.
Needs RADIATA_DISC, RADIATA_ISO and radiata-decomp beside this folder, as export_commands.py. After export_battle.py (battle/things.json)."""
import json, os, struct, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.environ.get('RADIATA_DECOMP', os.path.join(HERE, '..', '..', 'radiata-decomp')) + '/tools/py')
import disc
Disc, parts, pieces = disc.Disc, disc.parts, disc.pieces                       # the tools here have a disc.py of their own
del sys.modules['disc'], sys.path[0]
sys.path.insert(0, HERE)
import export_battle as battle
import export_missiles as M

S = struct.unpack_from
P = M.P                            # sets of figures
FILE = 206                         # of the disc: tables for fights
FIGURES = 4099, 4043, 4020, 4136, 4014
GLARE = 14099, '2095_1'            # number for it here, and its file with the dress
OF_THING = 9 << 12                 # where such an effect comes from (docs/effects.md of radiata-decomp)


def attacks(b, things):
    """{number: attack} of the table with the letters 0IPA; things = things.json"""
    assert S('<I', b, 4)[0] >> 8 == 0x102
    out, p = {}, 12
    for _ in range(S('<H', b, 8)[0]):
        number, hits, element, reach, kind, target, m8, ma = S('<HBBHBBHB', b, p)
        one = dict(element=element, reach=reach, kind=kind, target=target, m8=m8, ma=ma, hits=[battle.hit(b[p + 16 + 60 * i:p + 76 + 60 * i]) for i in range(hits)])
        t = things.get(str(number))
        for i, h in enumerate(one['hits']):
            if S('<I', b, p + 16 + 60 * i + 0x1c)[0] and t:                    # that of the thing takes the place of what stands on the disc, there mostly ffffffff
                h['effects'] = [[OF_THING | t['effect'] & 0xfff, t['whole'], t['value']]] if t['effect'] & 0xfff else []
        out[number] = one
        p += 16 + 60 * hits
    return out


def tones(who, image):
    """(file, {movement: [red, green, blue]}): what the scripts of a figure's movements multiply all its colours with. Word a: a colour, the second of three, at once"""
    i, n, file = P.number(who)
    image.index = P.opened(P.piece(image.list, 2 + i))
    b, out = image.person(n, 5, 1, file), {}
    for k in range(0, len(P.parts_of(b)) if b else 0, 2):
        script = P.script(P.piece(b, k + 1)) if P.piece(b, k) else None
        for _, op, bits, a in M.rows(script) if script else ():
            if op == 0x32 and not bits and a[0] == 0xa and a[1] == 0:
                out[k // 2] = [round(M.real(x), 4) for x in a[2:5]]
    return file, out


# the table of attacks, then the figures
def main():
    table = next(d for _, x in parts(Disc(os.environ['RADIATA_ISO']).file(FILE)) for _, _, d in pieces(x) if d[:4] == b'0IPA')
    out = attacks(table, json.load(open(os.path.join(battle.OUT, 'things.json'), encoding='utf8')))
    figures, marks, odd = M.figures_of(set(FIGURES), os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC'])
    figures[str(GLARE[0])] = dict(file=GLARE[1], scripts={}, windows={}, balls=[])      # no script and no movement: it stands as it was built
    marks[GLARE[1]] = dict(turn={}, moves={}, set='2095_5_1')
    with open(os.path.join(battle.OUT, 'used_things.json'), 'w', encoding='utf8', newline='\n') as f:
        json.dump(dict(attacks=out, figures=figures), f, ensure_ascii=False, separators=(',', ':'))
    image = P.Image(os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC'])
    with open(os.path.join(battle.OUT, 'mark_tones.json'), 'w', encoding='utf8', newline='\n') as f:
        json.dump({file: t for file, t in (tones(w, image) for w in FIGURES) if t}, f, separators=(',', ':'))
    for file, mark in marks.items():
        path = os.path.join(battle.OUT, 'mark_%s.json' % file)
        if not os.path.exists(path):
            with open(path, 'w', encoding='utf8', newline='\n') as f:
                json.dump(mark, f, ensure_ascii=False, separators=(',', ':'))
    print('%d attacks with things, %d figures (files %s)' % (len(out), len(figures), sorted(map(str, marks))))


if __name__ == '__main__':
    import told
    told.no_options()
    main()
