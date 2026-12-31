"""export_angles.py -- how wide the cameras of the rooms see: the angle in each camera object (piece RMAC of the model file, first number).
camera_angles.json  {room: {name of the camera: degrees across a 4:3 picture}}, only those that do not have the usual 33.3985: walking cameras (RailCam01..), those for scenes (AnimCam01..), those of fights (BttlCam01..)
Changes no file that is there. Needs RADIATA_DISC, as the other export tools."""
import glob, json, math, os, struct

import roomfile as R
from export_room import HERE, file_of

DATA = HERE + '/data'
DISC = os.environ.get('RADIATA_DISC', '')
USUAL = 33.3985                    # degrees; 9 of 10 cameras
CAMERA = 3                         # kind of a node


def angles(b):
    """{name: degrees} of all cameras in a model file. A node says where its object lies, counted from the first piece"""
    objects = {o: tag for o, tag, _ in R.chunks(b)}
    nodes = next((R.nodes(b, o) for o, tag in objects.items() if tag == 'FSS'), [])
    out = {}
    for n in nodes:
        if n['kind'] == CAMERA and objects.get(n['mesh']) == 'RMAC':
            out.setdefault(n['name'], math.degrees(struct.unpack_from('<f', b, n['mesh'] + 16)[0]))      # behind the head of the piece
    return out


if __name__ == '__main__':
    import told
    told.no_options()
    out, seen = {}, 0
    for called in sorted(os.listdir(DATA + '/rooms')):
        f = next(iter(glob.glob('%s/kods/%04d_*/0002_*.bin' % (DISC, file_of(int(called, 16))))), None)
        found = angles(open(f, 'rb').read()) if f else {}
        seen += len(found)
        other = {k: round(v, 4) for k, v in found.items() if abs(v - USUAL) > 0.001}
        if other:
            out[called] = other
    json.dump(out, open(DATA + '/camera_angles.json', 'w', newline='\n'), separators=(',', ':'))
    print('%d cameras, %d in %d rooms with an angle of their own' % (seen, sum(map(len, out.values())), len(out)))
