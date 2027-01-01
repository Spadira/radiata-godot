"""who.py STATE... -- everybody in the room with a position"""
import sys
from objs import load
for st in sys.argv[1:]:
    d,w,F=load(st); m=w(0x37fe88); t=w(m+0x14); r=[]
    for i in range(w(m+0x10)):
        o=t+0x80*i; p=w(o+0x5c)
        if w(o) and p:
            v=[round(x) for x in F(p+0x20,3)]
            if any(v): r.append('%x %s'%(w(o),v))
    print(st,'; '.join(r))
