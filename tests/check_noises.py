"""The rules by which the original's sound driver reads the score of a noise, tried on small scores of our own: python tests/check_noises.py"""
import os, sys
sys.path[:0] = [os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'tools')]
import noises as N

REGION = (0, 127, 0, 127, 0, 64, 0, 0, 0, N.STANDARD, 0)                # every key and strength, not shifted
wrong = 0


# one line of the result
def right(what, is_so):
    global wrong
    wrong += not is_so
    print('  right' if is_so else '  WRONG', what)


# the notes of a score of one channel
def notes(*score):
    return N.voices(list(score), lambda number: [REGION])


bent = [notes((0, 0xe0, a, b), (0, 60, 9, 100))[0]['key'] for a, b in ((0, 0), (32, 0), (224, 0), (2, 170), (127, 255))]
right('a bend is one number with sign, high byte first: %s' % bent, bent[:3] == [60, 72, 48] and 60.99 < bent[3] < 61 and 107.9 < bent[4] < 108)
right('it moves a note that sounds', notes((0, 60, 9, 100), (4, 0xe0, 224, 0))[0]['keys'] == [(4 * N.TICK, 48)])
right('control 8 silences the notes that begin', len(notes((0, 60, 9, 100), (1, 0xb0, 8, 1), (2, 62, 9, 100), (3, 0xb0, 8, 0), (4, 64, 9, 100))) == 2)
two = notes((0, 0xb0, 0x1b, 9), (0, 60, 1, 100), (2, 0xc0, 1, 0), (2, 62, 1, 100))
right('a new instrument brings its own envelope', two[0]['adsr'] != two[1]['adsr'] and two[1]['adsr'] == list(N.STANDARD[:2]))
again = notes((0, 60, 6, 100), (6, 60, 6, 40))
right('a note that follows as the same one ends begins anew (06:117c counts lengths before 06:7bc reads)', [(n['at'] // N.TICK, n['end'] // N.TICK) for n in again] == [(0, 6), (6, 12)] and again[0]['loud'] > again[1]['loud'])
right('one that comes while it still sounds only makes it longer', [n['end'] // N.TICK for n in notes((0, 60, 7, 100), (6, 60, 6, 40))] == [12])
right('register values of the driver: %s' % [N.rate(k) * 4096 for k in (60, 72, 83, 59.21875)], [N.rate(k) * 4096 for k in (60, 72, 83)] == [4286, 8572, 16180] and N.rate(59.21875) * 4096 == 4286 - ((4286 - 4045) * 50 >> 6))
print('%d WRONG' % wrong)
sys.exit(wrong > 0)
