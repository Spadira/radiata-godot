"""sheet.py TAG [COUNT] -- contact sheet of a run's PS2X_SOFTSHOT_EVERY pictures -> run/TAG.png"""
import glob, re, sys
from PIL import Image, ImageDraw
num = lambda n: int(re.search(r'_p0*(\d+)', n).group(1))
tag = sys.argv[1]; want = int(sys.argv[2]) if len(sys.argv) > 2 else 20
f = sorted(glob.glob('run/%s/*.ppm' % tag), key=num)
if len(f) > want: f = [f[i * (len(f) - 1) // (want - 1)] for i in range(want)]
o = Image.new('RGB', (5 * 320, (len(f) + 4) // 5 * 224))
for i, n in enumerate(f):
    im = Image.open(n).resize((320, 224)); ImageDraw.Draw(im).text((4, 4), str(num(n)), fill=(255, 255, 0))
    o.paste(im, (i % 5 * 320, i // 5 * 224))
o.save('run/%s.png' % tag); print(len(f), 'pictures')
