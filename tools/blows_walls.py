"""blows_walls.py : how deep the original's fighters stand in walls and in each other, in every recording run/*.fr that has its json with the room.
The same measure as blows_long.gd: a wall counts from its front; depth = radius - distance to it.
Reads run/NAME.fr with run/NAME.json (or .br.json) of the folder it is started in, and data/battle/radius.json and data/rooms/ID/walk.json. Writes nothing: prints how often, and the deepest case of each kind."""
import pickle,json,glob,os,math,collections
D=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','data')+'/'; rad=json.load(open(D+'battle/radius.json'))
# distance of the point p from the line between a and b, all as (x, z)
def seg(p,a,b):
    ax,az=a;bx,bz=b;dx,dz=bx-ax,bz-az;l=dx*dx+dz*dz
    t=0 if l==0 else max(0,min(1,((p[0]-ax)*dx+(p[1]-az)*dz)/l)); return math.hypot(p[0]-ax-t*dx,p[1]-az-t*dz)
tot=collections.Counter(); worst={}
for f in sorted(glob.glob('run/*.fr')):
    j=f[:-3]+'.json'
    if not os.path.exists(j): j=f[:-3]+'.br.json'
    if not os.path.exists(j): continue
    J=json.load(open(j))
    if not isinstance(J,dict) or 'room' not in J: continue
    try: R=pickle.load(open(f,'rb'))
    except Exception: continue
    if not isinstance(R,list) or not isinstance(R[0],dict) or not isinstance(R[0].get('who'),dict): continue
    W=[w for p in json.load(open(D+'rooms/%s/walk.json'%J['room']))['floor'] if p['layer']==0 and not p['off'] for w in p['walls']]
    for i,r in enumerate(R):
        P={}
        for k,o in r['who'].items():
            who=k.split('#')[0]; info=J.get('who',{}).get(k,{}) if isinstance(J.get('who'),dict) else {}
            rr=rad.get(who,{}).get(str(info.get('model',1)),0) or next(iter(rad.get(who,{'1':0}).values()))
            x,y,z=o['at']
            if x!=x: continue
            P[k]=(x,z,rr); tot['records']+=1
            T=o.get('throw',b''); st=T[0x84] if len(T)>0x88 else 0; mo=o.get('motion',-1)
            for w in W:
                nx,nz=w[1]-w[3],w[2]-w[0]
                if nx*(x-w[0])+nz*(z-w[1])>0:
                    d=rr-seg((x,z),(w[0],w[1]),(w[2],w[3]))
                    if d>3:
                        tot['in a wall']+=1; tot['in a wall, thrown']+=st!=0
                        if d>worst.get('wall',(0,))[0]: worst['wall']=(round(d,1),rr,os.path.basename(f),i,k,'throw state %d motion %s'%(st,mo))
                        break
        ks=sorted(P)
        for a in range(len(ks)):
            for b in range(a+1,len(ks)):
                A,B=P[ks[a]],P[ks[b]]; d=A[2]+B[2]-math.hypot(A[0]-B[0],A[1]-B[1])
                if d>12:
                    tot['in each other']+=1
                    if d>worst.get('body',(0,))[0]: worst['body']=(round(d,1),A[2]+B[2],os.path.basename(f),i,ks[a],ks[b])
    tot['files']+=1
print(dict(tot)); print(worst)
