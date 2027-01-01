"""doormap.py FROM TO [...] -- shortest way through doors between two rooms (hex room numbers), read from the disc's door lists; '-' as TO lists FROM's doors and who leads there"""
import sys,glob,os,struct
from rooms import room_of
from collections import deque
HERE=os.path.dirname(os.path.abspath(__file__))
R='path/to/extracted/kods/'
G={}; BACK=set(); SHUT={}
for k in glob.glob(R+'[01]*'):
    n=int(os.path.basename(k)[:4]); f=k+'/0000_slz3_RBAD.bin'
    if not os.path.exists(f): continue
    b=open(f,'rb').read(); c=struct.unpack_from('<I',b,8)[0] if len(b)>12 else 0
    if not 0<c<100 or 0x80+c*0x28>len(b): continue
    room=room_of(n)
    for i in range(c):
        v=struct.unpack_from('<4Q4BHBB',b,0x80+i*0x28)
        to=v[8]&0x3ff
        if not to: SHUT.setdefault((room,v[9]&0x3f),[]).extend(x for q,x in zip(v[4:8],v[:4]) if q==0x81 and x<0x4000)      # refused while this flag is on (a guard, a companion)
        if to: G.setdefault(room,[]).append((v[9]&0x3f,to,v[8]>>10,' '.join('%x:%x'%(q,x) for q,x in zip(v[4:8],v[:4]) if q or x)))
for r in list(G):                                    # rooms without a door list of their own: a door into them says at which of their doors one arrives, so that door leads back
    for d,t,e,c in list(G[r]):
        if t>0x220 and t not in G or t in BACK: BACK.add(t); G.setdefault(t,[]).append((e,r,d,'?'))
AVOID={int(x,16) for x in os.environ.get('AVOID','').split()}      # rooms the story keeps closed at the moment
NOW=set()
def closed(state):                                   # exits the story keeps shut in a saved state; way() leaves them out from then on
    from objs import load
    d,w,_=load(state); b=w(0x37f850+0x164); NOW.clear()
    NOW.update(k for k,l in SHUT.items() if any(w(b+0x10+(x>>5)*4)>>(x&31)&1 for x in l)); return NOW
if os.environ.get('CLOSED'): closed(os.environ['CLOSED'])      # CLOSED=STATE for the command line
def way(a,t):
    q=deque([a]); P={a:None}
    while q:
        r=q.popleft()
        for d,to,e,c in G.get(r,[]):
            if to not in P and to not in AVOID and (r,d) not in NOW: P[to]=(r,d,c); q.append(to)
    w=[]
    while t in P and P[t]: w.append((P[t][1],t,P[t][2])); t=P[t][0]
    return w[::-1]
if __name__=='__main__':
    print(len(G),'rooms',sum(map(len,G.values())),'doors')
    a=int(sys.argv[1],16)
    for t in sys.argv[2:]:
        if t=='-':
            print('from',[('door %d'%d,'%x'%to,c) for d,to,e,c in G.get(a,[])]); print('to',[('%x'%r,'door %d'%d,c) for r in G for d,to,e,c in G[r] if to==a]); continue
        t=int(t,16); w=way(a,t)
        print('%x:'%a,', '.join('door %d%s -> %x'%(d,' [%s]'%c if c else '',to) for d,to,c in w) if w else 'no way to %x'%t)
