"""Nodes of the same name: a movement's tracks go to each in turn, as the game's Scene_FindNode (00239820) gives them. No disc needed. Reads nothing; prints a line for each case, WRONG where roomfile.py gives another node.
timeout 40 python -X utf8 tests/check_ring.py"""
import os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'tools'))
import roomfile

wrong = 0


def tell(what, got, want):
    """one line, and counts it when it is not as it should be"""
    global wrong
    wrong += got != want
    print('right' if got == want else 'WRONG', what, got, '' if got == want else 'instead of %s' % (want,))


names = ['wall', 'object02', 'floor', 'box', 'object02', 'lamp']
ring = roomfile.Ring(names)
tell('both twins in their order', [ring.find(n) for n in names], [0, 1, 2, 3, 4, 5])
ring = roomfile.Ring(names)
tell('only the second one moves', [ring.find(n) for n in ('box', 'object02')], [3, 4])
tell('the same name again stays at the last hit', ring.find('object02'), 4)
tell('round to the beginning', ring.find('wall'), 0)
tell('a name nobody has leaves the place', [ring.find('nobody'), ring.find('object02')], [None, 1])
print('check_ring: %d WRONG' % wrong)
