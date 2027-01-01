"""anycmd.py FLAG [PATTERN] -- every script command in saved states whose first or second argument is FLAG (hex), whatever the command: finds setters scenes.py and whosets.py do not know"""
import sys,glob,os,struct,time
from objs import load
f=int(sys.argv[1],16); fs=sorted(glob.glob(sys.argv[2] if len(sys.argv)>2 else 'run/*/last.rss'),key=os.path.getmtime,reverse=True); t=time.time(); seen={}; n=0
for p in fs:
    if time.time()-t>80: break
    try: d,w,F=load(p); room=w(w(0x37fe78)+4)&0x3ff
    except Exception: continue
    n+=1; D=bytes(d)
    for v in (f,0x10000|f):
        q=struct.pack('<I',v); i=D.find(q,0x380000)
        while i>=0:
            if i%4==0:
                for back in (1,2):
                    h=w(i-4*back); c=h&0x7fffffff; k=c>>8
                    if back<=k<=12 and 0<(c&255)<=0xff and c<0x1000 and (h>>31 or w(i+4*(k-back+1))&0x7fffff00<0x1000):
                        seen.setdefault((room,'%02x.%d'%(c&255,k),'%x'%v),[]).append((os.path.basename(os.path.dirname(p)),'%x'%i))
            i=D.find(q,i+1)
print(n,'of',len(fs),'states')
for k,v in sorted(seen.items()): print('room %x cmd %s value %s: %d, %s'%(k[0],k[1],k[2],len(v),' '.join('%s@%s'%x for x in v[:2])))
