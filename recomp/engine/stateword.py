"""stateword.py WORD[:WORD...][,WORD...] [PATTERN] -- which saved states hold a 4-byte word (hex) in memory: finds scripts that lie in no room file. WORD:WORD = one after the other, e.g. 80000110:112a8 = the command that sets flag 12a8 (also 110:112a8)."""
import sys,glob,os,struct,mmap,time
from objs import load
ws=[(x,b''.join(struct.pack('<I',int(y,16)) for y in x.split(':'))) for x in sys.argv[1].split(',')]; fs=sorted(glob.glob(sys.argv[2] if len(sys.argv)>2 else 'run/*/last.rss'),key=os.path.getmtime,reverse=True); t=time.time(); n=0; seen={}
for f in fs:
    if time.time()-t>75: break
    try: d,w,F=load(f); room=w(w(0x37fe78)+4)&0x3ff
    except Exception: continue
    n+=1; d=bytes(d)
    for x,p in ws:
        i=d.find(p); 
        while i>=0:
            if i%4==0: seen.setdefault((x,room),[]).append((f,'%x'%i))
            i=d.find(p,i+1)
print(n,'of',len(fs),'states read')
for (x,r),v in sorted(seen.items()): print('word %s room %x: %d finds, e.g. %s'%(x,r,len(v),' '.join('%s@%s'%q for q in v[:3])))
