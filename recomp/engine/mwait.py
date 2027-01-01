"""mwait.py STATE [OLD | ALL] -- what the master script in memory is waiting for: every script there that starts with 'wait for flag F' (05) where F is on now, with the flags it will set; the day countdown (698-69b), time and room. With OLD only the flags that were off there"""
import sys
from objs import load
def st(p):
    d,w,F=load(p); b=w(0x37f850+0x164)+0x10; return w,(lambda n:w(b+4*(n>>5))>>(n&31)&1),w(b-8)
w,on,T=st(sys.argv[1]); old=st(sys.argv[2])[1] if len(sys.argv)>2 and sys.argv[2]!='ALL' else None
print('room %x, %.1f h, day %d, countdown %d'%(w(w(0x37fe78)+4)&0x3ff,T%5184000/216000,T//5184000,sum(on(0x698+i)<<i for i in range(4))))
a=0x700000; seen=set()
while a<0xb00000:
    h=w(a)
    if h&0xffff==0x205 and w(a+8)==0 and 0x100<=w(a+4)<0x2000 and w(a+4) not in seen:
        f=w(a+4); i=a; S=[]; C=[]
        for _ in range(60):
            h=w(i); n=h>>8&255; op=h&255
            if (h&0x7ffe0000) or n>70 or op>0x90 or (h==0 and i>a): break
            x=[w(i+4+4*k) for k in range(min(n,4))]
            if op==0x10 and n==1: S.append(('+' if x[0]>>16&1 else '-')+'%x'%(x[0]&0xffff))
            if op==2 and n==3:
                k=x[0]>>24&127
                if x[1] in(0x40000006,0x60000006): C.append('time %d:%02d'%(x[2]//216000,x[2]%216000//3600))
                elif k==1: C.append('%s%x%s%x'%('' if x[0]>>31 else 'not ',x[1]&0xffff,'/%d='%(x[1]>>16&15) if x[1]>>16&15 else '=',x[2]))
                elif k==12: C.append('room %x'%x[2])
            i+=4+4*n
        seen.add(f)
        if (on(f) or 'ALL' in sys.argv) and S and (old is None or not old(f)): print('%x waits on %x (%s): %s -> %s'%(a,f,'on' if on(f) else 'off',', '.join(C[:9]),' '.join(S[:8])))
    a+=4
