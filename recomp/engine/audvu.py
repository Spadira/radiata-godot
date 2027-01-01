"""audvu.py LOG CODEHASH -- the sound decoder's VU1 runs (entries 0xdc, 0x282, 0x2d2) in a PS2X_VU1LOG recording"""
import sys,struct,collections
from vu1rec import records
C=collections.Counter(); n=0
def fl(m,q,k=1): return ' '.join('%.4g'%x for x in struct.unpack_from('<%df'%(4*k),m,q*16))
def rng(m,a,b):
    v=struct.unpack_from('<%df'%((b-a)*4),m,a*16); g=[x for x in v if x==x and abs(x)<1e30]
    return 'max %.4g nonzero %d big/nan %d'%(max(map(abs,g),default=0),sum(x!=0 for x in g),sum(1 for x in v if x!=x or abs(x)>1e6))
for r in records(sys.argv[1]):
    e=r.pc&0xffff; C[(hex(e),'%08x'%r.code)]+=1
    if '%08x'%r.code==sys.argv[2] and n<9:
        n+=1; print('pc %x top %x code %08x pkts %d'%(r.pc,r.top,r.code,len(r.packets)))
        ch=[q for q in range(1024) if r.mem0[q*16:q*16+16]!=r.mem1[q*16:q*16+16]]
        R=[]; 
        for q in ch:
            if R and R[-1][1]==q: R[-1][1]=q+1
            else: R.append([q,q+1])
        for a,b in ((0x100,0x1e8),(0x1f0,0x200),(0x200,0x300),(0x300,0x400)): print('  in  %x-%x'%(a,b),rng(r.mem0,a,b))
        for a,b in R[:10]: print('  out %x-%x'%(a,b),rng(r.mem1,a,b),'|',fl(r.mem1,a))
print(C.most_common(40))
