"""nav.py ROOM X HEIGHT Z X HEIGHT Z -- way over the walkable floor (RLF2 on the disc) of a room (hex) from one point to another

RLF2: u32 magic, u16 sections, u16 points, u32 offset of the points (x, height, z, 1; or a normal, w 0), u32 offset of the door places.
Section from 0x10: u32, u16 triangles, u16 extra pairs, 0x28 bytes of bounds (centre, which the points are relative to; lowest, highest), then triangles (u16 a, b, c, normal, flags, kind: low byte = door number, or door + 100 in front of it) and the pairs."""
import os,sys,glob,struct,math,heapq
from rooms import file_of
R='path/to/extracted/kods/'
def floor(room):
    n=file_of(room); b=open(glob.glob(R+'%04d_*/000*_RLF2.bin'%n)[0],'rb').read()
    sec,pts,po,do=struct.unpack_from('<HHII',b,4); T=[]; o=0x10
    for k in range(sec):
        nt,ne=struct.unpack_from('<HH',b,o+4); c=struct.unpack_from('<3f',b,o+8); o+=0x30
        for i in range(nt):
            t=struct.unpack_from('<6H',b,o+12*i); T.append(([tuple(struct.unpack_from('<3f',b,po+16*j)[q]+c[q] for q in range(3)) for j in t[:3]],t[4],t[5],k))
        o+=nt*12+ne*4
    return T
def build(room,known={}):                            # kept: also so that the ids used below stay unique
    if room not in known: known[room]=join(room)
    return known[room]
def join(room):
    T=floor(room); tri=[t[0] for t in T]; N=[[] for _ in tri]; E=[]
    for k,t in enumerate(T):
        for a,b in ((0,1),(1,2),(2,0)):
            p,q=sorted((t[0][a],t[0][b])); m=tuple((p[i]+q[i])/2 for i in range(3)); E.append((round(m[0]/16),round(m[2]/16),k,p,q,m))
    G={}
    for e in E: G.setdefault(e[:2],[]).append(e)
    for x,z,k,p,q,m in E:
        if math.hypot(p[0]-q[0],p[2]-q[2])<=20: continue
        for i in (-1,0,1):
            for j in (-1,0,1):
                for _,_,l,r,s_,n in G.get((x+i,z+j),()):
                    if l!=k and max(min(math.dist(p,r),math.dist(p,s_)),min(math.dist(q,r),math.dist(q,s_)))<14: N[k].append((l,m))
    for x,z,k,p,q,m in E:                               # pieces whose edges are divided differently: the middle of the edge lies on the other piece
        c=[sum(v[i] for v in tri[k])/3 for i in range(3)]; d=math.hypot(m[0]-c[0],m[2]-c[2]) or 1; u=(m[0]+(m[0]-c[0])/d*12,m[2]+(m[2]-c[2])/d*12)
        for l,t in enumerate(T):
            if t[3]!=T[k][3] and inside(t[0],*u) and abs(level(t[0],*u)-m[1])<STEP: N[k].append((l,m)); N[l].append((k,m))
    for x,z,k,p,q,m in E:                               # edges nothing joins: walls and drops
        if math.hypot(p[0]-q[0],p[2]-q[2])>20 and not any(o==m for _,o in N[k]): WALLS.setdefault(id(tri),[]).append((p,q))
    return tri,N
WALLS={}; STEP=float(os.environ.get('NAVSTEP',12))
def close(tri,m,memo={}):                            # how much too close to a wall (he is about 40 wide)
    k=(id(tri),)+tuple(m)
    if k not in memo:
        d=70
        for p,q in WALLS.get(id(tri),()):
            if abs((p[1]+q[1])/2-m[1])>150: continue
            u,v=q[0]-p[0],q[2]-p[2]; t=max(0,min(1,((m[0]-p[0])*u+(m[2]-p[2])*v)/(u*u+v*v))); d=min(d,math.hypot(p[0]+t*u-m[0],p[2]+t*v-m[2]))
        memo[k]=(70-d)*4
    return memo[k]
def level(p,x,z):                                   # height of the triangle's plane at x, z
    (a,b,c),(d,e,f),(g,h,i)=p; n=(f-c)*(g-a)-(d-a)*(i-c)
    if abs(n)<1e-6: return b
    u=((z-c)*(g-a)-(x-a)*(i-c))/n; v=((x-a)*(f-c)-(z-c)*(d-a))/n
    return b+u*(e-b)+v*(h-b)
