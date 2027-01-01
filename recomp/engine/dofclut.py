"""dofclut.py FILE.gs FRAME -- lookup table used to turn depth into blur"""
import struct,sys
d=open(sys.argv[1],'rb').read(); want=int(sys.argv[2]); hs,=struct.unpack_from('<I',d,4); ss,=struct.unpack_from('<I',d,12); p=8+hs+ss+8192; v=0; R={}; up={}; seen=set(); img=None
while p<len(d) and v<=want:
    t=d[p]; p+=1
    if t==1: p+=1; v+=1
    elif t==3: p+=8192
    elif t==2: p+=4
    elif t==0:
        s,=struct.unpack_from('<I',d,p+1); q=p+5; e=q+s; p=e
        if v<want-1: continue
        while q+16<=e:
            lo,hi=struct.unpack_from('<QQ',d,q); q+=16; nl=lo&0x7fff; fl=lo>>58&3; nr=(lo>>60&15) or 16; D=[hi>>(4*i)&15 for i in range(nr)]
            if fl>=2: up.setdefault(R.get(0x50,0)>>32&0x3fff,[]).append((R.get(0x50,0),R.get(0x52,0),d[q:q+nl*16])); q+=nl*16; continue
            if fl==1: q+=(nl*nr+1)//2*16; continue
            for l in range(nl):
                for r in D:
                    a,b=struct.unpack_from('<QQ',d,q); q+=16
                    if r==14:
                        R[b&0x7f]=a; k=b&0x7f
                        if k in(6,7) and (a>>20&63)==0x13 and (a&0x3fff)>=0x2e00 and v==want and a not in seen:
                            seen.add(a); c=a>>37&0x3fff; print('TEX0 %016x tbp %04x cbp %04x cpsm %x csm %d csa %d cld %d'%(a,a&0x3fff,c,a>>51&15,a>>55&1,a>>56&31,a>>61),'uploads',[(hex(x[0]),hex(x[1]),len(x[2])) for x in up.get(c,[])][-2:])
                            if up.get(c):
                                w=struct.unpack('<%dI'%(len(up[c][-1][2])//4),up[c][-1][2]); print('  alpha',[x>>24 for x in w][:256])
