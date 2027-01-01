"""flagrefs.py STATE FLAG|FROM-TO... -- every script command on the disc that names a flag, with its conditions (yes/NO in this state)"""
import sys,glob,os,struct
from objs import load
from rooms import room_of
d,w,F=load(sys.argv[1]); b0=w(0x37f850+0x164)+0x10; flag=lambda n:w(b0+4*(n>>5))>>(n&31)&1 if n<0x2000 else None
want=set()
for a in sys.argv[2:]: p=a.split('-'); want|=set(range(int(p[0],16),int(p[-1],16)+1))
print('on now:',' '.join('%x'%x for x in sorted(want) if flag(x)))
for f in sorted(glob.glob('path/to/extracted/kods/[01]*/0001_slz3_kods/00*_bin.bin')):
    b=open(f,'rb').read(); W=struct.unpack('<%dI'%(len(b)//4),b[:len(b)&~3]); conds=[]; i=3
    while i<len(W):
        h=W[i]; n=h>>8&255; a=W[i+1:i+1+n]; op=h&255
        if op==2 and len(a)==3: conds.append((i,i+1+(a[0]&0xffff),a[0]>>24,a[1],a[2]))
        if any(x in want for x in a):
            k=int(f.replace('\\','/').split('/')[-3][:4]); c=[x for x in conds if x[0]<i<x[1] and x[0]!=i]
            print('file %04d.%d room %x at %d op %02x'%(k,int(os.path.basename(f)[:4]),room_of(k),i,op),' '.join('%x'%x for x in a[:8]),'|',' '.join('%s%x%s'%({0x81:'on ',1:'off '}.get(x[2],'c%x/'%x[2]),x[3],(':yes' if flag(x[3])==(x[2]>>7) else ':NO') if x[2] in(1,0x81) else '/%x'%x[4]) for x in c[-6:]))
        i+=1+n
