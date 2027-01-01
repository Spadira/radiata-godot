"""dup.py RAW... -- counts 1024-sample blocks that are played twice in a row in PS2X_AUDIODUMP recordings (a lost music block sounds like this)"""
import sys, numpy as np
for f in sys.argv[1:]:
    a=np.fromfile(f,'<i2').reshape(-1,2).astype(float).mean(1); a=np.diff(a)       # differences: the slow parts count less
    best=None
    for off in range(0,1024,32):
        b=a[off:off+(len(a)-off)//1024*1024].reshape(-1,1024); e=np.sqrt((b**2).sum(1))
        c=(b[:-1]*b[1:]).sum(1)/(e[:-1]*e[1:]+1); c[e[1:]<800]=0
        n=(c>.6).sum()
        if best is None or n>best[0]: best=(n,off,np.where(c>.6)[0])
    print(f,'repeated blocks',best[0],'of',len(a)//1024,'phase',best[1],[round(x*1024/48000,1) for x in best[2][:20]])
