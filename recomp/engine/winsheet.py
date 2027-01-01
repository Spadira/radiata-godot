# winsheet.py TAG NAME,NAME,... -- pictures of a wintest.py run side by side, with their sizes -> run/TAGq.png
import sys,os
from PIL import Image,ImageDraw
t=sys.argv[1]; N=sys.argv[2].split(','); o=Image.new('RGB',(1600,310*((len(N)+3)//4)))
for k,n in enumerate(N):
    p='run/%s/%s.png'%(t,n)
    if os.path.exists(p): b=Image.open(p).convert('RGB'); s=b.size; b.thumbnail((398,300)); ImageDraw.Draw(b).text((4,4),n+str(s),fill=(255,0,0)); o.paste(b,(400*(k%4),310*(k//4)))
o.save('run/%sq.png'%t)
