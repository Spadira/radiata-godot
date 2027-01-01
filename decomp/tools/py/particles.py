"""particles.py FILE [N]          what the particle pieces ("LCTP") in a file of the disc do, in words; N = only that one
particles.py -check FOLDER...    reads every piece below the folders and counts what does not fit
Where each number lies: FIELDS below. What it does: docs/particles.md. Read from Particles_Create (234340) and Particles_Emit (1f9220)."""
import os, struct, sys

SHAPES = ['a point', 'a box', 'a ball', 'the skin of a ball', 'a ball, circling', 'a cone', 'the skin of a ball, circling', 'a cylinder', 'the wall of a cylinder',
          'a cylinder, circling', 'the wall of a cylinder, circling', 'the corners of a mesh']
WAYS = ['fixed', 'random in a box', 'in a cone (across, speed, along)', 'in all directions', 'away from the middle', 'round the middle', 'in a cone round the corner', 'away from the middle, height of its own']
DRAWN = ['points', 'way 1 (never used)', 'lines', 'pictures', 'streaks', 'bends what is behind', 'leaves']
ENDS = ['after %g s', '%g away from its start', 'when invisible', 'after %g rounds of its pictures', 'at height %g', 'when it hits something (%g)']
WORK = ['stands still', 'moves', 'moves, fades', 'moves, fades, circles', 'moves, fades, no circling', 'program', 'special']
COMMANDS = {0: 'nothing', 1: 'speed', 2: 'acceleration', 3: 'turning speed', 4: 'turning acceleration', 5: 'radius speed', 6: 'radius acceleration', 7: 'acceleration = speed x', 8: 'turning acceleration = turning speed x',
            9: 'radius acceleration = radius speed x', 10: 'mark on', 11: 'mark off', 12: 'colour speed', 13: 'colour acceleration', 14: 'colour acceleration = colour speed x', 15: 'flicker off', 16: 'flicker at random',
            17: 'pulse', 18: 'pulse, how strong', 19: 'end', 20: 'wait s', 21: 'wait until so far away (squared)', 22: 'wait until invisible', 23: 'wait until black', 24: 'wait for rounds of pictures',
            25: 'wait for a bounce', 26: 'wait for the ground', 27: 'wait for height', 28: 'wait for a hit', 29: 'emit from the other one', 30: 'turn', 31: 'size', 32: 'speed +-', 33: 'acceleration +-', 34: 'turning speed +-',
            35: 'turning acceleration +-', 36: 'radius speed +-', 37: 'radius acceleration +-', 38: 'colour speed +-', 39: 'colour acceleration +-', 40: 'turn +-', 41: 'size +-'}
