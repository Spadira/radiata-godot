"""vramwrites.py FILE.gs LO HI -- every upload and every drawing target that reaches the blocks LO..HI (hex), per vsync"""
import struct,sys
d=open(sys.argv[1],'rb').read(); LO,HI=int(sys.argv[2],16),int(sys.argv[3],16); hs,=struct.unpack_from('<I',d,4); ss,=struct.unpack_from('<I',d,12); p=8+hs+ss+8192
bb=tr=0; v=0; left=0; seen=set(); need=got=0; R={}
def rep(s):
    if s not in seen: seen.add(s); print('vsync',v,s)
def close():
    if need and got<need: print('vsync',v,'SHORT upload to %04x: got %d of %d bytes'%(bb>>32&0x3fff,got,need))
while p<len(d):
    t=d[p]; p+=1
    if t==1: p+=1; v+=1
    elif t==3: p+=8192
    elif t==2: p+=4
    elif t==0:
        s,=struct.unpack_from('<I',d,p+1); q=p+5; e=q+s; p=e
        if left: m=min(left,(e-q)//16); got+=m*16; q+=m*16; left-=m
        while q+16<=e:
            lo,hi=struct.unpack_from('<QQ',d,q); q+=16; nl=lo&0x7fff; fl=lo>>58&3; nr=(lo>>60&15) or 16
            if fl>=2: m=min(nl,(e-q)//16); got+=m*16; q+=m*16; left=nl-m; continue
            if fl==1: q+=(nl*nr+1)//2*16; continue
            RG=[hi>>(4*i)&15 for i in range(nr)]
            if 14 not in RG: q+=nl*nr*16; continue
            for l in range(nl):
                for r in RG:
                    if q+16>e: break
                    a,b=struct.unpack_from('<QQ',d,q); q+=16
                    if r==14:
                        x=b&0xff
                        if x==0x50: bb=a
                        elif x==0x52: tr=a
                        elif x==0x53:
                            close(); D=bb>>32&0x3fff; w,h=tr&0xfff,tr>>32&0xfff; ps=bb>>56&63; bits={0:32,1:32,2:16,0xa:16,0x13:8,0x1b:8,0x14:4,0x24:4,0x2c:4}.get(ps,32); need=w*h*bits//8 if a&3==0 else 0; got=0; n=max(need//256,1)
                            if D+n>LO and D<HI: rep('upload dir %d to %04x..%04x psm %02x bw %d %dx%d'%(a&3,D,D+n,ps,bb>>48&63,w,h))
                        elif x in(0x4c,0x4d):
                            f=(a&511)*32; bw=a>>16&63; rep('target %04x bw %d psm %02x mask %08x'%(f,bw,a>>24&63,a>>32))
                        elif x in(0x4e,0x4f): rep('zbuf %04x psm %x mask %d'%((a&511)*32,a>>24&15,a>>32&1))
                        elif x in(0x40,0x41) and a!=R.get(x): R[x]=a; rep('scissor %d..%d %d..%d'%(a&2047,a>>16&2047,a>>32&2047,a>>48&2047))
