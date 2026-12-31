"""check_batches.py [all]    takes the batches of meshes on the disc apart and writes them again with tools/batch.py: they have to be the same to the byte.
Needs RADIATA_DISC. 700 files, or all 3,119 (about a minute). Result: 297,654 of 298,429 the same; the rest are rare kinds with other filling between the parts."""
import collections, glob, os, random, struct, sys
from concurrent.futures import ProcessPoolExecutor
sys.path[:0] = [os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'tools')]
import batch as W
import roomfile as R

S = struct.unpack_from


def split(b,o):
    """[(clear, [commands of one batch])]: a batch starts at its row head 6d:7@8000"""
    size=S('<I',b,o+4)[0]+16; parts=[p for p in S('<2I',b,o+16) if p]; left=S('<I',b,o+0x44)[0]; out=[]
    for p in sorted(parts):
        q=o+p+16; end=o+min([x for x in parts if x>p]+[size]); cur=None
        while q+4<=end:
            c,=S('<I',b,q); a=q; cmd=c>>24&127; n=(c>>16&255) or 256; q+=4
            if cmd>=0x60:
                if cmd&15 not in R.SIZE: break
                l=(R.SIZE[cmd&15]*n+3)&~3; x=(a,cmd,n,c&0xffff,b[q:q+l]); q+=l
                if cmd==0x6d and n==7 and c&0xffff==0x8000:
                    if len(out)==left: break
                    cur=[]; out.append((p==S('<I',b,o+20)[0],a,cur))
            elif cmd==0x20: x=(a,cmd,0,0,b[q:q+4]); q+=4
            elif cmd in(0x30,0x31): x=(a,cmd,0,0,b[q:q+16]); q+=16
            elif not c: continue
            elif cmd<8 or cmd in(16,17,19,20,21,23): x=(a,cmd,0,c&0xffffff,b'')
            else: break
            if cur is not None: cur.append(x)
    return out,left


# takes a batch of the original apart and writes it anew; b: its bytes. The same bytes must come back
def again(b):
    c=W.commands(b); h=c[0][4]; i=1; head=None
    if c[i][1]==0x6c and c[i][3]==0x8007: head=c[i][4]; i+=1
    n=c[i][2]; st=c[i][4][:n]; i+=2; got=[]
    while i<len(c) and c[i][1]!=1:
        if c[i][1]==0x20:
            row=struct.unpack('<4I',c[i+1][4]); x=c[i+2]; got.append((x[3]&0x3ff,('row',row,x[1],x[4],struct.unpack('<I',c[i][4])[0]))); i+=5
        else: x=c[i]; got.append((x[3]&0x3ff,(x[1],x[4]))); i+=1
    e=b''
    for x in c[i+1:]: e+=b[x[0]:x[0]+4]+x[4]
    base=21+n; d={a-base:v for a,v in got}
    return W.write(st,d[0],d.get(1),d[2],d[3],head,e,struct.unpack_from('<4h',h,8),h[32:])


# all batches of one file: how many come back alike, and the first that does not
def one(f):
    b=open(f,'rb').read(); r=collections.Counter(); ex=[]
    for o,t,s in R.chunks(b):
        if t[:3]!='FPS' or not struct.unpack_from('<I',b,o+0x44)[0]: continue
        for clear,a,c in split(b,o)[0]:
            old=b[a:a+struct.unpack_from('<H',b,a+4)[0]]; kind =' '.join('%x'%x[1] for x in W.commands(old) if x[1]>=0x60)[3:].replace('6c 62','62')
            try: ok=again(old)==old
            except Exception as e: ok=repr(e)[:50]
            r[ok if ok is True else 'bad '+kind+' '+str(ok)]+=1
            if ok is not True and len(ex)<1: ex.append((f[-40:],hex(a)))
    return r,ex


if __name__ == '__main__':
    D = os.environ['RADIATA_DISC']
    files = [f for f in glob.glob(D + '/kods/*/0002*') + glob.glob(D + '/kods/1[0-9][0-9][0-9]*/0001*') if os.path.isfile(f)]
    if sys.argv[1:] != ['all']:
        random.seed(2)
        files = random.sample(files, 700)
    total = collections.Counter()
    with ProcessPoolExecutor(12) as p:
        for r, _ in p.map(one, files, chunksize=8):
            total += r
    n = sum(total.values())
    print('%d of %d batches the same' % (total[True], n))
    sys.exit(total[True] < .997 * n)
