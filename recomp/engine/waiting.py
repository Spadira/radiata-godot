"""waiting.py STATE [all] -- area scripts on the disc that would play a scene now: every 'play scene' (06) whose flag conditions hold in this state and that needs at least one flag to be on"""
import sys,glob,os,struct
from objs import load
from rooms import room_of
R='path/to/extracted/kods/'
d,w,F=load(sys.argv[1]); base=w(w(0x37f850+0x164))if 0 else w(0x37f850+0x164)+0x10
def flag(n): return w(base+4*(n>>5))>>(n&31)&1
def cmds(W,i):
    while i<len(W):
        h=W[i]; n=h>>8&0xff; yield i,h&0xff,W[i+1:i+1+n]; i+=1+n
hits=[]
for k in sorted(glob.glob(R+'[01]*')):
    f=k+'/0001_slz3_kods/0000_bin.bin'
    if not os.path.exists(f): continue
    b=open(f,'rb').read(); W=struct.unpack('<%dI'%(len(b)//4),b[:len(b)&~3])
    conds=[]; area=next((W[i+2] for i in range(len(W)-2) if W[i]==0xf10),0)
    for i,op,a in cmds(W,3):
        if op==2 and len(a)==3: conds.append((i,i+1+(a[0]&0xffff),a[0]>>24,a[1],a[2]))
        if op==6 and a:
            c=[x for x in conds if x[0]<i<x[1]]; need=[x for x in c if x[2]==0x81 and x[4]==1]; no=[x for x in c if x[2]==1 and x[4]==1]; other=[x for x in c if x not in need and x not in no]
            ok=all(flag(x[3]) for x in need) and not any(flag(x[3]) for x in no)
            if (ok and need) or 'all' in sys.argv: n=int(os.path.basename(k)[:4]); hits.append((n,area,a[0],[('%x'%x[3]) for x in need],['%x'%x[3] for x in no],['%x:%x:%x'%x[2:] for x in other]))
for n,area,s,need,no,o in hits: print('file %04d room %x area %x scene %x needs %s not %s other %s'%(n,room_of(n),area,s,need,no,o))
print(len(hits),'scenes; check: flag 1224 =',flag(0x1224),'1187 =',flag(0x1187))
