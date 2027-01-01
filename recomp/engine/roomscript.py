"""roomscript.py STATE ROOM [NUMBER...] -- all scripts of a room (hex) as they lie on the disc, decoded; conditions with their value in this saved state"""
import sys,glob,os,struct
from objs import load
from rooms import file_of
d,w,F=load(sys.argv[1]); b0=w(0x37f850+0x164)+0x10; flag=lambda n:w(b0+4*(n>>5))>>(n&31)&1 if n<0x2000 else '?'
v0=w(0x37f9b4)+0x410; only={int(x) for x in sys.argv[3:]}
fl=lambda x: struct.unpack('<f',struct.pack('<I',x))[0]
def show(x): return '%.6g'%fl(x) if 0x3a000000<x<0x4a000000 or 0xba000000<x<0xca000000 else '%x'%x
for f in sorted(glob.glob('path/to/extracted/kods/%04d_*/0001_slz3_kods/*'%file_of(int(sys.argv[2],16)))):
    k=os.path.basename(f)[:4]; k=int(k) if k.isdigit() else -1
    if k<0: continue
    b=open(f,'rb').read()
    if only and k not in only: continue
    W=struct.unpack('<%dI'%(len(b)//4),b[:len(b)&~3]); print('==== %s %d words: %s'%(os.path.basename(f),len(W),' '.join('%x'%x for x in W[:3]))); i=3
    while i<len(W):
        h=W[i]; n=h>>8&255; op=h&255; a=W[i+1:i+1+n]; s=' '.join(show(x) for x in a)
        if op==2 and n==3:
            t=a[0]>>24; k2=t&0x7f; val=flag(a[1]&0xffff) if k2==1 else w(v0+4*(a[1]&0xffff)) if k2==2 else ''
            s='unless/if kind %02x skip %x: %x against %x   {now %s}'%(t,a[0]&0xffff,a[1],a[2],val)
        elif op==5 and n==2: s='flag %x arg %x {now %s}'%(a[0],a[1],flag(a[0]&0xffff))
        elif op==0x10 and n==1: s='%s flag %x'%('SET' if a[0]>>16&1 else 'clear',a[0]&0xffff)
        elif op==6: s='SCENE '+s
        print('%4d %s%02x.%d %s'%(i,'*' if h>>31 else ' ',op,n,s)); i+=1+n