def inside(p,x,z):
    s=[(p[(i+1)%3][0]-p[i][0])*(z-p[i][2])-(p[(i+1)%3][2]-p[i][2])*(x-p[i][0]) for i in range(3)]
    return min(s)>=0 or max(s)<=0
def at(tri,x,y,z):
    def far(p):
        c=[sum(q[i] for q in p)/3 for i in range(3)]; h=sum(q[1] for q in p)/3
        d=0 if inside(p,x,z) else 40+min(math.hypot(x-(q[0]*u+r[0]*(1-u)),z-(q[2]*u+r[2]*(1-u))) for q,r in ((p[0],p[1]),(p[1],p[2]),(p[2],p[0])) for u in (0,.25,.5,.75,1))
        lo,hi=min(q[1] for q in p),max(q[1] for q in p); return d+3*max(0,lo-y,y-hi)
    return min(range(len(tri)),key=lambda i:far(tri[i])),min(far(p) for p in tri)
def low(tri,m,memo={}):                              # stairs or a landing less than a man's height above: hardly a way
    k=(id(tri),)+tuple(m)
    if k not in memo: memo[k]=400 if any(20<m[1]-level(t,m[0],m[2])<190 for t in tri if inside(t,m[0],m[2])) else 0
    return memo[k]
def marks(room):                                     # section 1 normally holds script spots only; in caves (58) nearly the whole floor lies there
    S=[t[3] for t in floor(room)]; return () if S.count(1)>S.count(0) else (1,)
def walls(room,known={}):                            # triangles with bit 80 are walls, niches and banks Jack slides along (he hardly ever arrives on one): dear, but not forbidden
    if room not in known: m=marks(room); known[room]={k for k,t in enumerate(floor(room)) if t[1]&0x80 and t[3] not in m}
    return known[room]
def exits(room,known={}):                            # triangle -> number of the door or passage that takes Jack out of the room there
    if room not in known: m=marks(room); known[room]={k:t[2]&255 for k,t in enumerate(floor(room)) if t[3] not in m and 0<t[2]&255<100}
    return known[room]
def traps(room,known={}):                            # sand falls at the end of the world (18a, sections 42-65): middle of the hole; the rim starts the pour, the hole carries Jack one ring down
    if room not in known:
        S={}
        for t in floor(room) if room==0x18a else ():
            if 42<=t[3]<=65 and t[1]<0x100: S.setdefault(t[3],([],[]))[t[1]&1].extend(t[0])
        known[room]=[(tuple((min(v[i] for v in l)+max(v[i] for v in l))/2 for i in range(3)),rim+l) for rim,l in S.values()]      # middle of the hole, all corners
    return known[room]
def way(room,a,b,bad=()):                            # bad: spots that could not be reached; something stands there that is not in the floor
    tri,N=build(room); W=walls(room); X=exits(room); s,ds=at(tri,*a); g,dg=at(tri,*b); mine=X.get(g); q=[(0,0,s,tuple(a),None)]; seen={}; n=0
    while q:
        f,c,t,p,prev=heapq.heappop(q)
        if t in seen: continue
        seen[t]=(p,prev)
        if t==g: break
        for u,m in N[t]:
            if u not in seen and not (room==0x18a and u in W): n+=1; d=c+math.dist(p,m)+3000*(u in W or (u in X and X[u]!=mine))+low(tri,m)+close(tri,m)+sum(1500 for v in bad if math.dist(v,m)<60); heapq.heappush(q,(d+math.dist(m,b),d,u,tuple(m),t))
    if g not in seen:                                # the goal stands on a piece nothing leads to: the nearest place beside it
        c=lambda t:min(math.dist(b,v) for v in list(tri[t])+[[sum(q[i] for q in tri[t])/3 for i in range(3)]])
        g=min(seen,key=c)
        if c(g)>160: return None,(ds,dg,len(tri),len(seen))
    out=[tuple(b)]; t=g
    while seen[t][1] is not None: out.append(seen[t][0]); t=seen[t][1]
    return out[::-1],(ds,dg,len(tri),len(seen))
if __name__=='__main__':
    v=[float(x) for x in sys.argv[2:8]]; w,i=way(int(sys.argv[1],16),v[:3],v[3:]); print('off the floor by %.0f / %.0f; %d triangles, %d seen'%i)
    if w: print(len(w),'points:',' '.join('(%.0f %.0f %.0f)'%p for p in w))
    else: print('no way')
