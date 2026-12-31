"""make_example_hat.py -- writes mods/off-example-hat: a party hat for Jack. The smallest mod with a model, and nothing in it comes from the game:
one mesh, hung on a node with the name of the bone it belongs to."""
import json, os, struct, sys
import numpy as np
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, HERE + '/tools')
from export_room import Buffer
n, buf = 24, Buffer()
turn = np.arange(n + 1) * 2 * np.pi / n
ring = np.stack([np.cos(turn), np.zeros(n + 1), np.sin(turn)], 1)
pos = np.concatenate([ring * .13, ring * .01 + [0, .38, 0]]).astype('<f4')
nor = np.concatenate([ring + [0, .3, 0]] * 2).astype('<f4')
nor /= np.linalg.norm(nor, axis=1, keepdims=True)
tri = np.array([[a, a + n + 1, a + 1, a + 1, a + n + 1, a + n + 2] for a in range(n)], '<u4').reshape(-1)
stripes = np.where((np.arange(n + 1) // 3 % 2)[:, None], [[230, 60, 60, 255]], [[245, 225, 120, 255]]) // 2 | [0, 0, 0, 255]       # half as bright: the game doubles
colour = np.concatenate([stripes] * 2).astype('u1')
mesh = dict(name='party hat', primitives=[dict(attributes=dict(POSITION=buf.add(pos, 'VEC3', 34962, box=True), NORMAL=buf.add(nor, 'VEC3', 34962), COLOR_0=buf.add(colour, 'VEC4', 34962, norm=True)),
                                               indices=buf.add(tri, 'SCALAR', 34963), material=0)])
half = 2 ** -.5
g = dict(asset=dict(version='2.0', generator='radiata-godot'), scene=0, scenes=[dict(nodes=[0])],
         nodes=[dict(name='Bip01 Head', children=[1]), dict(name='party hat', mesh=0, translation=[.27, 0, 0], rotation=[0, 0, -half, half])],         # the bone's x points up
         meshes=[mesh], materials=[dict(name='party hat', doubleSided=True)], accessors=buf.acc, bufferViews=buf.views, buffers=[dict(byteLength=len(buf.data))])
text = json.dumps(g).encode()
text += b' ' * (-len(text) % 4)
data = bytes(buf.data) + b'\0' * (-len(buf.data) % 4)
out = HERE + '/mods/off-example-hat/persons'
os.makedirs(out, exist_ok=True)
open(out + '/1083.glb', 'wb').write(b'glTF' + struct.pack('<2I', 2, 28 + len(text) + len(data)) + struct.pack('<I4s', len(text), b'JSON') + text + struct.pack('<I4s', len(data), b'BIN\0') + data)
