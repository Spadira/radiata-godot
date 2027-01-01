"""ground.py STATE.rss [...] -- the ground as the game sees it under the leader: door number (100 more in front of a door), state word, direction, held buttons, flags the door scripts ask"""
import sys,os,math
from objs import load
for f in sys.argv[1:]:
    if not os.path.exists(f): print('no',f); continue
    d,w,F=load(f); m=w(0x37fe88); t=w(m,0x14); no=w(w(0x37f9b4),0x830)&0xffff; s=w(0x37f850+0x164); fl=lambda n:w(s+0x10+4*(n>>5))>>(n&31)&1
    for i in range(w(m,0x10)):
        o=t+i*0x80
        if w(o)&0xffff==no and w(o,4)==0 and w(o,0x5c):
            g=w(w(m,0x44)+0x1c0+4*i); q=F(w(o,0x5c)+0x30,4)
            print(f,'at %.0f %.0f %.0f'%F(w(o,0x5c)+0x20,3),'body %x'%g,'+4 %x'%w(g,4),'ground',' '.join('%08x'%w(g,0x10+4*k) for k in range(3)),'DOOR %d'%(w(g,0x10)>>16&255),'+c %x'%w(o,0xc),'yaw %.0f'%math.degrees(2*math.atan2(q[1],q[3])),'flags',[hex(n) for n in (0,3,4,5,0x63,0x37b,0x37c,0x394) if fl(n)],'9c4 %x'%(w(0x37f9c4)&1))