# name: (offset, format, how many). "+-" fields: the whole width of the random range, half of it to each side
FIELDS = dict(
    death_node=(0x00, 'i', 1), carrier=(0x04, 'i', 1), follow_node=(0x08, 'i', 1), timed_node=(0x0c, 'i', 1), mesh_node=(0x10, 'i', 1), picture=(0x14, 'i', 1), most=(0x18, 'i', 1), pieces=(0x1c, 'B', 1), drawn=(0x1d, 'B', 1),
    work=(0x1e, 'B', 1), ahead=(0x1f, 'B', 1), margin=(0x20, 'f', 1), stretch=(0x24, 'f', 1), lit=(0x2e, 'B', 1), blend=(0x2f, 'B', 1), shares=(0x31, 'B', 1), picture_number=(0x32, 'h', 1), fade_per_piece=(0x34, 'f', 1),
    tail_colour=(0x38, 'f', 4), tail_colour_end=(0x48, 'f', 4), ahead_s=(0x60, 'f', 1), end=(0x68, 'B', 1), carrier_follows=(0x6b, 'B', 1), far_less=(0x6c, 'B', 1), at_death=(0x6f, 'B', 1), death_count=(0x70, 'B', 1),
    shape=(0x75, 'B', 1), circles=(0x76, 'B', 1), at_birth=(0x78, 'B', 1), birth_count=(0x79, 'B', 1), timed=(0x81, 'B', 1), timed_count=(0x82, 'B', 1), fills_way=(0x87, 'B', 1), spreads=(0x88, 'B', 1), fill=(0x8c, 'f', 1), timed_s=(0x90, 'f', 1),
    timed_speed=(0x94, 'f', 1), end_at=(0x98, 'f', 1), far_step=(0x9c, 'f', 1), rate=(0xa4, 'f', 1), even=(0xa8, 'f', 1), size_of_shape=(0xac, 'f', 3), towards_middle=(0xb8, 'f', 1), circle=(0xbc, 'f', 2), circle_pm=(0xc4, 'f', 2),
    radius=(0xcc, 'f', 3), radius_pm=(0xd8, 'f', 3), way=(0xe9, 'B', 1), speed=(0xec, 'f', 3), speed_pm=(0xf8, 'f', 3), way_speed=(0x104, 'f', 1), way_speed_pm=(0x108, 'f', 1), way_far=(0x10c, 'f', 1), circle_speed=(0x110, 'f', 2),
    circle_speed_pm=(0x118, 'f', 2), radius_speed=(0x120, 'f', 3), radius_speed_pm=(0x12c, 'f', 3), takes_speed=(0x138, 'f', 1), room_speed=(0x13c, 'B', 1), takes=(0x13d, 'B', 1), room_acceleration=(0x13f, 'B', 1), acc_kind=(0x140, 'B', 1),
    colour_kind=(0x143, 'B', 1), acceleration=(0x144, 'f', 3), acceleration_pm=(0x150, 'f', 3), acc_share=(0x15c, 'f', 1), circle_acc=(0x160, 'f', 2), radius_acc=(0x170, 'f', 3), colour=(0x188, 'f', 4), colour_pm=(0x198, 'f', 4),
    turn_kind=(0x1a8, 'B', 4), turn=(0x1ac, 'f', 2), turn_speed=(0x1b4, 'f', 2), size=(0x1bc, 'f', 2), size_speed=(0x1c4, 'f', 2), fade_kind=(0x1cc, 'B', 2), version=(0x1ce, 'B', 1), ends_itself=(0x1cf, 'B', 1), fade=(0x1d8, 'f', 4),
    fade_pm=(0x1e8, 'f', 4), fade_acc=(0x1f8, 'f', 4), emits_s=(0x208, 'f', 1), gone_s=(0x20c, 'f', 1), commands=(0x240, 'H', 1), pushers=(0x242, 'h', 1), commands_at=(0x244, 'i', 1), first_picture=(0x248, 'B', 1), more_pictures=(0x249, 'B', 1), picture_step=(0x24a, 'B', 1))


def pieces(b):
    p = b.find(b'LCTP')
    while p >= 0:
        size = struct.unpack_from('<I', b, p + 4)[0] if p + 8 <= len(b) else 0
        if 0x250 <= size <= len(b) - p:
            yield p, b[p + 16:p + 16 + size]
        p = b.find(b'LCTP', p + 4)


def read(d):
    r = {}
    for k, (at, kind, n) in FIELDS.items():
        v = struct.unpack_from('<%d%s' % (n, kind), d, at)
        r[k] = v[0] if n == 1 else v
    r['program'] = [struct.unpack_from('<i4f', d, r['commands_at'] + 20 * i) for i in range(r['commands'])] if r['work'] == 5 else []
    return r


def wrong(r):
    limits = dict(drawn=6, work=6, end=5, shape=11, way=7, acc_kind=2, colour_kind=2)
    return [k for k, m in limits.items() if r[k] > m] + ['version'] * (r['version'] != 6) + ['command'] * any(c[0] not in COMMANDS for c in r['program'])


def num(v, pm=None, name=''):
    if isinstance(v, tuple):
        t = ' '.join('%g' % round(x, 3) for x in v)
        return name + t + (' (+- half of %s)' % ' '.join('%g' % round(x, 3) for x in pm) if pm and any(pm) else '')
    return name + '%g' % round(v, 3) + (' (+- half of %g)' % round(pm, 3) if pm else '')


