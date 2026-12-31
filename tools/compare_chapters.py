"""compare_chapters.py DISC-IMAGE FILE.. : is everybody where the original's own scripts want him, at any point of the story?
FILE = what the order "chapter" of godot/port/day_film.gd has written (state before a night, plans, day, doors, goods). This program reads the scripts of the night, the plans of the day,
the conditions of the doors and what scenes 800 and 516 hand out by itself, with storyscript.py and shops.py of radiata-decomp (RADIATA_DECOMP = its folder), and names whatever the port has otherwise.
Two things it does not know: a plan ordered less than a moment before the night outlives it (night_plans_check.gd), and 264, whose day asks where Jack is."""
import json,sys,re,collections,os,struct
sys.dont_write_bytecode=True
HERE=os.path.dirname(os.path.abspath(__file__)); D=os.path.join(HERE,'..','data','')
sys.path.insert(0,os.path.join(os.environ.get('RADIATA_DECOMP',os.path.join(HERE,'..','..','radiata-decomp')),'tools','py'))
import disc,shops,storyscript
SELLERS=[112,113,114,115,116,117,118,120,121,122,123,124,125,126,127,128,129,130,131,132,133,134,135,136,165,195,212,214,215,222,224,295,299,304]
def words(w):
    """a script of the exported data in words"""
    return storyscript.Script(struct.pack('<%dI'%len(w),*[int(x)&0xffffffff for x in w]),0)
N=json.load(open(D+'scripts/nights.json',encoding='utf8')); P=json.load(open(D+'scripts/plans.json',encoding='utf8')); G=json.load(open(D+'scripts/groups.json',encoding='utf8'))
W={}
def lines(k,w):
    if k not in W: W[k]=[(i,t) for i,t,_,_ in words(w).lines]
    return W[k]
num=lambda s:int(s[:-1],16) if s.endswith('h') else int(s)
grouped={f for g in G for f in g[4]}
unknown=collections.Counter()
def night(x):
    b=x['before']; F=set(b['flags']); A=x['after']; F=(F-grouped)|(set(A['flags'])&grouped)
    V=list(map(int,b['vars'])); all_=b['all']; lead=str(int(b['leads'])); party={int(p[0]) for p in b['party'] if p}
    own={int(k):int(v[3]) for k,v in all_.items()}; plan={int(k):[0,0,0] for k in all_}; again=[]
    day=int(A['clock'])
    def val(e,me):
        m=re.match(r'(self|leader|\d+)\.(own_story|friend_now|level|room)$',e)
        if m:
            w=me if m[1]=='self' else int(lead) if m[1]=='leader' else int(m[1])
            if m[2]=='own_story': return own.get(w,0)
            if m[2]=='level' and w==int(lead): return x.get('level',LEVEL)
            if m[2]=='room': return int(x['room'],16) if w==int(lead) else int(all_[str(w)][6])
            return int(all_[str(w)][{'friend_now':4,'level':5}[m[2]]])
        m=re.match(r'flag ([0-9a-f]+)(?:\.\.([0-9a-f]+))?$',e)
        if m:
            a=int(m[1],16); z=int(m[2] or m[1],16); return sum((a+i in F)<<i for i in range(z-a+1))
        m=re.match(r'V(\d+)$',e)
        if m: return V[int(m[1])]
        m=re.match(r'(\d+)\.record\+7c$',e)
        if m: return plan[int(m[1])][0]
        if re.match(r'-?[0-9a-f]+h?$',e): return num(e)
        if e=='room in place 0': return V[4] if False else None
        return None
    OP={'==':lambda a,b:a==b,'!=':lambda a,b:a!=b,'<':lambda a,b:a<b,'<=':lambda a,b:a<=b,'>':lambda a,b:a>b,'>=':lambda a,b:a>=b}
    def holds(c,me):
        neg=c.startswith('not '); c=c[4:] if neg else c
        if c=='self leads': r=str(me)==lead
        elif c=='self is in the party': r=me in party
        else:
            m=re.match(r'(.+?) (==|!=|<=|>=|<|>) (.+)$',c)
            a,z=(val(m[1],me),val(m[3],me)) if m else (None,None)
            if a is None or z is None: unknown[c]+=1; return False
            r=OP[m[2]](a,z)
        return r!=neg
    def play(me):
        w=N.get(str(me))
        if not w: return
        L=lines(('n',me),w); at={i:n for n,(i,t) in enumerate(L)}; n=0; loc={}
        for guard in range(500):
            if n>=len(L): return
            t=L[n][1]; n+=1
            if t in('end',): return
            m=re.match(r'(end )?if (.+?)(?: goto (\d+))?$',t)
            if m:
                c=m[2]
                for k,v in loc.items(): c=re.sub(r'\b%s\b'%k,str(v),c)
                if holds(c,me):
                    if m[1]: return
                    n=next(j for j,(i,_) in enumerate(L) if i>=int(m[3]))
                continue
            m=re.match(r'goto (\d+)$',t)
            if m: n=next(j for j,(i,_) in enumerate(L) if i>=int(m[1])); continue
            m=re.match(r'(self|\d+) plan ([0-9a-f]+h?)$',t)
            if m:
                w=me if m[1]=='self' else int(m[1]); v=num(m[2]); p=plan.setdefault(w,[0,0,0])
                if (v>>16)>p[1]:
                    if p[2] and p[2]!=w: again.append(p[2])
                    plan[w]=[v&0xffff,v>>16 if v&0xffff else 0,me]
                continue
            m=re.match(r'(set|clear) flag ([0-9a-f]+)$',t)
            if m: (F.add if m[1]=='set' else F.discard)(int(m[2],16)); continue
            m=re.match(r'(self|\d+)\.own_story (=|&=|\|=) (\S+)$',t)
            if m:
                w=me if m[1]=='self' else int(m[1]); v=loc.get(m[3]); v=num(m[3]) if v is None else v
                own[w]=v if m[2]=='=' else own.get(w,0)&v if m[2]=='&=' else own.get(w,0)|v; continue
            m=re.match(r'V(\d+) (=|-=|&=) (\S+)$',t)
            if m:
                k='V'+m[1]; v=val(m[3],me)
                loc[k]=v if m[2]=='=' else loc[k]-v if m[2]=='-=' else loc[k]&v; continue
            if t=='pause' or 'own_bits' in t or t.startswith('reaction'): continue
            unknown[t]+=1
    for me in all_:
        if int(me)<1000: play(int(me))
    for guard in range(200):
        if not again: break
        play(again.pop(0))
    return plan,F,own
