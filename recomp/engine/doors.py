"""doors.py [-v] STATE... -- the doors of the loaded area: number, destination room (disc file: rooms.py), entry point, conditions (kind:value, kind bit 7 inverts)"""
import sys,struct
from objs import load
from rooms import file_of
def doors(f):
    d,w,F=load(f); s=w(0x37fe78); l=w(s,0x14); n=w(l,8) if l else 0; e=w(l,12) if l else 0
    out=[]
    for i in range(n if n<200 else 0):
        b=d[(e+i*0x28)&0x1ffffff:][:0x28]; v=struct.unpack('<4Q4BHBB',b)
        out.append((v[9]&0x3f,v[8]&0x3ff,v[8]>>10,v[10],[(k,x) for k,x in zip(v[4:8],v[:4]) if k or x],b))
    return w(s,4)&0x3ff,l,e,out
if __name__=='__main__':
    for f in sys.argv[1:]:
        r,l,e,o=doors(f); print(f,'room %x list %x at %x'%(r,l,e))
        for a,to,en,m,c,b in o: print('   door %2d -> room %3x (file %04d) entry %d kind %d'%(a,to,file_of(to),en,m),' '.join('%x:%x'%x for x in c))
def place(d,w,i):
    """where door/entry i stands: x, height, z, angle (None if the area has none)"""
    s=w(0x37fe78); t=w(s,0x18); h=w(t,0x30) if t else 0
    if not h or not w(h,12): return None
    v=(h+w(h,12))&0x1ffffff
    if i>=w(v): return None
    x,y,z,f,a=struct.unpack_from('<3hHh',d,v+8+12*i)
    return None if f&0x8000 else (x,y,z,a*360//4096)
if __name__=='__main__':
    for f in sys.argv[1:]:
        d,w,F=load(f); print('places',f)
        for i in sorted({q[0] for q in doors(f)[3]}): print('   door %2d'%i,place(d,w,i),'inner side',place(d,w,i+0xfa))
