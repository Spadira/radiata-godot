"""persons.py STATE [ALL] -- people who have something new to say: the library of person scripts (disc block 0183, one script per person) tests story flags; lists everyone with a tested flag that is on now, and where he is. Some chapters begin only by talking to someone (Mikey, flag 1171)"""
import sys,glob,struct,os
from objs import load
from collections import Counter
d,w,F=load(sys.argv[1]); b0=w(0x37f850+0x164)+0x10; on=lambda n:w(b0+4*(n>>5))>>(n&31)&1
R={}; uses=Counter()
for f in sorted(glob.glob('path/to/extracted/kods/0183_lba1113275/0*_bin.bin')):
    b=open(f,'rb').read(); W=struct.unpack('<%dI'%(len(b)//4),b[:len(b)&~3]); i=3; t=[]; who=set()
    while i<len(W):
        x=W[i]; c=x>>8&255; op=x&255
        if x&0x7fffffff==0xf or c>70: i+=1; continue
        a=W[i+1:i+1+c]
        if op==0xc0 and c==2: who.add(a[0])
        if op==2 and c==3 and a[0]>>24&127==1 and 1<a[1]&0xffff<0x1800: t.append((a[1],a[2]))
        i+=1+c
    R[int(os.path.basename(f)[:4])]=(who,t)
    uses.update({q for q,_ in t})
for n,(who,t) in R.items():
    t=[x for x in dict.fromkeys(q for q,_ in t) if x<0x1800 and (on(x) or 'ALL' in sys.argv)]
    t=[x for x in t if uses[x]<6 and not 0x3e8<=x<0x424]                                 # flags many people test are the hour or the side of the war; 3e8-423 are chapters long past
    if t and who: print('script %d person %s: %s'%(n,'/'.join('%x'%x for x in sorted(who)),' '.join('%x'%x for x in t)))
