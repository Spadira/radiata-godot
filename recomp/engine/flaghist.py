"""flaghist.py FLAG[,FLAG...] PART PARTS -- all saved states in time order: when each story flag was on (first and last state, how many), plus the day; PART of PARTS splits the work"""
import sys,glob,os,time
from objs import load
FL=[int(x,16) for x in sys.argv[1].split(',')]; P,N=int(sys.argv[2]),int(sys.argv[3]); t=time.time()
fs=sorted(glob.glob('run/*/*.rss'),key=os.path.getmtime)[P::N]; R={f:[] for f in FL}; n=0; bad=0
for p in fs:
    if time.time()-t>85: print('OUT OF TIME after',n,'of',len(fs)); break
    n+=1
    try: d,w,F=load(p); b=w(0x37f850+0x164)+0x10; assert 0x400000<b<0x1f00000
    except Exception: bad+=1; continue
    for f in FL:
        if w(b+4*(f>>5))>>(f&31)&1: R[f].append((time.strftime('%d %H:%M',time.localtime(os.path.getmtime(p))),p[4:].replace(chr(92),'/'),'room %x'%(w(w(0x37fe78)+4)&0x3ff)))
print('part',P,n,'of',len(fs),'states,',bad,'without a game')
for f in FL:
    if R[f]: print('%x on in %d: first %s | last %s'%(f,len(R[f]),' '.join(R[f][0]),' '.join(R[f][-1])))
