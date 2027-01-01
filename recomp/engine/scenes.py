"""scenes.py STATE [SCENE...|from-to] -- every place in the scripts on the disc that names a scene (06, or any command with it as an argument), with ALL its conditions and whether each holds in this state"""
import sys,glob,os,struct
from objs import load
from rooms import room_of
d,w,F=load(sys.argv[1]); b0=w(0x37f850+0x164)+0x10; flag=lambda n:w(b0+4*(n>>5))>>(n&31)&1 if n<0x2000 else None
want=set()
for a in sys.argv[2:]:
    p=a.split('-'); want|=set(range(int(p[0],16),int(p[-1],16)+1))
for f in sorted(glob.glob('path/to/extracted/kods/[01]*/0001_slz3_kods/00*_bin.bin')):
    b=open(f,'rb').read(); W=struct.unpack('<%dI'%(len(b)//4),b[:len(b)&~3]); conds=[]; i=3
    while i<len(W):
        h=W[i]; n=h>>8&255; a=W[i+1:i+1+n]; op=h&255
        if op==2 and len(a)==3: conds.append((i,i+1+(a[0]&0xffff),a[0]>>24,a[1],a[2]))
        if op==6 and a and (a[0] in want):
            k=int(f.replace('\\','/').split('/')[-3][:4]); c=[x for x in conds if x[0]<i<x[1]]
            print('file %04d.%d room %x scene %x:'%(k,int(os.path.basename(f)[:4]),room_of(k),a[0]),' '.join('%s%x=%s'%({1:'on ',0:'off '}[(x[2]>>7)^(x[4]==0)] if x[2] in(1,0x81) and x[4]<2 else 'cond %x/'%x[2],x[3],('yes' if flag(x[3])==((x[2]>>7)^(x[4]==0)) else 'NO') if x[2] in(1,0x81) and x[4]<2 else '%x'%x[4]) for x in c))
        i+=1+n
