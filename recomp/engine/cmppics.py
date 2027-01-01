"""cmppics.py RUN RUN [RUN...] -- the first run's pictures against each other run's: same picture number, how many are equal, how different the rest are"""
import sys,glob,os
import numpy as np
from PIL import Image
P=[{os.path.basename(f):f for f in glob.glob('run/%s/soft_p*.ppm'%t)} for t in sys.argv[1:]]
for t,Q in zip(sys.argv[2:],P[1:]):
    n=eq=0; bad=[]
    for k in sorted(set(P[0])&set(Q)):
        a,b=(np.asarray(Image.open(x[k]).convert('RGB')).astype(int) for x in (P[0],Q)); n+=1
        if a.shape!=b.shape: bad.append((k[6:12],'size')); continue
        d=np.abs(a-b).max(2)
        if d.any(): bad.append((k[6:12],int((d>8).sum()),int(d.max())))
        else: eq+=1
    print('%s : %s  %d pictures, %d equal; differing (number, pixels off by more than 8, most):'%(sys.argv[1],t,n,eq),bad[:8])
