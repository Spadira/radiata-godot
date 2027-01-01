"""linkfind.py AREA [...] -- words in the areas' scripts and small tables (extracted/kods) that hold these area numbers as a halfword"""
import sys,glob,os
import numpy as np
R='path/to/extracted/kods/'
want=[int(x,16) for x in sys.argv[1:]]
for k in sorted(glob.glob(R+'0[2-5]*')):
    fs=glob.glob(k+'/0001_slz3_kods/[01]*.bin')+[f for f in glob.glob(k+'/000*.bin') if not any(t in f for t in ('FPS','SEQW','kods'))]
    out=[]; me=0
    for f in fs:
        b=open(f,'rb').read(); W=np.frombuffer(b[:len(b)&~3],'<u4')
        if f.endswith('kods/0000_bin.bin') or f.endswith('kods\\0000_bin.bin'):
            i=np.flatnonzero(W==0xf10); me=int(W[i[0]+2]) if len(i) and i[0]+2<len(W) else 0
        for w in want:
            for i in np.flatnonzero(((W&0xffff)==w)|((W>>16)==w)): out.append('%s@%x=%x'%(os.path.basename(f)[:9],i*4,W[i]))
    if out: print(os.path.basename(k)[:4],'area %x'%me,*out[:6])
