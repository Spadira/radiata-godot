"""Do the files of the source agree with each other about their functions?

    python tools/py/callcheck.py            counts only
    python tools/py/callcheck.py short      calls that give fewer arguments than the function uses
    python tools/py/callcheck.py kinds      declarations with other kinds of arguments or another result
                                            than the definition

A file can give the exact bytes of the game and still say something untrue: on the PlayStation 2 whole
numbers travel in a0-a3, t0-t3 and decimals in f12-f19, each counted on its own, so an argument that already
lies in its register can be left out, and a float may stand anywhere in the list. Compiled for a PC such a
call hands over rubbish. "Uses" is worked out through the whole source: an argument that is only handed on
counts when the one who gets it uses it. The reading is by patterns, not by a real C++ parser: member
functions and helpers inside structures are only seen in part.
"""
import collections, os, re, subprocess, sys

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
def files(): return [p for p in subprocess.run(['git','ls-files','src','equivalent'],capture_output=True,stdin=subprocess.DEVNULL).stdout.decode().split('\n') if re.search(r'\.(c|cpp)$',p)]
def rd(p): return open(p,'rb').read().decode('utf-8','surrogateescape')
def strip(t): # same length, comments, strings and # lines blanked
    f=lambda m:re.sub(r'[^\r\n]',' ',m[0])
    t=re.sub(r'/\*.*?\*/|//[^\n]*',f,t,flags=re.S); t=re.sub(r'"(?:\\.|[^"\\\n])*"',lambda m:m[0] if m[0]=='"C"' else '"'+' '*(len(m[0])-2)+'"',t)
    return re.sub(r'(?m)^[ \t]*#[^\n]*(?:\\\r?\n[^\n]*)*',f,t)
def close(t,i,o='(',c=')'):
    d=0
    for k in range(i,len(t)):
        if t[k]==o:d+=1
        elif t[k]==c:
            d-=1
            if d==0:return k
def split(s):
    if s.strip() in('','void'):return []
    r=[];d=0;c=''
    for ch in s:
        if ch in'([{':d+=1
        if ch in')]}':d-=1
        if ch==',' and d==0:r.append(c.strip());c=''
        else:c+=ch
    return r+[c.strip()]
BASIC=re.compile(r'^(?:(?:extern|static|inline|const|unsigned|signed|volatile|register|"C"|__declspec\(\w+\))\s+)*(void|int|char|short|long|float|bool|u8|s8|u16|s16|u32|s32|unsigned|signed|double|__int128|u64|s64|undefined\d*|uint|uchar|ushort)?\s*$')
def isfloat(x): return bool(re.match(r'^(const\s+)?float(\s+\w+)?$',x.strip()))
def pname(x):
    m=re.match(r'.*?\(\s*\*\s*(\w+)\s*\)',x)
    if m:return m[1]
    x=re.sub(r'\[[^\]]*\]','',x); w=re.findall(r'\w+',x)
    return w[-1] if len(w)>1 and not re.search(r'[*&]\s*$',x) else ''
def hidden(ret): # does it hand a structure back through a0
    r=ret.strip()
    return not r.endswith('*') and not r.endswith('&') and not BASIC.match(r)
class Fn: pass
HEAD=re.compile(r'[;{}",][^;{}",()]*$')
def image(p,a):
    """In the files of the title (_a) and of the fight (_b) an address from 381180 on is one of their own
    image, which the documents write as 1038xxxx and 2038xxxx."""
    m=re.search(r'_([ab])(?:_\d)?[/.]',p) or re.search(r'/f_([12])[0-9a-f]{7}\.',p)
    return {'a':'1','b':'2'}.get(m[1],m[1])+a[1:] if m and a[0]=='0' and int(a,16)>=0x381180 else a
