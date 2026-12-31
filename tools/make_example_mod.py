"""make_example_mod.py -- gives the example mod red bed linen: recolours YOUR converted picture of Jack's bed.
The result stays on your disk (git ignores it), because it is made from the game's art."""
import json, os
import numpy as np
from PIL import Image
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
g = json.load(open(HERE + '/data/rooms/a3/room.gltf', encoding='utf8'))
bed = next(n for n in g['nodes'] if n['name'] == 'EVA_jbed02')
key = g['materials'][g['meshes'][bed['mesh']]['primitives'][0]['material']]['name'].split('_')[0]
a = np.array(Image.open('%s/data/textures/%s.png' % (HERE, key))).astype(float)
light, tint = a[..., :3].mean(-1), a[..., 0] - a[..., 2]
cloth = np.clip((light - 95) / 30, 0, 1) * np.clip((62 - tint) / 20, 0, 1)      # bright and not brown; soft edges
red = light[..., None] * [1.35, .45, .4]
a[..., :3] += (red - a[..., :3]) * cloth[..., None]
out = HERE + '/mods/off-example-big-duck/textures'
os.makedirs(out, exist_ok=True)
Image.fromarray(a.clip(0, 255).astype('u1')).save('%s/%s.png' % (out, key))
print('red bed linen: textures/%s.png' % key)