def day(who,number,F):
    w=P.get(str(who),{}).get(str(number))
    if not w or not number: return []
    L=lines(('p',who,number),w); out=[]; room=None; skip=None
    for i,t in L:
        if skip is not None:
            if i<skip: continue
            skip=None
        m=re.match(r'label 1\.(\d+)$',t)
        if m: out.append([(int(m[1])&0x1ffff)/60,0,0,room]); continue
        if not out: continue
        m=re.match(r'self is in room ([0-9a-f]+)$',t)
        if m: room=int(m[1],16); out[-1][3]=room; continue
        if t=='self is in no room': room=0; out[-1][3]=0; continue
        m=re.match(r'start script (\d+) kind (\d+)',t)
        if m: out[-1][1:3]=[int(m[2]),int(m[1])]
    return out
if __name__=='__main__':
    LEVEL=0; T=collections.Counter(); flat=lambda h:{int(p):{int(i):int(v[0]) for i,v in g.items() if v[0]} for p,g in h.items()}
    H=shops.Shops(disc.Disc(sys.argv.pop(1))); first=H.hand_out(800,2); stock=[flat(first),flat(H.hand_out(516,4,first))]
    for f in sys.argv[1:]:
        x=json.load(open(f)); x['all']=None; LEVEL=int(x['before']['level'])
        plan,F,own=night(x); A=x['after']['all']; name=f.split('/')[-1][:-5]; bad=[]
        for k,v in A.items():
            if int(k)>999: continue
            got=[int(v[0]),int(v[1])]; want=plan[int(k)][:2]
            b=x['before']['all'][k]
            if got!=want: bad.append('%s plan %s, original %s (before %s)'%(k,got,want,[int(b[0]),int(b[1])]))
            if int(v[3])!=own[int(k)]: bad.append('%s own story %d, original %d'%(k,v[3],own[int(k)]))
            S=day(int(k),int(v[0]),set(A and x['after']['flags']))
            T['people']+=1
            if S and int(k) not in(264,):
                got={}; cur=None
                q=x['day'][k]
                for mi in range(0,1440,10):
                    for a,z in q:
                        if a==mi: cur=z
                    s=[y for y in S if y[0]<=mi][-1]; T['times']+=1
                    if not cur or int(cur[2])!=(s[3] or 0) and not (s[3]==0 and int(cur[2])in(0,9999,-1)) or [int(cur[0]),int(cur[1])]!=[s[1],s[2]]:
                        T['late']+=1; got.setdefault((str(cur),str(s[1:])),[]).append(mi)
                if got: bad.append('%s day: %s'%(k,[(a,'%02d:%02d'%divmod(m[0],60),len(m)) for a,m in got.items()][:3]))
        NF=set(x['noon']['flags']); NP={int(k):int(v[0]) for k,v in x['noon']['all'].items()}
        def hold(c):
            a=int(c[1]); 
            if int(c[0])&127==1: v=sum(((a&0xffff)+i in NF)<<i for i in range((a>>16&15)+1))
            elif int(c[0])&127==13: v=NP.get(a&0xffff,0)
            else: unknown['door %s'%c]+=1; return None
            return (v==int(c[2]))!=(int(c[0])&128!=0)
        rooms={}
        for k,g in x['doors'].items():
            r,n=k.split(':'); 
            if r not in rooms: rooms[r]=json.load(open(D+'rooms/%s/walk.json'%r,encoding='utf8'))['doors']
            T['doors']+=1
            es=[d for d in rooms[r] if int(d[0])==int(n)]; want=next((d for d in es if all(hold(c) for c in d[4])),[])
            if [str(i) for i in json.loads(json.dumps(want),parse_int=float)]!=[str(i) for i in json.loads(json.dumps(g),parse_int=float)]: bad.append('door %s leads %s, original %s'%(k,g[:3],want[:3]))
        sells=stock[bool({0x305,0x306}&set(x['before']['flags']))]
        for k in SELLERS:
            T['sellers']+=1; g={int(i):int(n) for i,n in x['things'].get(str(k),{}).items() if int(n)}
            if g!=sells.get(k,{}): bad.append('seller %d carries %s, original %s'%(k,g,sells.get(k,{})))
        print('==',name,'level',LEVEL,len(bad),'differ')
        for b in bad[:12]: print('  ',b)
    print(dict(T)); print(unknown.most_common(12))
