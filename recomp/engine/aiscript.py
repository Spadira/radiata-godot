"""aiscript.py STATE.rss RUN.err ADDR -- a battle AI's script lines as a run with PS2X_CALLS=3d90d0,3e0000,3f5350 executed them
(count, address, operation, operands); ADDR = the brain object. The scripts' format: func_003D8E60."""
import sys,re,struct; from objs import load
d,w,F=load(sys.argv[1]); brain=int(sys.argv[3],16); base=None
T=((0,0x3f5380),(0x1000,0x3f54a0),(0x2000,0x3f5530),(0x3000,0x3f5760),(0xe000,0x3f5790))
ops={}; 
for l in open(sys.argv[2],errors='replace'):
    m=re.match(r'\[call\] (\w+) from 1425ec a0 (\w+) .*word (\w+)',l)
    if m and int(m[2],16)==brain: a=int(m[3],16)-4; ops.setdefault(a,[0,[]]); ops[a][0]+=1; last=a
CMP='== != <= < >= >'.split()
def var(a):
    k0,k1,k2=d[a],d[a+1],d[a+2]; return 'v%x.%x'%(k0,k1)+('' if k2==255 else '.bit%d'%k2)
def val(a,fl,b):
    if not fl&(1<<b): return var(a)
    return '%g'%F(a,1)[0] if fl&(1<<(b+1)) else ('%d'%struct.unpack('<i',d[a:a+4]) if w(a)>9999999 or w(a)<65536 else '%x'%w(a))
prev=None
for a in sorted(ops):
    op=w(a)&0xffff; f=d[a+2]; n=f&0x7f; fl=d[a+3]; p=a+4
    if f&0x80: fl|=(w(a+4)&0xffff)<<8; p+=4
    args=[p+4*i for i in range(n)]
    if op==0x1007: t='%s = %s %s %s'%(var(args[0]),var(args[1]),CMP[d[args[0]+3]] if d[args[0]+3]<6 else '?',val(args[2],fl,0) if len(args)>2 else '')
    elif op==0x1009: t='if %s%s goto +%x'%('not ' if fl&4 else '',val(args[1],fl,0),w(args[0]))
    elif op==0x1000: t='%s = %s'%(var(args[0]),val(args[1],fl,0))
    else: t=' '.join(val(x,fl,i) for i,x in enumerate(args))
    fn=next(w(tb+12*(op-o)+8) for o,tb in reversed(T) if op>=o)
    if prev is not None and a-prev>0x60: print()
    prev=a; print('%5d %x  %04x/%x fl %x  %s'%(ops[a][0],a,op,fn,fl,t))
