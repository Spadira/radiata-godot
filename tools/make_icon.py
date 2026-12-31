"""make_icon.py: draws the icon of the finished program and writes it into godot/port/pictures/program.ico: a golden star over a leaf-green field. Drawn here, nothing of the game."""
import math, pathlib
from PIL import Image, ImageDraw
N = 1024; C = N / 2                                   # drawn large, made small afterwards
def star(far, near, points, turn=0.0):
    """Corners of a star: far and near = its radii."""
    return [(C + math.sin(turn + i * math.pi / points) * (near if i % 2 else far), C - math.cos(turn + i * math.pi / points) * (near if i % 2 else far)) for i in range(points * 2)]
im = Image.new('RGBA', (N, N)); d = ImageDraw.Draw(im)
d.rounded_rectangle((24, 24, N - 24, N - 24), 200, fill=(26, 58, 44), outline=(214, 178, 92), width=44)
d.polygon(star(300, 105, 4, math.pi / 4), fill=(150, 108, 44))
d.polygon(star(430, 118, 4), fill=(240, 206, 118))
for i in range(4):                                     # one half of each ray in shadow
    a = i * math.pi / 2
    d.polygon([(C, C), (C + math.sin(a) * 430, C - math.cos(a) * 430), (C + math.sin(a + math.pi / 4) * 118, C - math.cos(a + math.pi / 4) * 118)], fill=(198, 152, 66))
out = pathlib.Path(__file__).resolve().parent.parent / 'godot/port/pictures/program.ico'
im.resize((256, 256), Image.LANCZOS).save(out, sizes=[(s, s) for s in (16, 24, 32, 48, 64, 128, 256)]); print(out)