def scan(t,p=''):
    """one pass: definitions, prototypes {addr: [(o,c,type)]}, calls [(addr,start,o,c)]"""
    fs=[];pr={};ca=[]
    for m in re.finditer(r'\bf_([0-9a-f]{8})\s*\(',t):
        o=m.end()-1; e=close(t,o)
        if e is None: continue
        k0=max(t.rfind(ch,max(0,m.start()-160),m.start()) for ch in ';{}",()#'); k0=max(k0,m.start()-161,-1)
        pre=t[k0+1:m.start()]; ty=re.sub(r'\b(extern|static|inline)\b','',pre).strip(); after=t[e+1:e+24].lstrip()
        typ=bool(re.match(r'[A-Za-z_][\w\s*&]*$',ty)) and not re.match(r'(return|else|goto|case|delete|do)\b',ty)
        if typ and after[:1]=='{':
            f=Fn(); f.a=image(p,m[1]); f.ret=ty; f.o=o; f.c=e; f.b=t.index('{',e); f.e=close(t,f.b,'{','}')
            if f.e is None: continue
            f.par=split(t[o+1:e]); fs.append(f)
        elif after[:1] in(';',',') and (typ or (t[k0]==',' and k0>0 and re.fullmatch(r'[*&\s]*',pre) and pr and last==t.rfind(';',0,k0))): pr.setdefault(image(p,m[1]),[]).append((o,e,ty)); last=t.rfind(';',0,m.start())
        else: ca.append((image(p,m[1]),m.start(),o,e))
    for m in re.finditer(r'~\w+\s*\(\s*\)\s*\{',t):
        f=Fn(); f.a='~'; f.ret='void'; f.o=t.index('(',m.start()); f.c=t.index(')',f.o); f.b=m.end()-1; f.e=close(t,f.b,'{','}'); f.par=['int (int)this']
        if f.e: fs.append(f)
    return fs,pr,ca
RAW={}
# library functions without a readable source: how many arguments they take
LIB={'00106bb8':3,'00106d70':3,'001094a0':3,'00110808':4,'00115568':6,'00124f90':1,'00125030':1}
def argpos(s,o,e):
    r=[];d=0;b=o+1
    for i in range(o+1,e):
        if s[i] in'([{':d+=1
        if s[i] in')]}':d-=1
        if s[i]==',' and d==0:r.append((b,i));b=i+1
    if s[o+1:e].strip() not in('','void'): r.append((b,e))
    return r
def usage(I):
    """I[p]=(s,fs,PR,CA). -> need {addr: number of parameters really used}. A parameter that is only handed on
    counts when the one who gets it uses it; an unknown receiver counts as using it."""
    best={}
    for p,(s,fs,PR,CA) in I.items():
        for f in fs:
            if f.a!='~' and (f.a not in best or '/auto/' in best[f.a][0] or '/gen/' in best[f.a][0]): best[f.a]=(p,f)
    used={};fwd={}; ar=dict(LIB)
    for p in I:
        if '/gen/' in p or '/auto/' in p: continue
        for nm,a in re.findall(r'(?m)^#define (\w+) f_([0-9a-f]{8})\s*$',RAW.setdefault(p,rd(p))):
            m=re.search(r'\b'+nm+r'\s*\(',I[p][0])
            while m:
                e=close(I[p][0],m.end()-1)
                if e and I[p][0][e+1:e+20].lstrip()[:1]=='{': ar[a]=len(split(I[p][0][m.end():e])); break
                m=re.compile(r'\b'+nm+r'\s*\(').search(I[p][0],m.end())
    for a,(p,f) in best.items():
        s=I[p][0]; body=s[f.b:f.e]; inner=[]
        for b,ms,o,e in I[p][3]:
            if f.b<ms<f.e and (b in ar or b in best and '...' not in best[b][1].par):
                hs=1 if I[p][2].get(b) and hidden(I[p][2][b][0][2]) and b in best and not hidden(best[b][1].ret) else 0
                for k,(x,y) in enumerate(argpos(s,o,e)): inner.append((s[x:y].strip(),b,k+hs,x-f.b,y-f.b))
        for i,x in enumerate(f.par):
            n=pname(x)
            if not n: continue
            U=False; fw=[]
            for m in re.finditer(r'(?<![\w.>])'+re.escape(n)+r'\b(?!\s*:[^:])',body):
                h=next(((b,k) for t,b,k,u,v in inner if t==n and u<=m.start()<v),None)
                if h: fw.append(h)
                elif not fw and re.match(r'\s*=(?!=)',body[m.end():]): break   # written before it is read
                else: U=True;break
            used[a,i]=U; fwd[a,i]=fw
    ch=True
    while ch:
        ch=False
        for k,u in used.items():
            if not u and any((q[1]<ar[q[0]]) if q[0] in ar else used.get(q,q[1]<len(best[q[0]][1].par)) for q in fwd[k]): used[k]=True; ch=True
    need={}
    for a,(p,f) in best.items(): need[a]=max([i+1 for i in range(len(f.par)) if used.get((a,i))],default=0)
    for a,n in ar.items(): need[a]=n
    return need,best