def words(r):
    o = ['%s, at most %d%s, blend %d%s' % (DRAWN[r['drawn']], r['most'], ', each a tail of %d' % r['pieces'] if r['pieces'] > 1 else '', r['blend'], ', in the light of the room' if r['lit'] else '')]
    o.append('emits %g a second%s%s from %s %s' % (round(r['rate'], 2), '' if r['even'] >= 100 else ', %g%% even' % r['even'], ', for %g s' % r['emits_s'] if r['ends_itself'] else '', SHAPES[r['shape']], num(r['size_of_shape'])))
    o.append('ends ' + (ENDS[r['end']] % r['end_at'] if '%' in ENDS[r['end']] else ENDS[r['end']]) if r['work'] not in (0, 5) else WORK[r['work']])
    k = r['colour_kind']
    o.append('colour ' + num(r['colour'], r['colour_pm'] if k == 1 else None) + (', and by the distance ' + num(r['colour_pm']) if k == 2 else ''))
    if 0 < r['work'] < 6:
        w = r['way']
        o.append('speed %s: %s' % (WAYS[w], num(r['speed'], r['speed_pm'] if w == 1 else None) + (' (speed +- half of %g)' % r['speed_pm'][1] if w in (2, 6) else '') if w in (0, 1, 2, 6) else num(r['way_speed'], r['way_speed_pm'])))
        a = r['acc_kind']
        if a == 2 or any(r['acceleration']) or a == 1 and any(r['acceleration_pm']):
            o.append('acceleration ' + ('speed x %g' % round(r['acc_share'], 3) if a == 2 else num(r['acceleration'], r['acceleration_pm'] if a else None)))
    if 1 < r['work'] < 6:
        o.append('changes colour by ' + num(r['fade'], r['fade_pm'] if r['fade_kind'][0] == 1 else None) + ' a second' + (', and that by ' + ('itself x ' if r['fade_kind'][1] else '') + num(r['fade_acc']) if any(r['fade_acc']) else ''))
    if 2 < r['work'] < 6 and r['circles']:
        o.append('circles: angles %s, faster by %s; radius %s, wider by %s' % (num(r['circle'], r['circle_pm']), num(r['circle_speed']), num(r['radius'], r['radius_pm']), num(r['radius_speed'])))
    if r['drawn'] in (3, 5, 6):
        o.append('size %s, wider by %s; turn %s, faster by %s' % tuple(num(r[k][0], r[k][1] if r['turn_kind'][i] else None) for k, i in (('size', 2), ('size_speed', 3), ('turn', 0), ('turn_speed', 1))))
    for on, node, count, what in (('at_death', 'death_node', 'death_count', 'when one ends'), ('at_birth', 'follow_node', 'birth_count', 'when one is born'), ('timed', 'timed_node', 'timed_count', 'every %g s' % r['timed_s'])):
        if r[on]:
            o.append('%s node %d emits %d' % (what, r[node], r[count]))
    return o + ['  %2d  %s %s' % (i, COMMANDS.get(c[0], '? %d' % c[0]), num(c[1:]) if any(c[1:]) else '') for i, c in enumerate(r['program'])]


if __name__ == '__main__':
    a = sys.argv[1:]
    if not a:
        raise SystemExit(__doc__)
    if a[0] == '-check':
        n, bad = 0, []
        for top in a[1:]:
            for folder, _, files in os.walk(top):
                for f in files:
                    path = os.path.join(folder, f)
                    for p, d in pieces(open(path, 'rb').read()):
                        w = wrong(read(d))
                        n += 1
                        bad += [(path, p, w)] if w else []
        print('%d pieces, %d with something that does not fit' % (n, len(bad)))
        for path, p, w in bad[:20]:
            print('  %s %x: %s' % (path, p, ', '.join(w)))
    else:
        for i, (p, d) in enumerate(pieces(open(a[0], 'rb').read())):
            if len(a) < 2 or i == int(a[1]):
                print('%d at %x\n    %s' % (i, p, '\n    '.join(words(read(d)))))
