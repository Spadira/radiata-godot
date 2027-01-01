"""mscript.py STATE ADDRESS... -- the master script around a command in memory (hex address), decoded from its beginning up to there: waits, conditions with their value now, flags, scenes"""
import sys
from objs import load
d,w,F=load(sys.argv[1]); b=w(0x37f850+0x164)+0x10; on=lambda n:w(b+4*(n>>5))>>(n&31)&1
names={0x40000006:'time',0x60000006:'time'}
for a in sys.argv[2:]:
    e=int(a,16); s=e
    while s>e-0x700 and w(s)&0xffffff!=0x445645 and w(s)!=0x1445645: s-=4
    print('== %x, script begins %x: %x %x'%(e,s,w(s+4),w(s+8))); i=s+12; n=0
    while i<=e+24 and n<70:
        h=w(i); k=h>>8&0x7fffff; op=h&255; x=[w(i+4+4*j) for j in range(min(k,6))]; n+=1
        t=''
        if op==2 and k==3:
            c=x[0]>>24&127; inv='NOT ' if x[0]>>31 else ''
            if c==1: g=x[1]>>16&15; v=sum(on((x[1]&0xffff)+j)<<j for j in range(g+1)); t='jump %x if %sflag %x%s == %x {now %x}'%(x[0]&0xffff,inv,x[1]&0xffff,'/%d'%g if g else '',x[2],v)
            elif x[1] in names: t='jump %x if %stime(%x) %.1f h'%(x[0]&0xffff,inv,c,x[2]/216000)
            elif c==12: t='jump %x if %sroom %x'%(x[0]&0xffff,inv,x[2])
            else: t='jump %x if %skind %x: %x , %x'%(x[0]&0xffff,inv,c,x[1],x[2])
        elif op==5: t='WAIT '+' '.join('%x'%y for y in x)+(' {now %d}'%on(x[0]) if k==2 and x[0]<0x2000 else '')
        elif op==0x10: t=('SET ' if x[0]>>16&1 else 'clear ')+'%x'%(x[0]&0xffff)
        elif op==6: t='SCENE %x'%x[0]
        if t or op in(0x14,0x15,0x20): print('  %5d %s'%((i-s)//4,t or '%02x: '%op+' '.join('%x'%y for y in x)))
        i+=4+4*k
