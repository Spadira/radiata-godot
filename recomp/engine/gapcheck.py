"""gapcheck.py TAG... -- complete silences of 150-450 ms between loud sound, and whether the pictures around them are dark (= a room change); pictures must be recorded with PS2X_SOFTSHOT_EVERY"""
import sys,glob,re,os
import numpy as np
from PIL import Image
for t in sys.argv[1:]:
    a=np.fromfile('run/%s/a.raw'%t,'<i2').reshape(-1,2)[:,0].astype(float); z=np.abs(a)<2
    e=np.flatnonzero(np.diff(np.concatenate(([0],z.astype(int),[0])))); G=[]
    for s,q in zip(e[::2],e[1::2]):
        if 7200<=q-s<=21600 and s>4800 and q+4800<len(a) and min((a[s-960:s]**2).mean(),(a[q:q+960]**2).mean())>60**2: G.append((s/48000,(q-s)/48))
    I=[]
    for p in glob.glob('run/%s/*.*'%t):
        m=re.search(r'(\d+)\.(ppm|png|bmp)$',p)
        if m: I.append((int(m[1]),p))
    I.sort(); print(t,'%.0f s sound,'%(len(a)/48000),len(I),'pictures',I[0][0] if I else '',I[-1][0] if I else '')
    for s,l in G:
        n=s*60; near=[(k,int(np.asarray(Image.open(p).convert('L').resize((32,28))).mean())) for k,p in I if abs(k-n)<=200]
        print('  %.1f s, %d ms: brightness'%(s,l),near)
