"""oddgs.py FILE.gs -- per vsync: display registers when they change, unknown GS registers, uploads that are cut short, frame buffers seen for the first time, and packet sizes"""
import struct,sys
d=open(sys.argv[1],'rb').read(); hs,=struct.unpack_from('<I',d,4); ss,=struct.unpack_from('<I',d,12); p=8+hs+ss+8192
known=set(range(0,0x0b))|{0xc,0xd,0xf,0x14,0x15,0x16,0x17,0x18,0x19,0x1a,0x1b,0x1c,0x22,0x34,0x35,0x36,0x37,0x3b,0x3d,0x3f,0x40,0x41,0x42,0x43,0x44,0x45,0x46,0x47,0x48,0x49,0x4a,0x4b,0x4c,0x4d,0x4e,0x4f,0x50,0x51,0x52,0x53,0x54,0x60,0x61,0x62}
v=0; left=0; disp=None; seen=set(); pk=0; shown=0
def say(*a):
    global shown
    shown+=1
    if shown<60: print('vsync',v,'packet',pk,*a)
while p<len(d):
    t=d[p]; p+=1
    if t==1: p+=1; v+=1; pk=0
    elif t==3:
        r=d[p:p+8192]; p+=8192; x=tuple(struct.unpack_from('<Q',r,o)[0] for o in (0,0x70,0x80,0x90,0xa0))
        if x!=disp:
            if disp is None or len({x,disp})>1 and x not in seen: say('display',' '.join('%x'%y for y in x)); seen.add(x)
            disp=x
    elif t==2: p+=4
    elif t==0:
        s,=struct.unpack_from('<I',d,p+1); q=p+5; e=q+s; p=e; pk+=1; start=q
        if left: m=min(left,(e-q)//16); q+=m*16; left-=m
        while q+16<=e:
            at=q; lo,hi=struct.unpack_from('<QQ',d,q); q+=16; nl=lo&0x7fff; fl=lo>>58&3; nr=(lo>>60&15) or 16
            if lo>>16&0x3fffffff and lo>>16&0x3fffffff!=0x10000000>>0 and nl and (lo>>16&0xfffffff): say('ODD TAG %016x %016x at %x of %x'%(lo,hi,at-start,s)); q=e; break
            if fl>=2: m=min(nl,(e-q)//16); q+=m*16; left=nl-m; continue
            if fl==1: q+=(nl*nr+1)//2*16; continue
            R=[hi>>(4*i)&15 for i in range(nr)]
            if 14 in R:
                for l in range(nl):
                    for r in R:
                        if q+16>e: break
                        a,b=struct.unpack_from('<QQ',d,q); q+=16
                        if r==14:
                            y=b&0xff
                            if y not in known: say('UNKNOWN REG %02x = %016x at %x of %x'%(y,a,q-16-start,s))
                            elif y in(0x4c,0x4d) and ('f',a&0xffffffff) not in seen: seen.add(('f',a&0xffffffff)); say('frame %04x bw %d psm %02x'%((a&511)*32,a>>16&63,a>>24&63))
                            elif y==0x50 and ('b',a>>32) not in seen and v>0: seen.add(('b',a>>32)); say('upload target %04x psm %02x bw %d'%(a>>32&0x3fff,a>>56&63,a>>48&63))
            else: q+=nl*nr*16
print(shown,'findings',v,'vsyncs')
