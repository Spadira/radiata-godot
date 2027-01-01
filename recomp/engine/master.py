"""master.py STATE FLAG [WORDS] -- the game's master script in memory (it sets the story flags by flag and time of day), decoded around every mention of FLAG"""
import sys
from objs import load
d,w,F=load(sys.argv[1]); fl=int(sys.argv[2],16); N=int(sys.argv[3]) if len(sys.argv)>3 else 60
b=w(0x37f850+0x164)+0x10; on=lambda n:w(b+4*(n>>5))>>(n&31)&1
def t(v): return '%d:%02d'%(v//216000,v%216000//3600)
def dec(a,end):
    while a<end:
        h=w(a); n=h>>8&255; op=h&255
        if h==0 and w(a+8)<64 and w(a+4)>0x1000000 and w(a+4)<0x2000000: print('%x ---- script (kind %d)'%(a,w(a+8))); a+=16; continue
        x=[w(a+4+4*i) for i in range(min(n,8))]; s=' '.join('%x'%v for v in x)
        if op==5 and n==2: s='flag %x (now %s) arg %x   {%x}'%(x[0],'on' if on(x[0]) else 'off',x[1],h>>16)
        elif op==0x10 and n==1: s='%s flag %x'%('SET' if x[0]>>16&1 else 'clear',x[0]&0xffff)
        elif op==2 and n==3 and x[1] in(0x40000006,0x60000006): s='if time %02x len %x: %s  [%x]'%(x[0]>>24,x[0]&0xffff,t(x[2]),x[1])
        elif op==2 and n==3: s='if %02x len %x: %s %x'%(x[0]>>24,x[0]&0xffff,'%x (now %s)'%(x[1],'on' if x[1]<0x2000 and on(x[1]) else 'off'),x[2])
        elif op==6: s='play scene '+s
        elif op==1: s='jump %d'%((x[0]&0xffffff)-(0x1000000 if x[0]&0x800000 else 0))
        print('%x %s%02x.%d %s'%(a,'*' if h>>31 else ' ',op,n,s)); a+=4+4*n
if len(sys.argv)>4: dec(int(sys.argv[4],16),int(sys.argv[4],16)+4*N); sys.exit()
seen=0
for a in range(0x700000,0xb00000,4):
    if w(a)&0xffff==fl and w(a)>>16<4 and a>seen and w(a-4)&0x7fffffff in(0x110,0x10205):
        dec(a-4,a-4+4*N); seen=a+4*N; print('======')
        break
