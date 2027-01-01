"""hits.py RUN... | STATE.rss... -- checks the damage formula (radiata-decomp/docs/damage.md).
States: the computed values of all fighters against the attributes they come from. Runs: every hit that was logged against the range the formula gives.
Such a run: python walk.py run/evbd1/look.rss TAG "lead FF 80 12 stop,fight 6,save f1,fight 6,save f2" 60 PS2X_CALLS=387fe0,3aefd4,37f328,400000"""
import re,sys,glob
from objs import load
import numpy as np
def fighters(f):
    d,w,F=load(f); a=np.frombuffer(d,'<u4'); m=w(0x37fe88); t=w(m,0x14); n=w(m,0x10); s=lambda x:(lambda v:v-65536 if v&32768 else v)(w(x&~3)>>(8*(x&2))&65535)
    b=lambda x:w(x&~3)>>(8*(x&3))&255; R=[]
    for o in range(t,t+0x80*n,0x80):
        if not w(o): continue
        for k in np.nonzero(a==o)[0]:
            e=int(k)*4-0xa4; 
            if e<0x41b000: continue
            q=w(e,0x70)
            if not 0x500000<q<0x2000000 or w(q)!=0x15f680: continue
            v=w(q,0x8c)&0x1ffffff; r=w(v,0x60)&0x1ffffff; c=lambda x:max(0,min(999,s(r+x)+s(r+x+2)))
            A,D,E,L=c(0x14),c(0x18),c(0x1c),c(0x20)
            R.append(dict(id=w(o),copy=w(o,4),e=e,lv=b(r+0x25),A=A,D=D,E=E,L=L,hp=w(r),maxhp=w(r,4),got=(s(v+0x78),s(v+0x7a),b(v+0x7c),b(v+0x7d),b(v+0x7e)),want=(min(999,A+(s(v+0x90)&65535)),min(999,L//5+D+(s(v+0x92)&65535)+E//2),(E//10+L//20)&255,(E//10+L//20)&255,L>>3&255),el=(b(v+0x8a),b(v+0x8b)),red=[s(v+2*i) for i in range(5)],mind=w(e,0x58),lo=b(e+0x10)&15))
    return R
def values(files):
    bad=n=0; seen=set()
    for f in files:
        for r in fighters(f):
            k=(r['id'],r['lv'],r['got'])
            if k in seen: continue
            seen.add(k); n+=1; bad+=r['got']!=r['want']
            if r['got']!=r['want']: print('BAD',f,'%x'%r['id'],r['got'],r['want'])
    print(n,'different fighters,',bad,'off')
if sys.argv[1].endswith('.rss'): values(sys.argv[1:]); sys.exit()
tot=bad=0; kinds={}
for run in sys.argv[1:]:
    T=open('run/%s/%s.err'%(run,run),'rb').read().replace(b'\0',b'').decode('latin1')
    C=[(m[1],int(m[2]),*[int(x,16) for x in m.group(3,4,5,6)]) for m in re.finditer(r'\[call\] (\w+) from \w+ t (\d+) a0 (\w+) a1 (\w+) a2 (\w+) a3 (\w+)',T)]
    st=[]
    for f in sorted(glob.glob('run/%s/f*.rss'%run)):
        d,w,F=load(f); st.append((d,w,F,{r['e']:r for r in fighters(f)}))
    chain={}
    for i,c in enumerate(C):
        if c[0]!='387fe0': continue
        _,t,att,de,atk,kind=c
        g=[x for x in st if att in x[3] and de in x[3]]
        g0=[x for x in st if de in x[3]]
        if not g0: continue
        body=g0[0][1](de,0x70); n,last=chain.get(de,(0,-999)); n=n if t-last<=75 else 0
        nx=next((x for x in C[i+1:i+4000] if x[0]=='387fe0' or (x[0]=='3aefd0' and x[2]==body)),None)
        real=nx[3] if nx and nx[0]=='3aefd0' else None
        if real is not None and kind&255!=1: chain[de]=(n+1,t)
        if not g: continue
        d,w,F,P=g[0]; a,b=P[att],P[de]
        p=F(atk+0x14,1)[0]; typ=d[atk+0x22]; o=w(atk,0x48); el=d[o+9]; 
        if el==5: el=a['el'][0]
        ef=F(0x3f32b0+20*el+4*b['el'][1],1)[0] if el<5 and b['el'][1]<5 else 1
        A=a['got'][0]; D=b['got'][1]; base=max(0,2*A-D)/4 if typ==1 else A
        lo=(base*.98+a['got'][3])*(1+.01*n)*p*ef; hi=(base*1.02+a['got'][3])*(1+.01*n)*p*ef
        k=kind&255; m={0:1,1:.1,2:.4}[k]; lo,hi=int(lo*m+(.99 if k else 0)),int(hi*m+(.99 if k else 0))
        red=b['red'][el] if el<5 else 0; crit=(int(lo*1.4),int(hi*1.4))
        if real is not None and typ in(1,5):
            ok='ok' if lo<=real<=hi else 'crit' if k==0 and crit[0]<=real<=crit[1] else 'small' if hi<=2 and real<=2 else 'BAD'
            tot+=1; bad+=ok=='BAD'; kinds[(ok,k)]=kinds.get((ok,k),0)+1
            if ok!='ok' or tot<6: print(run,t,'%x->%x'%(a['id'],b['id']),'A',A,'D',D,'power %.2f'%p,'type',typ,'el',el,b['el'][1],'chain',n,'guard',k,'range',lo,hi,'real',real,ok,'red',red)
        elif real is None: kinds[('no damage',k)]=kinds.get(('no damage',k),0)+1
print(tot,'hits,',bad,'off',kinds)
