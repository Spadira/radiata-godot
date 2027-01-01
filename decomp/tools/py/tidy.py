"""Make drafted code read as if written by hand, as far as the compiled code stays exact.

    python tools/py/tidy.py [FILE ... | LIST.txt]      without anything: all of src/. Changes the files.

Tried in every function, kept only when it still equals the game byte for byte:
  - a helper (t1, r2, v3 ...) used once goes into the place where it is used; one nobody reads goes away
  - v4 = v3 : both become one variable, unless it would then hold two different things
  - x = x | 8 -> x |= 8;  (a < b) != 0 -> a < b;  brackets around a single thing
  - goto to the end -> return;  if (a) { if (b) -> if (a && b);  labels nobody jumps to
Comments stay. When a group of changes fails, it is halved until the ones at fault are found.
"""
import re,os,sys,time,collections,subprocess
from concurrent.futures import ThreadPoolExecutor
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import rs,match
os.chdir(rs.ROOT); OUT='build/tidy'; os.makedirs(OUT,exist_ok=True)
TMP='t[0-9]+|[rvlw][0-9]+'
def blank(t):
    t=re.sub(r'/\*.*?\*/|//[^\n]*|"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'',lambda m:re.sub(r'[^\n]',' ',m[0]),t,flags=re.S)
    return re.sub(r'(?m)^[ \t]*#(?:[^\n]*\\\n)*[^\n]*',lambda m:re.sub(r'[^\n]',' ',m[0]),t)
def close(s,i):
    d=0
    for k in range(i,len(s)):
        c=s[k]
        if c in '([{': d+=1
        elif c in ')]}':
            d-=1
            if d==0: return k
def bodies(t):
    s=blank(t); out=[]
    for m in re.finditer(r'\bf_([0-9a-f]{8})(?:__\w+)?\s*\(',s):
        e=close(s,m.end()-1)
        if e is None: continue
        q=re.match(r'\s*\{',s[e+1:e+60])
        if not q: continue
        b=e+q.end(); z=close(s,b)
        if z: out.append((b,z+1,int(m[1],16)))
    return out
def decl(s,v):
    """places where v is declared without a value: (start,end) of its piece, or None"""
    for m in re.finditer(r'(?:^|(?<=[;{}]))\s*((?:unsigned |signed |struct )?\w+(?: int| char| short| long)?)\s+([^;=(){}]*);',s):
        for k in re.finditer(r'(\**)\s*\b(\w+)\b\s*(?=,|$)',m[2]):
            if k[2]==v: return m[1].strip(),k[1],m.start(2)+k.start(),m.start(2)+k.end(),m
    return None
PURE=re.compile(r'[A-Za-z_]\w*\s*\(')
def stmts(s,v): return [m for m in re.finditer(r'(?<!->)(?<!\.)\b%s\b'%v,s)]
def text_cands(t,s):
    out=[]
    for m in re.finditer(r'(?<=[;{})e])\s*(?<![\w>.])([\w][^;{}=]*?) = ([^;{}]*);',s):          # x = x | 8
        a,e=t[m.start(1):m.end(1)],t[m.start(2):m.end(2)]; r=None
        if not e.startswith(a+' ') or '/*' in t[m.start(1):m.end()] or '"' in e: continue
        r=re.match(r'(\+|-|\*|/|\||&|\^|<<|>>|%) (.+)$',e[len(a)+1:],re.S)
        if not r: continue
        o,x=r[1],r[2]
        if re.search(r'^[^\s(]*(\([^()]*\))*\s*[-+*/|&^<>?=%]',blank(x)) and not simple(x): continue
        if x[0]=='(' and close(x,0)==len(x)-1 and not re.match(r'\((int|char|short|unsigned|struct|float|long|void)\b',x): x=x[1:-1]
        new=a+('++' if (o,x)==('+','1') else '--' if (o,x)==('-','1') else ' %s= %s'%(o,x))+';'
        out.append(('re',t[m.start(1):m.end()],new))
    neg={'<':'>=','>=':'<','>':'<=','<=':'>','==':'!=','!=':'=='}
    for m in re.finditer(r'\(',s):
        e=close(s,m.start())
        if e is None: continue
        q=re.match(r' (!=|==) 0(?=\)|;| &&| \|\|)',s[e+1:e+12]); c=t[m.start()+1:e]
        if q and '/*' not in c and '\n' not in c:
            f=[k for k in re.finditer(r' (<|>|<=|>=|==|!=|&&|\|\|) ',s[m.start()+1:e]) if blank(c)[:k.start()].count('(')==blank(c)[:k.start()].count(')')]
            if len(f)==1 and f[0][1] in neg and ' ? ' not in c:
                o=f[0]; n=c if q[1]=='!=' else c[:o.start(1)]+neg[o[1]]+c[o.end(1):]
                old=t[m.start():e+1+q.end()]; single=s[m.start()-1:m.start()]=='(' and s[e+1+q.end():e+2+q.end()]==')'
                out.append(('re',old,n if single else '('+n+')'))
        elif re.search(r'(?:[-+*/|&^<>=,(]|\breturn) ?$',s[:m.start()]) and not re.match(r'\s*[\w(*&~]',s[e+1:e+4]) and c.strip() and not re.match(r'[*&]',c):
            if re.fullmatch(r'[\w.>\-]+|\w+\([^()]*\)',c) and '-' not in c.replace('->',''): out.append(('re',t[m.start()-1:e+2],t[m.start()-1]+c+t[e+1:e+2]))
    for m in re.finditer(r'\(\w[\w ]*\**\)\(',s):                                              # (T*)(f(x)) = (T*)f(x)
        i=m.end()-1; e=close(s,i); c=t[i+1:e] if e else ''
        if e and re.fullmatch(r'\w+(?:->\w+)*|\w+\(.*\)',c,re.S) and simple(c) and not re.match(r'\s*(\(|\[|->|\.)',s[e+1:e+5]): out.append(('re',t[m.start():e+1],t[m.start():i]+c))
    for m in re.finditer(r'\b(L\w+): ;[ \t]*\n?',s):
        n=len(re.findall(r'\bgoto %s;'%m[1],s)); r=re.match(r'\s*(return\b[^;]*;|\}\s*$)',s[m.end():])
        if not n: out.append(('re',t[m.start():m.end()],''))
        elif r: out.append(('re','goto %s;'%m[1],r[1] if r[1][0]=='r' else 'return;'))
    for m in re.finditer(r'\b(%s) = ([^;{}]*);\s*return \1;'%TMP,s):
        if '/*' not in t[m.start():m.end()]: out.append(('re',t[m.start():m.end()],'return %s;'%t[m.start(2):m.end(2)]))
    for m in re.finditer(r'\bif \(',s):                                                          # if (a) { if (b) { } }
        e=close(s,m.end()-1); q=re.match(r' \{\s*if \(',s[e+1:]) if e else None
        if not q: continue
        i=e+1+q.end()-1; f=close(s,i); q=re.match(r' \{',s[f+1:]) if f else None
        if not q: continue
        g=close(s,f+2); h=close(s,e+2)
        if not g or not h or s[g+1:h].strip() or re.match(r'\s*else\b',s[h+1:]) or '/*' in t[e:i] or '/*' in t[g:h]: continue
        A,B=(('('+y+')' if re.search(r'\|\||\?|[^=!<>]=[^=]',blank(y)) else y) for y in (t[m.end():e],t[i+1:f]))
        out.append(('re',t[m.start():h+1],'if ('+A+' && '+B+') {'+re.sub(r'\n    ','\n',t[f+3:g])+'}'))
    return list(dict.fromkeys(out))
def cands(t):
    """(kind, name) for one body"""
    s=blank(t); out=[]
    for v in dict.fromkeys(re.findall(r'\b(?:%s)\b'%TMP,s)):
        d=decl(s,v)
        if not d: continue
        use=[m for m in stmts(s,v) if not d[2]<=m.start()<d[3]]
        w=[m for m in use if re.match(r'\s*=(?!=)',s[m.end():]) and re.search(r'[;{}:)]\s*$|\belse\s*$',s[:m.start()])]
        rd=[m for m in use if m not in w]
        if w and not rd: out.append(('dead',v))
        elif len(w)==1 and len(rd)==1 and rd[0].start()>w[0].start():
            e=s.index(';',w[0].end()); mid=s[e+1:rd[0].start()]
            if not re.search(r'[;{}]',mid) and not re.search(r'\b(while|for|do)\b',mid) and s[w[0].end():e].count('{')==0: out.append(('in',v))
            elif s[w[0].end():rd[0].start()].count('\n')<=5 and '{' not in mid.replace('{',' ',1) and not PURE.search(re.sub(r'\b(FIELD|BITF0?|int|SELF|SUB)\s*\(','(',s[w[0].end():e])) and e-w[0].end()<70: out.append(('in',v))
    for m in re.finditer(r'(?:[;{}]|\belse|\))\s*(%s) = (%s);'%(TMP,TMP),s):
        if m[1]!=m[2]: out.append(('co',m[1],m[2]))
    return list(dict.fromkeys(out))+text_cands(t,s)
def simple(e): return re.fullmatch(r'[\w.>\-]+(\[[^\]]*\])?|[\w]+\(.*\)|\(.*\)',e,re.S) and close('('+blank(e)+')',0)==len(e)+1 and not re.search(r'^\(.*\)\s*\S.*\(.*\)$',e,re.S) and '-' not in e.replace('->','')
def undeclare(t,v):
    s=blank(t); d=decl(s,v); m=d[4]; a,b=d[2],d[3]
    if s[m.start(2):a].strip()=='' and s[b:m.end(2)].strip()=='':            # the only one
        x=m.start(1); y=m.end() 
        while y<len(t) and t[y]==' ': y+=1
        ls=t.rfind('\n',0,x)
        if t[ls+1:x].strip()=='' and t[y:y+1]=='\n': x=ls+1; y+=1
        return t[:x]+t[y:]
    r=re.match(r'\s*,\s*',s[b:])
    if r: return t[:a]+t[b+r.end():]
    q=s.rindex(',',0,a); return t[:q]+t[b:].lstrip(' ') if t[b:].lstrip(' ')[:1]==';' else t[:q]+t[b:]
def selfmade(s,v): return len(re.findall(r'\b%s = [^;]*(?:\b%s->|FIELD\([^,;]*, (?:\([^()]*\))?%s\b|\w\((?:[^;]*[(, )])?%s\b)[^;]*;'%(v,v,v,v),s))
def apply(t,k,v,o=None):
    if k=='re': return t.replace(v,o) if v in t and v!=o and (o or 'goto '+v.split(':')[0]+';' not in t) else None
    if k=='co':
        s=s0=blank(t); d=decl(s,o)
        if v[0]!='l' and re.search(r'\b%s->|FIELD\([^,;]*, (?:\([^()]*\))?%s\b|(?<!if )(?<!while )(?<!\w )[\w*]\)?\((?:[^;=<>]*[(, )])?%s\b(?! [=!<>&])'%(o,o,o),re.sub(r'\b%s = %s;'%(v,o),';',s)):
            if any(not re.fullmatch(r'(?:%s|-?\w+)'%re.escape(o),e.strip()) or re.fullmatch(TMP,e.strip()) and e.strip()!=o for e in re.findall(r'\b%s = ([^;]*);'%v,s)): return None
        if not d or not decl(s,v): return None
        for m in reversed([m for m in stmts(s,o) if not d[2]<=m.start()<d[3]]):
            if s[m.start()-2:m.start()]=='->' or s[m.start()-1:m.start()]=='.': continue
            t=t[:m.start()]+v+t[m.end():]
        t=undeclare(t,o); s=blank(t)
        if v[0]!='l' and selfmade(s,v)>selfmade(s0,v)+selfmade(s0,o): return None    # one name, one meaning: not fighter = brain_of(fighter)
        for m in reversed(list(re.finditer(r'(?<=[;{})e])\s*\b%s = %s;'%(v,v),s))):
            a=s.index(v,m.start())
            bare=re.search(r'[;{}]\s*$',s[:a]); t=t[:m.start() if bare else a]+('' if bare else ';')+t[m.end():]
        return t
    s=blank(t); d=decl(s,v)
    if not d: return None
    use=[m for m in stmts(s,v) if not d[2]<=m.start()<d[3]]; ty=(d[0]+' '+d[1]).strip()
    if k=='in' and len(use)!=2: return None
    if k=='dead' and any(not re.match(r'\s*=(?!=)',s[m.end():]) for m in use): return None
    if k=='dead':
        for m in reversed(use):
            e=s.index(';',m.end()); q=s.index('=',m.end())+1; ex=t[q:e].strip()
            if PURE.search(re.sub(r'\b(FIELD|BITF0?|sizeof|int|SELF|SUB)\s*\(','(',s[q:e])): t=t[:m.start()]+ex+t[e:]
            else:
                a=m.start(); y=e+1; ls=t.rfind('\n',0,a)
                if t[ls+1:a].strip()=='' and t[y:y+1]=='\n' and re.search(r'[;{}]\s*$',s[:a]): t=t[:ls+1]+t[y+1:]
                elif re.search(r'[;{}]\s*$',s[:a]): t=t[:a]+t[y:].lstrip(' ')
                else: t=t[:a]+';'+t[y:]
        return undeclare(t,v)
    m,u=use; e=s.index(';',m.end()); q=s.index('=',m.end())+1; ex=t[q:e].strip()
    whole=re.search(r'(?:=|\(|,|\breturn)\s*$',s[:u.start()]) and re.match(r'\s*[;,)]',s[u.end():]) and not re.search(r'\(\s*\w+\s*\**\s*\)\s*$',s[:u.start()])
    new=ex if whole or simple(ex) else '('+ex+')'
    a=m.start(); y=e+1; ls=t.rfind('\n',0,a); t2=t[:u.start()]+new+t[u.end():]
    if t[ls+1:a].strip()=='' and t[y:y+1]=='\n': t2=t2[:ls+1]+t2[y+1:]
    else: t2=t2[:a]+t2[y:].lstrip(' ')
    return undeclare(t2,v)
def notes(t): return sorted(re.sub(r'\s+',' ',x) for x in re.findall(r'/\*.*?\*/|//[^\n]*',t,re.S))
def variant(t,cs):
    n=0
    for c in cs:
        try: x=apply(t,*c)
        except (ValueError,TypeError,IndexError): x=None
        if x and notes(x)!=notes(t): x=None                      # no remark may get lost
        if x: t=x; n+=1
    return t
def verdicts(p,text,tag):
    q='%s/%s%s'%(OUT,tag,os.path.splitext(p)[1]); open(q,'w',encoding='utf-8',newline='',errors='surrogateescape').write(text)
    obj,err=match.compile_source(q,obj=q+'.o')
    if obj is None: return None,err
    return {a:st=='EXACT' for _,a,st,_,_ in match.check(obj)},''
def assemble(t,bs,new):
    out=[];p=0
    for b,z,a in bs: out+= [t[p:b],new.get(a,t[b:z])]; p=z
    return ''.join(out+[t[p:]])
def bad_at(err,text,bs,new):
    """functions blamed by the compiler's line numbers"""
    ln=[int(x) for x in re.findall(r'(?m)^#\s*(\d+):',err)]
    out=set()
    x=bodies(text); L=[0]+[m.end() for m in re.finditer('\n',text)]
    for l in ln:
        if l-1<len(L):
            c=L[l-1]; e=L[l] if l<len(L) else len(text)
            out|={a for b,z,a in x if b<e and z>c}
    return out
def work(p):
    t=open(p,encoding='utf-8',errors='surrogateescape').read(); tag=p.replace('/','_').rsplit('.',1)[0]
    bs=[x for x in bodies(t) if x]; cur={a:t[b:z] for b,z,a in bs}
    if len(cur)!=len(bs): return p,t,0,0,'double'
    total=0; builds=0; no=collections.defaultdict(set); first=None
    for sweep in range(12):
        job={}
        for a in cur:
            c=[x for x in cands(cur[a]) if x not in no[a]]
            if c: job[a]=[c]                                   # groups still to try
        if not job: break
        gain=0
        while job:
            new=dict(cur); tried={}
            for a,g in job.items():
                x=variant(cur[a],g[0]); tried[a]=(g[0],x); new[a]=x
            text=assemble(t,bs,new); ok,err=verdicts(p,text,tag); builds+=1
            if ok is None:
                b=bad_at(err,text,bs,new)&set(tried)
                if not b: b=set(list(tried)[:max(1,len(tried)//2)])
                ok=None
            for a in list(job):
                g,x=tried[a]
                if ok is None and a not in b: continue          # say nothing yet
                if ok is not None and ok.get(a):
                    gain+=len(g); cur[a]=x; job[a].pop(0)
                elif x==cur[a] or len(g)==1:
                    no[a]|=set(g); job[a].pop(0)
                else: h=len(g)//2; job[a][0:1]=[g[:h],g[h:]]
                if job[a]:                                       # what is still there after the last change
                    have=set(cands(cur[a])); job[a]=[y for y in ([c for c in g2 if c in have] for g2 in job[a]) if y]
                if not job[a]: del job[a]
        total+=gain
        if not gain: break
    text=assemble(t,bs,cur); ok,err=verdicts(p,text,tag); builds+=1
    good=ok and all(ok.values())
    return p,text,total,builds,'ok' if good else 'BAD '+err[:200]
if __name__=='__main__':
    t0=time.time(); fs=sys.argv[1:] or [p for p in subprocess.run(['git','ls-files','src'],capture_output=True,stdin=subprocess.DEVNULL).stdout.decode().split('\n') if re.search(r'\.(c|cpp)$',p)]
    if len(fs)==1 and fs[0].endswith('.txt'): fs=open(fs[0]).read().split()
    with ThreadPoolExecutor(6) as pool:
        for p,text,n,b,st in pool.map(work,fs):
            if n and st=='ok':
                q=p; raw=open(p,'rb').read(); nl='\r\n' if b'\r\n' in raw else '\n'
                open(q,'w',encoding='utf-8',newline=nl,errors='surrogateescape').write(text)
            if n or st!='ok': print(p,'|',n,'folded |',b,'builds |',st)
    print(round(time.time()-t0),'s')
