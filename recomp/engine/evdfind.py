"""evdfind.py DIR FLAG[,FLAG...] -- unpacked disc files whose EVD scripts test (02, type 1) or set/clear (14, single flag) these story flags"""
import os,sys,time
from concurrent.futures import ProcessPoolExecutor
import numpy as np
want=[int(x,16) for x in sys.argv[2].split(',')] if len(sys.argv)>2 else []
def scan(fs):
    out=[]; n=0
    for f in fs:
        try: b=open(f,'rb').read()
        except OSError: continue
        if b'EVD\1' not in b and b'\x45\x56\x44\x01' not in b: continue
        n+=1
        for sh in range(4):
            c=b[sh:]; W=np.frombuffer(c[:len(c)&~3],'<u4').astype(np.int64)
            S=np.flatnonzero(W==0x1445645)
            if not len(S): continue
            for i in np.flatnonzero((W&0xff00ffff)==0x80000302):
                if i+3>=len(W): continue
                h,a=int(W[i+1]),int(W[i+2])
                if h>>24&0x7f==1 and a&0xffff in want: k=np.searchsorted(S,i)-1; out.append((f,int(S[k])*4+sh if k>=0 else -1,i*4+sh,'test %s%x second %x'%('not ' if h>>31 else '',a&0xffff,int(W[i+3]))))
            for i in np.flatnonzero((W&0xff00ffff)==0x80000314):
                if i+3>=len(W): continue
                p,a,v=int(W[i+1]),int(W[i+2]),int(W[i+3])
                if p>>4&15==0 and a in want: k=np.searchsorted(S,i)-1; out.append((f,int(S[k])*4+sh if k>=0 else -1,i*4+sh,'set %x param %x to %x'%(a,p,v)))
    return n,out
if __name__=='__main__':
    t=time.time(); fs=[os.path.join(r,x) for r,_,xs in os.walk(sys.argv[1]) for x in xs]; ch=[fs[i::64] for i in range(64)]; tot=0; hits=[]
    with ProcessPoolExecutor(8) as ex:
        for n,o in ex.map(scan,ch): tot+=n; hits+=o
    print('%d files, %d with scripts, %.0f s'%(len(fs),tot,time.time()-t))
    for h in sorted(hits): print(os.path.relpath(h[0],sys.argv[1]),'script %x at %x: %s'%h[1:])
