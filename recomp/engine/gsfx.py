"""gsfx.py FILE.gs FRAME -- sprites (screen effects) and strip counts of one vsync, in order, with frame, texture, alpha, test, colour"""
import struct,sys
d=open(sys.argv[1],'rb').read(); want=int(sys.argv[2]); hs,=struct.unpack_from('<I',d,4); ss,=struct.unpack_from('<I',d,12); p=8+hs+ss+8192; R={}; v=0; last=None; cnt=0; out=[]
f32=lambda x: struct.unpack('<f',struct.pack('<I',x&0xffffffff))[0]
def key():
    c=R.get(0,0)>>9&1; fr=R.get(0x4c+c,0); t=R.get(6+c,0); a=R.get(0x42+c,0); te=R.get(0x47+c,0); pr=R.get(0,0)
    s='prim %d%s%s%s F %04x/%d/%02x m%08x'%(pr&7,'T' if pr&16 else '-','F' if pr&32 else '-','A' if pr&64 else '-',(fr&511)*32,fr>>16&63,fr>>24&63,fr>>32)
    if pr&16: s+=' T %04x/%d/%02x %dx%d fx%d%s'%(t&0x3fff,t>>14&63,t>>20&63,1<<(t>>26&15),1<<(t>>30&15),t>>35&3,'c' if t>>34&1 else '')
    if pr&64: s+=' A %d%d%d%d fix %02x'%(a&3,a>>2&3,a>>4&3,a>>6&3,a>>32&255)
    return s+' test %05x z %s'%(te&0x7ffff,'%x'%(R.get(0x4e+c,0)>>32&1))
ver=[]
def kick(xy,draw):
    global last,cnt,ver
    ty=R.get(0,0)&7; ver.append(xy)
    k=key()
    if k!=last:
        if last: out.append((last,cnt,info))
        last=k; cnt=0
    if draw: cnt+=1
    if ty==6 and len(ver)>=2:
        c=R.get(0,0)>>9&1; o=R.get(0x18+c,0); ox,oy=(o&0xffff)/16,(o>>32&0xffff)/16; a,b=ver[-2:]; globals()['info']='(%.1f,%.1f)-(%.1f,%.1f) rgba %08x uv %x %x'%(a[0]-ox,a[1]-oy,b[0]-ox,b[1]-oy,R.get(1,0)&0xffffffff,a[2],b[2]); ver=[]
info=''
def wr(r,x):
    global ver
    if r in(4,5,0xc,0xd):
        kick(((x&0xffff)/16,(x>>16&0xffff)/16,R.get(3,0)),r<8)
    else:
        R[r]=x
        if r==0: ver=[]
def reg_state():
    b=8+hs+4
    for i,r in enumerate((0,0x1a,0x1c,0x22,0x3b,0x3d,0x44,0x45,0x46,0x49)): R[r]=struct.unpack_from('<Q',d,b+i*8)[0]
    for c in range(2):
        for i,r in enumerate((0x18,6,0x14,8,0x34,0x36,0x40,0x42,0x47,0x4a,0x4c,0x4e)): R[r+c]=struct.unpack_from('<Q',d,b+120+(c*12+i)*8)[0]
reg_state()
while p<len(d) and v<=want:
    t=d[p]; p+=1
    if t==1: p+=1; v+=1
    elif t==3: p+=8192
    elif t==2: p+=4
    elif t==0:
        s,=struct.unpack_from('<I',d,p+1); q=p+5; e=q+s; p=e
        if v!=want and v!=want-1: continue
        while q+16<=e:
            lo,hi=struct.unpack_from('<QQ',d,q); q+=16; nl=lo&0x7fff; fl=lo>>58&3; nr=(lo>>60&15) or 16
            if fl>=2: q+=nl*16; continue
            if lo>>46&1 and nl and fl==0: wr(0,lo>>47&0x7ff)
            D=[hi>>(4*i)&15 for i in range(nr)]
            if fl==1:
                for i in range(nl*nr): wr(D[i%nr],struct.unpack_from('<Q',d,q+i*8)[0])
                q+=(nl*nr+1)//2*16; continue
            for l in range(nl):
                for r in D:
                    a,b=struct.unpack_from('<QQ',d,q); q+=16
                    if r==14: wr(b&0x7f,a)
                    elif r==0: wr(0,a&0x7ff)
                    elif r==1: R[1]=(a&255)|(a>>24&0xff00)|(b&255)<<16|(b>>8&0xff000000)
                    elif r==3: R[3]=(a&0x3fff)|(a>>16&0x3fff0000)
                    elif r in(4,5): wr(r if not b>>47&1 else r+8,(a&0xffff)|(a>>16&0xffff0000))
                    elif r<14 and r not in(2,10): wr(r,a)
        if v==want-1: out.clear()
out.append((last,cnt,info))
prev=None
for k,c,i in out: print(c,k,i if k.startswith('prim 6') else '')
