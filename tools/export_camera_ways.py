"""export_camera_ways.py -- the flights that cameras of a room have of their own and that a script can let run (command 53 (hex), camera_motion):
data/friends/camera_ways.json, {room: {node: track as in motion.json: form, before, after, keys}}. Only the woods with the totems ask for them.
Needs RADIATA_DISC. A second."""
import glob, json, os
import export_walk as W

ROOMS = [0x11c]
DATA = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'data')


# all of it, see above
def main():
    out = {}
    for room in ROOMS:
        moves = glob.glob('%s/kods/%04d_*/0003_*FAS_.bin' % (os.environ['RADIATA_DISC'], W.file_of(room)))
        tracks = W.motion(open(moves[0], 'rb').read())['tracks'] if moves else []
        out['%x' % room] = {t[0]: t[2:6] for t in tracks if t[0].startswith('AnimCam') and t[1] == W.PLACE}
    os.makedirs(DATA + '/friends', exist_ok=True)
    with open(DATA + '/friends/camera_ways.json', 'w', newline='\n') as f:
        json.dump(out, f, separators=(',', ':'))
    print(sum(map(len, out.values())), 'flights in', len(out), 'rooms')


if __name__ == '__main__':
    main()
