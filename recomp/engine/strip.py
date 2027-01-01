"""strip.py STATE.rss [...] -- where the leader stands, which door strip the game sees under him, and what the floor on the disc says there"""
import sys,os,nav
from objs import load
def inside(p,t):
    s=[(b[0]-a[0])*(p[2]-a[2])-(b[2]-a[2])*(p[0]-a[0]) for a,b in zip(t,t[1:]+t[:1])]; return min(s)>=0 or max(s)<=0
for f in sys.argv[1:]:
    if not os.path.exists(f): print('no',f); continue
    d,w,F=load(f); m=w(0x37fe88); t=w(m,0x14); no=w(w(0x37f9b4),0x830)&0xffff; room=w(w(0x37fe78)+4)&0x3ff
    for i in range(w(m,0x10)):
        o=t+i*0x80
        if w(o)&0xffff==no and w(o,4)==0 and w(o,0x5c):
            p=F(w(o,0x5c)+0x20,3); print(f,'room %x'%room,'at %.1f %.1f %.1f'%p,'floor:',[('flags %x kind %x sec %d'%(q[1],q[2],q[3]),'y %.0f'%q[0][0][1]) for q in nav.floor(room) if inside(p,q[0])])
