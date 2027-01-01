"""objs.py STATE.rss [...] -- the characters and objects of the scene manager: id, place, model (m58), transform (m5c), animation (m74)"""
import struct,sys
def load(f):
    d=open(f,'rb').read()[0x1c:0x1c+(32<<20)]; return d,(lambda a,k=0:struct.unpack_from('<I',d,(a+k)&0x1fffffc)[0]),(lambda a,n:struct.unpack_from('<%df'%n,d,a&0x1fffffc))
if __name__=='__main__':
    for f in sys.argv[1:]:
        d,w,F=load(f); m=w(0x37fe88); t=w(m,0x14); print(f,'manager %x count %d'%(m,w(m,0x10)))
        for i in range(min(w(m,0x10),196)):
            o=t+i*0x80
            if w(o): q=w(o,0x5c); print('  %2d id %4x/%2x at %x flags %x model %x xf %x anim %x at'%(i,w(o),w(o,4),o,w(o,8),w(o,0x58),q,w(o,0x74)),['%.0f'%x for x in F(q+0x20,3)] if q else '')
