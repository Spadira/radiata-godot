"""fighters.py STATE.rss [...] -- the fighters of a battle: record, body (m70), mind (m58), flags; vtables name the classes"""
import sys; from objs import load
import numpy as np
for f in sys.argv[1:]:
    d,w,F=load(f); m=w(0x37fe88); t=w(m,0x14); n=w(m,0x10); a=np.frombuffer(d,'<u4'); print('==',f)
    for o in range(t,t+0x80*n,0x80):
        if not w(o): continue
        for k in np.nonzero(a==o)[0]:
            e=int(k)*4-0xa4
            if e<0x41b000: continue
            p,q=w(e,0x58),w(e,0x70)
            if not(0x500000<p<0x2000000 and 0x500000<q<0x2000000): continue
            vp=[w(p,j) for j in(0,4)]; vq=[w(q,j) for j in (0,4)]
            print('id %x E %x hi %x fl ae %x af %x mind %x vt %s body %x vt %s'%(w(o),e,w(e,0x10)&0xff,w(e,0xac)>>16&0xff,w(e,0xac)>>24,p,['%x'%x for x in vp],q,['%x'%x for x in vq]))
