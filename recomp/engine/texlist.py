"""texlist.py GSFILE -- every (texture, palette) used by triangle draws with its triangle count and whether both were uploaded in the recording"""
import struct,sys
from collections import Counter
d=open(sys.argv[1],'rb').read(); hs,=struct.unpack_from('<I',d,4); ss,=struct.unpack_from('<I',d,12); p=8+hs+ss+8192; T={}; prim=0; C=Counter(); up={}; bb=tr=0; n=0; left=0
while p<len(d):
    t=d[p]; p+=1
    if t==1: p+=1
    elif t==3: p+=8192
    elif t==2: p+=4
    elif t==0:
        s,=struct.unpack_from('<I',d,p+1); q=p+5; e=q+s; p=e
        if left: m=min(left,(e-q)//16); q+=m*16; left-=m
        while q+16<=e:
            lo,hi=struct.unpack_from('<QQ',d,q); q+=16; nl=lo&0x7fff; fl=lo>>58&3; nr=(lo>>60&15) or 16
            if fl>=2: m=min(nl,(e-q)//16); q+=m*16; left=nl-m; continue
            if lo>>46&1 and nl and fl==0: prim=lo>>47&0x7ff
            if fl==1: q+=(nl*nr+1)//2*16; continue
            R=[hi>>(4*i)&15 for i in range(nr)]
            for l in range(nl):
                for r in R:
                    if q+16>e: break
                    a,b=struct.unpack_from('<QQ',d,q); q+=16
                    if r==14:
                        x=b&0xff
                        if x in(6,7): T[x-6]=a
                        elif x==0: prim=a&0x7ff
                        elif x==0x50: bb=a
                        elif x==0x52: tr=a
                        elif x==0x53: up[bb>>32&0x3fff]='%dx%d'%(tr&0xfff,tr>>32&0xfff)
                    elif r in(6,7): T[r-6]=a
                    elif r==0: prim=a&0x7ff
                    elif r in(4,5) and prim&7>=3 and prim&7!=6 and prim&16 and not b>>47&1: C[T.get(prim>>9&1,0)]+=1
for a,c in C.most_common():
    tb,ps,cb=a&0x3fff,a>>20&63,a>>37&0x3fff
    print('%6d tris  tex %04x psm %02x %4dx%-4d %-9s clut %04x cpsm %02x csm%d csa %2d cld %d %s'%(c,tb,ps,1<<(a>>26&15),1<<(a>>30&15),up.get(tb,'NOT UP'),cb,a>>51&15,a>>55&1,a>>56&31,a>>61&7,up.get(cb,'NOT UP')))
