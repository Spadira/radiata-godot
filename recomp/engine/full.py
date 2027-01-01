"""full.py OUT TAG FROM TO [COLUMNS] -- the soft shots of a run between two presents at full size, side by side; skips ones equal to the picture before"""
import sys,glob,re
import numpy as np
from PIL import Image
out,tag,a,b=sys.argv[1],sys.argv[2],int(sys.argv[3]),int(sys.argv[4]); c=int(sys.argv[5]) if len(sys.argv)>5 else 4
o=[]; last=None
for f in sorted(glob.glob('run/%s/soft_p*.ppm'%tag)):
    n=int(re.findall(r'p(\d+)\.',f)[0])
    if not a<=n<=b: continue
    m=Image.open(f).convert('RGB'); v=np.asarray(m).astype(int)
    if last is None or np.abs(v-last).mean()>.8: o.append((n,m)); last=v
o=o[:c*4]; w,h=o[0][1].size; s=Image.new('RGB',(w*c,h*((len(o)+c-1)//c)))
for i,(n,m) in enumerate(o): s.paste(m,(i%c*w,i//c*h))
s.save('run/%s.png'%out); print('presents',[n for n,_ in o])