def kind(x):
    x=x.strip()
    if x=='...':return '.'
    if re.search(r'[*&\[]',x): return 'p'
    if re.match(r'(const\s+)?float\b',x):return 'f'
    if re.match(r'(const\s+)?double\b',x):return 'd'
    if re.match(r'(const\s+)?(__int128|long long|long\b|u64|s64|unsigned long)',x):return 'L'
    if BASIC.match(re.sub(r'\s+\w+$','',x)) or BASIC.match(x):return 'i'
    if re.match(r'(ConstructorDestructor|\w*(Fn|Func|Handler|Callback))\b',x):return 'p'   # pointer to a function
    return 'S'
def rk(r,h):
    r=r.strip()
    return 'f' if re.match(r'float$',r) else 'S' if h else 'v' if r=='void' else 'i'

def names():
    return {l[:8]:l.split(' | ')[1] for l in open('docs/functions.txt',encoding='utf-8') if ' | ' in l}
def main():
    what=sys.argv[1] if len(sys.argv)>1 else ''
    N=names(); I={}
    for p in files(): s=strip(rd(p)); I[p]=(s,)+scan(s,p)
    need,best=usage(I)
    R=collections.defaultdict(list); K=collections.Counter()
    for p,(s,fs,PR,CA) in I.items():
        for a,ms,o,e in CA:
            if a not in best or '...' in best[a][1].par: continue
            f=best[a][1]; pr=PR.get(a,[]); hc=bool(pr) and hidden(pr[0][2]); g=len(argpos(s,o,e))+(1 if hc and not hidden(f.ret) else 0)
            if g>=need[a] or (hidden(f.ret) and not hc and pr): continue
            c=next((x for x in fs if x.b<ms<x.e),None)
            if c is None: K['outside a function (member, helper or prototype)']+=1
            R[a].append((p,s.count('\n',0,ms)+1,c.a if c else '-',g,' '.join(s[ms:e+1].split())[:90]))
    if what=='short':
        for a,v in sorted(R.items()):
            print(f"{a} {N.get(a)} ({', '.join(' '.join(x.split()) for x in best[a][1].par)}) uses {need[a]}")
            for p,l,c,g,x in v: print(f'    {p}:{l} | in {c} {N.get(c)} | gives {g}: {x}')
    print(sum(map(len,R.values())),'calls of',len(R),'functions give too few arguments')
    K=collections.Counter(); out=[]
    for p,(s,fs,PR,CA) in I.items():
        called={a for a,*_ in CA}
        for a,L in PR.items():
            if a not in best or a not in called: continue
            f=best[a][1]; d=[kind(x) for x in f.par]; hd=hidden(f.ret)
            for o,c,ty in L[:1]:
                q=[kind(x) for x in split(s[o+1:c])]; hp=hidden(ty)
                if hp and not hd: q=['p']+q
                if hd and not hp: d2=['p']+d
                else: d2=d
                if s[o+1:c].strip()=='' or '.' in q or '.' in d2: 
                    if 'f' in d2: K['open list, callee takes decimals']+=1
                    bad=''
                else:
                    n=min(len(q),len(d2)); bad=''
                    for i in range(n):
                        x,y=q[i],d2[i]
                        if (x=='f')!=(y=='f'): bad='order/kind of argument %d: %s here, %s there'%(i+1,x,y); break
                        if (x=='S')!=(y=='S') : bad='structure by value, argument %d: %s here, %s there'%(i+1,x,y); break
                        if (x=='L')!=(y=='L'): bad='64 bit, argument %d'%(i+1); break
                    # same registers all the same?
                r1,r2=rk(ty,hp),rk(f.ret,hd)
                if not bad and r1!=r2 and 'f' in(r1,r2): bad=f'result {r1} here, {r2} there'
                if not bad and r1 in 'i' and r2=='v' and re.search(r'(=|return|\(|,|if)\s*\(?\w*\)?\s*f_'+a+r'\s*\(',s[c:]): bad='result used, but the function is void'
                if bad: K[re.sub(r' \d+:.*| \d+$','',bad)]+=1; out.append((a,N.get(a),bad,p,' '.join((ty+' ('+s[o+1:c]+')').split()),' '.join((f.ret+' ('+', '.join(f.par)+')').split())))
    out.sort()
    if what=='kinds':
        for x in out: print(' | '.join(map(str,x)))
    print(len(out),'declarations do not fit their definition:',', '.join(f'{n} {t}' for t,n in K.most_common()))
if __name__=='__main__': main()
