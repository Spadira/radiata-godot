"""vtxstat.py FILE.gs ... -- strip vertices by draw / don't-draw: where they are on screen, depth, Q; and a few raw strips"""
import struct,sys
import numpy as np
for fn in sys.argv[1:]:
    d=open(fn,'rb').read(); hs,=struct.unpack_from('<I',d,4); ss,=struct.unpack_from('<I',d,12); p=8+hs+ss+8192; V=[]; strips=[]; paths={}
    while p<len(d):
        t=d[p]; p+=1
        if t==1: p+=1
        elif t==3: p+=8192
        elif t==2: p+=4
        elif t==0:
            path=d[p]; s,=struct.unpack_from('<I',d,p+1); q=p+5; e=q+s; p=e; paths[path]=paths.get(path,0)+1
            while q+16<=e:
                lo,hi=struct.unpack_from('<QQ',d,q); q+=16; nl=lo&0x7fff; fl=lo>>58&3; nr=(lo>>60&15) or 16
                if fl>=2: q+=nl*16; continue
                if fl==1: q+=(nl*nr+1)//2*16; continue
                R=[hi>>(4*i)&15 for i in range(nr)]; xi=[i for i,r in enumerate(R) if r in(4,5)]; st=[i for i,r in enumerate(R) if r==2]
                if nl and xi and (lo>>46&1) and (lo>>47&7)==4 and q+nl*nr*16<=e:
                    a=np.frombuffer(d,'<u4',nl*nr*4,q).reshape(nl,nr,4); v=a[:,xi[0]]; Q=a[:,st[0],2].copy().view('<f4') if st else np.zeros(nl,'f4')
                    sh=4 if R[xi[0]]==4 else 0
                    o=np.stack([(v[:,0]&0xffff)/16-2048,(v[:,1]&0xffff)/16-2048,(v[:,2]>>sh).astype(float),Q,(v[:,3]>>15&1).astype(float)],1); V.append(o)
                    if len(strips)<400: strips.append((lo>>47&0x7ff,R,o))
                q+=nl*nr*16
    V=np.concatenate(V); print(fn,'vertices',len(V),'paths',paths)
    for k,n in((0,'draw'),(1,'dont')):
        w=V[V[:,4]==k]
        if len(w): print('  %s %6d  on screen %.0f%%  x %s y %s  z %s  q %s  q<=0 %.0f%%'%(n,len(w),100*np.mean((abs(w[:,0])<330)&(abs(w[:,1])<240)),*[np.array2string(np.percentile(w[:,i],[5,50,95]),precision=4) for i in range(4)],100*np.mean(w[:,3]<=0)))
    for pr,R,o in strips[::max(1,len(strips)//3)][:3]: print('  strip prim %x regs %s n %d'%(pr,R,len(o))); print(np.array2string(o[:6],precision=4,suppress_small=True))
