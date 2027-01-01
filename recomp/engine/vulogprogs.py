"""vulogprogs.py LOG... -- how many recorded VU1 runs (PS2X_VU1LOG) belong to which program image, and which translated file that is"""
import sys, struct, glob, os, collections
def body(b): return b[:0x3f90]
gen={body(open(f,'rb').read()):os.path.basename(f)[:-4] for f in glob.glob('vunative/gen/????????.bin')}
for log in sys.argv[1:]:
    d=open(log,'rb').read(); p=0; n=collections.Counter()
    while p+32<=len(d):
        m,pc,top,itop,h,st,pk,_=struct.unpack_from('<8I',d,p)
        if m!=0x52315556: print('bad record at',p); break
        n[h]+=1; p+=32+2*(st+16384)+pk
    for h,c in n.most_common():
        f=os.path.join(os.path.dirname(log),'vu1code_%08x.bin'%h); print('%08x %5d runs -> %s'%(h,c,gen.get(body(open(f,'rb').read()),'NOT TRANSLATED') if os.path.exists(f) else 'image missing'))
