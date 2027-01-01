"""open_scenes.py STATE [OLDSTATE] -- every 'play scene' in any script of any room whose flag conditions hold (needed flags may be none); with OLDSTATE only those that did not hold there"""
import sys,glob,os,struct
from objs import load
from rooms import room_of
def flags(s):
    d,w,F=load(s); b=w(0x37f850+0x164)+0x10; v=[w(b+4*i) for i in range(0x1800>>5)]; return lambda n:n<0x1800 and v[n>>5]>>(n&31)&1
S=[flags(s) for s in sys.argv[1:3]]; hits=0
for f in sorted(glob.glob('path/to/extracted/kods/[01]*/0001_slz3_kods/00*_bin.bin')):
    b=open(f,'rb').read(); W=struct.unpack('<%dI'%(len(b)//4),b[:len(b)&~3]); conds=[]; i=3
    while i<len(W):
        h=W[i]; n=h>>8&255; a=W[i+1:i+1+n]
        if h&255==2 and len(a)==3: conds.append((i,i+1+(a[0]&0xffff),a[0]>>24,a[1],a[2]))
        if h&255==6 and a:
            c=[x for x in conds if x[0]<i<x[1]]; fl=lambda x: x[2] in(1,0x81) and x[4]<2; need=[x[3] for x in c if fl(x) and (x[2]>>7)^(x[4]==0)]; no=[x[3] for x in c if fl(x) and not (x[2]>>7)^(x[4]==0)]; oth=[x for x in c if not fl(x)]
            ok=[all(F(x) for x in need) and not any(F(x) for x in no) for F in S]
            if ok[0] and (len(ok)<2 or not ok[1]):
                k=int(f.replace('\\','/').split('/')[-3][:4]); hits+=1
                print('file %04d.%d room %x scene %x needs %s not %s other %s'%(k,int(os.path.basename(f)[:4]),room_of(k),a[0],['%x'%x for x in need],['%x'%x for x in no],['%x:%x:%x'%x[2:] for x in oth][:6]))
        i+=1+n
print(hits,'scenes')
