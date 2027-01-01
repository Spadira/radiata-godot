"""Compare every jump table a source file compiles to with the retail one. usage: jumptables.py file.cpp ...
Tables come out of .rel.rodata (words pointing into .text); the retail address comes from the lui/addiu before each `jr`."""
import sys,re,struct,os; sys.path.insert(0,'tools/py')
import match,rs
from concurrent.futures import ThreadPoolExecutor
def ob(p):
    d=open(p,'rb').read(); sh=struct.unpack_from('<I',d,32)[0]; n,sx=struct.unpack_from('<HH',d,48)
    S=[struct.unpack_from('<10I',d,sh+40*i) for i in range(n)]; nm=lambda t,o:d[t[4]+o:d.index(b'\0',t[4]+o)].decode()
    return d,S,[nm(S[sx],s[0]) for s in S],nm
def rd(t,n,A):
    try:
        b=rs.read(t|(A&0xf0000000),n)
        if b and len(b)==n: return b
    except Exception: pass
    return rs.read(t,n)
def one(f):
    a=re.search(r'f_([0-9a-f]{8})',os.path.basename(f)).group(1); A=int(a,16)
    o,e=match.compile_source(f,obj=os.path.join(rs.ROOT,'build','jt_%s.o'%a))
    if not o: return a,['COMPILE FAILED']
    d,S,N,nm=ob(o)
    for x in (o,o+'.alias'):
        if os.path.exists(x): os.remove(x)
    sy=[s for s in S if s[1]==2][0]; st=S[sy[6]]
    sym=[struct.unpack_from('<IIIBBH',d,sy[4]+16*i) for i in range(sy[5]//16)]
    F=[(s[5],s[1],s[2]) for s in sym if nm(st,s[0]).startswith('f_'+a) and s[5] and N[s[5]].startswith('.text')]
    if not F: return a,['NO SYMBOL']
    sec,base,size=F[0]; code=d[S[sec][4]+base:S[sec][4]+base+size]; T={}
    for r in S:
        if r[1] not in (4,9) or r[7] not in range(len(S)) or 'rodata' not in N[r[7]]: continue
        step=12 if r[1]==4 else 8
        for i in range(r[5]//step):
            off,info=struct.unpack_from('<II',d,r[4]+i*step); s=sym[info>>8]
            if s[5]!=sec: continue
            add=struct.unpack_from('<I',d,r[4]+i*step+8)[0] if step==12 else struct.unpack_from('<I',d,S[r[7]][4]+off)[0]
            T.setdefault(r[7],{})[off]=s[1]+add-base
    w=struct.unpack('<%dI'%(size//4),code); ret=struct.unpack('<%dI'%(size//4),bytes(rs.read(A,size))); out=[]
    # our table offset for each jr: .rel.text entries on the lui/addiu
    rt={}
    for r in S:
        if r[1] in (4,9) and r[7]==sec:
            step=12 if r[1]==4 else 8
            for i in range(r[5]//step):
                off,info=struct.unpack_from('<II',d,r[4]+i*step); rt[(off-base)//4]=(info&255,sym[info>>8])
    for i,x in enumerate(ret):
        if x&0xfc1fffff!=8 or x>>21&31==31: continue
        bound=hi=t=off=k=None
        for j in range(i-1,max(-1,i-40),-1):
            y=ret[j]
            if y>>26==0x0b and bound is None: bound=y&0xffff
            if t is None and y>>26==0x09 and j in rt and rt[j][0]==6: lo=y&0xffff; t=lo-0x10000 if lo&0x8000 else lo; q=rt[j][1]; k=q[5]; ad=w[j]&0xffff; off=q[1]+(ad-0x10000 if ad&0x8000 else ad)
            if t is not None and y>>26==0x0f and hi is None: hi=(y&0xffff)<<16
        if None in (bound,hi,t,off): out.append('jr@%d UNREAD'%i); continue
        R=[v-(A&0x0fffffff) for v in struct.unpack('<%dI'%bound,bytes(rd(hi+t,bound*4,A)))]; M=[T.get(k,{}).get(off+4*z) for z in range(bound)]
        bad=[z for z in range(bound) if R[z]!=M[z]]
        out.append('jr@%d table %x entries %d %s'%(i,hi+t,bound,'OK' if not bad else 'DIFFER at %s'%bad[:12]))
    return a,out
if __name__=='__main__':
    fs=[x for x in sys.argv[1:]]
    if fs==['-']: fs=sys.stdin.read().split()
    with ThreadPoolExecutor(6) as ex:
        n=0
        for a,o in ex.map(one,fs):
            for l in o: n+=1; print(a,l)
    print(len(fs),'files',n,'tables')
