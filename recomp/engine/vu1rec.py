"""vu1rec.py -- reads PS2X_VU1LOG files: for r in records(path): r.pc r.top r.itop r.code r.before r.mem0 r.after r.mem1 r.packets"""
import struct, types
def records(path):
    with open(path,'rb') as f:
        while True:
            h=f.read(32)
            if len(h)<32: return
            m,pc,top,itop,code,ss,pb,_=struct.unpack('<8I',h); assert m==0x52315556
            b=f.read(ss); m0=f.read(16384); a=f.read(ss); m1=f.read(16384); p=f.read(pb)
            if len(p)<pb: return
            q=[]; at=0
            while at<len(p): n,=struct.unpack_from('<I',p,at); q.append(p[at+4:at+4+n]); at+=4+n
            yield types.SimpleNamespace(pc=pc,top=top,itop=itop,code=code,before=b,mem0=m0,after=a,mem1=m1,packets=q)
def tags(pk):
    """(nloop, flg, regs, prim, offset of the data) of every GIF tag"""
    at=0
    while at+16<=len(pk):
        lo,hi=struct.unpack_from('<QQ',pk,at); n=lo&0x7fff; flg=lo>>58&3; nreg=(lo>>60)or 16; at+=16
        yield n,flg,[hi>>4*i&15 for i in range(nreg)],(lo>>47&0x7ff) if lo>>46&1 else None,at
        at+=16*n*nreg if flg==0 else (n*nreg+1)//2*16 if flg==1 else n*16
