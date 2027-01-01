# memat.py STATE ADDRESS LINES -- words of a saved state at an address (hex), and the heap block they belong to
import sys; sys.path.insert(0,'.')
import objs,numpy as np
a=np.frombuffer(objs.load(sys.argv[1])[0],'<u4'); p=int(sys.argv[2],16)//4
for r in range(p,p+int(sys.argv[3])*4,4): print('%x: %s'%(r*4,' '.join('%08x'%x for x in a[r:r+4])))
h=np.nonzero(a[:p]==0x4d655279)[0][-1]; h=int(h)*4-0x1c; print('block %x size %x'%(h,a[h//4]))
