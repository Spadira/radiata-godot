"""attacks.py STATE.rss [all] | write STATE.rss -- the attacks of every person (library of file kind 4 in memory during a battle, magic 0CPA): per weapon record the attacks 0..9 there are, V = Volty,
the combo given by the disc, and how many pairs of attacks have a link. Without 'all': only people who can join the party (001..130)."""
import struct,sys
from names import base,name
def unpack(d,p,size):                              # SLZ type 3, as slz3.py
    o=[]; bits=0; n=1; h=lambda: struct.unpack_from('<H',d,p)[0]
    while len(o)*2<size:
        n-=1
        if n==0: bits=h(); n=16; p+=2
        else: bits>>=1
        t=h()
        if bits&1: o.append(t); p+=2; continue
        dist=t&0xfff
        if dist==0: break
        for i in range((t>>12)+2): o.append(o[len(o)-dist])
        p+=2
    return struct.pack('<%dH'%len(o),*o)
def library(m):
    w=lambda a,q='I':struct.unpack_from('<'+q,m,a&0x1ffffff)[0]
    h=w(w(0x37fe40)+0x98+0x14); n=w(h+4,'H'); r={}
    for k in range(n):
        o=w(h+8+2*k,'H')
        if o==0xffff: continue
        a=h+8+2*n+4*o; d=m[a:a+0x8000]
        r[k]=unpack(d,16,struct.unpack_from('<I',d,8)[0]) if d[:3]==b'SLZ' else d
    return r
def records(d):
    assert d[:4]==b'0CPA'; p=0x40
    for _ in range(struct.unpack_from('<H',d,8)[0]):
        cnt,n=d[p+3],d[p+4]; o=p+0xc+((n*(n+1)+3)&~3); t=o; first=struct.unpack_from('<H',d,o)[0]; mv={}
        for _ in range(cnt-first):
            i=struct.unpack_from('<H',d,t)[0]
            if t>=len(d) or i>=cnt: break
            mv[i]=d[t:t+0x10]; t+=d[t+2]*60+0x10
            if t-p>=struct.unpack_from('<H',d,p+10)[0]: break
        yield tuple(d[p:p+3]),cnt,n,d[p+5:p+10],d[p+0xc:p+0xc+n*(n+1)],mv
        p+=struct.unpack_from('<H',d,p+10)[0]
def table(m):
    """[(person, (k0,k1,k2), combo, [(attack, hits, power %, reach, kind, form)])]"""
    L=library(m); T=[]
    for k in sorted(L):
        if k>0x130: continue
        d=L[k]; p=0x40
        for _ in range(struct.unpack_from('<H',d,8)[0]):
            n=d[p+4]; t=p+0xc+((n*(n+1)+3)&~3); end=p+struct.unpack_from('<H',d,p+10)[0]; mv=[]
            while t<end:
                i,c,el,reach,kind,form=struct.unpack_from('<HBBHBB',d,t)
                if 25<=i<35: mv.append((i-25,c,round(sum(struct.unpack_from('<f',d,t+16+60*j+20)[0] for j in range(c))*100),reach,kind,form))
                t+=16+60*c
            T.append((k,tuple(d[p:p+3]),tuple(d[p+5:p+10]),mv)); p=end
    return T
def write(m,path):
    """the table for ps2xRuntime/src/lib/player_attacks.cpp: what can be chosen = hits (kind 0) and shots (kind 1) that do harm, and whatever the disc's own combo has;
    help = the other moves, 10 = the big spell (motion 14). Who has no attack at all borrows Jack's first three as his numbers 1 to 3 (0 is a barrier); a big spell that does harm counts as an attack (10)."""
    o=['// made by attacks.py write STATE.rss: person, key of the record, combo of the disc (-1 = none), attacks {number, hits, strength in %, from far}, help {number, kind, for whom, effect, its value, hits, strength}, borrows\n']
    L=library(m); T=table(m); arms={k for k,key,c,mv in T if any(x[4]<2 and x[5]==3 and x[2]>0 for x in mv)}; at={}
    for k,key,c,mv in T:
        d=L[k]; p=at.get(k,0x40); n=d[p+4]; t=p+0xc+((n*(n+1)+3)&~3); end=p+struct.unpack_from('<H',d,p+10)[0]; at[k]=end; hp=[]
        while t<end:
            i,cnt,_,_,kind,form=struct.unpack_from('<HBBHBB',d,t); a=i-25 if 25<=i<35 else 10 if i==14 else -1
            if a>=0 and (a==10 or kind>1) and kind<8:
                e=[struct.unpack_from('<II',d,t+16+60*q+0x1c+8*r) for q in range(cnt) for r in range(4)]; e=next((x for x in e if x[0]==0x17),next((x for x in e if x[0] not in(0,0xffffffff)),(0,0)))
                hp.append((a,kind,form,e[0],e[1] if e[1]<1000 else 0,cnt,round(sum(struct.unpack_from('<f',d,t+16+60*q+20)[0] for q in range(cnt))*100)))
            t+=16+60*cnt
        if k==1: continue
        big=next((x for x in hp if x[0]==10 and x[1]<2),None); b=k not in arms and big is None; a=[(x,0,0,0) for x in (1,2,3)] if b else [(x[0],x[1],x[2],int(x[3]>=400)) for x in mv if (x[4]<2 and x[5]==3 and x[2]>0) or x[0] in c]
        if b: c=(1,2,255,255,255)
        elif k not in arms: a=[(10,big[5],big[6],1)]; c=(10,255,255,255,255)
        o.append('{0x%x, {%d, %d, %d}, {%s}, {%s}, {%s}, %s},\n'%(k,*key,', '.join(str(x if x<255 else -1) for x in c),', '.join('{%d, %d, %d, %d}'%x for x in a),', '.join('{%d, %d, %d, 0x%x, %d, %d, %d}'%x for x in hp),str(b).lower()))
    open(path,'w',newline='\n').write(''.join(o)); print(len(o)-1,'records',sum('true}' in x for x in o),'borrow')
if __name__=='__main__':
    if sys.argv[1]=='write': write(open(sys.argv[2],'rb').read(0x1c+0x2000000)[0x1c:],'ps2xRuntime/src/lib/player_attacks.inc'); sys.exit()
    m=open(sys.argv[1],'rb').read(0x1c+0x2000000)[0x1c:]; b=base(m); L=library(m)
    for k in sorted(L):
        if k>0x130 and len(sys.argv)<3: continue
        for key,cnt,n,c,x,mv in records(L[k]):
            at=[i-25 for i in mv if 25<=i<35]; print('%3x %-12s %s attacks %s%s%s combo %s matrix %d'%(k,name(m,b,k) if k<0x131 else '',key,''.join(map(str,at)),' V' if 75 in mv else '',' other '+' '.join(str(i) for i in mv if not(25<=i<35 or i in(75,12))) ,' '.join('%d'%v if v<255 else '-' for v in c),n))
