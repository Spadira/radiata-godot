"""attached.py STATE.rss ... -- meshes (class 0x157b70) of every character and the meshes attached to them (list at +0x884)"""
import sys; sys.path.insert(0,'.'); from objs import load
def info(X,b):
    w=X[1]; return '%x vt %x parent %x a%.2f vis%d flags %s res %x tri %x cull %x n798 %x'%(b,w(b),w(b,4),X[2](b+0x200,1)[0],X[0][(b&0x1ffffff)+0x51],X[0][(b&0x1ffffff)+0x60:(b&0x1ffffff)+0x70].hex(),w(b,0x634),w(b,0x638),w(b,0x790),w(b,0x798))
if __name__=='__main__':
    for f in sys.argv[1:]:
        X=load(f); w=X[1]; m=w(0x37fe88); t=w(m,0x14); print(f[4:])
        for i in range(min(w(m,0x10),196)):
            o=t+i*0x80; p=w(o,0x58)
            if not w(o) or not p or w(p)!=0x158150: continue
            q,h=w(p,0x18),w(p,0x20)
            for k in range(min(w(h,4),200)):
                c,b=w(q+k*16,12),w(q+k*16,8)
                if c and b and w(b)==0x157b70:
                    print('  %3x part %d %s'%(w(o),k,info(X,b))); end=b+0x884; print('      list %x %x %x %x'%tuple(w(end,j) for j in (0,4,8,12))); e=w(end,8); n=0
                    while e and e!=end and n<8 and e<0x2000000: print('      child',info(X,e)); e=w(e,8); n+=1
