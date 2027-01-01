"""shadows.py STATE.rss ... -- every character shadow (class 0x157f60): opacity, visible byte, draw gate, sub-objects"""
import sys; sys.path.insert(0,'.'); from objs import load
for f in sys.argv[1:]:
    X=load(f); w=X[1]; m=w(0x37fe88); t=w(m,0x14); print(f[4:])
    if not t or w(m,0x10)>196: continue
    for i in range(w(m,0x10)):
        o=t+i*0x80; p=w(o,0x58)
        if not w(o) or not p or w(p)!=0x158150: continue
        q,h=w(p,0x18),w(p,0x20)
        for k in range(min(w(h,4),200)):
            c,b=w(q+k*16,12),w(q+k*16,8)
            if c and b and w(b)==0x157f60:
                g=w(b,0x830); print('  %3x: %x a%.2f vis%d flags %s gate %x>%x m208 %x 920 %x 924 %x 878 %x %x %x'%(w(o),b,X[2](b+0x200,1)[0],X[0][b+0x51],X[0][b+0x60:b+0x70].hex(),g,w(g,0x6c)&0xffff if g else 0,w(b,0x208),w(b,0x920),w(b,0x924),w(b,0x878),w(b,0x87c),w(b,0x880)))
